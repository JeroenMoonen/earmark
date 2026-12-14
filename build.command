#!/bin/zsh
# Double-click (or ./build.command) to build Earmark.app and start it. It lives in the menu bar.
cd "$(dirname "$0")"
swift build -c release --product Earmark || exit 1
mkdir -p Earmark.app/Contents/MacOS && cp Info.plist Earmark.app/Contents/ &&
  cp "$(swift build -c release --show-bin-path)/Earmark" Earmark.app/Contents/MacOS/ || exit 1
# Sign with your Apple Development cert if you have one, so the audio permission survives rebuilds.
id=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign -f -s "${id:--}" Earmark.app || exit 1
pkill -f "$PWD/Earmark.app" ; open Earmark.app
