# SlimRec 2.7.6

SlimRec is an independent modification of [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder) by lihaoyun6 and its contributors. The original authors retain their rights. [Joker123op](https://github.com/Joker123op) modified the project as PrismRec on 29–31 December 2026 and renamed it SlimRec on 1 January 2027. The source snapshot used for the fork had no Git history, so its exact upstream revision is unknown.

SlimRec 由 PrismRec 更名而来，基于 QuickRecorder 二次开发。改动涵盖录制时钟、音频混合、独立相机轨、分段保存、菜单栏交互、界面本地化和构建流程。2.7.5 启用新的摄像机图标、菜单栏标记和独立应用标识。2.7.6 于 2027 年 1 月 1 日增加固定签名打包和升级身份验证。详见 [CHANGELOG.md](CHANGELOG.md)。

The complete work is distributed under the [GNU Affero General Public License, version 3](LICENSE), without warranty. See the license for your rights and obligations. The complete source and build scripts are available at [Joker123op/SlimRec](https://github.com/Joker123op/SlimRec).

## Credits

- [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder/blob/main/LICENSE) provides the upstream implementation and license. The earlier PrismRec 2.7.4 release used [QuickRecorder’s original app icon](https://github.com/lihaoyun6/QuickRecorder/blob/main/QuickRecorder/Assets.xcassets/AppIcon.appiconset/icon_512x512%402x.png). That artwork is absent from the SlimRec 2.7.6 package.
- The black-and-white camera icon and its monochrome menu bar variant were designed for SlimRec. The [editable SVG](Resources/AppIcon.svg), [PNG](Resources/AppIcon.png) and [menu bar drawing code](Sources/SlimRec/UI/StatusBarController.swift) are included under the same project license.
- [QuickRecorder’s acknowledgments](https://github.com/lihaoyun6/QuickRecorder/blob/main/README_zh.md) credit [Azayaka](https://github.com/Mnpn/Azayaka) by Mnpn for inspiration and parts of the recording engine. They also credit [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) and [SwiftLAME](https://github.com/hidden-spectrum/SwiftLAME). SlimRec uses Carbon for hotkeys and Apple media frameworks for audio. Its build has no third-party Swift package dependencies.
- The optional regression runner calls a separately installed [ffprobe](https://ffmpeg.org/ffprobe.html). The application does not bundle FFmpeg.
