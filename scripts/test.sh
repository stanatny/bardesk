#!/bin/bash
# 运行单元测试（Swift Testing）。
#
# 只装了 Command Line Tools 的机器上没有 XCTest，需要 --disable-xctest。
# 该工具链在测试源码改动后的首次编译里，经常报
#   external macro implementation type 'TestingMacros.*' could not be found … plugin for module 'TestingMacros' not found
# 这是工具链自身的问题，重跑即可通过。本脚本只对这一种错误自动重试一次，其余失败原样返回。
set -uo pipefail
cd "$(dirname "$0")/.."

run() {
  swift test --disable-xctest "$@" 2>&1
}

out=$(run "$@")
status=$?
if [ $status -ne 0 ] && printf '%s' "$out" | grep -q "plugin for module 'TestingMacros' not found"; then
  echo "scripts/test.sh: 命中工具链的 TestingMacros 插件查找偶发错误，重试一次" >&2
  out=$(run "$@")
  status=$?
fi
printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g'
exit $status
