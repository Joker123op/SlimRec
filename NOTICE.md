# PrismRec 2.7.4 · 棱镜录屏

PrismRec is an independent modification of [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder) by lihaoyun6 and its contributors. The original authors retain their rights. PrismRec changes by [Joker123op](https://github.com/Joker123op), 29–31 December 2026. The source snapshot used for the fork had no Git history, so its exact upstream revision is unknown.

PrismRec 改动包括录制时钟、音频混合、独立相机轨、分段保存、菜单栏交互、界面本地化和构建流程。详见 [CHANGELOG.md](CHANGELOG.md)。

The complete work is distributed under the [GNU Affero General Public License, version 3](LICENSE), without warranty. See the license for your rights and obligations. The complete source and build scripts are available at [Joker123op/PrismRec](https://github.com/Joker123op/PrismRec).

## Credits

- [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder/blob/main/LICENSE) provides the upstream implementation and license. The source icon in this repository is identical to [QuickRecorder’s 1024 px app icon](https://github.com/lihaoyun6/QuickRecorder/blob/main/QuickRecorder/Assets.xcassets/AppIcon.appiconset/icon_512x512%402x.png). No separate ownership of that artwork is claimed.
- [QuickRecorder’s acknowledgments](https://github.com/lihaoyun6/QuickRecorder/blob/main/README_zh.md) credit [Azayaka](https://github.com/Mnpn/Azayaka) by Mnpn for inspiration and parts of the recording engine. They also credit [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) and [SwiftLAME](https://github.com/hidden-spectrum/SwiftLAME). PrismRec uses Carbon for hotkeys and Apple media frameworks for audio. Its build has no third-party Swift package dependencies.
- The optional regression runner calls a separately installed [ffprobe](https://ffmpeg.org/ffprobe.html). The application does not bundle FFmpeg.
