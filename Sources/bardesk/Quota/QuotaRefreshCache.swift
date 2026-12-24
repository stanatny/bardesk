import Foundation

/// 同一屏幕上的表盘可在换肤、改布局时重建。查询结果和在途请求独立于视图，只保留在本进程。
@MainActor
final class QuotaRefreshCache {
    static let dashboard = QuotaRefreshCache()

    private struct Key: Hashable {
        let display: DisplaySelectionIdentity
        let source: QuotaSource
    }

    private struct Entry {
        let reading: QuotaReading?
        let issue: QuotaIssue?
        let completed: Date
    }

    private var entries: [Key: Entry] = [:]
    private var pending: [Key: Task<(QuotaBatch, Date), Never>] = [:]

    // Claude 只检查本机状态栏文件。远端服务按上次完成时间分别计时，失败也等待一个周期。
    private func deadline(_ key: Key, preferences: QuotaPreferences) -> Date {
        guard let entry = entries[key] else { return .distantPast }
        let seconds = key.source == .claude ? 30 : preferences.refreshMinutes * 60
        return entry.completed.addingTimeInterval(TimeInterval(seconds))
    }

    func snapshot(_ context: QuotaContext) -> (batch: QuotaBatch, next: Date) {
        var batch = QuotaBatch()
        var next = Date.distantFuture
        for source in context.preferences.sources {
            guard context.preferences.access(source) == .direct else {
                batch.issues[source] = .unconfigured
                continue
            }
            let key = Key(display: context.identity, source: source)
            batch.readings[source] = entries[key]?.reading
            batch.issues[source] = entries[key]?.issue
            next = min(next, deadline(key, preferences: context.preferences))
        }
        return (batch, next)
    }

    func fetch(_ context: QuotaContext, at date: Date, force: Bool, read: QuotaRouter.Read?) async {
        let prefs = context.preferences
        let keys = prefs.sources.filter { prefs.access($0) == .direct }
            .map { Key(display: context.identity, source: $0) }
        // 同一次调用能返回多个模型组。任一组到期时一起更新本屏已授权的组，避免错开轮询。
        let providers = Set(keys.filter { force || deadline($0, preferences: prefs) <= date }.map { $0.source.provider })
        let due = keys.filter { pending[$0] == nil && providers.contains($0.source.provider) }
        if !due.isEmpty {
            var subset = prefs
            subset.sources = due.map(\.source)
            let task = Task.detached(priority: .utility) { [subset] in
                let batch = await QuotaRouter.fetch(subset, read: read)
                return (batch, Date())
            }
            for key in due { pending[key] = task }
        }

        // 先固定本次要等待的任务。授权变化时，已作废的旧请求即使晚到也不能写回。
        let jobs = keys.compactMap { key in pending[key].map { (key, $0) } }
        for (key, task) in jobs {
            let (batch, completed) = await task.value
            guard pending[key] == task else { continue }
            pending[key] = nil
            let issue = batch.issues[key.source]
            let keep = issue?.keepLastReading == true && key.source != .claude
            let reading = keep ? entries[key]?.reading : batch.readings[key.source]
            entries[key] = Entry(reading: reading, issue: issue, completed: completed)
        }
    }

    func removeDisconnected(on display: DisplaySelectionIdentity, preferences: QuotaPreferences) {
        let allowed = Set(preferences.sources.filter { preferences.access($0) == .direct })
        entries = entries.filter { $0.key.display != display || allowed.contains($0.key.source) }
        pending = pending.filter { $0.key.display != display || allowed.contains($0.key.source) }
    }

    /// 即使表盘未挂载也要清除旧授权。验证结果只能回填本屏已授权、同一次查询返回的模型组。
    func invalidate(_ source: QuotaSource, verified: [QuotaSource: QuotaReading] = [:],
                    display: DisplaySelectionIdentity? = nil, preferences: QuotaPreferences? = nil) {
        entries = entries.filter { !$0.key.source.sharesConnection(with: source) }
        pending = pending.filter { !$0.key.source.sharesConnection(with: source) }
        guard let display, let preferences else { return }
        let completed = Date()
        for item in preferences.sources where item.provider == source.provider && preferences.access(item) == .direct {
            guard let reading = verified[item], reading.source == item else { continue }
            entries[Key(display: display, source: item)] = Entry(reading: reading, issue: nil, completed: completed)
        }
    }
}

extension QuotaSource {
    func sharesConnection(with other: QuotaSource) -> Bool {
        self == other || (command != nil && command == other.command)
    }
}
