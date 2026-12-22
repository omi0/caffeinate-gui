#!/bin/zsh
# Builds Caffeinate.app, installs it into ~/Applications and launches it.
set -euo pipefail
cd "${0:A:h}"

# In the macOS 27 SDK, @State is a macro whose plugin ships only with Xcode.
# With just the Command Line Tools, build against the macOS 26 SDK instead.
dev=$(xcode-select -p)
sdk=$dev/SDKs/MacOSX26.sdk
if [[ -z ${SDKROOT:-} && $dev == */CommandLineTools && -d $sdk ]]; then
  export SDKROOT=$sdk
fi

swift build -c release
bin=$(swift build -c release --show-bin-path)

app=.build/Caffeinate.app
rm -rf $app
mkdir -p $app/Contents/MacOS
cp $bin/Caffeinate $app/Contents/MacOS/
cp Info.plist $app/Contents/
codesign --force --sign - $app

pkill -x Caffeinate && sleep 1 || true
mkdir -p ~/Applications
rm -rf ~/Applications/Caffeinate.app
cp -R $app ~/Applications/
open ~/Applications/Caffeinate.app
