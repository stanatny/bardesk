import Foundation
import Darwin

/// 一次采样的系统指标快照
struct MetricsSnapshot: Equatable {
    var cpuTotal: Double = 0                 // 0...1
    var perCore: [Double] = []               // 每核心 0...1
    var memoryUsedGB: Double = 0
    var memoryTotalGB: Double = 0
    var netDownBytesPerSec: Double = 0
    var netUpBytesPerSec: Double = 0
    var diskUsedGB: Double = 0
    var diskTotalGB: Double = 0
    var diskName: String = "Macintosh HD"
    var date: Date = Date()
    var netHistory: [Double] = []            // 最近 30 个采样的下行速率（字节/秒）
    var inboundCounterStalled = false        // 接口入站计数不可用（出站在走、入站长期不变）
}

/// 错误：指标采集失败（日志用英文）
enum MetricsError: Error {
    case hostStatisticsFailed(Int32)
    case processorInfoFailed(Int32)
}

/// 指标采集服务：每秒采样 CPU / 内存 / 网络，每 10 秒采样磁盘。
/// 采样在后台队列执行，采样状态只在该队列访问；发布 snapshot 时切回主线程。
final class MetricsService: ObservableObject {
    @Published private(set) var snapshot = MetricsSnapshot()

    /// 调试 / 回归测试：注入一份固定的预览数据（不启动采样）
    func usePreviewSnapshot(_ s: MetricsSnapshot) { snapshot = s }

    private var timer: Timer?
    private let queue = DispatchQueue(label: "bardesk.metrics", qos: .utility)

    // CPU 采样状态
    private var lastCoreTicks: [(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)]?
    // 网络采样状态
    private var lastNetBytes: (in: UInt64, out: UInt64)?
    private var tickCounter = 0
    private var inboundStallTicks = 0          // 入站计数连续未变的采样数
    private var outboundMoved = false

    func start(interval: TimeInterval = 1.0) {
        stop()
        // 先取一次基准值，第一秒的 CPU / 网速才不会是假数据
        queue.async { [weak self] in self?.primeBaseline() }
        DispatchQueue.main.async { [weak self] in self?.scheduleTick(interval: interval) }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func scheduleTick(interval: TimeInterval) {
        // 定时器在主线程 RunLoop 上触发，采样工作派发到后台队列
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.sample() }
    }

    private func primeBaseline() {
        _ = readCoreTicks()
        lastNetBytes = readNetBytes()
    }

    private func sample() {
        tickCounter += 1
        let wantDisk = tickCounter % 10 == 1
        queue.async { [weak self] in
            guard let self else { return }
            var next = self.snapshot

            // CPU
            if let cores = self.readCoreTicks() {
                if let last = self.lastCoreTicks, last.count == cores.count {
                    var loads: [Double] = []
                    var totalUser: Double = 0, totalSys: Double = 0, totalIdle: Double = 0, totalNice: Double = 0
                    for (i, cur) in cores.enumerated() {
                        let du = Double(cur.user &- last[i].user)
                        let ds = Double(cur.system &- last[i].system)
                        let di = Double(cur.idle &- last[i].idle)
                        let dn = Double(cur.nice &- last[i].nice)
                        let sum = du + ds + di + dn
                        loads.append(sum > 0 ? (du + ds) / sum : 0)
                        totalUser += du; totalSys += ds; totalIdle += di; totalNice += dn
                    }
                    let total = totalUser + totalSys + totalIdle + totalNice
                    next.cpuTotal = total > 0 ? (totalUser + totalSys) / total : 0
                    next.perCore = loads
                }
                self.lastCoreTicks = cores
            }

            // 内存
            var vm = vm_statistics64()
            var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
            let kr = withUnsafeMutablePointer(to: &vm) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
                }
            }
            if kr != KERN_SUCCESS && tickCounter % 60 == 1 { Log.warn("host_statistics64 failed kr=\(kr)") }
            if kr == KERN_SUCCESS {
                var pageSize: vm_size_t = 0
                host_page_size(mach_host_self(), &pageSize)
                let page = Double(pageSize)
                let used = Double(vm.active_count + vm.wire_count + vm.compressor_page_count) * page
                next.memoryUsedGB = used / 1_073_741_824
                next.memoryTotalGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
            }

            // 网络
            let net = self.readNetBytes()
            if let last = self.lastNetBytes {
                let dIn = net.in &- last.in, dOut = net.out &- last.out
                next.netDownBytesPerSec = Double(dIn)
                next.netUpBytesPerSec = Double(dOut)
                // 入站计数健康检查：出站持续有变化而入站连续 10 秒不变 → 该系统/驱动不上报入站
                if dIn == 0 { self.inboundStallTicks += 1 } else { self.inboundStallTicks = 0; self.outboundMoved = false }
                if dOut > 0 { self.outboundMoved = true }
                let stalled = self.inboundStallTicks >= 10 && self.outboundMoved
                if stalled != next.inboundCounterStalled {
                    next.inboundCounterStalled = stalled
                    if stalled { Log.warn("inbound interface counter appears stalled (outbound moving); showing download as unavailable") }
                }
            }
            self.lastNetBytes = net
            next.netHistory.append(next.netDownBytesPerSec)
            if next.netHistory.count > 30 { next.netHistory.removeFirst(next.netHistory.count - 30) }

            // 磁盘（每 10 秒）
            if wantDisk {
                let url = URL(fileURLWithPath: "/")
                let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeNameKey]
                if let values = try? url.resourceValues(forKeys: keys) {
                    let total = Double(values.volumeTotalCapacity ?? 0)
                    let free = Double(values.volumeAvailableCapacityForImportantUsage ?? 0)
                    next.diskTotalGB = total / 1_000_000_000
                    next.diskUsedGB = (total - free) / 1_000_000_000
                    next.diskName = values.volumeName ?? next.diskName
                }
            }

            next.date = Date()
            DispatchQueue.main.async { self.snapshot = next }
        }
    }

    // MARK: - 读取函数

    private func readCoreTicks() -> [(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)]? {
        var info: processor_info_array_t?
        var count = natural_t(0)
        var processorCount: natural_t = 0
        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &processorCount, &info, &count)
        guard kr == KERN_SUCCESS, let info else { return nil }
        defer {
            let size = vm_size_t(Int(count) * MemoryLayout<integer_t>.size)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), size)
        }
        var result: [(UInt64, UInt64, UInt64, UInt64)] = []
        // CPU_STATE_MAX = 4 个 tick 字段：user, system, idle, nice
        for i in 0..<Int(processorCount) {
            let base = i * Int(CPU_STATE_MAX)
            result.append((UInt64(max(0, info[base + Int(CPU_STATE_USER)])),
                           UInt64(max(0, info[base + Int(CPU_STATE_SYSTEM)])),
                           UInt64(max(0, info[base + Int(CPU_STATE_IDLE)])),
                           UInt64(max(0, info[base + Int(CPU_STATE_NICE)]))))
        }
        return result
    }

    private func readNetBytes() -> (in: UInt64, out: UInt64) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (0, 0) }
        defer { freeifaddrs(ifaddr) }
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let name = String(cString: current.pointee.ifa_name)
            // 只统计活跃的物理 / Wi‑Fi 接口，排除回环与 bridge
            if (flags & IFF_UP) != 0, (flags & IFF_RUNNING) != 0, (flags & IFF_LOOPBACK) == 0,
               name.hasPrefix("en") {
                if let data = current.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                    inBytes &+= UInt64(data.pointee.ifi_ibytes)
                    outBytes &+= UInt64(data.pointee.ifi_obytes)
                }
            }
            ptr = current.pointee.ifa_next
        }
        return (inBytes, outBytes)
    }
}
