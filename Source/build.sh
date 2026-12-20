set -e
cd "$(dirname "$0")"
mkdir -p stage/Noctra.app/Contents/MacOS
swiftc -swift-version 6 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macosx26.0 -Osize -whole-module-optimization -module-name Noctra n/*.swift -o stage/Noctra.app/Contents/MacOS/Noctra
strip -x stage/Noctra.app/Contents/MacOS/Noctra
codesign --force --sign - stage/Noctra.app
