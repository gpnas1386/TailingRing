#!/bin/bash
# 编译 libTLMod.dylib — 在 Mac 上执行
# 前置: Xcode + iOS SDK
set -e
cd "$(dirname "$0")"

SDK=$(xcrun --sdk iphoneos --show-sdk-path)
echo "SDK: $SDK"

# 编译 dylib
clang -dynamiclib -fapplication-extension \
  -isysroot "$SDK" \
  -arch arm64 \
  -miphoneos-version-min=12.0 \
  -install_name @rpath/libTLMod.dylib \
  -o libTLMod.dylib TLMod.m \
  -framework UIKit -framework Foundation -framework CoreBluetooth

echo "✅ libTLMod.dylib 编译完成"
lipo -info libTLMod.dylib
