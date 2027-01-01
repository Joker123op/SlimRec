# SlimRec 2.7.5 验证指南

## 可复现检查

在项目根目录运行。需要 Apple Silicon、macOS 14 或更新版本、配套 Swift 6 编译器和 macOS 26+ SDK、Python 3。媒体回读另需 PATH 中有 [ffprobe](https://ffmpeg.org/ffprobe.html)，应用本身不打包 FFmpeg。

```sh
python3 Tests/resources.py
python3 Tests/packaging.py
python3 Tests/Regression/run.py
./build_app.sh release
codesign --verify --strict --verbose=2 build/SlimRec.app
./package_dmg.sh
hdiutil verify build/SlimRec-2.7.5-arm64.dmg
```

资源检查核对名称、应用标识、图标尺寸和格式、版本、三种语言的字符串键和占位符、权限说明和脚本语法。打包测试在临时目录模拟镜像创建失败、校验重试和忽略规则。实际生成镜像需要 macOS 的磁盘映像服务。

媒体回归程序以 `SLIMREC_TEST` 切换入口，调用项目内的写入器和音频处理代码，输入合成帧与音频缓冲区。它不会要求录制桌面、麦克风或摄像头。部分场景会初始化 AppKit，请在已登录的图形会话中运行。默认退出后删除临时目录。保留样本时请指定一个项目目录外尚不存在的路径。

```sh
python3 Tests/Regression/run.py --artifacts "$(mktemp -d)/samples"
```

安装完整 Xcode 后也可运行 `swift test` 执行策略测试。仅有 Command Line Tools 的环境可能缺少 XCTest，上述独立回归程序也会执行同一套 `PolicyCases`。SwiftPM 适合编译检查，使用本地化和权限说明时请构建完整的应用包。

## 本轮验证

在 Apple Silicon、macOS 27.3.1、Swift 6.4.4 的 Swift 5 语言模式、macOS 26.5 SDK 上，独立回归程序通过 29 个场景，资源检查 7 项和打包测试 3 项均通过。macOS 14 会跳过 HDR 用例。完整 Xcode 的 XCTest 入口尚未单独验证。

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
