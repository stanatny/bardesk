// bardesk 硬件桥接实现（仅只读）
//
// AppleSMC 结构体布局来自 2026-12-09 在 Apple Silicon（macOS 27.2.1）上的只读实测：
//   - 内核要求输入、输出结构体都必须恰好 80 字节（64 / 72 以及 88–200 均返回 kIOReturnBadArgument）；
//   - 输入与输出必须使用两块独立缓冲：复用同一缓冲时，内核回写的状态码会落在命令字节上，
//     READ_BYTES 返回 0x84（键未找到）；
//   - READ_BYTES 之前必须先 READ_KEYINFO，并把 dataSize / typeCode / attributes 原样回填进输入；
//   - 子命令 9 = READ_KEYINFO，5 = READ_BYTES，8 = READ_INDEX。本文件只使用只读命令。
#include "CBridge.h"

#include <IOKit/IOKitLib.h>
#include <mach/mach.h>
#include <stddef.h>
#include <string.h>

#define BD_SMC_KERNEL_INDEX 2
#define BD_SMC_CMD_READ_BYTES 5
#define BD_SMC_CMD_READ_KEYINFO 9
#define BD_SMC_CMD_READ_INDEX 8
#define BD_SMC_STRUCT_SIZE 80

// 与内核约定的 80 字节参数结构体（自然对齐即可得到 80 字节，下列断言钉死每个偏移）
typedef struct {
    uint32_t key;            // 0   键（内存字节序为四字符反序）
    uint8_t  reserved0[24];  // 4   vers + pLimitData，本程序不读取，保持为零
    uint32_t keyDataSize;    // 28  keyInfo.dataSize
    uint32_t keyTypeCode;    // 32  keyInfo.dataType
    uint8_t  keyAttributes;  // 36  keyInfo.dataAttributes
    uint8_t  keyData8;       // 37
    uint16_t keyData16;      // 38
    uint8_t  result;         // 40
    uint8_t  status;         // 41
    uint8_t  data8;          // 42  子命令（输入）；内核在此回写 SMC 状态码
    uint8_t  pad43;          // 43
    uint32_t data32;         // 44
    uint8_t  bytes[32];      // 48  READ_BYTES 的数据落点
} bd_smc_param_t;

_Static_assert(sizeof(bd_smc_param_t) == BD_SMC_STRUCT_SIZE, "AppleSMC param struct must be exactly 80 bytes");
_Static_assert(offsetof(bd_smc_param_t, keyDataSize) == 28, "keyInfo.dataSize offset");
_Static_assert(offsetof(bd_smc_param_t, keyTypeCode) == 32, "keyInfo.dataType offset");
_Static_assert(offsetof(bd_smc_param_t, keyAttributes) == 36, "keyInfo.dataAttributes offset");
_Static_assert(offsetof(bd_smc_param_t, data8) == 42, "command byte offset");
_Static_assert(offsetof(bd_smc_param_t, data32) == 44, "data32 offset");
_Static_assert(offsetof(bd_smc_param_t, bytes) == 48, "bytes offset");

int bd_smc_open(void **out_conn) {
    if (!out_conn) return KERN_INVALID_ARGUMENT;
    *out_conn = NULL;
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return kIOReturnNotFound;
    io_connect_t conn = 0;
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 0, &conn);
    IOObjectRelease(service);
    if (kr != KERN_SUCCESS) return kr;
    *out_conn = (void *)(uintptr_t)conn;
    return KERN_SUCCESS;
}

void bd_smc_close(void *conn) {
    if (!conn) return;
    IOServiceClose((io_connect_t)(uintptr_t)conn);
}

int bd_smc_key_info(void *conn, uint32_t key, bd_smc_key_info_t *info) {
    if (!conn || !info) return KERN_INVALID_ARGUMENT;
    memset(info, 0, sizeof(*info));

    bd_smc_param_t input;
    bd_smc_param_t output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    input.key = key;
    input.data8 = BD_SMC_CMD_READ_KEYINFO;

    size_t output_size = BD_SMC_STRUCT_SIZE;
    kern_return_t kr = IOConnectCallStructMethod((io_connect_t)(uintptr_t)conn, BD_SMC_KERNEL_INDEX,
                                                 &input, BD_SMC_STRUCT_SIZE, &output, &output_size);
    if (kr != KERN_SUCCESS) return kr;
    if (output.data8 != 0) return KERN_SUCCESS;   // 键不存在：dataSize 保持 0

    info->dataSize = output.keyDataSize;
    info->typeCode = output.keyTypeCode;
    info->attributes = output.keyAttributes;
    return KERN_SUCCESS;
}

int bd_smc_read_bytes(void *conn, uint32_t key, const bd_smc_key_info_t *info,
                      uint8_t *out_bytes, uint32_t capacity, uint8_t *smc_status) {
    if (!conn || !info || !out_bytes || !smc_status) return KERN_INVALID_ARGUMENT;
    *smc_status = 0;
    if (info->dataSize == 0) {
        *smc_status = 0x84;   // 与内核的「键未找到」状态码保持一致
        return KERN_SUCCESS;
    }

    bd_smc_param_t input;
    bd_smc_param_t output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    input.key = key;
    input.keyDataSize = info->dataSize;
    input.keyTypeCode = info->typeCode;
    input.keyAttributes = info->attributes;
    input.data8 = BD_SMC_CMD_READ_BYTES;

    size_t output_size = BD_SMC_STRUCT_SIZE;
    kern_return_t kr = IOConnectCallStructMethod((io_connect_t)(uintptr_t)conn, BD_SMC_KERNEL_INDEX,
                                                 &input, BD_SMC_STRUCT_SIZE, &output, &output_size);
    if (kr != KERN_SUCCESS) return kr;

    *smc_status = output.data8;
    if (output.data8 != 0) return KERN_SUCCESS;

    uint32_t count = info->dataSize;
    if (count > 32) count = 32;
    if (count > capacity) count = capacity;
    memcpy(out_bytes, output.bytes, count);
    return KERN_SUCCESS;
}

int bd_smc_key_at_index(void *conn, uint32_t index, uint32_t *out_key) {
    if (!conn || !out_key) return KERN_INVALID_ARGUMENT;
    *out_key = 0;

    bd_smc_param_t input;
    bd_smc_param_t output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    input.data32 = index;
    input.data8 = BD_SMC_CMD_READ_INDEX;

    size_t output_size = BD_SMC_STRUCT_SIZE;
    kern_return_t kr = IOConnectCallStructMethod((io_connect_t)(uintptr_t)conn, BD_SMC_KERNEL_INDEX,
                                                 &input, BD_SMC_STRUCT_SIZE, &output, &output_size);
    if (kr != KERN_SUCCESS) return kr;
    if (output.data8 != 0) return KERN_SUCCESS;   // 这个序号没有键

    *out_key = output.key;
    return KERN_SUCCESS;
}

void bd_smc_type_text(uint32_t typeCode, char *out) {
    if (!out) return;
    // 内核回写的内存字节序是四字符的反序，这里还原成可读顺序
    out[0] = (char)((typeCode >> 24) & 0xFF);
    out[1] = (char)((typeCode >> 16) & 0xFF);
    out[2] = (char)((typeCode >> 8) & 0xFF);
    out[3] = (char)(typeCode & 0xFF);
    out[4] = '\0';
}

// ---- IOHID 温度传感器 ----
//
// SDK 公开头文件 IOKit/hidsystem/IOHIDEventSystemClient.h 与 IOHIDServiceClient.h 已声明
// CopyServices / CopyProperty 等基础接口；下面几个事件接口只有符号导出、没有公开声明，
// 这里按实测签名补充声明（只读）。
#include <IOKit/hidsystem/IOHIDEventSystemClient.h>
#include <IOKit/hidsystem/IOHIDServiceClient.h>

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern IOHIDEventSystemClientRef IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef matching);
extern void IOHIDEventSystemClientScheduleWithRunLoop(IOHIDEventSystemClientRef client, CFRunLoopRef run_loop, CFStringRef mode);
extern CFTypeRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int eventType, int field, int options);
extern double IOHIDEventGetFloatValue(CFTypeRef event, int field);

#define BD_HID_EVENT_TYPE_TEMPERATURE 15
#define BD_HID_FIELD_TEMPERATURE_LEVEL (BD_HID_EVENT_TYPE_TEMPERATURE << 16)

void *bd_hid_client_create(void) {
    return (void *)IOHIDEventSystemClientCreate(kCFAllocatorDefault);
}

void bd_hid_client_release(void *client) {
    if (!client) return;
    CFRelease((CFTypeRef)client);
}

int bd_hid_set_temperature_matching(void *client) {
    if (!client) return -1;
    int page = 0xFF00;    // kHIDPage_AppleVendor
    int usage = 0x0005;   // kHIDUsage_AppleVendorTemperatureSensor
    CFNumberRef page_number = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
    CFNumberRef usage_number = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
    const void *keys[] = {CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage")};
    const void *values[] = {page_number, usage_number};
    CFDictionaryRef matching = CFDictionaryCreate(kCFAllocatorDefault, keys, values, 2,
                                                  &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    IOHIDEventSystemClientRef result = IOHIDEventSystemClientSetMatching((IOHIDEventSystemClientRef)client, matching);
    CFRelease(matching);
    CFRelease(page_number);
    CFRelease(usage_number);
    return result ? 0 : -1;
}

void bd_hid_schedule(void *client, CFRunLoopRef run_loop, CFStringRef mode) {
    if (!client || !run_loop) return;
    IOHIDEventSystemClientScheduleWithRunLoop((IOHIDEventSystemClientRef)client, run_loop, mode);
}

int bd_hid_read_temperatures(void *client, bd_hid_sensor_t *sensors, int capacity) {
    if (!client || !sensors || capacity <= 0) return 0;
    int count = 0;
    CFArrayRef services = IOHIDEventSystemClientCopyServices((IOHIDEventSystemClientRef)client);
    if (!services) return 0;

    CFIndex total = CFArrayGetCount(services);
    for (CFIndex i = 0; i < total && count < capacity; i++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
        bd_hid_sensor_t *item = &sensors[count];
        memset(item, 0, sizeof(*item));
        strncpy(item->name, "?", sizeof(item->name) - 1);

        CFTypeRef name = IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
        if (name) {
            if (CFGetTypeID(name) == CFStringGetTypeID()) {
                CFStringGetCString((CFStringRef)name, item->name, sizeof(item->name), kCFStringEncodingUTF8);
            }
            CFRelease(name);
        }

        // 实测：field 参数必须为 0，传入非零字段会让进程在 IOKit 内部崩溃
        CFTypeRef event = IOHIDServiceClientCopyEvent(service, BD_HID_EVENT_TYPE_TEMPERATURE, 0, 0);
        if (event) {
            item->celsius = IOHIDEventGetFloatValue(event, BD_HID_FIELD_TEMPERATURE_LEVEL);
            item->has_value = 1;
            CFRelease(event);
        }
        count++;
    }
    CFRelease(services);
    return count;
}
