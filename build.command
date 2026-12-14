#!/bin/zsh
# Double-click (or ./build.command) to build Earmark.app and start it. It lives in the menu bar.
# ./build.command --release  builds a universal (Apple Silicon + Intel), ad-hoc signed Earmark.zip instead.
cd "$(dirname "$0")"
if [[ $1 == --release ]]; then flags=(-c release --arch arm64 --arch x86_64) app=dist/Earmark.app; else flags=(-c release) app=Earmark.app; fi
swift build $flags --product Earmark || exit 1
# rm first: overwriting a running binary in place can crash it; a new file is safe.
mkdir -p $app/Contents/MacOS && cp Info.plist $app/Contents/ && rm -f $app/Contents/MacOS/Earmark &&
  cp "$(swift build $flags --show-bin-path)/Earmark" $app/Contents/MacOS/ || exit 1
if [[ $1 == --release ]]; then
  codesign -f -s - $app && ditto -c -k --keepParent $app dist/Earmark.zip && echo "Built dist/Earmark.zip"
  exit
fi
# Sign with your Apple Development cert if you have one, so the audio permission survives rebuilds.
id=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign -f -s "${id:--}" $app || exit 1
[[ $1 == --no-open ]] && exit
pkill -f "$PWD/$app" ; open $app
