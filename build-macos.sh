#!/bin/bash
# Build nhanh VSUnlock40.dylib trên macOS (chỉ cần Xcode Command Line Tools)
set -e
cd "$(dirname "$0")"

SDK=$(xcrun --sdk iphoneos --show-sdk-path)
OUT=VSUnlock40.dylib

xcrun --sdk iphoneos clang \
  -arch arm64 -arch arm64e \
  -miphoneos-version-min=15.0 \
  -isysroot "$SDK" \
  -dynamiclib -fobjc-arc -O2 -w \
  -framework Foundation -framework UIKit -framework StoreKit \
  -install_name @executable_path/VSUnlock40.dylib \
  -o "$OUT" VSUnlock40.m

if command -v ldid >/dev/null 2>&1; then
  ldid -S "$OUT"
else
  codesign -s - -f "$OUT" || true
fi

echo "OK -> $OUT"
ls -la "$OUT"
