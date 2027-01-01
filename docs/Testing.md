# SlimRec 2.7.6 验证指南

## 可复现检查

在项目根目录运行。需要 Apple Silicon、macOS 14 或更新版本、配套 Swift 6 编译器和 macOS 26+ SDK、Python 3。媒体回读另需 PATH 中有 [ffprobe](https://ffmpeg.org/ffprobe.html)，应用本身不打包 FFmpeg。

```sh
python3 Tests/resources.py
python3 Tests/packaging.py
python3 Tests/Regression/run.py
./build_app.sh release
codesign --verify --strict --verbose=2 build/SlimRec.app
./package_dmg.sh --local
hdiutil verify build/SlimRec-2.7.6-arm64-local.dmg
```

资源检查核对名称、应用标识、图标尺寸和格式、版本、三种语言的字符串键和占位符、权限说明和脚本语法。打包测试在临时目录模拟镜像创建失败、校验重试和忽略规则。实际生成镜像需要 macOS 的磁盘映像服务。

媒体回归程序以 `SLIMREC_TEST` 切换入口，调用项目内的写入器和音频处理代码，输入合成帧与音频缓冲区。它不会要求录制桌面、麦克风或摄像头。部分场景会初始化 AppKit，请在已登录的图形会话中运行。默认退出后删除临时目录。保留样本时请指定一个项目目录外尚不存在的路径。

```sh
python3 Tests/Regression/run.py --artifacts "$(mktemp -d)/samples"
```

安装完整 Xcode 后也可运行 `swift test` 执行策略测试。仅有 Command Line Tools 的环境可能缺少 XCTest，上述独立回归程序也会执行同一套 `PolicyCases`。SwiftPM 适合编译检查，使用本地化和权限说明时请构建完整的应用包。

## 固定签名与更新检查

普通用户直接安装发行版即可。维护者的 Mac 需要在登录钥匙串中保留原来的 SlimRec Developer 签名身份。换电脑前请确认已有受保护的钥匙串备份。不要把私钥、证书导出包或口令放进仓库或发给用户。重新创建一张同名证书会改变身份。

1. 在项目根目录双击 `一键签名打包.command`，或运行 `./package_dmg.sh`。只生成签名应用可用 `./build_app.sh distribution`。构建产物位于 `build/distribution/SlimRec.app`。
2. 打包脚本使用 macOS 钥匙串中的固定签名身份。脚本只保存公开证书指纹，签名后核对应用标识、证书 SHA-256、有效期和 macOS 生成的指定要求。缺失或不一致时停止。镜像位于 `build/SlimRec-2.7.6-arm64.dmg`。这一步没有 Apple 公证。
3. 可用以下命令核对一份或两份已签名的应用。传入两份时会双向检查 [macOS 的指定要求](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/)。请把示例路径替换成实际应用路径。相同文件、临时签名和不同身份均不算跨版本通过。

```sh
./Scripts/check-update.sh build/distribution/SlimRec.app
./Scripts/check-update.sh "/path/to/previous/SlimRec.app" build/distribution/SlimRec.app
```

### 实机覆盖更新

先在单独的测试账户中安装较早的固定签名构建。仅启用想测试的功能，按提示授权并试录。退出应用，推出镜像，用较新构建覆盖原位置。再次运行相同功能，核对是否无需重新授权且录像包含预期音轨。对曾拒绝的权限也应核对拒绝状态未变。不要重置系统权限。记录两个构建号、macOS 版本和提示的完整措辞，区分首次打开的系统安全提示和录屏、麦克风、摄像头、辅助功能各自的授权提示。

双向检查验证签名兼容性。实际权限是否延续需要在目标 Mac 上确认。2.7.5 使用临时签名，不能作为固定签名更新的起点。

## 本轮验证

在 Apple Silicon、macOS 27.3.1、Swift 6.4.4 的 Swift 5 语言模式、macOS 26.5 SDK 上，独立回归程序通过 29 个场景，资源检查 7 项和打包测试 6 项均通过。macOS 14 会跳过 HDR 用例。完整 Xcode 的 XCTest 入口尚未单独验证。

| 场景 | 核对内容 |
| --- | --- |
| 第一段中间暂停 2 秒，第二段输入 4 秒 | H.264 30 fps 解码 120 帧，HEVC 60 fps 解码 240 帧，第二段均为 4 秒 |
| 分段、定时停止、暂停、重复停止 | 模拟有效录制时钟，验证计时持续、早停和等待超过 4 秒的保存回调 |
| 音频输出 | 检查 AAC、ALAC、FLAC、PCM 和 Opus 的采样率、有效样本或时长，并检查视频内混合与分轨音频 |
| 时序和混音 | 模拟 1 小时连续音频包，另写入 60 秒 AAC。测试重叠、空隙、单路缺失和恢复 |
| 视频格式 | 回读 H.264、HEVC、ProRes 4444 和 HDR 10 位 PQ 元数据。HEVC Alpha 用例核对容器、编码和帧数，透明像素合成效果待实机检查 |
| 文件处理 | 已有同名文件、重复相机轨命名、无效输出目录、零帧停止 |
| 界面 | 独立预览窗口核对中英文启动栏浅色和深色图标，渲染三语设置页面。预览使用示例配置和空设备列表 |

## 仍需实机验证

- [ ] 在 macOS 14、15、26 和更新版本上验证首次授权、拒绝及重新授权流程，试录屏幕、窗口、应用、跨显示器区域和纯系统声音。
- [ ] 连续录制超过 30 分钟，途中暂停、恢复，设置 15 分钟分段与 30 分钟停止，回放各段边界并核对声画同步。
- [ ] 切换或断开 USB、蓝牙麦克风，回放系统声和麦克风轨道。验证低音量与静音设置不会因开录而变化。
- [ ] 使用实体相机和 USB 移动设备，对比暂停前后画面、切换设备、快速停止和退出时的文件完整性。
- [ ] 在专用测试卷模拟空间不足、慢盘和写入失败，确认旧录像保留且错误可见。不要对唯一副本进行断电或拔盘测试。
- [ ] 在支持 HDR 的显示器和可识别透明通道的编辑器中核对实际颜色和透明度。
- [ ] 如需向公众分发安装包，在另一台 Mac 验证签名、公证、首次启动和升级。
