// bardesk 调试截图垫片。
//
// CGWindowListCreateImage 自 macOS 14 起被标记弃用，官方替代 ScreenCaptureKit 需要用户授予
// 「屏幕录制」权限。bardesk 的自截只针对本应用自己的窗口，用 CGWindowListCreateImage 无需任何授权，
// 且能如实截到 Core Animation 动画（表针、动态背景）的当前呈现状态；NSView.cacheDisplay 只能画
// 出图层模型值，表针会停在起始角度。因此在最低系统版本仍为 14 的现阶段继续使用该接口，
// 并在这里集中屏蔽弃用告警，保证 Swift 侧零警告。最低系统版本提高后再整体迁移。
#include "CBridge.h"

#include <ApplicationServices/ApplicationServices.h>

CGImageRef bd_create_window_image(uint32_t window_id) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow, (CGWindowID)window_id,
                                   kCGWindowImageBoundsIgnoreFraming | kCGWindowImageBestResolution);
#pragma clang diagnostic pop
}

CGImageRef bd_create_screen_image(CGRect rect) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return CGWindowListCreateImage(rect, kCGWindowListOptionOnScreenOnly, kCGNullWindowID, kCGWindowImageBestResolution);
#pragma clang diagnostic pop
}
