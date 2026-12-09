# LightMotion 架构

更新日期：2026-12-10。版本、产物与验证范围以[交付记录](RELEASE.md)为准；视觉目标与实现差异见[特效需求](../design/effects/特效需求.md)，音频参数见[信号说明](../design/effects/信号采集说明.md)。

## 目标与边界

原生 UI、播放调度、GPU 资源和视觉公式分层。macOS 与 iOS 共用 Metal 渲染核心，分别使用 AppKit / UIKit；Android 使用 Kotlin + Vulkan；Windows 使用 Win32 + D3D12。macOS、iOS 和 Android 为 ARM64 构建，Windows 提供 ARM64 与 32 位 x86 构建。

已注册的生命光环、赛博光环和赛博都是全屏程序化片元着色器；赛博复用赛博光环的视觉源码，只额外随音频改变背景画风。赛博光环通过着色器中的逆透视映射、双叶高度波和随时间变化的倾角绘制三条环线，不创建场景图或多通道后处理。平台资源创建不进入视觉公式。

## 文件职责

| 位置 | 职责 |
| --- | --- |
| `design/effects/catalog.json` | 稳定 ID、中文名、描述与 shader 名 |
| `design/effects/<id>.shader` | 每种效果的唯一视觉源码 |
| `design/shaders/common.shader` | 调色、散列、输出映射等公共函数 |
| `scripts/generate-shaders.py` | 平台着色器、原生效果目录及像素 Y 轴约定 |
| `design/shaders/beams.shader` | 背景坐标对齐的音频光束，独立限亮并与主体交叉叠加 |
| `apple/Shared/EffectRenderer.swift` | Metal 帧提交、播放时间、光强、分频响度均衡、音频包络和参数绑定 |
| `apple/Shared/Effects/EffectPipelineStore.swift` | 管线编译队列与缓存 |
| `apple/Shared/Audio/AudioFeatures.swift` | 共享特征快照与 Apple 采集后端接口 |
| `apple/macOS/UI/EffectsWindowController.swift` | 设置面板、效果切换（含方向键）、光强、音频开关与灵敏度 |
| `apple/Shared/Audio/PCMBuffer.swift` / `SpectrumAnalyzer.swift` | Apple 共用 PCM 缓冲、声道选择与 FFT 分析 |
| `apple/macOS/Audio/` | 采集会话和 Core Audio Tap |
| `apple/iOS/App.swift` | AppDelegate 配置 SceneDelegate，窗口由 UIWindowScene 创建 |
| `apple/iOS/Audio/IOSSystemAudioCapture.swift` | iOS 27+ 系统共享选择器、音频流与特征发布 |
| `apple/iOS/UI/EffectsViewController.swift` | UIKit 设置面板、效果选择、播放、光强、系统音频开关、灵敏度与三频指示 |
| `apple/Resources/Effects/*.metal` | 生成的 Metal 源码资源，运行时编译 |
| `android/app/src/main/java/.../rendering/` | Choreographer 调度、状态、渲染线程和 JNI 调用；`RingLightDynamics.kt` 与 Apple 使用相同的分频均衡公式 |
| `android/app/src/main/java/.../audio/AudioSignalSource.kt` | Android 特征快照及平台采集接口 |
| `android/app/src/main/java/.../audio/AndroidPlaybackAudioCapture.kt` | MediaProjection 回放采集、FFT 与信号分析 |
| `android/app/src/main/java/.../audio/AudioProjectionService.kt` | 投影授权后的前台服务保活与生命周期 |
| `android/app/src/main/cpp/renderer.cpp` | JNI 转发 |
| `android/app/src/main/cpp/VulkanRenderer.h` | Vulkan 设备、交换链、管线与同步 |
| `android/app/src/main/shaders/` | 生成的 GLSL，构建时编译为 SPIR-V |
| `windows/src/main.cpp` | Win32 窗口、设置面板、输入与播放状态 |
| `windows/src/rendering/D3D12Renderer.cpp` | D3D12 设备、交换链、管线与同步 |
| `windows/src/effects.generated.h` | 生成的目录与内嵌 HLSL |
| `windows/src/installer.cpp` | 当前用户安装、快捷方式与卸载登记 |
| `scripts/generate-app-icon.swift` | 当前单条彩虹光环完整图和透明前景 |
| `scripts/package-macos-icon.py` | PNG iconset 打包为 ICNS |
| `scripts/package-windows-icon.py` | PNG 打包为 ICO 和 RES |
| `scripts/package-deliverables.py` | 安装产物校验、文档副本、源码 ZIP 与交付清单 |

目录由 `catalog.json` 统一生成，UI 按目录选择效果，渲染器按资源名或索引加载管线。ID 必须稳定，不能用中文名作为标识；跨版本持久化应保存 ID。新增着色器无需在各平台渲染器增加加载分支。三个效果共用同一音频响应与 256 段中央频谱。目录的 `source` 让效果复用另一效果的视觉源码（赛博复用 `halo-3d.shader`）；`orbitsFigure`、`brightBeams`、`restylesBackground` 分别由生成器转为环绕人物的投影与遮挡、更亮的音频光束和随音频改变的背景画风。原生代码只读取生成的 `restylesBackground`（选中时开启背景），不按 ID 判断。

生成文件可独立审阅，修改应回到 `design/`。生成器只处理约定中的语言差异，并不是任意着色器语言的完整编译器。

## 着色器与坐标契约

```c
float3 renderEffect(float2 pixel, float2 size, float time,
                    float intensity, float4 audio, float4 motion)
```

`pixel` / `size` 使用实际渲染目标像素，`time` 为播放秒数，`intensity` 为全局光强。返回不透明 RGB，当前使用 8 位 UNORM 目标，不是 HDR 输出。效果按短边规范化坐标，并按实际像素计算抗锯齿宽度。

| 后端 | CPU 基础参数 | 音频输入 |
| --- | --- | --- |
| Apple Metal | 64 字节：基础 16 字节，audio / motion / background 各 16 字节 | 288 个 Float（32 段面板 + 256 段中心）另绑 fragment buffer(1)，背景另绑 buffer(2)；macOS Core Audio Tap 与 iOS 27+ ScreenCaptureKit 采集 |
| Android Vulkan | 64 字节 push constants：基础 / audio / motion / background | Activity 从平台采集接口接收分析结果，经 JNI 逐帧传给 shader |
| Windows D3D12 | 64 字节根常量：基础 / audio / motion / background | WASAPI loopback 特征快照和 288 个 Float 的独立频谱缓冲 |

生成器为 Metal / HLSL 定义 `FX_PIXEL_Y_DOWN=1`，GLSL 为 0。生命光环据此统一角度方向，使用 `ringAngle = a + time × rotationSpeed`。三环角速度为 0.044、0.064、0.032 弧度/秒，以播放时间独立驱动；音频不修改这三个值。

生命光环的三环基础半径统一为短边的 0.244，不按环序号错开半径；不同相位的 3、7、11 阶整数谐波形成交织，波浪幅度在上一版基础上加倍（最大径向偏移不超过短边的 0.0206），圆周接缝在公式上连续。音频不参与生命光环的几何或转速计算；低、中、高频的即时 `rawLevels` 分别调制对应环线周围散射光的宽度与亮度，鼓点的三次方叠加短促亮度跳动，线芯亮度保持一致；同一缓慢呼吸因子作用于全部三环。生命光环绕过 190 ms 的分析器显示平滑，渲染端以 8–16 ms 上升时间常数跟随；下降从 3 强度单位/秒开始，以 45 强度单位/秒² 加速，精确停在目标，目标立即归零时 200 ms 内收光。外侧散光宽度由 0.001 扩至 0.025，内侧仅扩至 0.009，原始散光系数由零扩至 1.5，三环累加后按最大 RGB 分量软限制到线性光 0.65 以下，保留色相比和线芯对比；散光单独使用 `smoothstep(0.190, 0.220, r)` 渐隐，轻微覆盖内圈边缘，短边 0.190 半径以内保持黑色。线芯与贴线光晕仍使用原 `smoothstep(0.190, 0.207, r)`；静音不叠加音频散光。

每个生成着色器单独编译，公共函数以 `fx` 为前缀，效果间不共享可变全局状态。

共享背景源为 `design/imgs/赛博摇滚.png`，普通模式与赛博效果使用同一张图片。赛博着色器按音频强度和节拍实时改变柔化、色调、饱和度与对比度，不切换图片。`scripts/background_asset.py` 由共享生成器调用，将 8 位 RGB/RGBA PNG 转换为小端宽高头与 RGBA 像素缓冲。Metal 绑定 buffer(2)，Vulkan 使用只读 storage buffer 描述符，D3D12 使用根 SRV；三端均绑定 288 个 Float 的频谱。`design/shaders/background.shader` 统一居中等比铺满、双线性采样、赛博画风变化和屏幕混合公式。关闭背景时跳过 PNG 合成，后续仍绘制音频光束。Windows 资源 102 内嵌背景，Apple 以 Background 目录打包，Android 以 assets 打包。

## 界面与播放

主页面只覆盖效果、可选背景和左下角三点设置按钮；“显示背景”默认勾选。面板不显示标题与音乐律动文字，顺序为效果、带实时两位小数的光强和灵敏度、大号播放／停止音频按钮、显示背景，不显示频谱柱图。采集状态保留在辅助功能描述或 tooltip。鼠标离开后 2 秒隐藏，返回、菜单跟踪和滑杆拖动期间取消或推迟；触屏保留点击交互。macOS、iOS、Android 使用约 0.5 的面板背景 alpha；Windows 对整个子面板应用 `128/255` 的 alpha，控件也会变透明。窗口标题栏等系统装饰仍由平台管理；macOS 注册原生窗口菜单，Windows 保留默认窗口管理及系统菜单快捷键。

启动默认播放，移除用户暂停状态、按钮及快捷键。切换效果复用设备和命令队列，重置该效果播放时间并保留光强与背景开关，切入赛博时开启背景。上、下方向键按目录顺序循环切换效果：macOS 使用窗口内本地按键监视，效果菜单展开时不拦截；iOS 通过 `UIKeyCommand` 响应硬件键盘；Android 处理 D-pad 上下键；Windows 在消息循环中拦截，焦点位于设置面板控件内时留给控件。移动端进入后台时停止持续提交；macOS 遮挡时暂停，失去键盘焦点仍继续；Windows 失焦时继续绘制，最小化时暂停。macOS 默认光强 1.8，其他平台默认 1.0，用户范围均为 0.3–1.8。

## 线程与资源生命周期

Apple 的 UI 和 MTKView 默认绘制回调在主线程。首个效果同步编译，后续首次选择由独立串行队列编译并缓存，结果回到主线程；选择序号防止旧请求覆盖较新的选择。缓存保留管线，最多三个提交在途。后台或遮挡时停止持续提交；macOS 失去键盘焦点本身不停止画面。缩放或旋转过程中，MTKView 按等比填充显示上一帧 drawable，不拉伸。

Android 主线程管理 Choreographer、时间、音频快照和控制状态；单个 HandlerThread 独占 JNI 句柄与 Vulkan 操作。AudioRecord 与 FFT 在独立工作线程运行，UI 分发只保留最新特征。用户先授予录音和系统屏幕共享权限，再启动 `mediaProjection` 前台服务；撤销授权、关闭开关或退出时停止采集、清零信号并释放投影。帧请求合并，状态变化可补绘一帧。Surface 销毁时排空已入队工作并释放原生窗口资源；退出时先释放资源，再停止线程。方向和窗口尺寸变化由系统更新 Activity 和 Surface 尺寸（Manifest 声明 `resizeableActivity`，并自行处理 `smallestScreenSize` / `screenLayout` 变化），`surfaceChanged` 将新尺寸传给 Vulkan。交换链尺寸以 SurfaceHolder 报告的逻辑宽高为准，不等待滞后的 Vulkan `currentExtent` 与变换提示，避免宽高比不同的缓冲被拉伸；超过 `maxImageExtent` 时等比缩小。设备支持时固定使用 identity 变换，由合成器旋转，单纯的旋转提示及其 SUBOPTIMAL 不触发重建；不支持时使用当前变换，90°/270° 交换帧缓冲宽高，GLSL 将片元坐标逆变换到屏幕逻辑坐标。运行时每 15 帧复查逻辑尺寸和（非 identity 时的）变换，处理迟到的方向变化。所有效果、频谱、光束及背景共用逻辑宽高。背景按逻辑视口居中等比铺满，仅裁剪超出部分。交换链重建前等待 GPU 空闲，管线按需重建。Activity 状态恢复当前使用效果索引。

Windows 的窗口线程持有播放状态和渲染器，首次选择同步编译并缓存管线，失败时保留旧管线并恢复选择。D3D12 fence、双缓冲和帧延迟等待对象负责同步；缩放前等待 GPU。每次窗口尺寸变化后按新尺寸重建交换链并立即重绘；系统拖动缩放循环中用定时器持续绘制，避免旧帧被窗口管理器拉伸。窗口失焦时保持动画和音频响应，最小化时停止持续绘制。消息循环每轮处理完输入后最多等待 20 ms 帧延迟对象再绘制，输入排队不会跳过帧；交换链使用 `DXGI_SCALING_NONE`，缩放时不拉伸旧帧。首次 HLSL 编译可能短暂停顿，后续切换复用缓存。

不进行无限制管线预加载，避免效果数量增加后启动开销线性增加。更多效果可引入分类选择器；如增加每效果参数，应引入明确的参数模型，避免继续在窗口控制器堆叠 ID 判断。

## macOS 音频链路

`SystemAudioCapture` 在专用串行队列持有 Core Audio Tap、私有聚合设备、监听器、IOProc 与分析计时器；需要 macOS 14.2+。私有指该分析设备不公开给其他应用，不表示更改系统输出或静音播放器。

IO 回调只尝试非阻塞锁并写入有界 Float32 PCM 缓冲，无法取得锁时丢弃可视化样本。多声道选择能量较高的声道，避免反相立体声相加抵消。FFT 和主线程通知都在 IO 回调之外执行；PCM 不写文件、不上传。

`SpectrumAnalyzer` 复用 Hann 窗和 FFT 工作缓冲，计算 2048 点 FFT、整体与分频能量、32 段面板频谱、独立 256 段细频谱及瞬态包络。特征发布合并，主线程最多保留一个待处理通知。`AudioReactiveController` 通过会话 token 拒绝已停止会话的迟到回调。

输出设备或 Tap 格式改变时，先释放 IOProc、聚合设备和 Tap，再按新格式重建并复位分析状态。停止异步排队，进程退出时等待有序释放；不改变系统默认输出设备。

`audio = (整体, 低频, 中频, 高频)`；`motion = (鼓点, 0, 开关, 0)`。生命光环对每个即时 rawLevels 维护 350 ms 局部响度均值与 800 ms 衰减峰值，以 35% 持续强度和 65% 正向起伏混合；灵敏度使用有理增益曲线，不把不同强度硬截成同一满值。持续声音保留适度底光、起伏仍能展开。上升时间常数为 8–16 ms，下降采用初速度 3、加速度 45 的匀加速收光，不叠加分析器 190 ms 电平衰减。FFT 与采集调度仍会增加实际延迟。

关闭音频清零能量、鼓点和频谱。后台期间采集和前台服务可继续运行，返回时根据时间戳淘汰过期视觉信号。生命光环中心波形读取独立 256 段实时频谱：35–14,000 Hz 对数细分频段，在各段边界内累计 FFT 能量并按 Hann 增益归一化；不继承面板 160 ms 衰减。渲染端 8 ms 上升、45 ms 回落并使用灵敏度柔和增益，着色器将中央波形顺时针旋转 270°，频率从下方低频排列到上方高频，黄橙尖峰向左、黄绿尖峰向右展开，高为短边 0.34、宽不超过 0.150，完全位于环内。中心使用随频率平滑变化的增益 0.62 / 0.78 / 0.92，再乘整体 0.94，输入经 `smoothstep(0.035,0.98,x)` 和 1.35 次幂映射高度；去掉原先向满幅推高的指数映射，且不按每帧最大值归一化。面板仍用原 32 段分析与颜色；音频关闭时隐藏中心波形。具体参数与公式以[信号说明](../design/effects/信号采集说明.md)为准。

## iOS 音频链路

iOS 27+ 的 `IOSSystemAudioCapture` 实现 `AudioSignalCapture`，由 `SCContentSharingPicker.present()` 请求系统授权。取得过滤器后创建 `SCStream`，仅注册 `.audio` 输出，配置 48 kHz、双声道并排除本应用声音；不注册画面或麦克风输出，不保存文件。无需广播扩展或 App Groups。iOS 16–26 保留基础动画，设置中明确标注音频所需系统版本。应用音频会话使用 `.ambient` 类别，不打断其他应用正在播放的音乐；系统共享选择器返回后，以 `didBecomeActive` 恢复前台状态。

音频回调在独立串行队列解析 CMSampleBuffer 的 Float32 缓冲，复用共享 PCMBuffer 和 SpectrumAnalyzer；至少 512 个新采样后分析最新 2048 点。通知合并，主线程最多处理一个待投递快照；会话 token 隔离已停止采集的迟到回调。授权取消、开关关闭、系统结束共享或采集失败时，清零特征并释放 SCStream 与选择器观察。切到播放器时暂停渲染，返回前台后接收新特征；渲染器对超过 250 ms 的旧特征回落。受系统策略保护的音频不保证可采集，真实播放器行为需真机验收。

## 图标与构建产物

应用图标是静态资源，与 GPU 三环效果分开生成。1024 px 完整图用于 Apple 和 Android 传统启动器图标，透明前景用于 Android 自适应图标。macOS 打包 ICNS；Windows 图标打包脚本从 Apple iconset 取五档 PNG，生成 ICO / RES，资源组 ID 为 101。

Windows 交叉构建将 RES 同时链接到应用和安装程序；窗口读取同一资源。Windows 原生 CMake 构建通过 `app.rc` 编译图标，当前只生成应用。

Android 输出优化后的 SPIR-V，禁用 AGP 的重复 shader 编译，防止替换已优化资源。Windows 在 EXE 中内嵌 HLSL，运行时编译为 D3D12 管线。Apple 分发独立 Metal 文本资源，由管线存储编译。

iOS 已使用原 Personal Team 导出可安装的开发 IPA；签名描述文件包含当前测试 iPhone 11。旧的待签名归档包含应用与调试符号，本身不能安装。交付脚本的 `all` 模式只覆盖 macOS、Android、Windows，本次三端合包另行包含 iOS 待签名归档。

## 修改与验证

1. 先更新需求和信号说明；新增效果时在目录注册稳定 ID。
2. 修改共享视觉源码，生成并检查各平台资源。
3. 构建受影响的平台，核对架构、签名、效果资源、图标与归档完整性。
4. 真机验证首次加载、快速切换、自动播放、光强、缩放、前后台和音频响应，记录实测帧时间。
5. 同步文档副本、交付清单与 SHA-256，不用编译结果代替真机验收。

`scripts/test-audio.sh` 验证分析指标、包络与最高灵敏度响度均衡；GPU 测试验证编译、音频差异、最大光强下的散光亮度上限、内圈少量覆盖和中央留黑，不检查旋转方向或闭合轮廓。执行环境无 Metal 设备时返回 77；已有 DSP 测试记录与当前真机验收状态见[交付记录](RELEASE.md)。

## 赛博背景光束合成

`design/shaders/beams.shader` 是三个特效共用的背景增强层，赛博光环和赛博使用更高的持续亮度与峰值；生成器将其同步到 Metal、Vulkan GLSL 与 D3D12 HLSL。顺序为 PNG 等比裁切采样 → 与主体屏幕混合 → 中央细频谱 → 同坐标光束屏幕混合。复用现有 audio / motion / background 参数；Windows 已扩充到与其余平台一致的 64 字节参数和 288 段频谱。光束在静音或音频关闭时消失，背景开关仅控制 PNG 显示；不使用环线或中央遮罩，光束可穿越人物、光环及频谱，交叉处单独限亮。GPU 检查分别隔离背景层验证强弱信号、零输入、音频开关、跨越光环及频谱、亮度与覆盖范围，以及普通音乐可见度、相同频段强度下的鼓点闪动差异、方形、横屏和竖屏视口；不替代真机性能与音乐观感验收。
