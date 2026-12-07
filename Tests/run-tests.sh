#!/bin/sh
# 墨码 InkForge · 核心逻辑单元测试（Linux Swift 6.0.3）
#
# 只编译不依赖 SwiftUI / UIKit / Security 的纯 Swift 引擎：
#   Deflate / SHA256 / RepoParser / Models / CodeHighlighter / OutlineParser /
#   DiffEngine / ActionsLogParser / ZipReader / IPAInspector /
#   TemplateLibrary / SnippetLibrary / AIClient / GitHubClient / LocalStore
#
# 用法：./Tests/run-tests.sh
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLCHAIN="${SWIFT_TOOLCHAIN:-/workspace/toolchain/swift-6.0.3-RELEASE-ubuntu22.04}"
SYSROOT="${SWIFT_SYSROOT:-/workspace/toolchain/sysroot}"
BINUTILS="${SWIFT_BINUTILS:-/workspace/toolchain/binutils/usr/bin}"
CRT="${SWIFT_CRT:-/workspace/toolchain/crt}"
BUILD="${BUILD_DIR:-$ROOT/build-tests}"
export PATH="$BINUTILS:$PATH"
export LD_LIBRARY_PATH="$TOOLCHAIN/usr/lib/swift/linux:$BINUTILS/../lib/x86_64-linux-gnu:${LD_LIBRARY_PATH:-}"
if [ -d /workspace/work/shimlibs ]; then export LD_LIBRARY_PATH="/workspace/work/shimlibs:$LD_LIBRARY_PATH"; fi
mkdir -p "$BUILD"

CORE="$ROOT/InkForge/Sources/Core"
SOURCES="$CORE/Deflate.swift $CORE/SHA256.swift $CORE/RepoParser.swift $CORE/Models.swift \
$CORE/CodeHighlighter.swift $CORE/OutlineParser.swift $CORE/DiffEngine.swift \
$CORE/ActionsLogParser.swift $CORE/ZipReader.swift $CORE/IPAInspector.swift \
$CORE/TemplateLibrary.swift $CORE/SnippetLibrary.swift $CORE/AIClient.swift \
$CORE/GitHubClient.swift $CORE/LocalStore.swift $ROOT/Tests/main.swift"

FLAGS="-Xcc -fmodule-map-file=$TOOLCHAIN/usr/lib/swift/linux/x86_64/glibc.modulemap \
-Xcc -isystem -Xcc $SYSROOT/usr/include \
-Xcc -isystem -Xcc $SYSROOT/usr/include/x86_64-linux-gnu"

echo "== 类型检查 =="
# shellcheck disable=SC2086
"$TOOLCHAIN/usr/bin/swiftc" -typecheck $FLAGS $SOURCES

echo "== 编译 =="
cd "$BUILD"
rm -f ./*.o test-run
# shellcheck disable=SC2086
"$TOOLCHAIN/usr/bin/swiftc" -c -module-name InkForgeCore $FLAGS $SOURCES

echo "== 链接 =="
"$TOOLCHAIN/usr/bin/clang" -B"$CRT" -pie -o test-run ./*.o \
  -L"$CRT" -L"$SYSROOT/usr/lib/x86_64-linux-gnu" -L"$SYSROOT/usr/lib/x86_64-linux-gnu" \
  -L"$TOOLCHAIN/usr/lib/swift/linux" \
  -lswiftSwiftOnoneSupport -lswiftCore -lswift_Concurrency -lswift_StringProcessing \
  -lswift_RegexParser -lswiftGlibc -lBlocksRuntime -ldispatch -lswiftDispatch \
  -lFoundation -lFoundationNetworking -lFoundationEssentials -lFoundationInternationalization \
  -lm -lpthread -lutil -ldl \
  -rpath "$TOOLCHAIN/usr/lib/swift/linux"

echo "== 运行 =="
cd "$ROOT"
LD_LIBRARY_PATH="$TOOLCHAIN/usr/lib/swift/linux:$BINUTILS/../lib/x86_64-linux-gnu" ./build-tests/test-run "$ROOT/Tests/fixtures/sample.ipa"
