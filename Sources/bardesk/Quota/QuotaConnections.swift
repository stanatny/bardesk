import Foundation

/// 本机共用查询清单和连接状态。凭据留在钥匙串或对应客户端，读数不写入偏好。
final class QuotaConnections {
    private let defaults: UserDefaults
    private let key = "quota.connectedSources"
    private(set) var saved = QuotaPreferences()

    init(defaults: UserDefaults, preferredProfile: String?) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key) {
            saved = (try? JSONDecoder().decode(QuotaPreferences.self, from: data)) ?? QuotaPreferences()
            return
        }

        // 首次升级以原目标屏为先，追加其他 UUID 档已直连的来源，忽略无归属的旧编号档。
        let prefix = "display.profile."
        let keys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }.sorted()
        let ordered = keys.filter { $0 == preferredProfile } + keys.filter { $0 != preferredProfile }
        for name in ordered {
            let uuid = name.dropFirst(prefix.count)
            guard !defaults.bool(forKey: "display.sharedUUID.\(uuid)"),
                  let data = defaults.data(forKey: name),
                  let profile = try? JSONDecoder().decode(DisplayProfile.self, from: data) else { continue }
            migrate(profile.quota)
        }
        if !saved.sources.isEmpty { persist() }
    }

    private func migrate(_ old: QuotaPreferences) {
        let sources = old.sources.filter { old.access($0) == .direct && saved.access($0) != .direct }
        guard !sources.isEmpty else { return }
        if saved.sources.isEmpty { copyOptions(old) }
        for source in sources {
            saved.sources.append(source)
            saved.connections[source] = .direct
            saved.periods[source] = old.periods[source]
        }
        saved.hideMoney = saved.hideMoney || old.hideMoney
    }

    private func copyOptions(_ preferences: QuotaPreferences) {
        saved.rotationSeconds = preferences.rotationSeconds
        saved.refreshMinutes = preferences.refreshMinutes
        saved.countdown = preferences.countdown
    }

    /// 关闭组件不丢配置。仅向已启用的组件或用户主动打开的编辑草稿提供共用清单。
    func preferences(for local: QuotaPreferences) -> QuotaPreferences {
        guard !saved.connections.isEmpty else { return local }
        var result = saved
        result.stackedPeriods = local.stackedPeriods
        result.hideMoney = local.sources.isEmpty ? local.hideMoney || saved.hideMoney : local.hideMoney
        result.connections = saved.connections.filter { saved.sources.contains($0.key) }
        result.periods = saved.periods.filter { saved.sources.contains($0.key) }
        return result
    }

    /// 通过验证立即记住连接，用户保存清单前不把新来源加入其他屏的查询。
    func connect(_ source: QuotaSource) {
        guard saved.access(source) != .direct else { return }
        saved.connections[source] = .direct
        persist()
    }

    /// 只在用户明确保存 AI 设置时调用，防止旧布局覆盖新清单或恢复已撤销的连接。
    func saveSelection(_ preferences: QuotaPreferences) {
        saved.sources = preferences.sources
        for source in preferences.sources where saved.access(source) == .direct {
            saved.periods[source] = preferences.periods[source]
        }
        copyOptions(preferences)
        saved.hideMoney = saved.hideMoney || preferences.hideMoney
        persist()
    }

    func forget(_ source: QuotaSource) {
        saved.connections[source] = .unconfigured
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: key) }
    }
}
