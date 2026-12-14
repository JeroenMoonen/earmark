<div align="center">

# 🔖 Earmark

**Every app gets its own speaker.**
Spotify on your MacBook speakers, your browser in your AirPods, Slack at 35%.

[![test](https://github.com/JeroenMoonen/earmark/actions/workflows/test.yml/badge.svg)](https://github.com/JeroenMoonen/earmark/actions/workflows/test.yml)
![macOS 14.2+](https://img.shields.io/badge/macOS-14.2%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![No dependencies](https://img.shields.io/badge/dependencies-0-brightgreen)
[![MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<img src="docs/menu.png" width="360" alt="Earmark menu: Brave Browser to AirPods Pro, Slack at 35% on the default output, Spotify to MacBook Pro Speakers">

</div>

macOS sends all sound to one output. Earmark is a tiny menu bar app that lets you pick an output **and a volume per app**. No kernel extension, no virtual audio driver, nothing to install system-wide: it uses the Core Audio process taps Apple added in macOS 14.2.

## Features

- 🎧 **Per-app output.** Any app that plays sound shows up in the menu; pick a device for it.
- 🔉 **Per-app volume.** Turn one app down without touching the rest.
- 🧠 **Remembers your choices**, and follows apps that spawn new audio processes (browser tabs, helpers).
- ⚡ **All to Default** in one click, for when the AirPods come out.
- 🚀 **Start at login** toggle, right in the menu.
- 🎨 **Pick your menu bar icon**: speaker, headphones, AirPods, a bookmark, and more.
- 🔇 **Fails quiet, not loud.** If your AirPods disconnect, apps sent to them stay muted instead of blasting through the speakers.
- 🪶 **Small.** About 330 lines of Swift, zero dependencies.

## Install

Requires macOS 14.2 or newer. Runs on Apple Silicon and Intel.

### Download

Grab `Earmark.zip` from the [latest release](https://github.com/JeroenMoonen/earmark/releases/latest), unzip it and move `Earmark.app` to `/Applications`.

The release is not notarized (that needs a paid Apple developer account), so macOS blocks the first launch. Open it once, then go to System Settings → Privacy & Security and click **Open Anyway**. Or from a terminal:

```sh
xattr -d com.apple.quarantine /Applications/Earmark.app
```

### Build from source

Needs Xcode or the Swift toolchain.

```sh
git clone https://github.com/JeroenMoonen/earmark.git
cd earmark
./build.command        # or double-click it in Finder
```

This builds `Earmark.app` and starts it. Look for the speaker icon in your menu bar.

The first time you route an app, macOS asks for **System Audio Recording** permission. Allow it. If you missed the prompt: System Settings → Privacy & Security → Screen & System Audio Recording → System Audio Recording Only → enable Earmark.

## Usage

Click the menu bar icon. Every app that has played sound since Earmark started gets a card:

- **Dropdown:** where its sound goes. *Default* follows your normal macOS output.
- **Slider:** its volume, on top of the system volume.

At the bottom:

- **Menu bar icon:** pick the icon you like.
- **Start at login:** start Earmark automatically.
- **All to Default:** send every app back to the normal output in one click (volumes are kept).
- **Quit:** stop Earmark; all apps go back to normal.

## How it works

```mermaid
flowchart LR
    A["App (e.g. Brave)"] -- "audio" --> T["Process tap<br/>(mutes the original)"]
    T --> G["Private aggregate device"]
    G -- "copy × volume" --> D["Chosen output<br/>(e.g. AirPods)"]
    O["Other apps"] --> S["Default output<br/>(e.g. MacBook speakers)"]
```

For each app you route, Earmark:

1. groups all of the app's audio processes (a browser has helpers) by their `.app` bundle,
2. creates a **process tap** on them with `mutedWhenTapped`, so the app no longer plays on its normal output,
3. creates a private **aggregate device** with your chosen output as the clock and the tap as input,
4. copies the tap into the output in a real-time IO callback, applying the volume (and mixing to mono if the output is mono, like AirPods during a call).

Apps you leave on *Default* at 100% are not touched at all. Quit Earmark and everything is back to normal.

## Development

```sh
swift test                                              # unit tests (buffer routing, volume, app grouping)
swift build && .build/debug/Earmark --snapshot docs/menu.png   # regenerate the screenshot
./build.command --release                               # universal, ad-hoc signed dist/Earmark.zip
```

Releases are built by GitHub Actions: bump `CFBundleShortVersionString` in `Info.plist`, push a `v*` tag, and the zip is attached to a new release.

`Sources/EarmarkCore` holds the Core Audio plumbing, `Sources/Earmark` the SwiftUI menu.

## Known limits

- While an app is routed, the target output stays open even when the app is silent (Bluetooth headphones won't go idle).
- An app whose output device is gone is muted until it comes back or you switch it to *Default*.

## License

[MIT](LICENSE)
