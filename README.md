# 光影动效 / LUMA

更新日期：2026-12-10。原生 GPU 光影视觉应用；macOS、Android、iOS 构建为 ARM64，Windows 另有 x86 版本。macOS 版本为 0.3.0，Android、Windows 和 iOS 版本为 0.2.0。

| 特效 | 独立源码 | 当前画面 |
| --- | --- | --- |
| 生命光环 | [`breathing-ring.shader`](design/effects/breathing-ring.shader) | 三条闭合的渐变波环交织，亮度一致、中心留黑、散光随音乐大幅收放；分别以各自固定的慢速顺时针旋转 |
| 赛博光环 | [`halo-3d.shader`](design/effects/halo-3d.shader) | 三条透视彩虹环以双叶波浪起伏并缓慢倾转，像失稳陀螺般环绕人物；后半圈受人物遮挡，音频光束更明亮 |
| 赛博 | [`halo-3d.shader`](design/effects/halo-3d.shader)（与赛博光环共用） | 赛博光环特效，默认显示赛博摇滚背景；音乐强度和鼓点实时改变图片的色调、对比度与柔化 |

主页面显示特效、背景图片和左下角三点设置图标；默认打开即播放动画。面板去掉“设置”标题与“音乐律动”文字，使用大号播放／停止按钮启用或关闭音频响应，光强和灵敏度旁显示两位小数。鼠标离开面板 2 秒后自动隐藏，返回或拖动控件时取消隐藏；触屏保留点击交互。四端提供灵敏度控制，画面上半部显示 256 段连续频谱。画面由 GPU 实时计算，背景使用 `design/imgs/赛博摇滚.png`。

应用图标采用近黑色底板和**单条连续彩虹光环**，带轻微波纹、细亮线芯和柔和光晕，中心留空。图标与页面内的三环特效分别维护。

## 文档导航

- [特效需求与实现记录](design/effects/特效需求.md)：通用视觉要求、三种效果、图标要求和待验收项。
- [信号采集说明](design/effects/信号采集说明.md)：平台能力、采集流程、分析指标、信号映射及调校参数。
- [架构说明](docs/ARCHITECTURE.md)：模块职责、着色器契约、线程和资源生命周期。
- [打包与交付记录](docs/RELEASE.md)：当前文件清单、签名状态、校验结果和重建方式。

## 平台与当前交付

| 平台 | 系统与渲染 | 当前产物 | 音频能力 |
| --- | --- | --- | --- |
| macOS | macOS 13+，AppKit + Metal | `.app` 和 ZIP，ad-hoc 签名 | 系统输出采集需要 macOS 14.2+，默认关闭 |
| Android | Android 8.0+ / API 26，Vulkan 1.0.3+ | Debug APK、开发密钥签名的 Release APK | Android 10+ 可通过屏幕共享授权分析系统播放音频 |
| Windows | Windows ARM64 或 32 位 x86，支持 D3D12 的 GPU | 两种架构的应用 EXE 和按当前用户安装的 EXE | WASAPI loopback 分析默认输出设备的系统播放音频，默认关闭 |
| iOS | iOS 16+，UIKit + Metal | Personal Team 开发签名 IPA（build 23） | iOS 27+ 通过系统屏幕共享授权分析播放音频；旧系统播放基础动画 |

Android 使用 compileSdk / targetSdk 36。显示名为“光影动效”，工程名为 `LightMotion`。

本次三端合包为 `dist/光影动效-Android-Windows-iOS-ARM64-2026-12-03.zip`，展开目录为 `dist/交付-2026-12-03/`。上述合包是较早的交付快照，iOS 部分为待签名归档。当前另行导出 `dist/ios/光影动效-iOS-arm64-development.ipa`，使用原 Personal Team 签名，包含测试 iPhone 11；此 IPA 未回填到旧合包。

本轮保留生命光环的彩虹配色、固定慢速顺时针旋转、波浪幅度与内圈少量散光，散光内外半径缩小 50%，线芯和贴线光晕变细，采用分频响度均衡和柔和灵敏度增益；持续响声保留适度底光，重音仍能带动收放。三环散光总亮度单独限制，避免高灵敏度时淹没线芯。本轮构建与安装状态见[交付记录](docs/RELEASE.md)；真实音乐观感与真机性能仍需设备确认。

## 使用

桌面窗口沿用系统快捷键。macOS 在“窗口”菜单提供系统填满、全屏、最小化、关闭与缩放；Windows 保留系统最大化／最小化、关闭和窗口菜单行为。播放／停止按钮只控制音乐响应和音频采集，动画持续播放。Windows 点击按钮后采集默认输出设备的播放音频；切换输出设备后自动重连。

点击左下角设置图标，切换“生命光环”、“赛博光环”或“赛博”，调整光强；也可用键盘上、下方向键（Android 为 D-pad 上下键）按顺序循环切换。macOS 效果菜单展开时、Windows 焦点位于设置面板控件内时，方向键仍由控件处理。所有效果默认显示 `赛博摇滚.png`；赛博根据音乐强度和鼓点连续调整同一张图片的画风。可在面板手动切换背景；切换效果时保留当前选择，切到赛博时自动开启背景。生命光环、赛博光环和赛博启用音乐律动时，斜向光束随音频收放、重拍提亮；关闭背景只隐藏图片，黑底仍显示音乐光束。光强范围为 0.3–1.8；macOS 默认 1.8，其他平台默认 1.0。

设置面板背景目标为 50% 不透明度。Apple 与 Android 使用约 0.5 的背景 alpha；Windows 当前以 `128/255` 设置整个面板的 alpha，控件也会一起变透明，和仅背景透明的目标仍有差异。

在 macOS 14.2+ 在设置面板点击“音乐律动”图标，按系统提示允许系统音频访问，然后播放音乐。权限被拒绝时，在“系统设置 → 隐私与安全性 → 屏幕与系统音频录制”检查授权后重新启用。面板频谱显示分析器原值，灵敏度范围 0.5–2.5，默认 1.5。

Android 10+ 在设置面板点击“音乐律动”波形图标，先允许录音，再确认系统屏幕共享。Android 会显示前台服务通知；再次关闭开关即可结束共享和采集。系统只提供允许捕获的应用回放音频，因此部分应用或受保护内容可能没有动态响应。

生命光环的旋转、基础直径和波形不随音乐改变。低、中、高频分别让对应环线周围的散光从零到大范围扩散；先均衡持续响度与短时起伏，再快速展开、加速收回；内侧散光范围受限，关闭背景后频谱以外的黑色区域保持干净，线芯保持清晰稳定。画面上半部的 256 段频谱沿垂直轴排列，使用与三色线圈相同的彩虹调色，邻近频段以直线连接成尖峰波形，随音频快速收放；中低频适当衰减并保留动态余量，避免持续顶满。设置面板不再显示频谱柱图；关闭音乐律动时隐藏画面频谱。

系统播放音频采集不改变默认输出设备，不静音播放器，不使用麦克风，不保存或上传 PCM。切换输出设备时会重建采集。macOS 13–14.1、Android 8–9 和 iOS 16–26 目前只播放基础动画。

## 构建

从仓库根目录运行以下命令。使用本机 Xcode、Android SDK、JDK 17、NDK r26d 和 Zig 0.15.2；本工作区的 NDK 与 Zig 路径记录在 `build/toolchains/toolchain-paths.env`，SDK / NDK 的机器配置位于 `android/local.properties`，不纳入版本库和源码归档；新环境需自行创建（`sdk.dir=…`，可选 `ndk.dir=…`）。

先生成背景资源并确认共享资源同步：

```bash
python3 scripts/generate-shaders.py
python3 scripts/generate-shaders.py --check
```

### macOS

```bash
bash apple/scripts/build-macos.sh
```

产物为 `dist/macos/光影动效.app` 和 `dist/macos/光影动效-macOS-arm64.zip`。跨机器传输使用 ZIP，解压后再打开。当前使用本地 ad-hoc 签名，没有 Developer ID 公证；默认不生成 PKG 或 DMG。

### Android

```bash
source build/toolchains/toolchain-paths.env
bash android/scripts/build.sh
# 连接开启 USB 调试的 ARM64 设备后：
"$HOME/Library/Android/sdk/platform-tools/adb" install -r 'dist/android/光影动效-android-arm64-dev-release.apk'
```

脚本在英文临时目录构建，输出 Debug 与开发测试 Release APK 到 `dist/android/`。两者使用开发密钥；Release 不是商店发布签名。已有 Gradle 缓存可通过 `GRADLE_OPTS=-Dorg.gradle.offline=true` 限制为离线构建。

### Windows ARM64 / x86

macOS 使用现有工具链交叉编译应用与安装程序：

```bash
source build/toolchains/toolchain-paths.env
python3 windows/scripts/build-cross.py
```

分别运行 `dist/windows/光影动效-Windows-arm64-安装包.exe` 或 `dist/windows/光影动效-Windows-x86-安装包.exe` 安装，也可以直接运行同架构的应用 EXE。安装程序写入当前用户的 `LocalAppData/Programs/Luma`，创建开始菜单快捷方式并登记卸载入口；两种架构共用安装位置，后安装的版本会覆盖前一个。

Windows 原生构建目前只生成应用：

```powershell
cmake -S windows -B build/windows -A ARM64
cmake --build build/windows --config Release
# 32 位 x86：使用单独的构建目录
cmake -S windows -B build/windows-x86 -A Win32
cmake --build build/windows-x86 --config Release
```

### iOS 真机

只验证 ARM64 真机代码编译：

```bash
bash apple/scripts/build-ios.sh
```

生成待签名归档并压缩：

```bash
xcodebuild -project apple/Luma.xcodeproj -scheme Luma-iOS \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath apple/build/XcodeDerivedData \
  -archivePath apple/build/Luma-iOS-unsigned.xcarchive \
  CODE_SIGNING_ALLOWED=NO archive
mkdir -p dist/ios
ditto -c -k --keepParent apple/build/Luma-iOS-unsigned.xcarchive \
  'dist/ios/光影动效-iOS-arm64-待签名归档.zip'
```

取得开发签名后，在 Xcode 选择 `Luma-iOS` scheme、自己的 Team 和已信任且启用开发者模式的测试设备。自动签名需能获取包含该设备的描述文件；随后可 Run 或执行：

```bash
TEAM_ID='你的 Team ID' bash apple/scripts/export-ios-device.sh
```

成功时输出 `dist/ios/光影动效-iOS-arm64-development.ipa`。当前已用原 Personal Team 完成签名，修复 Scene 生命周期导致的启动退出。安装后在左下角设置中点击播放图标，允许系统屏幕共享，播放音乐后返回应用；灵敏度为 0.5–2.5，设置面板不显示频谱柱图。未保存或上传音视频，不采麦克风。受保护内容可能不给出有效音频。待签名归档不能作为可安装 IPA 使用。

### 批量构建与交付

一键构建所有端：

```bash
bash scripts/build-all.sh                      # 着色器 + 测试 + macOS / iOS / Android / Windows
TEAM_ID='你的 Team ID' bash scripts/build-all.sh  # 同时导出签名 iOS IPA
bash scripts/build-all.sh --only android,windows --skip-tests
```

脚本先生成并校验共享着色器（失败即停止），再运行测试并依次构建各端；单个平台失败不影响其他平台，最后汇总结果并列出本次生成的产物，任一步失败时退出码非零。每步日志写入 `build/logs/`。未设置 `TEAM_ID` 时 iOS 只做真机编译检查。它不会生成待签名归档或多端合包。

现有交付脚本用于 macOS 单端或 macOS / Android / Windows 三端的校验和源码导出：

```bash
python3 scripts/package-deliverables.py --platform macos --output-dir '/指定的交付目录'
# --platform all 包含 macOS、Android、Windows；目前不包含 iOS 归档。
```

输出目录必须在源码树之外。脚本同时导出使用说明、架构说明、特效需求、信号说明、交付记录、源码 ZIP 和 SHA-256 清单。当前三端安装产物合包及其校验清单的位置见[交付记录](docs/RELEASE.md)。

## 图标资源

```bash
mkdir -p /private/tmp/luma-icon
swift scripts/generate-app-icon.swift \
  /private/tmp/luma-icon/app-icon-final.png \
  /private/tmp/luma-icon/app-icon-foreground.png \
  /private/tmp/luma-icon/app-icon-ios.png
```

脚本输出圆角完整图标、Android 透明前景和 iOS 专用的不透明方形图标。iOS 圆角由系统裁切；将 `app-icon-ios.png` 放入 iOS 资源目录，其他平台使用对应的圆角完整图标或透明前景。重新绘制后，需要复制并缩放到以下目录，再打包和重建应用；仅修改绘制脚本不会更新现有资源。

| 平台 | 资源 | 尺寸与配置 |
| --- | --- | --- |
| iOS | `apple/Resources/Assets.xcassets/AppIcon.appiconset/` | 1024 px，Xcode 编译为图标目录 |
| macOS | `apple/Resources/AppIcon.iconset/` → `AppIcon.icns` | 16、32、128、256、512 px，含 @2x |
| Android | `android/app/src/main/res/` | 48 / 72 / 96 / 144 / 192 px 启动图；1024 px 透明前景；自适应背景 `#090D12` |
| Windows | `windows/resources/` | ICO / RES 含 16、32、64、128、256 px；原生构建读取 `app.rc` |

```bash
python3 scripts/package-macos-icon.py apple/Resources/AppIcon.iconset apple/Resources/AppIcon.icns
python3 scripts/package-windows-icon.py
```

Windows 交叉构建会自动重打包图标并嵌入应用 EXE 与安装程序；窗口通过资源 ID 101 加载图标。图标视觉要求见[特效需求](design/effects/特效需求.md#应用图标)。

## 新增效果与验证

先在[特效需求](design/effects/特效需求.md)和[信号说明](design/effects/信号采集说明.md)记录要求，再创建独立 `.shader` 并在 `design/effects/catalog.json` 注册稳定 ID、名称和 shader 名。运行 `python3 scripts/generate-shaders.py` 生成各平台资源，使用 `--check` 检查同步。不要手改生成文件。

新增效果不需要修改平台渲染器；各端共用信号快照语义，并由各自平台实现采集。macOS、Android、Windows 与 iOS 27+ 已接入采集入口；iOS 由系统屏幕共享选择器授权，使用公共 FFT 分析器，Windows 使用 WASAPI loopback。真机需验证加载、切换、自动播放、光强、缩放、前后台，以及音频强弱变化。

```bash
bash scripts/test-audio.sh
```

此脚本验证频段、频谱、鼓点、静音衰减、非法 PCM、反相立体声、64 字节 Metal 参数布局，及背景开关、图片等比铺满与合成像素检查，以及 30 / 60 / 120 帧下散光快速展开和加速收回；并验证最高灵敏度下仍有强弱变化、持续音保留适度底光；随后尝试实际 GPU 编译、音频输入差异绘制、最大光强下的散光亮度上限、三档外侧散光、内圈少量覆盖与中央留黑检查。GPU 不可访问时返回 77，不能记作 GPU 通过。它不覆盖三环旋转方向、完整性、散光回落观感或最终真机性能验收。
