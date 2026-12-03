# 光影动效 / LUMA

macOS 0.3.0 / 其他平台 0.2.0 原生 GPU 光影实验应用，仅面向 ARM64。提供两种可切换的实时特效：

| 特效 | 独立源码 | 画面 |
| --- | --- | --- |
| 生命光环 | `design/effects/breathing-ring.shader` | 三条完整闭合的渐变彩色波环，等亮度、中心纯黑、线芯清晰 |
| 极光流带 | `design/effects/aurora.shader` | 六层流动极光、细亮曲线、渐变光幕 |

主页面以纯黑背景显示特效和左下角设置图标；特效选择、暂停、光强及平台支持的音乐律动选项位于半透明设置面板中。所有画面由 GPU 实时计算，无 WebView 或视频贴图。

## 平台与产物

| 目录 | 平台 | 界面 / 渲染 | 产物 |
| --- | --- | --- | --- |
| `apple` | macOS 13+ / iOS 16+ | Swift，AppKit / UIKit，Metal + MetalKit | macOS `.app` 和 ZIP；iOS 真机开发包待描述文件 |
| `android` | Android 8.0+（API 26），Vulkan 1.0.3+ | Kotlin，NDK C++ + Vulkan | ARM64 Debug / 开发测试 Release APK |
| `windows` | Windows on ARM，支持 D3D12 的 GPU | C++ Win32 + Direct3D 12 | ARM64 EXE 和按用户安装程序 |
| `design` | 共享视觉定义 | 独立特效源码、公共函数、目录清单 | 生成各平台着色器与原生目录 |

Android 使用 compileSdk / targetSdk 36，最低 API 26。显示名称和安装包名称为“光影动效”，工程目录为 `LightMotion`。

macOS 0.3.0 增加系统音频驱动；原生构建、音频分析测试和离线视觉参考检查通过。当前桌面连接无法访问窗口，执行环境无法访问 Metal GPU，因此新版本的实际音频权限弹窗、真实系统音频采集和 GPU 动态画面仍待本机验证。此前 0.2.0 的四种基础效果已做本机 GPU 验证；不能用旧验证代替 0.3.0 验证。

Android / Windows 仍交付 0.2.0，尚未接入系统音频采集；本次共享着色器为这两个后端传入零音频参数，保留基础效果，已检查 GLSL 编译兼容性。iOS 真机代码编译通过，尚缺包含测试手机的开发描述文件。

各平台尚未测量真机帧时间，目标刷新率不代表实测性能。`design/reference-frame.png` 展示旧版呼吸光环的渐变轮廓和辉光风格；中心柱状图属于旧画面，不是当前效果的一部分。

## macOS 音乐律动

打开设置面板，启用“音乐律动”，按 macOS 提示允许系统音频访问，再播放本机音乐或其他系统声音。权限被拒绝时可在“系统设置 → 隐私与安全性 → 屏幕与系统音频录制”检查应用授权，随后重新启用。设置面板显示实时 32 段频谱，灵敏度可调。没有声音时特效自然回到基础动画；暂停冻结画面，音频监测仍可继续。

- 生命光环：低、中、高频分别调节三条闭合环的波幅，三环亮度一致；静音时保持轻微波动和缓慢旋转。
- 极光流带：低音放大流带起伏，中高频驱动亮线与行进光点。

该实现使用 Core Audio 私有全局 Tap，需要 macOS 14.2+；macOS 13 仍可运行基础动画。应用不改动默认输出设备，不静音播放器，不采集麦克风，不保存音轨，不上传音频。切换扬声器、耳机或输出设备时会重建 Tap 并重新读取采样率。受系统或播放器限制的音频源可能无法采集；实时频谱可用于判断实际是否收到声音。

## 架构与新增特效

具体职责、线程和资源生命周期见 `docs/ARCHITECTURE.md`。每种效果单独存放在 `design/effects/`；公共着色器函数在 `design/shaders/common.shader`，原生窗口、播放调度、GPU 管线缓存分别管理。

新增全屏程序化特效：

1. 新建 `design/effects/<id>.shader`，实现共享着色器函数契约；Apple 可使用音频、律动和 32 段频谱输入，Android 与 Windows 当前传入静音值。
2. 在 `design/effects/catalog.json` 注册稳定 ID、中文名、描述与唯一着色器名。
3. 运行 `python3 scripts/generate-shaders.py`，生成 Metal / GLSL / HLSL 及各端目录。
4. 构建各平台，检查新效果画面、切换、暂停及窗口尺寸变化。

运行 `python3 scripts/generate-shaders.py --check` 可检查生成文件是否与源码同步。不要手改生成文件。当前选择器适用于少量效果；数量增多时 Apple 选择器应改为菜单或分类列表，渲染后端无需因此修改。

## 构建与使用

复用本机现有 Xcode、Android Studio、Android SDK、JDK 17 和 Gradle 缓存。NDK r26d 与 Windows 交叉编译工具 Zig 0.15.2 已缓存于 `build/toolchains`，不放入源码归档；脚本不自动下载安装 SDK。

### macOS

```bash
./apple/scripts/build-macos.sh
```

打开 `dist/macos/光影动效.app`。传给另一台 Mac 时请传 ZIP，解压后再打开，避免 U 盘或共享目录破坏应用结构与执行权限。默认不生成 DMG 或 PKG。包使用本地 ad-hoc 签名，没有 Developer ID 公证。也可打开 `apple/Luma.xcodeproj` 的 `Luma-macOS` scheme。

### Android

Android Studio 打开 `android`，配置 `local.properties` 指向现有 SDK / NDK，或设置 `ANDROID_HOME` / `ANDROID_NDK_HOME`。

```bash
source build/toolchains/toolchain-paths.env
./android/scripts/build.sh
# 连接开启 USB 调试的 ARM64 真机后：
"$HOME/Library/Android/sdk/platform-tools/adb" install -r './dist/android/光影动效-android-arm64-dev-release.apk'
```

使用 JDK 17；可设置 `GRADLE_OPTS=-Dorg.gradle.offline=true` 仅使用现有依赖。脚本在英文临时目录构建并复制回 `dist/android`。开发测试 Release APK 使用现有调试密钥，非商店发布签名。

### Windows ARM64

macOS 使用已有工具链交叉编译：

```bash
source build/toolchains/toolchain-paths.env
python3 windows/scripts/build-cross.py
```

Windows 本机构建：

```powershell
cmake -S windows -B build/windows -A ARM64
cmake --build build/windows --config Release
```

运行 `dist/windows/光影动效-Windows-arm64-安装包.exe`，或直接运行同目录应用 EXE。安装程序写入当前用户目录、创建开始菜单快捷方式并提供卸载入口。

### iOS 真机

打开 `apple/Luma.xcodeproj` 的 `Luma-iOS` scheme，连接并信任 iPhone，启用设备开发者模式，在 Signing & Capabilities 选择自己的 Team。取得包含该设备的描述文件后可直接 Run，或导出：

```bash
TEAM_ID='你的 Team ID' ./apple/scripts/export-ios-device.sh
```

成功后生成 `dist/ios/光影动效-iOS-arm64-development.ipa`。普通本地自测真机安装也需要开发签名及设备描述文件。只验证代码编译可执行 `./apple/scripts/build-ios.sh`，它不生成安装包。

当前未配置 Apple 开发签名，已生成 `dist/ios/光影动效-iOS-arm64-待签名归档.zip`，包含真机 ARM64 的 `.xcarchive` 和调试符号，可在配置签名后通过 Xcode Organizer 导出。此归档不能直接安装到 iPhone。

## 交付归档

各平台构建完成后：

```bash
python3 scripts/package-deliverables.py --platform macos --output-dir '/指定的交付目录'
```

脚本检查架构、当前效果资源与签名，复制安装成品、完整源码、架构说明并生成 SHA-256 清单。源码 ZIP 排除构建缓存、密钥、机器路径配置和已编译的二进制。旧的 PKG 不属于当前交付。macOS 音频更新使用 `--platform macos` 导出，其他平台继续保留其独立版本。

## 音频测试

```bash
./scripts/test-audio.sh
```

涵盖三种采样率的频段分离、32 段频谱、鼓点检测、持续音不重复触发、静音衰减、非法 PCM、反相立体声和 Metal 参数布局；随后尝试目录中所有着色器的真实 GPU 编译与音频参数差异绘制。没有 GPU 访问时后半段明确返回 77（不可用），不计作 GPU 通过。
# 应用图标

应用图标采用近黑色圆角底板，单条连续彩虹渐变光环，轮廓轻微起伏，细亮线芯配柔和光晕，中心留空，呼应生命光环特效。Apple 图标资源位于 `apple/Resources/Assets.xcassets/AppIcon.appiconset`，Android 启动器图标位于 `android/app/src/main/res`；图标可由 `scripts/generate-app-icon.swift` 重新绘制，macOS ICNS 由 `scripts/package-macos-icon.py` 打包。Windows 使用 `scripts/package-windows-icon.py` 将同一组 PNG 尺寸打包成 ICO 与 RES；应用窗口、EXE 和安装程序均嵌入该图标，Windows 原生 CMake 构建使用 `windows/resources/app.rc`。
