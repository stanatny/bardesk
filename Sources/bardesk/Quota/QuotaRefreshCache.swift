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
        let failures: Int
    }

    private var entries: [Key: Entry] = [:]
    private var pending: [Key: Task<(QuotaBatch, Date), Never>] = [:]
    private let completedAt: @Sendable () -> Date

    init(completedAt: @escaping @Sendable () -> Date = { Date() }) {
        self.completedAt = completedAt
    }

    // 启动时网络可能尚未就绪。只对临时故障退避重试，成功后恢复用户选择的查询间隔。
    private func deadline(_ key: Key, preferences: QuotaPreferences) -> Date {
        guard let entry = entries[key] else { return .distantPast }
        if entry.issue?.needsUserAction == true { return .distantFuture }
        if key.source != .claude, let issue = entry.issue, issue.canRetryAutomatically {
            let seconds: TimeInterval
            if issue == .rateLimited {
                seconds = TimeInterval(max(300, preferences.refreshMinutes * 60))
            } else {
                let backoff: [TimeInterval] = [15, 30, 60, 120, 300]
                seconds = backoff[min(max(0, entry.failures - 1), backoff.count - 1)]
            }
            return entry.completed.addingTimeInterval(seconds)
        }
        let seconds = key.source == .claude ? 30 : preferences.refreshMinutes * 60
        return entry.completed.addingTimeInterval(TimeInterval(seconds))
    }

    func retryAt(_ source: QuotaSource, in context: QuotaContext) -> Date? {
        guard context.preferences.access(source) == .direct, source != .claude else { return nil }
        let key = Key(display: context.identity, source: source)
        guard entries[key]?.issue?.canRetryAutomatically == true else { return nil }
        return deadline(key, preferences: context.preferences)
    }

    // 为当前页标记真正需要查询的来源，不能让别家的请求盖住本页的认证错误。
    func loadingSources(_ context: QuotaContext, at date: Date, force: Bool) -> Set<QuotaSource> {
        let keys = context.preferences.sources.filter { context.preferences.access($0) == .direct }
            .map { Key(display: context.identity, source: $0) }
        let providers = Set(keys.filter { force || deadline($0, preferences: context.preferences) <= date }
            .map { $0.source.provider })
        return Set(keys.filter { pending[$0] != nil || providers.contains($0.source.provider) }.map(\.source))
    }

    // 在途来源保留旧读数，但下一次唤醒只考虑当前还可以发起查询的来源。
    func snapshot(_ context: QuotaContext, excluding loading: Set<QuotaSource> = []) -> (batch: QuotaBatch, next: Date) {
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
            if !loading.contains(source) {
                next = min(next, deadline(key, preferences: context.preferences))
            }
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
            let task = Task.detached(priority: .utility) { [subset, completedAt] in
                let batch = await QuotaRouter.fetch(subset, read: read)
                return (batch, completedAt())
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
            let previous = entries[key]?.issue?.canRetryAutomatically == true ? (entries[key]?.failures ?? 0) : 0
            let failures = issue?.canRetryAutomatically == true ? min(previous + 1, 5) : 0
            entries[key] = Entry(reading: reading, issue: issue, completed: completed, failures: failures)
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
        let completed = completedAt()
        for item in preferences.sources where item.provider == source.provider && preferences.access(item) == .direct {
            guard let reading = verified[item], reading.source == item else { continue }
            entries[Key(display: display, source: item)] = Entry(reading: reading, issue: nil, completed: completed, failures: 0)
        }
    }
}

private extension QuotaIssue {
    var canRetryAutomatically: Bool {
        switch self {
        case .network, .timeout, .unavailable, .rateLimited: return true
        default: return false
        }
    }

    var needsUserAction: Bool {
        switch self {
        case .unconfigured, .missingKey, .invalidKey, .keychain, .missingCLI, .invalidCLI,
             .signIn, .forbidden, .loginFailed, .unsupported, .cliConfig, .accountMismatch: return true
        default: return false
        }
    }
}

extension QuotaSource {
    func sharesConnection(with other: QuotaSource) -> Bool {
        self == other || (command != nil && command == other.command)
    }
}
