/* macOS 只读诊断。正常退出时只输出接口和字节数，不输出地址或报文。 */
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <net/if.h>
#include <net/if_mib.h>
#include <net/route.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int print_socket_bytes(int fd) {
    struct tcp_connection_info info = {0};
    socklen_t n = sizeof(info);
    if (getsockopt(fd, IPPROTO_TCP, TCP_CONNECTION_INFO, &info, &n) < 0) {
        perror("TCP_CONNECTION_INFO");
        return 1;
    }
    if (n < offsetof(struct tcp_connection_info, tcpi_rxbytes) + sizeof(info.tcpi_rxbytes)) {
        fputs("Incomplete TCP_CONNECTION_INFO\n", stderr);
        return 1;
    }
    printf("TCP socket %llu %llu\n", (unsigned long long)info.tcpi_rxbytes,
           (unsigned long long)info.tcpi_txbytes);
    return 0;
}

static void print_interface(const struct if_msghdr2 *header) {
    char name[IF_NAMESIZE];
    if (!if_indextoname(header->ifm_index, name)) return;
    printf("ROUTE %s %llu %llu\n", name, (unsigned long long)header->ifm_data.ifi_ibytes,
           (unsigned long long)header->ifm_data.ifi_obytes);
    int mib[] = {CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, header->ifm_index, IFDATA_GENERAL};
    struct ifmibdata data;
    size_t len = sizeof(data);
    if (sysctl(mib, 6, &data, &len, NULL, 0) == 0 && len == sizeof(data)) {
        printf("IFMIB %s %llu %llu\n", name, (unsigned long long)data.ifmd_data.ifi_ibytes,
               (unsigned long long)data.ifmd_data.ifi_obytes);
    } else {
        fprintf(stderr, "IFMIB unavailable on %s\n", name);
    }
}

int main(int argc, char **argv) {
    if (argc == 2) return print_socket_bytes(atoi(argv[1]));
    int mib[] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    size_t len = 0;
    if (sysctl(mib, 6, NULL, &len, NULL, 0) < 0) { perror("Route list size"); return 1; }
    char *buf = malloc(len);
    if (!buf || sysctl(mib, 6, buf, &len, NULL, 0) < 0) { perror("Route list"); free(buf); return 1; }
    for (size_t pos = 0; pos + 4 <= len;) {
        const struct if_msghdr2 *header = (const void *)(buf + pos);
        if (!header->ifm_msglen || header->ifm_msglen > len - pos) { free(buf); return 1; }
        if (header->ifm_type == RTM_IFINFO2 && header->ifm_msglen >= sizeof(*header)) {
            print_interface(header);
        }
        pos += header->ifm_msglen;
    }
    free(buf);
    return 0;
}
