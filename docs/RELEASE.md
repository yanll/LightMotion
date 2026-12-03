# 打包与交付记录

更新日期：2026-12-03。本记录对应当前单条彩虹光环图标、生命光环和极光流带两个效果。所有构建均为 ARM64。

## 当前版本与文件

| 平台 | 版本 | 文件（相对仓库根目录） | 安装或签名状态 |
| --- | --- | --- | --- |
| macOS | 0.3.0 | `dist/macos/光影动效.app`、`dist/macos/光影动效-macOS-arm64.zip` | 本地 ad-hoc 签名；无 Developer ID 公证 |
| Android | 0.2.0 / versionCode 4 | `dist/android/光影动效-android-arm64-debug.apk` | 开发密钥签名，供调试 |
| Android | 0.2.0 / versionCode 4 | `dist/android/光影动效-android-arm64-dev-release.apk` | 开发密钥签名，供测试，非商店发布签名 |
| Windows | 0.2.0 | `dist/windows/光影动效-Windows-arm64.exe` | ARM64 应用；未配置发布证书签名 |
| Windows | 0.2.0 | `dist/windows/光影动效-Windows-arm64-安装包.exe` | 按当前用户安装，含应用、快捷方式与卸载入口 |
| iOS | 0.2.0 / build 6 | `dist/ios/光影动效-iOS-arm64-development.ipa` | 原 Personal Team 开发签名；已覆盖安装并启动于 iPhone 11；包含系统音频开关 |

Android、Windows、iOS 较早一轮合包为 `dist/光影动效-Android-Windows-iOS-ARM64-2026-12-03.zip`，对应展开目录为 `dist/交付-2026-12-03/`。旧合包不含 macOS 应用，iOS 部分是待签名归档。本次 build 6 的开发 IPA 单独导出，未回填到旧合包；仓库当前不存在该合包的展开目录。

## 图标与效果

- 当前应用图标是一个完整闭合的彩虹渐变光环，中心留黑，轮廓轻微波动，有细亮线芯和柔和光晕。Apple、Android 和 Windows 使用同一套源图，不再使用音频柱或三环交织图标。
- 页面内的生命光环是基础半径相同的三条闭合环，不同波纹相位让三环交织；顺时针转速在此前版本基础上提高一倍，分别为 0.044 / 0.064 / 0.032 弧度/秒，旋转速度不随音频变化。macOS 的低、中、高频分别驱动对应环的波幅、扩张量和波形变化。
- 极光流带保留六层光带。目前仍有深色底光，与纯黑背景目标存在差异。
- macOS 设置面板提供系统音频开关、灵敏度和 32 段频谱；Android 设置面板提供系统播放音频动态开关，并使用 MediaProjection 权限采集。iOS 27+ 设置面板新增“随系统音频动态变化”、0.5–2.5 音乐灵敏度与三频百分比；系统授权后通过 ScreenCaptureKit 采集，并复用共享 FFT 和渲染平滑。Windows 尚未实现音频采集。

## 本轮已完成校验

| 范围 | 结果与边界 |
| --- | --- |
| 共享资源 | `generate-shaders.py --check` 通过；两个效果的生成文件与共享源码一致 |
| macOS | 原生构建成功；应用已重新签名，新 ICNS 与源资源一致 |
| Android | 本轮 Debug / Release 均重新构建成功；包含 MediaProjection 音频采集开关和 48 字节 Vulkan 音频参数，APK 使用开发签名 |
| Android 图标 | 两个 APK 解码后的透明前景像素与新源图一致；Release 的资源文件名会被优化，不按原始文件名核对 |
| Windows | 交叉构建应用与安装程序成功；PE 架构为 ARM64，无额外 libstdc++ / libc++ / libgcc DLL 依赖；两个 EXE 内 16–256 px 的五档图标均与源 PNG 一致 |
| iOS | build 6 编译、Personal Team 归档导出与严格签名检查通过；已在 iPhone 11 覆盖安装并通过命令启动。上一版缺少 Scene 生命周期导致的 SIGTRAP 已修复，用户确认修复版能够打开；新增音频的系统授权与真实播放器响应待手机验证 |
| 文档交付 | 源码内文档与合包内文档同步，交付清单和 SHA-256 文件随文档更新重算 |

已有音频 DSP 测试覆盖 44.1 / 48 / 96 kHz 频段、32 段频谱、鼓点、持续音、静音、非法 PCM、反相立体声和 Metal 参数布局。本轮在受限环境中 GPU 不可访问，获得权限后重新运行：两个 Metal 效果均编译、绘制成功，音频输入产生不同画面。本轮重新执行 Android Debug / Release 构建；尚未在 Android 真机上验证授权界面、系统回放捕获及实际视觉响应。

## 尚未完成的验收

- macOS 真实系统输出采集、首次权限流程、设备切换时的实际表现，以及当前效果的 GPU 动态画面。
- Android / Windows 的完整交互、缩放与前后台验收；iOS 当前版本的系统共享授权、真实音频输入、交互与前后台行为。
- 生命光环的顺时针方向、强信号时整圈完整性、三环等亮度和缓慢回落观感的最终视觉验收。
- 各平台实测 GPU 帧时间、持续运行温度和功耗。刷新率配置不等于实测性能。
- iOS 16–26 上的基础动画兼容性；iOS 系统音频后端仅在 iOS 27+ 可用，框架已验证为弱链接。

## 重建与导出

各平台命令见 [README](../README.md#构建)。`scripts/build-all.sh` 不生成本次三端合包；没有 `TEAM_ID` 时也不构建 iOS 归档。

`scripts/package-deliverables.py` 当前仅支持两种导出模式：

| 模式 | 包含内容 |
| --- | --- |
| `--platform macos` | macOS 应用与 ZIP、源码 ZIP、项目文档和校验清单 |
| `--platform all` | 上述内容加 Android 两种 APK、Windows 应用与安装程序；不包含 iOS 归档 |

该脚本要求输出目录位于源码树之外，且会验证所选安装产物。它不会执行原生构建或补齐签名。本次 Android / Windows / iOS 合包是按已构建产物单独汇集的交付，不能用该脚本的 `all` 模式直接替代。

旧合包目录设计为包含五份项目文档、面向安装者的 `使用说明.md`、`交付清单.json` 和 `SHA256SUMS.txt`。旧合包安装者可使用 Android 的 dev-release APK、Windows 安装程序；当前 iPhone 测试使用单独导出的开发 IPA。

文档发生变更时，同步更新合包目录中的文档副本与使用说明，重算 JSON 清单中的文档哈希及 `SHA256SUMS.txt`，再重建合包 ZIP。文档更新无需改动安装产物。

## iOS build 5 使用与修复

- 保留原 Personal Team（`7TB7BJT53V`）和 Bundle ID `studio.luma.breath.ios`，无需更换账号。受限执行环境可能读不到钥匙串和 Xcode 描述文件；不应将这种结果认定为账号失效。
- 启动窗口改为由 `SceneDelegate` 绑定 `UIWindowScene`，并在 Info.plist 声明场景，修复设备日志 `UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption` 触发的启动 SIGTRAP。
- 音频默认关闭。点左下角设置，开启“随系统音频动态变化”，按系统面板允许屏幕共享；切到播放器播放后返回应用，查看三频百分比及光环振幅。若电平为零，需检查共享状态、播放器是否允许捕获及受保护内容限制；不能用基础动画判定采集成功。
- 只订阅系统音频样本，不采麦克风，不记录屏幕画面，不保存或上传原始音频。取消、关闭、系统停止共享或失败时清零特征。真实信号验收未完成前，不将该功能标记为真机验证通过。

## 四端光环同步更新

- 三环基础半径统一为画面短边的 0.244，移除环序号造成的内中外三档尺寸；依靠相位不同的周期波纹交织，保留闭合轮廓、黑色中心与三频振幅响应。
- 三条环的顺时针转速统一提高一倍，为 0.044 / 0.064 / 0.032 弧度/秒；对应约 143 / 98 / 196 秒一圈，仍由播放时间驱动。
- iOS、macOS、Android 和 Windows 均已重新构建。核对 macOS 与 IPA 内 Metal 源码一致；两个 Android APK 内 SPIR-V 与当前 GLSL 重新编译结果逐字节一致；Windows 应用内 HLSL 与当前源码一致，安装器包含当前应用。
- macOS 实际 GPU 静态预览已检查三环交织；共享音频 DSP 与两个效果的 Metal 音频响应测试通过。iPhone 已覆盖安装 build 6 并启动；Android 和 Windows 本轮未做真机动态视觉验收。
