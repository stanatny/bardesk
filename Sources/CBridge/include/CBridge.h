#ifndef CBRIDGE_H
#define CBRIDGE_H

// bardesk C 桥接：AppleSMC 键读取、IOHID 温度传感器与调试截图垫片。
// 结构体字节布局在 smc_bridge.c 内用 _Static_assert 钉死，任何平台都不能改动填充。

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define BD_HID_MAX_SENSORS 64

typedef struct {
    uint32_t dataSize;    // 数据长度（字节）
    uint32_t typeCode;    // 四字符类型码（按内核回写的内存字节序保存，供读取时原样回填）
    uint8_t  attributes;  // 属性位
} bd_smc_key_info_t;

/// 打开 AppleSMC 用户客户端（无需 root）。成功返回 0，并把连接句柄写入 *out_conn。
int bd_smc_open(void **out_conn);

/// 关闭连接；传入 NULL 无副作用。
void bd_smc_close(void *conn);

/// 读取键信息（只读子命令 9）。返回 IOKit 返回码；成功时填充 info。
/// 键不存在时同样返回 0，此时 info.dataSize 为 0。
int bd_smc_key_info(void *conn, uint32_t key, bd_smc_key_info_t *info);

/// 读取键的原始字节（只读子命令 5）。info 须来自 bd_smc_key_info 且 dataSize > 0；
/// 最多写入 min(dataSize, capacity, 32) 字节到 out_bytes。
/// 返回 IOKit 返回码；*smc_status == 0 表示 SMC 层读取成功。
int bd_smc_read_bytes(void *conn, uint32_t key, const bd_smc_key_info_t *info,
                      uint8_t *out_bytes, uint32_t capacity, uint8_t *smc_status);

/// 按序号读键名（只读子命令 8 = READ_INDEX）。index 取 0 到 #KEY 键数减 1。
/// 返回 IOKit 返回码；这个序号没有键时 *out_key 为 0。键名以四字符码写进 *out_key，
/// 可用 bd_smc_type_text 转成文本。
int bd_smc_key_at_index(void *conn, uint32_t index, uint32_t *out_key);

/// 把类型码转成可读四字符文本（如 "ui8 "、"flt "、fpe2），out 至少 5 字节并以 NUL 结尾。
void bd_smc_type_text(uint32_t typeCode, char *out);

// ---- IOHID 温度传感器 ----

/// 创建 IOHIDEventSystem 客户端（CF 对象，由 bd_hid_client_release 释放）；失败返回 NULL。
void *bd_hid_client_create(void);

/// 释放客户端。
void bd_hid_client_release(void *client);

/// 设置温度传感器匹配条件（PrimaryUsagePage = 0xFF00，PrimaryUsage = 0x05）。返回 0 表示已设置。
int bd_hid_set_temperature_matching(void *client);

/// 把客户端调度到 runloop。必须先调用它并留出匹配投递时间，之后才能安全读取温度事件。
void bd_hid_schedule(void *client, CFRunLoopRef run_loop, CFStringRef mode);

/// 单个传感器读数
typedef struct {
    char   name[48];   // 传感器名称，如 "PMU tdie1"
    double celsius;    // 最近一次温度事件值（摄氏度）
    int    has_value;  // 1 = 有温度事件，0 = 尚无事件
} bd_hid_sensor_t;

/// 枚举全部温度传感器并读取最近事件，最多写入 capacity 条到 sensors。
/// 前置条件：client 已调度到「调用线程」的 runloop。返回实际写入条数。
int bd_hid_read_temperatures(void *client, bd_hid_sensor_t *sensors, int capacity);

// ---- 调试截图垫片（仅 BARDESK_SELF_CAPTURE / BARDESK_PREFS_CAPTURE / BARDESK_MENU_CAPTURE 使用）----

/// 截取指定窗口的合成像素（含 Core Animation 动画的当前呈现状态）；返回 CGImageRef（调用方负责释放），失败返回 NULL。
CGImageRef bd_create_window_image(uint32_t window_id);

/// 截取屏幕上一块区域（全局 CG 坐标，原点在主屏左上角）当前在屏内容；失败返回 NULL。
CGImageRef bd_create_screen_image(CGRect rect);

#ifdef __cplusplus
}
#endif

#endif /* CBRIDGE_H */
