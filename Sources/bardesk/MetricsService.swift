import AppKit
import Combine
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
    var networkInterface: String? = nil      // 当前主接口名（如 en0 / en1）
    var netDownBytesPerSec: Double = 0       // 实时下行速率（B/s）
    var netUpBytesPerSec: Double = 0         // 实时上行速率（B/s）
    var netDownHistory: [Double] = Array(repeating: 0, count: 30)  // 最近 30 次采样下行
    var netUpHistory: [Double] = Array(repeating: 0, count: 30)    // 最近 30 次采样上行
    var inboundCounterStalled: Bool = false  // 入站计数健康检查：出站增长而入站连续停滞时自动降级
    // v0.2.0 新增指标
    var gpu = GPUMetrics()
    var battery = BatteryMetrics()
    var thermal = ThermalMetrics()
    var power = PowerMetrics()
    var fan = FanMetrics()
    var date: Date = Date()

    /// 是否具备展示实时流量看板的条件（已连接 + 入站计数健康）
    func shouldShowLiveTraffic(preference: NetworkDisplayPreference) -> Bool {
        guard preference == .auto else { return false }
        return networkState.isConnected && !inboundCounterStalled
    }
}

/// 指标采集服务：按当前屏幕启用的组件按需启停数据源，并分级采样
/// （CPU / GPU / 网络跟随刷新间隔，温度 / 功耗 / 风扇 2 秒，电池 10 秒，磁盘 15 秒）。
/// 采样在后台串行队列执行，合并与发布均在主线程完成，避免与网络路径事件竞态。
final class MetricsService: ObservableObject {
    @Published private(set) var snapshot = MetricsSnapshot()
    /// 启动时一次性探测的硬件能力；只有变化时才发布，不随每秒快照刷新
    @Published private(set) var capabilities = HardwareCapabilities()

    /// 调试 / 回归测试：注入一份固定的预览数据（不启动采样）
    func usePreviewSnapshot(_ s: MetricsSnapshot) { snapshot = s }

    /// 调试 / 回归测试：注入硬件能力（如模拟笔记本电池）
    func usePreviewCapabilities(_ c: HardwareCapabilities) { capabilities = c }

    /// 网络状态按事件更新（来自 NetworkStatusService），同时重置入站停滞检查
    func updateNetworkState(_ state: NetworkState, interface: String? = nil) {
        let stateChanged = snapshot.networkState != state || snapshot.networkInterface != interface
        var next = snapshot
        next.networkState = state
        next.networkInterface = interface
        if stateChanged {
            next.inboundCounterStalled = false
            queue.async { [weak self] in
                self?.inboundStallSeconds = 0
                self?.outboundDuringStall = 0
                self?.isConnectedForHealth = state.isConnected
                self?.needsInterfaceRefresh = true
            }
        }
        snapshot = next
    }

    // MARK: - 调度状态

    private var timer: Timer?
    private var minuteSyncTimer: Timer?
    private var currentInterval: TimeInterval = 1.0
    private var clockCancellables: Set<AnyCancellable> = []
    private let queue = DispatchQueue(label: "bardesk.metrics", qos: .utility)

    /// 当前屏幕启用的组件需要的数据源（仅主线程读写）
    private var requestedKinds: Set<MetricKind> = []

    // 以下状态仅在后台 queue 访问
    private var providers: [MetricKind: MetricProvider] = [:]
    private var activeKinds: Set<MetricKind> = []
    private var nextDue: [MetricKind: TimeInterval] = [:]
    private var queueInterval: TimeInterval = 1.0
    private var suspended = false
    private var didPrime = false
    private var probedHasBattery: Bool?
    private var needsNetworkBaseline = true
    private var memoryFailureLogged = false

    /// 启动时缓存恒定硬件页大小与物理内存总量，避免每秒重复系统调用
    private static let pageSizeBytes: Double = {
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        return Double(pageSize)
    }()
    private static let physicalMemoryGB: Double = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824

    // 以下采样状态仅在后台 queue 访问
    private var lastCoreTicks: [(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)]?
    private var lastNetCounters: [String: (rx: UInt64, tx: UInt64)] = [:]
    private var lastNetSampleTime: TimeInterval?
    private var cachedInterfaces: [(name: String, index: UInt32)] = []
    private var needsInterfaceRefresh: Bool = true
    private var lastInterfaceRefreshTick: Int = -100
    private var netTick = 0
    private var inboundStallSeconds: Double = 0
    private var outboundDuringStall: UInt64 = 0
    private var isConnectedForHealth: Bool = false

    /// 一轮采样收集到的新值（nil 表示本轮未采样该数据源，保留旧值）
    private struct Collected {
        var gpu: GPUMetrics?
        var battery: BatteryMetrics?
        var thermal: ThermalMetrics?
        var power: PowerMetrics?
        var fan: FanMetrics?
    }

    /// 基础指标的增量结果
    private struct Patch {
        var date = Date()
        var cpuTotal: Double?
        var perCore: [Double]?
        var memoryUsedGB: Double?
        var memoryTotalGB: Double?
        var diskUsedGB: Double?
        var diskTotalGB: Double?
        var diskName: String?
        var networkSampled = false
        var netDown: Double = 0
        var netUp: Double = 0
        var stalled: Bool?
    }

    // MARK: - 生命周期

    /// 启动采样。刷新间隔变化时再次调用即可：只重建数据源与定时器，不重复做硬件探测。
    func start(interval: TimeInterval = 1.0) {
        currentInterval = max(1.0, interval)
        stopTimers()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.installClockCalibrationObservers()
            self.scheduleAlignedTick(interval: self.currentInterval)
        }
        let kinds = requestedKinds
        queue.async { [weak self] in
            guard let self else { return }
            let intervalChanged = self.queueInterval != self.currentInterval
            self.queueInterval = self.currentInterval
            self.suspended = false
            if !self.didPrime {
                self.primeBaseline()
                self.didPrime = true
            }
            if self.probedHasBattery == nil {
                let hasBattery = BatteryProvider.probeHasBattery()
                self.probedHasBattery = hasBattery
                Log.info("hardware capability probe: hasBattery=\(hasBattery)")
                DispatchQueue.main.async { [weak self] in
                    self?.capabilities = HardwareCapabilities(hasBattery: hasBattery)
                }
            }
            if intervalChanged {
                for provider in self.providers.values {
                    provider.end()
                }
                self.providers.removeAll()
            }
            self.applyActive(kinds)
        }
    }

    func stop() {
        stopTimers()
        clockCancellables.removeAll()
        queue.async { [weak self] in
            guard let self else { return }
            for provider in self.providers.values {
                provider.end()
            }
            self.providers.removeAll()
            self.activeKinds = []
            self.nextDue.removeAll()
        }
    }

    /// 暂停全部采样（窗口隐藏 / 休眠时调用，恢复后立即刷新）
    func suspendSampling() {
        stopTimers()
        queue.async { [weak self] in self?.suspended = true }
    }

    /// 恢复采样并立刻拉取最新快照
    func resumeSampling() {
        start(interval: currentInterval)
    }

    /// 根据当前屏幕启用的组件更新需要的数据源；未用到的数据源立即停止轮询
    func updateRequiredMetrics(_ kinds: Set<MetricKind>) {
        guard kinds != requestedKinds else { return }
        requestedKinds = kinds
        queue.async { [weak self] in self?.applyActive(kinds) }
    }

    private func stopTimers() {
        timer?.invalidate()
        timer = nil
        minuteSyncTimer?.invalidate()
        minuteSyncTimer = nil
    }

    /// 在后台队列上应用新的活跃数据源集合：启动新增、停止移除，并写明日志
    private func applyActive(_ kinds: Set<MetricKind>) {
        let previous = activeKinds
        activeKinds = kinds
        for kind in kinds.subtracting(previous) {
            if let provider = providers[kind] ?? makeProvider(kind) {
                providers[kind] = provider
                provider.begin()
            }
            nextDue[kind] = 0
            Log.info("metric provider started: \(kind.rawValue)")
        }
        for kind in previous.subtracting(kinds) {
            providers[kind]?.end()
            providers[kind] = nil
            nextDue[kind] = nil
            Log.info("metric provider stopped: \(kind.rawValue)")
        }
        if kinds.contains(.network), !previous.contains(.network) {
            needsNetworkBaseline = true
        }
    }

    /// 创建数据源提供者；CPU / 内存 / 网络由本类直接读取，返回 nil
    private func makeProvider(_ kind: MetricKind) -> MetricProvider? {
        let interval = MetricSchedule.interval(for: kind, refreshInterval: queueInterval)
        switch kind {
        case .gpu:
            return GPUProvider(interval: interval)
        case .battery:
            let hasBattery = probedHasBattery ?? BatteryProvider.probeHasBattery()
            return BatteryProvider(interval: interval, probedHasBattery: hasBattery)
        case .thermal:
            return ThermalProvider(interval: interval)
        case .power:
            return PowerProvider(interval: interval)
        case .fan:
            return FanProvider(interval: interval)
        case .cpu, .memory, .network, .disk:
            return nil
        }
    }

    // MARK: - 时钟校准

    /// 监听系统时钟校时、时区变更与休眠唤醒，立即重新校准定时器与时钟显示
    private func installClockCalibrationObservers() {
        guard clockCancellables.isEmpty else { return }
        let onEvent: (String) -> Void = { [weak self] name in
            guard let self else { return }
            CachedDateFormatters.invalidateCache()
            var next = self.snapshot
            next.date = Date()
            self.snapshot = next
            self.scheduleAlignedTick(interval: self.currentInterval)
            self.sample()
            Log.info("clock recalibrated on \(name)")
        }
        NotificationCenter.default.publisher(for: .NSSystemClockDidChange)
            .receive(on: RunLoop.main)
            .sink { onEvent($0.name.rawValue) }
            .store(in: &clockCancellables)
        NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)
            .receive(on: RunLoop.main)
            .sink { onEvent($0.name.rawValue) }
            .store(in: &clockCancellables)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { onEvent($0.name.rawValue) }
            .store(in: &clockCancellables)
    }

    /// 将采样定时器对齐到系统墙钟整秒边界（+20 ms），保证数字时钟与系统菜单栏同步翻秒/翻分
    private func scheduleAlignedTick(interval: TimeInterval) {
        stopTimers()

        let now = Date().timeIntervalSinceReferenceDate
        let nextSecond = floor(now) + 1.02
        let fireDate = Date(timeIntervalSinceReferenceDate: nextSecond)
        let aligned = Timer(fire: fireDate, interval: interval, repeats: true) { [weak self] _ in
            self?.sample()
        }
        aligned.tolerance = min(0.02, interval * 0.02)
        RunLoop.main.add(aligned, forMode: .common)
        timer = aligned

        // 采样间隔大于 1 秒（如 2s / 5s）时，额外在每分钟整点触发一次轻量校准，确保 HH:MM 零滞后
        if interval > 1.0 {
            let nextMinute = (floor(now / 60.0) + 1.0) * 60.0 + 0.02
            let mTimer = Timer(fire: Date(timeIntervalSinceReferenceDate: nextMinute), interval: 60.0, repeats: true) { [weak self] _ in
                guard let self else { return }
                var next = self.snapshot
                next.date = Date()
                self.snapshot = next
            }
            mTimer.tolerance = 0.02
            RunLoop.main.add(mTimer, forMode: .common)
            minuteSyncTimer = mTimer
        }
    }

    private func primeBaseline() {
        lastCoreTicks = readCoreTicks()
        needsInterfaceRefresh = true
        lastNetCounters = readPhysicalInterfaceCounters(tick: 0)
        lastNetSampleTime = ProcessInfo.processInfo.systemUptime
    }

    // MARK: - 采样

    private func sample() {
        queue.async { [weak self] in self?.sampleOnQueue() }
    }

    /// 在后台串行队列上执行：只采样本轮到期的活跃数据源
    private func sampleOnQueue() {
        let now = ProcessInfo.processInfo.systemUptime
        var due = Set<MetricKind>()
        if !suspended {
            for kind in activeKinds where now >= (nextDue[kind] ?? 0) {
                due.insert(kind)
                nextDue[kind] = now + MetricSchedule.interval(for: kind, refreshInterval: queueInterval)
            }
        }

        var patch = Patch()
        if due.contains(.cpu) {
            readCPU(into: &patch)
        }
        if due.contains(.memory) {
            readMemory(into: &patch)
        }
        if due.contains(.network) {
            readNetwork(into: &patch, now: now)
        }
        if due.contains(.disk) {
            readDisk(into: &patch)
        }

        var collected = Collected()
        if due.contains(.gpu), let provider = providers[.gpu] as? GPUProvider {
            provider.sample()
            collected.gpu = provider.metrics
        }
        if due.contains(.battery), let provider = providers[.battery] as? BatteryProvider {
            provider.sample()
            collected.battery = provider.metrics
        }
        if due.contains(.thermal), let provider = providers[.thermal] as? ThermalProvider {
            provider.sample()
            collected.thermal = provider.metrics
        }
        if due.contains(.power), let provider = providers[.power] as? PowerProvider {
            provider.sample()
            collected.power = provider.metrics
        }
        if due.contains(.fan), let provider = providers[.fan] as? FanProvider {
            provider.sample()
            collected.fan = provider.metrics
        }

        DispatchQueue.main.async { [weak self] in
            self?.publish(patch, collected)
        }
    }

    /// 在主线程合并本轮结果并发布
    private func publish(_ patch: Patch, _ collected: Collected) {
        var next = snapshot
        next.date = patch.date
        if let cpuTotal = patch.cpuTotal { next.cpuTotal = cpuTotal }
        if let perCore = patch.perCore { next.perCore = perCore }
        if let memoryUsedGB = patch.memoryUsedGB { next.memoryUsedGB = memoryUsedGB }
        if let memoryTotalGB = patch.memoryTotalGB { next.memoryTotalGB = memoryTotalGB }
        if let diskTotalGB = patch.diskTotalGB { next.diskTotalGB = diskTotalGB }
        if let diskUsedGB = patch.diskUsedGB { next.diskUsedGB = diskUsedGB }
        if let diskName = patch.diskName { next.diskName = diskName }
        if patch.networkSampled {
            next.netDownBytesPerSec = patch.netDown
            next.netUpBytesPerSec = patch.netUp
            next.netDownHistory.append(patch.netDown)
            if next.netDownHistory.count > 30 {
                next.netDownHistory.removeFirst(next.netDownHistory.count - 30)
            }
            next.netUpHistory.append(patch.netUp)
            if next.netUpHistory.count > 30 {
                next.netUpHistory.removeFirst(next.netUpHistory.count - 30)
            }
        }
        if let stalled = patch.stalled, stalled != next.inboundCounterStalled {
            next.inboundCounterStalled = stalled
            if stalled {
                Log.warn("inbound interface counter stalled while outbound active; falling back to connection status view")
            } else {
                Log.info("inbound interface counter recovered; live network rate view restored")
            }
        }
        if let gpu = collected.gpu { next.gpu = gpu }
        if let battery = collected.battery { next.battery = battery }
        if let thermal = collected.thermal { next.thermal = thermal }
        if let power = collected.power { next.power = power }
        if let fan = collected.fan { next.fan = fan }
        snapshot = next
    }

    // MARK: - 基础指标读取（后台队列）

    private func readCPU(into patch: inout Patch) {
        guard let cores = readCoreTicks() else { return }
        if let last = lastCoreTicks, last.count == cores.count {
            var loads: [Double] = []
            loads.reserveCapacity(cores.count)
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
            patch.cpuTotal = total > 0 ? (totalUser + totalSys) / total : 0
            patch.perCore = loads
        }
        lastCoreTicks = cores
    }

    private func readMemory(into patch: inout Patch) {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if kr != KERN_SUCCESS {
            if !memoryFailureLogged {
                memoryFailureLogged = true
                Log.warn("host_statistics64 failed kr=\(kr)")
            }
            return
        }
        memoryFailureLogged = false
        let used = Double(vm.active_count + vm.wire_count + vm.compressor_page_count) * Self.pageSizeBytes
        patch.memoryUsedGB = used / 1_073_741_824
        patch.memoryTotalGB = Self.physicalMemoryGB
    }

    /// 实时网络流量（64 位 IFMIB，覆盖活跃物理 en* 接口，排除 lo0 与 utun*）
    private func readNetwork(into patch: inout Patch, now: TimeInterval) {
        netTick += 1
        let curNet = readPhysicalInterfaceCounters(tick: netTick)
        var downRate: Double = 0
        var upRate: Double = 0
        var stalled = false
        if needsNetworkBaseline {
            // 数据源刚启用：只记录基线，避免把停用期间的平均值当成瞬时速率
            needsNetworkBaseline = false
        } else if let lastTime = lastNetSampleTime, now > lastTime {
            let dt = now - lastTime
            var totalRxDelta: UInt64 = 0
            var totalTxDelta: UInt64 = 0
            for (name, cur) in curNet {
                if let prev = lastNetCounters[name] {
                    if cur.rx >= prev.rx { totalRxDelta &+= (cur.rx - prev.rx) }
                    if cur.tx >= prev.tx { totalTxDelta &+= (cur.tx - prev.tx) }
                }
            }
            downRate = Double(totalRxDelta) / dt
            upRate = Double(totalTxDelta) / dt

            // 入站健康检查：仅在已连接状态下统计；持续 10 秒以上有明显出站（≥ 8 KB）但入站恒 0 才判定停滞
            if isConnectedForHealth {
                if totalRxDelta > 0 {
                    inboundStallSeconds = 0
                    outboundDuringStall = 0
                } else {
                    inboundStallSeconds += dt
                    outboundDuringStall &+= totalTxDelta
                }
                stalled = inboundStallSeconds >= 10.0 && outboundDuringStall >= 8_192
            } else {
                inboundStallSeconds = 0
                outboundDuringStall = 0
                stalled = false
            }
        }
        lastNetCounters = curNet
        lastNetSampleTime = now
        patch.networkSampled = true
        patch.netDown = downRate
        patch.netUp = upRate
        patch.stalled = stalled
    }

    private func readDisk(into patch: inout Patch) {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeNameKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return }
        let total = Double(values.volumeTotalCapacity ?? 0)
        let free = Double(values.volumeAvailableCapacityForImportantUsage ?? 0)
        patch.diskTotalGB = total / 1_000_000_000
        patch.diskUsedGB = max(0, total - free) / 1_000_000_000
        patch.diskName = values.volumeName
    }

    // MARK: - 系统读取函数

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
        result.reserveCapacity(Int(processorCount))
        for i in 0..<Int(processorCount) {
            let base = i * Int(CPU_STATE_MAX)
            result.append((UInt64(max(0, info[base + Int(CPU_STATE_USER)])),
                           UInt64(max(0, info[base + Int(CPU_STATE_SYSTEM)])),
                           UInt64(max(0, info[base + Int(CPU_STATE_IDLE)])),
                           UInt64(max(0, info[base + Int(CPU_STATE_NICE)]))))
        }
        return result
    }

    /// 刷新活跃物理网卡（en*）索引表：仅在启动、网络路径变化或每 30 秒执行一次 getifaddrs
    private func refreshPhysicalInterfaceList(tick: Int) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return }
        defer { freeifaddrs(ifaddr) }

        var seen = Set<String>()
        var list: [(name: String, index: UInt32)] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            let flags = Int32(bitPattern: current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_RUNNING) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: current.pointee.ifa_name)
            guard name.hasPrefix("en"), !seen.contains(name) else { continue }
            seen.insert(name)
            let idx = if_nametoindex(name)
            if idx > 0 {
                list.append((name: name, index: idx))
            }
        }
        cachedInterfaces = list
        needsInterfaceRefresh = false
        lastInterfaceRefreshTick = tick
    }

    /// 通过无特权 64 位 IFMIB 直接按缓存索引读取物理网卡（en*）精确字节计数（~0.7 µs/次，避免每秒调用 getifaddrs）
    private func readPhysicalInterfaceCounters(tick: Int) -> [String: (rx: UInt64, tx: UInt64)] {
        if needsInterfaceRefresh || cachedInterfaces.isEmpty || (tick - lastInterfaceRefreshTick) >= 30 {
            refreshPhysicalInterfaceList(tick: tick)
        }

        var result: [String: (rx: UInt64, tx: UInt64)] = [:]
        result.reserveCapacity(cachedInterfaces.count)
        for item in cachedInterfaces {
            var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(item.index), IFDATA_GENERAL]
            var data = ifmibdata()
            var len = MemoryLayout<ifmibdata>.size
            if sysctl(&mib, UInt32(mib.count), &data, &len, nil, 0) == 0, len == MemoryLayout<ifmibdata>.size {
                let flags = Int32(bitPattern: data.ifmd_flags)
                if (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0 {
                    result[item.name] = (rx: data.ifmd_data.ifi_ibytes, tx: data.ifmd_data.ifi_obytes)
                } else {
                    needsInterfaceRefresh = true
                }
            } else {
                needsInterfaceRefresh = true
            }
        }
        return result
    }
}
