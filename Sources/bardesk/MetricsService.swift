import Foundation
import Darwin

/// 一次采样的系统指标快照
struct MetricsSnapshot: Equatable {
    var cpuTotal: Double = 0                 // 0...1
    var perCore: [Double] = []               // 每核心 0...1
    var memoryUsedGB: Double = 0
    var memoryTotalGB: Double = 0
    var diskUsedGB: Double = 0
    var diskTotalGB: Double = 0
    var diskName: String = "Macintosh HD"
    var networkState: NetworkState = .detecting
    var date: Date = Date()
}

/// 指标采集服务：每秒采样 CPU / 内存 / 网络，每 10 秒采样磁盘。
/// 采样在后台队列执行，采样状态只在该队列访问；发布 snapshot 时切回主线程。
final class MetricsService: ObservableObject {
    @Published private(set) var snapshot = MetricsSnapshot()

    /// 调试 / 回归测试：注入一份固定的预览数据（不启动采样）
    func usePreviewSnapshot(_ s: MetricsSnapshot) { snapshot = s }

    /// 网络状态按事件更新（来自 NetworkStatusService），与定时采样无关
    func updateNetworkState(_ state: NetworkState) {
        var next = snapshot
        next.networkState = state
        snapshot = next
    }

    private var timer: Timer?
    private let queue = DispatchQueue(label: "bardesk.metrics", qos: .utility)

    // CPU 采样状态
    private var lastCoreTicks: [(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)]?
    private var tickCounter = 0

    func start(interval: TimeInterval = 1.0) {
        stop()
        // 先取一次基准值，第一秒的 CPU 才不会是假数据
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

}
