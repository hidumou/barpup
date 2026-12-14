<p align="center">
  <img src="docs/assets/logo.png" width="128" height="128" alt="BarPup">
</p>
<h1 align="center">BarPup</h1>
<p align="center"><strong>Pixel dogs fetch your Mac’s menu bar icons and bring them back.</strong></p>
<p align="center">
  <a href="https://github.com/hidumou/barpup/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/hidumou/barpup?sort=date&amp;color=7553cc"></a>
  <a href="https://github.com/hidumou/barpup/releases"><img alt="ZIP downloads" src="https://img.shields.io/github/downloads/hidumou/barpup/BarPup-macOS-universal.zip?displayAssetName=false&amp;color=16836a"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-333333?logo=apple">
  <a href="https://github.com/hidumou/barpup/actions/workflows/ci.yml"><img alt="macOS CI" src="https://github.com/hidumou/barpup/actions/workflows/ci.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/github/license/hidumou/barpup?color=4266bc"></a>
</p>
<p align="center">
  <a href="https://github.com/hidumou/barpup/releases/latest/download/BarPup-macOS-universal.zip"><strong>Download for macOS</strong></a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="README.md">简体中文</a>
</p>

![Three pixel dogs carry icons to the kennel and return them one by one](docs/assets/demo.gif)

Press **Control–Shift–B** and click a wiggling icon. A dog carries it to the kennel. Keep clicking different icons to send out more dogs. **Click the kennel** to bring one back. If several are tucked away, scroll through the picker and choose one.

BarPup covers each icon **in place**. Its neighbors stay put and the amount of usable menu bar space stays the same. Right-click the kennel and choose **全部展开** (Show All), or quit BarPup, to restore every icon.

## Install

Requires macOS 14 or later. The Universal build supports Apple silicon and Intel. The app menus are in Simplified Chinese.

1. Download `BarPup-macOS-universal.zip` and `SHA256SUMS` from the [latest release](https://github.com/hidumou/barpup/releases/latest). In the download directory, run `shasum -a 256 -c SHA256SUMS` and check for `OK`.
2. Unzip the app, move it to Applications and open it. The app is **ad hoc signed and has not been notarized by Apple**. macOS may block it. You can also [build from source](#build-from-source).
3. Right-click the kennel and choose **允许读取菜单栏原图…**. Enable Screen Recording for BarPup in System Settings → Privacy & Security, then reopen the app. This option disappears once permission is granted. An update may require permission again.

## Controls

| Action | Result |
| --- | --- |
| Control–Shift–B or right-click → 收纳图标 | Start choosing icons on the display under the pointer. Clicking an empty kennel also works. |
| Press and release on the same icon | Send one dog. Move off the icon before releasing to cancel that click. |
| Esc, the shortcut again, or a kennel click during collection | Recall the dogs. Previously hidden icons stay hidden. |
| Esc while picking or returning | Close the picker or turn the dog around before it drops off the icon. |
| Right-click → 减少动态效果 or 音效 | Toggle reduced motion or sound. System Reduce Motion takes priority. |

If the menu bar automatically hides, move to the top of the screen within eight seconds. The picker for new icons times out after 20 seconds of inactivity. Dogs already running can finish.

## Privacy and limitations

BarPup uses ScreenCaptureKit to read eligible status windows and a narrow strip of the menu bar. It keeps the icon artwork and background tiles in memory, refreshing them as needed. It does not record audio, continuously record the screen, save screenshots or upload images. It does not require Accessibility permission, move the pointer or simulate input.

Hidden icons remain in their own apps. Covers intercept clicks and scrolling, but keyboard shortcuts and accessibility tools may still reach the original items. BarPup skips Apple system items, Surge, other BarPup instances and items that are too wide, overlap or cannot be identified reliably. Backgrounds may briefly look different after a display, desktop or appearance change. Show All works without another screen capture.

## Build from source

Use the Xcode command line tools on macOS. The Swift package uses system frameworks and has no third-party dependencies.

```sh
swift test
./scripts/build.sh
open "dist/BarPup.app"
```

For both architectures, install full Xcode and run `./scripts/build.sh --universal`. See [Contributing](CONTRIBUTING.md) for desktop tests and the release CLI. [Report a bug](https://github.com/hidumou/barpup/issues/new/choose) or [report a security issue privately](SECURITY.md).

[MIT License](LICENSE) · Copyright © 2026 hidumou

## Star History

<a href="https://www.star-history.com/?repos=hidumou%2Fbarpup&amp;type=date&amp;legend=top-left">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=hidumou/barpup&amp;type=date&amp;theme=dark&amp;legend=top-left">
    <img alt="Star History for hidumou/barpup" src="https://api.star-history.com/chart?repos=hidumou/barpup&amp;type=date&amp;legend=top-left" width="680">
  </picture>
</a>
