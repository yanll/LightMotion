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
| iOS | 0.2.0 / build 4 | `dist/ios/光影动效-iOS-arm64-待签名归档.zip` | 真机 `.xcarchive` 与调试符号；无开发签名和设备描述文件，不能直接安装 |

Android、Windows、iOS 当前合包为 `dist/光影动效-Android-Windows-iOS-ARM64-2026-12-03.zip`，对应展开目录为 `dist/交付-2026-12-03/`。合包不含 macOS 应用；iOS 部分是待签名归档，不能称为已导出的可安装 IPA。

## 图标与效果

- 当前应用图标是一个完整闭合的彩虹渐变光环，中心留黑，轮廓轻微波动，有细亮线芯和柔和光晕。Apple、Android 和 Windows 使用同一套源图，不再使用音频柱或三环交织图标。
- 页面内的生命光环仍是三条独立闭合环；固定慢速顺时针旋转，旋转速度不随音频变化。macOS 的低、中、高频分别驱动对应环的波幅、扩张量和波形变化。
- 极光流带保留六层光带。目前仍有深色底光，与纯黑背景目标存在差异。
- macOS 设置面板提供系统音频开关、灵敏度和 32 段频谱；Android 设置面板提供系统播放音频动态开关，并使用 MediaProjection 权限采集。Windows / iOS 尚未实现音频采集。

## 本轮已完成校验

| 范围 | 结果与边界 |
| --- | --- |
| 共享资源 | `generate-shaders.py --check` 通过；两个效果的生成文件与共享源码一致 |
| macOS | 原生构建成功；应用已重新签名，新 ICNS 与源资源一致 |
| Android | 本轮 Debug / Release 均重新构建成功；包含 MediaProjection 音频采集开关和 48 字节 Vulkan 音频参数，APK 使用开发签名 |
| Android 图标 | 两个 APK 解码后的透明前景像素与新源图一致；Release 的资源文件名会被优化，不按原始文件名核对 |
| Windows | 交叉构建应用与安装程序成功；PE 架构为 ARM64，无额外 libstdc++ / libc++ / libgcc DLL 依赖；两个 EXE 内 16–256 px 的五档图标均与源 PNG 一致 |
| iOS | ARM64 真机代码构建和未签名归档成功；归档包含编译后的图标目录、当前两个 Metal 效果和调试符号；ZIP 完整性检查通过 |
| 文档交付 | 源码内文档与合包内文档同步，交付清单和 SHA-256 文件随文档更新重算 |

已有音频 DSP 测试覆盖 44.1 / 48 / 96 kHz 频段、32 段频谱、鼓点、持续音、静音、非法 PCM、反相立体声和 Metal 参数布局。执行环境中的 Metal GPU 测试曾因设备不可访问而返回 77，未记为通过。本轮重新执行 Android Debug / Release 构建；尚未在 Android 真机上验证授权界面、系统回放捕获及实际视觉响应。

## 尚未完成的验收

- macOS 真实系统输出采集、首次权限流程、设备切换时的实际表现，以及当前效果的 GPU 动态画面。
- Android / Windows / iOS 真机上的安装或运行、交互、缩放与前后台切换。
- 生命光环的顺时针方向、强信号时整圈完整性、三环等亮度和缓慢回落观感的最终视觉验收。
- 各平台实测 GPU 帧时间、持续运行温度和功耗。刷新率配置不等于实测性能。
- iOS Apple 开发签名与包含测试设备的描述文件；就绪后才能导出可安装 IPA。

## 重建与导出

各平台命令见 [README](../README.md#构建)。`scripts/build-all.sh` 不生成本次三端合包；没有 `TEAM_ID` 时也不构建 iOS 归档。

`scripts/package-deliverables.py` 当前仅支持两种导出模式：

| 模式 | 包含内容 |
| --- | --- |
| `--platform macos` | macOS 应用与 ZIP、源码 ZIP、项目文档和校验清单 |
| `--platform all` | 上述内容加 Android 两种 APK、Windows 应用与安装程序；不包含 iOS 归档 |

该脚本要求输出目录位于源码树之外，且会验证所选安装产物。它不会执行原生构建或补齐签名。本次 Android / Windows / iOS 合包是按已构建产物单独汇集的交付，不能用该脚本的 `all` 模式直接替代。

合包目录包含五份项目文档、面向安装者的 `使用说明.md`、`交付清单.json` 和 `SHA256SUMS.txt`。安装者优先使用 Android 的 dev-release APK、Windows 安装程序；iOS 归档留给配置签名后的开发者。

文档发生变更时，同步更新合包目录中的文档副本与使用说明，重算 JSON 清单中的文档哈希及 `SHA256SUMS.txt`，再重建合包 ZIP。文档更新无需改动安装产物。
