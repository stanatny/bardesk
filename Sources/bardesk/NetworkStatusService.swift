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

    /// 异常 / 断开用红色
    var isAlarm: Bool { if case .disconnected = self { return true } else { return false } }
}

/// 基于 NWPathMonitor 的路径监听：按事件更新，不做任何测速
final class NetworkStatusService {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "bardesk.network", qos: .utility)
    private var generation = 0
    var onUpdate: ((NetworkState) -> Void)?

    func start() {
        generation += 1
        let gen = generation
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self, gen == self.generation else { return }   // 重启后忽略旧回调
            let state = NetworkStatusService.state(for: path)
            DispatchQueue.main.async { self.onUpdate?(state) }
        }
        monitor.start(queue: queue)
    }

    func stop() {
        generation += 1
        monitor.cancel()
    }

    static func state(for path: NWPath) -> NetworkState {
        guard path.status == .satisfied else {
            return path.status == .requiresConnection ? .waiting : .disconnected
        }
        if path.usesInterfaceType(.wifi) { return .connected(.wifi) }
        if path.usesInterfaceType(.wiredEthernet) { return .connected(.wired) }
        if path.usesInterfaceType(.cellular) { return .connected(.cellular) }
        return .connected(.other)
    }
}
