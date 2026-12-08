import Foundation
import Network

/// 网络连接状态（只表达系统是否有可用路径及其类型，不测速、不代表具体网站可达）
enum NetworkState: Equatable {
    case detecting                 // 首次收到路径回调前
    case connected(Kind)           // 可用路径
    case waiting                   // 路径需要建立连接
    case disconnected              // 没有可用路径

    enum Kind: Equatable { case wifi, wired, cellular, other }

    /// 用户看到的状态文字
    var title: String {
        switch self {
        case .detecting: return "正在检测"
        case .connected(.wifi): return "Wi-Fi 已连接"
        case .connected(.wired): return "有线已连接"
        case .connected(.cellular): return "蜂窝已连接"
        case .connected(.other): return "网络已连接"
        case .waiting: return "等待连接"
        case .disconnected: return "未连接"
        }
    }

    /// 紧凑连接类型简称（用于流量看板角标）
    var shortLabel: String {
        switch self {
        case .detecting: return "检测中"
        case .connected(.wifi): return "Wi-Fi"
        case .connected(.wired): return "有线"
        case .connected(.cellular): return "蜂窝"
        case .connected(.other): return "网络"
        case .waiting: return "等待"
        case .disconnected: return "未连接"
        }
    }

    /// 用于绘制的图标语义（两种皮肤各自映射为自己的图形）
    var icon: Icon {
        switch self {
        case .detecting: return .detecting
        case .connected(.wifi): return .wifi
        case .connected(.wired): return .wired
        case .connected(.cellular): return .cellular
        case .connected(.other): return .other
        case .waiting: return .waiting
        case .disconnected: return .disconnected
        }
    }

    enum Icon { case detecting, wifi, wired, cellular, other, waiting, disconnected }

    /// 截图 / 回归用：从环境变量解析模拟状态
    static func parseSimulated(_ raw: String) -> NetworkState? {
        switch raw.lowercased() {
        case "detecting": return .detecting
        case "wifi": return .connected(.wifi)
        case "wired", "ethernet": return .connected(.wired)
        case "cellular": return .connected(.cellular)
        case "other": return .connected(.other)
        case "waiting": return .waiting
        case "disconnected", "none": return .disconnected
        default: return nil
        }
    }

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    /// 异常 / 断开用红色
    var isAlarm: Bool {
        if case .disconnected = self { return true }
        return false
    }
}

/// 基于 NWPathMonitor 的路径监听：按事件更新，同时回报主路由接口名（如 en0 / en1）
final class NetworkStatusService {
    private var monitor: NWPathMonitor?
    private let queue = DispatchQueue(label: "bardesk.network", qos: .utility)
    private var generation = 0
    var onUpdate: ((NetworkState, String?) -> Void)?

    func start() {
        stop()
        generation += 1
        let gen = generation
        let mon = NWPathMonitor()
        monitor = mon
        mon.pathUpdateHandler = { [weak self] path in
            guard let self, gen == self.generation else { return }   // 重启后忽略旧回调
            let state = NetworkStatusService.state(for: path)
            let iface = NetworkStatusService.primaryInterfaceName(for: path, state: state)
            DispatchQueue.main.async { self.onUpdate?(state, iface) }
        }
        mon.start(queue: queue)
    }

    func stop() {
        generation += 1
        monitor?.cancel()
        monitor = nil
    }

    static func state(for path: NWPath) -> NetworkState {
        guard path.status == .satisfied else {
            return path.status == .requiresConnection ? .waiting : .disconnected
        }
        if path.usesInterfaceType(.wiredEthernet) { return .connected(.wired) }
        if path.usesInterfaceType(.wifi) { return .connected(.wifi) }
        if path.usesInterfaceType(.cellular) { return .connected(.cellular) }
        return .connected(.other)
    }

    static func primaryInterfaceName(for path: NWPath, state: NetworkState) -> String? {
        guard case .connected(let kind) = state else { return nil }
        let wantedType: NWInterface.InterfaceType? = {
            switch kind {
            case .wired: return .wiredEthernet
            case .wifi: return .wifi
            case .cellular: return .cellular
            case .other: return nil
            }
        }()
        if let wantedType, let match = path.availableInterfaces.first(where: { $0.type == wantedType }) {
            return match.name
        }
        return path.availableInterfaces.first?.name
    }
}
