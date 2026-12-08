"""从仓库根目录运行 python3 design/codex/network_check.py；下载并丢弃 1 MiB 公共数据。"""
import datetime
import http.client
import os
import pathlib
import socket
import subprocess
import time

HERE = pathlib.Path(__file__).resolve().parent
PROBE = HERE.parents[1] / ".build" / "network-audit" / "network-probe"
SIZE = 1_048_576


def snapshot():
    rows = subprocess.check_output([PROBE], text=True).splitlines()
    values = {}
    for row in rows:
        source, interface, rx, tx = row.split()
        values[source, interface] = int(rx), int(tx)
    return time.monotonic(), values


def print_changes(start, end, label):
    print(f"{label}: {end[0] - start[0]:.3f} s; RX / TX (bytes)")
    for key in sorted(start[1].keys() & end[1].keys()):
        delta = tuple(b - a for a, b in zip(start[1][key], end[1][key]))
        if any(delta) or key[1] in ("en0", "lo0"):
            print(*key, *delta)
    print("Other interfaces present in both snapshots: unchanged")


def connection_bytes(fd):
    return subprocess.check_output([PROBE, str(fd)], pass_fds=(fd,), text=True).strip()


def main():
    PROBE.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["xcrun", "clang", "-Wall", "-Wextra", "-O2", HERE / "network_probe.c",
                    "-o", PROBE], check=True)
    print(datetime.datetime.now().astimezone().isoformat(timespec="seconds"))
    idle_start = snapshot()
    time.sleep(2)
    before = snapshot()
    print_changes(idle_start, before, "Baseline")
    conn = http.client.HTTPSConnection("registry.npmjs.org", timeout=12)
    try:
        conn.connect()
        # 保留连接对象关闭后仍可查询的 socket，核对下载实际对端所走的路由接口。
        with socket.socket(fileno=os.dup(conn.sock.fileno())) as probe_socket:
            fd = probe_socket.fileno()
            peer = probe_socket.getpeername()[0]
            route = subprocess.check_output(["/sbin/route", "-n", "get", peer], text=True)
            print(next((s.strip() for s in route.splitlines() if "interface:" in s), "Route unavailable"))
            print("After TLS handshake:", connection_bytes(fd))
            conn.request("GET", "/typescript/-/typescript-5.9.3.tgz",
                         headers={"Range": f"bytes=0-{SIZE-1}", "Accept-Encoding": "identity"})
            response = conn.getresponse()
            if response.status != 206 or not (response.getheader("Content-Range") or "").startswith(
                    f"bytes 0-{SIZE-1}/"):
                raise RuntimeError("Expected a partial response for the exact requested range")
            midpoint = None
            total = 0
            while total < SIZE:
                data = response.read(min(65_536, SIZE - total))
                if not data:
                    break
                total += len(data)
                if midpoint is None and total >= SIZE // 2:
                    midpoint = snapshot()
                    print("Half of body read:", connection_bytes(fd))
                time.sleep(0.04)
            if total != SIZE:
                raise RuntimeError(f"Incomplete download ({total} bytes)")
            print("HTTP", response.status, "body bytes:", total, connection_bytes(fd))
            after = snapshot()
            print_changes(before, midpoint, "First half")
            print_changes(before, after, "Download window")
    finally:
        conn.close()
    time.sleep(2)
    print_changes(after, snapshot(), "After download")


if __name__ == "__main__":
    main()
