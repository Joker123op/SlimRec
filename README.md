<p align="center">
  <img src="Resources/AppIcon.png" width="104" height="104" alt="SlimRec 应用图标">
</p>

<h1 align="center">SlimRec</h1>

<p align="center">
  在 Mac 上录制屏幕、窗口和系统声音，支持麦克风分轨与摄像头画中画<br>
  Apple Silicon · macOS 14 及以上 · 简体中文 / 繁體中文 / English · AGPL v3
</p>

<p align="center">
  <strong><a href="https://github.com/Joker123op/SlimRec/releases/latest">下载最新安装包（DMG）</a></strong>
 　·　<a href="https://github.com/Joker123op/SlimRec/releases">版本历史与校验文件</a>
 　·　<a href="CHANGELOG.md">更新日志</a>
 　·　<a href="https://github.com/Joker123op/SlimRec/issues">反馈问题</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/launcher-dark.png">
  <img src="docs/images/launcher-light.png" alt="SlimRec 悬浮启动栏，从左到右为系统声音、全屏、区域、应用、窗口、移动设备和偏好设置">
</picture>

录一段操作教程时，可以只保留演示窗口，让观众看清鼠标点在哪里、你按了哪些快捷键。需要后期剪辑时，可以把麦克风和系统声音分轨保存，再单独留一份摄像头视频。只想发个简短的操作步骤，也可以录完直接修剪，拖到聊天窗口。

SlimRec 基于 [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder) 二次开发，使用 Swift、AppKit、SwiftUI 和 ScreenCaptureKit。录制文件保存在你选择的目录，无需注册账号。

## 安装与更新

**从 SlimRec 2.7.5 升级**　退出旧版，打开 DMG，把 SlimRec 拖到「应用程序」并选择替换。2.7.6 开始使用固定证书签名，首次切换时 macOS 可能需要你重新授权。后续请从同一渠道下载更新，覆盖同一位置。无需安装证书或运行配置脚本。

**从 PrismRec 切换**　新旧应用可以并存。SlimRec 使用独立的应用标识，首次打开请按提示授权，重新确认保存目录、应用屏蔽列表、声音来源和快捷键。旧版设置和已有录像不会自动搬移。建议先退出旧版，避免两个应用争用同一组快捷键。[下载旧版 PrismRec 2.7.4](https://github.com/Joker123op/SlimRec/releases/tag/v2.7.4)。

> **安装提示**　新版 DMG 适用于 Apple 芯片 Mac，不支持 Intel Mac。2.7.6 安装包使用 SlimRec Developer 自签名证书，未经 Apple 公证。macOS 可能会阻止首次打开。请核对下载来源，参阅 [Apple 的安全打开说明](https://support.apple.com/zh-cn/102445)，也可选择[从源码构建](#从源码构建)。

## 第一次录制

1. **安装**　打开从 [Releases](https://github.com/Joker123op/SlimRec/releases/latest) 下载的 DMG，把 SlimRec 拖入「应用程序」，再从那里启动。
2. **选好保存位置**　在「偏好设置 → 音频与输出」选择目录。首次使用默认保存到桌面。录长视频前先看一下「画质与码率」中的体积估算。
3. **选范围和声音**　从启动栏选「录制窗口内容」或「录制屏幕区域」。只录操作画面时可关闭声音。要边演示边讲解，勾选麦克风并确认输入设备。
4. **试录十秒**　按系统提示授权，点击红色录制按钮。停止后从右下角预览回放，检查文字、声音和需要隐藏的内容，再开始正式录制。

## 选对录制范围

左键点击菜单栏里的摄像机，打开下面的快捷面板。右键可直接开始录制当前屏幕、选择区域或录制系统声音。

<p align="center">
  <img src="docs/images/idle-light.png" width="52" alt="浅色菜单栏中的 SlimRec 摄像机图标">
  <img src="docs/images/idle-dark.png" width="52" alt="深色菜单栏中的 SlimRec 摄像机图标">
</p>

<p align="center">
  <img src="docs/images/menu.png" alt="菜单栏快捷面板，提供六种录制方式、偏好设置和退出入口" width="488">
</p>

| 想录什么 | 选择入口 | 实用技巧 |
| --- | --- | --- |
| 全屏演示、跨应用操作 | 录制全屏画面 | 多显示器环境先选目标屏幕，可控制是否录入菜单栏，并隐藏桌面文件 |
| 网页的一小块、固定尺寸的演示 | 录制屏幕区域 | 拖动边框调整范围，也可以直接填写宽度和高度 |
| 一个应用的多个窗口 | 录制应用程序 | 按应用选择录制对象，适合需要在文档、工具栏和弹窗之间切换的演示 |
| 只保留指定窗口 | 录制窗口内容 | 支持单选或多选。若新弹窗也需要入镜，录制前先确认选中的窗口 |
| 播放中的声音和解说 | 录制系统声音 | 可同时混入麦克风，直接生成音频文件，省去从视频提取音频的步骤 |
| iPhone 或 iPad 操作 | 录制移动设备 | 用 USB 连接，选择可用设备、画质和是否静音。此模式的控制项与 Mac 录屏不同 |

### 开录前，在同一行调整常用选项

<img src="docs/images/area.png" alt="区域录制栏示例，选择 1280 × 720 的范围、日常教程、60 FPS、系统声音和 30 分钟定时停止">

左侧显示选区尺寸。中间可以换场景、帧率、背景和摄像头，控制光标、按键提示及声音。点击帧率旁的画质按钮，能快速调整码率和编码器。红色录制键旁的计时器用于设置自动停止，设为 0 即关闭。

## 画质与文件大小

先按用途选预设，再按需要调整分辨率和码率。比如要把一段故障复现发给同事，优先选「轻量分享」。录代码或设计稿时，可以先试「日常教程」，回放时把小字放到实际观看尺寸检查。

| 场景预设 | 分辨率与目标帧率 | 编码与容器 | 适合用途 |
| --- | --- | --- | --- |
| 轻量分享 | 1080p 范围内等比缩放 · 30 fps | H.264 · MP4 | 聊天分享、问题复现 |
| 日常教程 | 原生 · 60 fps | HEVC · MP4 | 软件教学、幻灯片和代码演示 |
| 高刷游戏 / 动效 | 原生 · 120 fps | HEVC · MP4 | 快速滚动、转场和高刷新率内容 |
| 后期剪辑 | 原生 · 60 fps | HEVC · MOV | 最高画质档、1 秒关键帧间隔，方便剪辑定位 |

<table>
  <tr>
    <td width="63%" align="center"><img src="docs/images/video.png" alt="画质面板显示预设、分辨率、帧率和十分钟预计占用空间"></td>
    <td width="37%" align="center"><img src="docs/images/bitrate.png" alt="快捷码率面板选择自定义码率 24 Mbps、H.265 和预计每分钟体积"></td>
  </tr>
  <tr>
    <td align="center">场景预设与空间估算</td>
    <td align="center">开录前快速调整码率</td>
  </tr>
</table>

<details>
<summary><strong>进阶设置</strong>　分辨率、帧率、码率、ProRes、HDR 和透明背景</summary>

- **尺寸与帧率**　提供原生 Retina、4K、2K、1080p、720p、1× 和 0.5× 七档。固定分辨率选项按比例适配。帧率可选自动或 10 到 240 fps 的多个档位。实际出帧受刷新率、画面变化、分辨率和编码性能影响。
- **控制体积**　H.264 和 HEVC 支持自动估算或手动设置 2–300 Mbps 的目标码率。以 24 Mbps 为例，十分钟视频数据约 1.8 GB，实际大小还受音轨、封装和编码器影响。
- **剪辑格式**　可手动选择 Apple ProRes 422 Proxy、422 或 4444，使用 MOV 封装。ProRes 素材通常需要更多存储空间。
- **HDR 与透明通道**　macOS 15 及以上可选 HEVC 10 位 HDR。透明通道使用 MOV，搭配支持 Alpha 的 HEVC 或 ProRes 4444。两者互斥。录 HDR 时平滑缩放不可用。

</details>

## 讲解、声音与摄像头

<table>
  <tr>
    <td width="50%" align="center"><img src="docs/images/audio.png" alt="音频与输出设置，包含采样率、麦克风混音、智能闪避和输出目录"></td>
    <td width="50%" align="center"><img src="docs/images/effects.png" alt="特效与摄像头设置，包含独立摄像头轨、按键回显、点击波纹和缩放模式"></td>
  </tr>
  <tr>
    <td align="center">音频与输出</td>
    <td align="center">特效与摄像头</td>
  </tr>
</table>

### 系统声音和麦克风怎么选

- **录完就发**　同时开启系统声音和麦克风，在「音频与输出」打开「将麦克风混缩到主音轨」。两路声音合并后，普通播放器就能直接听到讲解和演示声音。
- **边讲边播放**　混音时可开启「智能闪避」。说话时自动压低背景音，停顿时恢复。可以先用中等强度，根据回放效果调整。
- **留给后期**　录视频时关闭混缩，两路声音会保存为同一视频文件中的独立音轨。部分播放器只播放其中一条，需要用支持多音轨的剪辑软件检查和调整。
- **只录声音**　AAC、ALAC 保存为 M4A，另可选择 FLAC、WAV 和 Opus（CAF）。支持 44.1 或 48 kHz，Opus 固定使用 48 kHz。纯音频模式开启麦克风后会混入系统声音。

### 让观众跟上操作

**光标与按键**　可以给鼠标加光晕和点击波纹。教快捷键时，开启「仅组合键」就能显示 ⌘C 这样的操作。选择「全部按键」可能会把输入内容录进画面，输入隐私信息前请关闭。

**局部放大**　为「平滑缩放聚焦」绑定快捷键，选择按住放大或一键切换，倍率可选 1.5×、2×、2.5× 和 3×。放大会跟随光标并写入录制画面，适合讲解小字号菜单。

**摄像头画中画**　可选 Mac 摄像头或可用的 iPhone 互通相机，边框提供圆形、圆角方形和 16:9 圆角三种样式。开启双轨录制后，会额外保存一份带 `_Camera` 后缀的 MOV。主视频能否看到画中画取决于录制目标，单独录一个窗口时尤其需要先试录。

## 录制中查看状态

<p align="center">
  <img src="docs/images/bar.png" width="168" alt="菜单栏录制控制器，带停止、暂停、计时和摄像头按钮">
  　<img src="docs/images/floating.png" width="358" alt="全屏悬浮控制条显示时长、帧率和当前文件大小">
</p>

<table>
  <tr>
    <td width="36%" align="center"><img src="docs/images/live.png" alt="录制统计面板，显示实时帧率、体积、写入码率、丢帧和当前分段"></td>
    <td>
      <strong>点击菜单栏里的计时数字</strong>，查看这一段的文件大小、实时帧率、写入码率和丢帧数。开启麦克风后还可查看输入电平。<br><br>
      在这里可以暂停、继续或停止录制，也能在录屏时截取当前帧、切换缩放聚焦。全屏应用遮住菜单栏时，可以使用悬浮控制条。<br><br>
      小技巧　需要换文档或整理窗口时先暂停，准备好再继续。暂停期间不累计有效录制时长。
    </td>
  </tr>
</table>

### 录一节课，自动分段保存

在「录制与安全」把自动切片设为 **每 15 分钟**，再把开录面板的计时器设为 **30 分钟**。录制到约 15 分钟时开始第二段，有效时长达到 30 分钟时停止。中途暂停 5 分钟，整个过程大约花 35 分钟。

<p align="center">
  <img src="docs/images/recorder.png" alt="录制与安全设置，示例开启分片索引、每十五分钟分段和三秒倒计时" width="640">
</p>

- **分段保存**　录屏可选择单文件或每 15、30、60 分钟生成新文件，后续文件以 `_Part2` 等后缀区分。暂停后恢复不会清零总时长。
- **分片索引**　打开后，MP4 / MOV 写入器每 5 秒写一次索引。意外中断时可能保留部分可读内容，仍建议正常停止并等到保存完成。
- **空间和休眠**　可以防止 Mac 在录制中休眠。可用空间低于 1 GiB 时会在开录前提醒，低于 120 MiB 时会阻止开录或提前停止。高码率录制请预留更多空间。

## 停止后预览、修剪和分享

<table>
  <tr>
    <td width="35%" align="center"><img src="docs/images/preview.png" alt="录后预览卡片，下方是访达、拷贝和修剪按钮"></td>
    <td width="65%" align="center"><img src="docs/images/trimmer.png" alt="视频修剪窗口，底部黄色时间线用于选择起止位置"></td>
  </tr>
  <tr>
    <td align="center">悬停预览卡片，显示快捷操作</td>
    <td align="center">拖动黄色范围的两端，保留需要的片段</td>
  </tr>
</table>

- 点击预览播放文件，或直接拖到访达、剪辑软件和支持文件拖放的聊天窗口中。
- 悬停后可在访达中定位文件、拷贝文件或打开修剪窗口。右键菜单还可以将文件移到废纸篓。
- 修剪 MP4 或 MOV 时会另存带时间标记的副本，保留原视频。经常需要去掉开头和结尾，可以在「录制与安全」打开「录制完成后自动打开剪辑器」。

<details>
<summary><strong>更多界面</strong>　全局快捷键、应用屏蔽列表、启动与权限设置</summary>

<table>
  <tr>
    <td width="50%"><img src="docs/images/hotkeys.png" alt="深色外观的全局快捷键设置"></td>
    <td width="50%"><img src="docs/images/blocklist.png" alt="深色外观的应用屏蔽列表"></td>
  </tr>
  <tr>
    <td>给录制当前屏幕、最前窗口、暂停、停止、保存当前帧或切换摄像头等操作设置全局快捷键。</td>
    <td>录制全屏或区域时，可以排除指定应用的窗口。开始前检查通知是否会入镜，分享前再回放核对。</td>
  </tr>
</table>

<p align="center">
  <img src="docs/images/general.png" width="600" alt="通用设置，包含登录启动、程序坞、菜单栏入口和权限管理">
</p>

「通用」里可以控制登录时启动、程序坞与菜单栏入口，并从「隐私与安全性」进入系统设置。界面语言跟随 macOS 的应用语言。

</details>

截图来自独立运行的 SlimRec 2.7.5 界面，通用设置中的版本号和签名状态以当前安装包为准。使用示例设置、空设备列表和静音演示素材，部分设备控件因此显示为灰色。录制状态中的数字仅演示界面布局。点击图片可查看大图。

## 常见问题

**更新后还会要求授权吗？**

在「偏好设置 → 通用」里查看签名。自 2.7.6 起，发行包使用相同的应用标识和固定证书，供 macOS 在更新时识别同一应用。若切换到临时签名的本地构建，或用户撤回授权，系统仍可能再次询问。请按需授权，保留拒绝使用某项功能的选择。了解 [Apple 的应用身份识别机制](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/)。

**为什么只录系统声音也会提示录屏权限？**

SlimRec 通过 ScreenCaptureKit 取得系统声音。请在 macOS「系统设置 → 隐私与安全性」中检查录屏与系统音频权限。麦克风、摄像头和按键显示所需的权限见 [隐私说明](PRIVACY.md)。

**为什么选了某种音频格式，视频里却是 AAC？**

音频文件和视频容器支持的格式不同。MP4 配合 FLAC、WAV 或 Opus 时，应用会用 AAC 写入视频的音轨。如果需要原格式的独立文件，请从「录制系统声音」开始。

**如何核对下载的安装包？**

从[对应的 Release](https://github.com/Joker123op/SlimRec/releases) 下载同一版本的 `SHA256SUMS.txt`。在 DMG 所在目录执行以下命令，将结果与校验文件中同名条目比对。请将文件名换为你下载的版本。

```sh
shasum -a 256 SlimRec-2.7.6-arm64.dmg
```

## 从源码构建

开发环境需要 Apple Silicon Mac、Swift 6 工具链和 macOS 26 或更新的 SDK。部署目标为 macOS 14。可使用 Xcode 或包含所需 SDK 的 Command Line Tools。应用构建无需下载第三方 Swift 包。

```sh
git clone --depth 1 https://github.com/Joker123op/SlimRec.git
cd SlimRec
./build_app.sh release
open build/SlimRec.app
```

调试构建使用 `./build_app.sh debug`。若安装多个 SDK，可以通过 `SLIMREC_SDK` 指定完整 SDK 路径。如需个人测试镜像，运行 `./package_dmg.sh --local`，生成的文件名以 `-local.dmg` 结尾。

**本地构建** 默认使用临时签名，已配置签名身份的开发者可指定 `CODE_SIGN_IDENTITY`。请勿用临时签名构建覆盖日常使用的发行版，以免触发重新授权。

**维护者打包** 在持有固定签名身份的 Mac 上双击 `一键签名打包.command`，或运行 `./package_dmg.sh`。脚本核对签名身份与应用标识，校验通过后生成安装镜像。签名不可用时停止。普通用户只需安装 DMG 中的应用。详见[签名与升级检查](docs/Testing.md#固定签名与更新检查)。

[测试步骤与实机验证清单](docs/Testing.md) · [贡献指南](CONTRIBUTING.md) · [隐私说明](PRIVACY.md)

<details>
<summary>Quick start in English</summary>

SlimRec is the new name for PrismRec. The new app uses its own preferences and permissions. Check the output folder, blocklist and shortcuts before recording.

SlimRec records a display, a region, selected windows, apps, system audio, or a connected iPhone or iPad. Download the [Apple Silicon build](https://github.com/Joker123op/SlimRec/releases/latest) for macOS 14 or later, or use the build commands above. Starting with 2.7.6, distribution builds use a fixed, self-signed SlimRec Developer identity and are not notarized by Apple. Quit SlimRec and replace the app in Applications. macOS may ask again for permission when switching from the ad-hoc 2.7.5 build. No certificate installation is required.

Open **Preferences → Audio & Output** to choose a destination. Select a capture target and make a short test recording. Click the menu bar timer for live statistics and recording controls. The interface follows the language set for SlimRec in macOS.

</details>

## 来源与许可

SlimRec 由 [Joker123op](https://github.com/Joker123op) 基于 lihaoyun6 和其他贡献者的 [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder) 修改。项目采用 [GNU Affero General Public License 第 3 版](LICENSE)，按现状提供，不附带担保。上游实现、新图标和其他致谢见 [NOTICE.md](NOTICE.md)。
