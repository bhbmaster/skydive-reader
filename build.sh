#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
app="${READER_BUNDLE:-Skydive Reader.app}"
base="$app/Contents"
model="Vendor/kokoro-int8-multi-lang-v1_0"
libs="Vendor/sherpa-onnx-v1.13.8-osx-arm64-shared-lib/lib"
mkdir -p .build/Reader.iconset "$base"/{MacOS,Helpers,Frameworks,Resources/Kokoro}
cp Info.plist "$base/"
plutil -lint "$base/Info.plist"
swift Icon.swift .build/Reader.iconset
iconutil -c icns .build/Reader.iconset -o "$base/Resources/Reader.icns"
cp -R Vendor/Notices "$base/Resources/"
cp -R "$model"/{model.int8.onnx,tokens.txt,voices.bin,lexicon-us-en.txt,espeak-ng-data,LICENSE,README.md} "$base/Resources/Kokoro/"
for library in libonnxruntime.dylib libsherpa-onnx-c-api.dylib; do
    cp "$libs/$library" "$base/Frameworks/"
    codesign --force --sign - "$base/Frameworks/$library"
done
clang -arch arm64 -Wall -O2 -IVendor Sources/VoiceWorker.c -L"$libs" -lsherpa-onnx-c-api \
    -Wl,-rpath,@executable_path/../Frameworks -o "$base/Helpers/VoiceWorker"
codesign --force --sign - "$base/Helpers/VoiceWorker"
swiftc -parse-as-library -swift-version 5 -target arm64-apple-macosx14.0 -O Sources/*.swift -o "$base/MacOS/SkydiveReader"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"
du -sh "$app"
