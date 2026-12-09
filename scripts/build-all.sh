#!/bin/bash
# Build every platform in one step: shared shaders, tests, macOS, iOS, Android and Windows.
# Each step logs to build/logs/<step>.log. A failed platform does not stop the others;
# the exit status is non-zero if any step failed.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

usage() {
 cat <<'EOF'
用法：scripts/build-all.sh [选项]

  --only macos,ios,android,windows   只构建列出的平台（逗号分隔）
  --skip-tests                       跳过音频 DSP 与 Metal GPU 测试
  -h, --help                         显示本说明

环境变量：
  TEAM_ID   设置后导出签名的 iOS 开发 IPA 到 dist/ios/；未设置时只做 iOS 真机编译检查
EOF
}

ALL=(macos ios android windows)
TARGETS=("${ALL[@]}")
RUN_TESTS=1
while [ $# -gt 0 ]; do
 case "$1" in
  --only) IFS=, read -r -a TARGETS <<< "${2:?--only 需要平台列表}"; shift 2 ;;
  --skip-tests) RUN_TESTS=0; shift ;;
  -h|--help) usage; exit 0 ;;
  *) echo "未知选项：$1" >&2; usage >&2; exit 2 ;;
 esac
done
for target in "${TARGETS[@]}"; do
 case " ${ALL[*]} " in *" $target "*) ;; *) echo "未知平台：$target" >&2; exit 2 ;; esac
done
if [ "$(uname)" != Darwin ]; then echo '需要在 macOS 上运行（Windows 端为交叉编译）。' >&2; exit 2; fi
if [ -f build/toolchains/toolchain-paths.env ]; then source build/toolchains/toolchain-paths.env; fi

LOGS="$ROOT/build/logs"
mkdir -p "$LOGS"
SUMMARY=()
FAILED=0

# step <name> <command...>; exit status 77 means the step cannot run in this environment (no GPU).
step() {
 local name=$1 log="$LOGS/$1.log" start=$SECONDS status=0
 shift
 printf '▶ %-8s ' "$name"
 "$@" >"$log" 2>&1 || status=$?
 local took="$((SECONDS - start))s"
 case $status in
  0) echo "完成（${took}）"; SUMMARY+=("✓ ${name}  ${took}") ;;
  77) echo '跳过'; SUMMARY+=("- ${name}  当前环境不可用，见 build/logs/${name}.log") ;;
  *) echo "失败（退出码 ${status}）"; tail -n 15 "$log" | sed 's/^/    /'
     SUMMARY+=("✗ ${name}  见 build/logs/${name}.log"); FAILED=1 ;;
 esac
}
wants() { case " ${TARGETS[*]} " in *" $1 "*) return 0 ;; esac; return 1; }
build_ios() {
 if [ -n "${TEAM_ID:-}" ]; then bash apple/scripts/export-ios-device.sh
 else bash apple/scripts/build-ios.sh; fi
}

# Every platform consumes the generated shaders and catalogs, so nothing else runs if this fails.
step shaders bash -c 'python3 scripts/generate-shaders.py && python3 scripts/generate-shaders.py --check'
if [ "$FAILED" = 1 ]; then echo '着色器生成失败，已停止。' >&2; exit 1; fi
if [ "$RUN_TESTS" = 1 ]; then step tests bash scripts/test-audio.sh; fi
if wants macos; then step macos bash apple/scripts/build-macos.sh; fi
if wants ios; then
 if [ -z "${TEAM_ID:-}" ]; then echo '  未设置 TEAM_ID：iOS 只做真机编译检查，不导出 IPA。'; fi
 step ios build_ios
fi
if wants android; then step android bash android/scripts/build.sh; fi
if wants windows; then step windows python3 windows/scripts/build-cross.py; fi

echo
echo '构建结果：'
printf '  %s\n' "${SUMMARY[@]}"
echo '本次生成的产物：'
for dir in dist/macos dist/ios dist/android dist/windows; do
 if [ -d "$dir" ]; then
  find "$dir" -maxdepth 1 \( -name '*.zip' -o -name '*.ipa' -o -name '*.apk' -o -name '*.exe' \) -newer "$LOGS/shaders.log" | sort | sed 's/^/  /'
 fi
done
exit "$FAILED"
