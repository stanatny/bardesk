import Foundation
import Testing
@testable import bardesk

@Suite("多屏视频背景的播放失败状态")
@MainActor
struct VideoBackdropFailureTests {
    private let first = VideoBackdropSource(bookmark: Data([1, 2]), fileName: "scene.mp4")
    private let second = VideoBackdropSource(bookmark: Data([1, 3]), fileName: "scene.mp4")

    @Test("同名视频的书签不同，一个加载失败不影响另一屏")
    func distinctSources() {
        let status = BackgroundEngineStatus()
        status.reportVideoFailure(for: first, reason: "unreadable")
        #expect(status.videoFailure(for: first)?.reason == "unreadable")
        #expect(status.videoFailure(for: second) == nil)
        status.clearVideoFailure(for: second)
        #expect(status.videoFailure(for: first)?.reason == "unreadable")
    }

    @Test("重新读取配置后可匹配原视频，重试只清除该源的错误")
    func retryAfterDecoding() throws {
        let status = BackgroundEngineStatus()
        let data = try JSONEncoder().encode(first)
        let decoded = try JSONDecoder().decode(VideoBackdropSource.self, from: data)
        status.reportVideoFailure(for: first, reason: "unreadable")
        status.reportVideoFailure(for: second, reason: "decode failed")
        #expect(status.videoFailure(for: decoded)?.reason == "unreadable")
        status.clearVideoFailure(for: decoded)
        #expect(status.videoFailure(for: first) == nil)
        #expect(status.videoFailure(for: second)?.reason == "decode failed")
    }
}
