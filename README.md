# PrismRec · 棱镜录屏

面向 Apple Silicon Mac 的开源录屏工具。可以只录一个窗口、一块区域或某个应用，也可以录下整个屏幕、系统声音或通过 USB 连接的移动设备。基于 [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder) 二次开发。

**2.7.4** · macOS 14+ · Swift / AppKit / SwiftUI · [AGPL-3.0](LICENSE) · [更新日志](CHANGELOG.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/launcher-dark.png">
  <img alt="PrismRec 中文悬浮启动栏，提供系统声音、全屏、区域、应用程序、窗口、移动设备和偏好设置入口" src="docs/images/launcher-light.png">
</picture>

## 录制方式

- **讲解与演示**　录制系统声音和麦克风，混合或分轨保存。混音时可在说话期间自动降低系统声音。可选鼠标点击反馈、按键提示和摄像头画中画。
- **剪辑素材**　支持 H.264、HEVC 和 Apple ProRes。可独立保存摄像头 MOV，录制结束后从预览卡片拖出文件或打开修剪工具。
- **长时间录制**　支持暂停、定时停止、视频自动分段和剩余空间提醒。分段按实际录制时长计算，暂停时间不计入。
- **只录音频**　支持 AAC、ALAC、FLAC、WAV 和 Opus。可选 44.1 或 48 kHz，Opus 使用 48 kHz。

<details>
<summary>查看画质设置</summary>

<img src="docs/images/video.png" alt="画质与码率设置，包含场景预设、预计文件体积、分辨率、帧率和编码器" width="720">

截图来自独立预览窗口，使用示例设置并关闭麦克风。实际可用选项取决于 macOS 版本、设备和所选格式。

</details>

## 从源码构建

使用 Apple Silicon Mac、Swift 6 工具链和 macOS 26 或更新的 SDK。部署目标为 macOS 14。可安装 Xcode 或包含所需 SDK 的 Command Line Tools，构建无需下载第三方 Swift 依赖。

```sh
git clone https://github.com/Joker123op/PrismRec.git
cd PrismRec
./build_app.sh release
open build/PrismRec.app
```

应用包包含图标、简体中文、繁体中文、英文和权限说明。语言跟随 macOS 的应用语言设置。日常调试可用 `./build_app.sh debug`。如果安装了多个 SDK，可以用 `PRISMREC_SDK` 指定本机 SDK 的完整路径。

### 首次使用

1. 在「偏好设置 → 音频与输出」确认保存位置。新配置默认保存到桌面。
2. 从启动栏选择录制目标。按系统提示允许屏幕与系统音频录制，按需开启麦克风、摄像头或按键显示。
3. 选择画质，开始录制。停止后请等到保存完成，再移动文件或断开外置硬盘。正式录制前建议先录一小段并回放，检查画面和声音。

应用只录系统声音时也会使用 ScreenCaptureKit。权限和本地文件说明见 [PRIVACY.md](PRIVACY.md)。

### 打包与签名

```sh
./package_dmg.sh
```

脚本会重新构建、检查签名并验证镜像，成功后生成 `build/PrismRec-2.7.4-arm64.dmg`。默认使用本机临时签名（ad-hoc），更新后 macOS 可能再次询问权限。脚本不安装证书、不更改系统信任设置，也不执行公证。对外分发二进制前请另行完成 [Developer ID 签名与公证](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。如已配置签名身份，可通过环境变量 `CODE_SIGN_IDENTITY` 显式指定。

## 测试与参与

- [验证步骤与实机测试清单](docs/Testing.md) 涵盖暂停后分段、音频采样率、编码回读和保存失败等场景。
- [贡献指南](CONTRIBUTING.md) 说明如何提交问题和改动。
- Quick start in English — Build with `./build_app.sh release` on an Apple Silicon Mac with Swift 6 and the macOS 26+ SDK. Open `build/PrismRec.app` and select a capture target. The app supports English, Simplified Chinese and Traditional Chinese.

## 来源与许可

PrismRec 由 [Joker123op](https://github.com/Joker123op) 基于 lihaoyun6 和其他贡献者的 [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder) 修改。项目沿用 [GNU Affero General Public License 第 3 版](LICENSE)，按现状提供，不附带担保。上游、图标来源与修改记录见 [NOTICE.md](NOTICE.md) 和 [CHANGELOG.md](CHANGELOG.md)。
