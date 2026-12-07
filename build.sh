#!/bin/sh
# Builds build/Lidawake.app (Apple Silicon and Intel). Needs Xcode or the Command Line Tools: xcode-select --install
set -e
cd "$(dirname "$0")"
A=build/Lidawake.app/Contents
rm -rf build && mkdir -p "$A/MacOS" "$A/Resources"
for arch in arm64 x86_64; do
  swiftc -O -parse-as-library -target "$arch-apple-macos14" app/Lidawake.swift -o "build/Lidawake-$arch"
done
lipo -create build/Lidawake-arm64 build/Lidawake-x86_64 -output "$A/MacOS/Lidawake" && rm build/Lidawake-*
cp app/Info.plist "$A/" && cp app/AppIcon.icns "$A/Resources/" && cp lidawake "$A/Resources/" && chmod 755 "$A/Resources/lidawake"
codesign --force --sign - build/Lidawake.app  # ad-hoc: fine for a build you made yourself
echo "Built build/Lidawake.app. Drag it to /Applications and open it."
