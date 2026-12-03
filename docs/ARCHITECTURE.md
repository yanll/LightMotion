# LightMotion 架构

## 目标与边界

原生 UI 与 GPU 渲染分层；视觉公式与平台 API 分离。每种特效有自己的源文件，可独立修改和审阅。macOS 与 iOS 共用 Metal 渲染核心，分别维护 AppKit / UIKit 界面。

现阶段注册的特效都是无纹理的全屏程序化片元着色器。尚不包含通用场景图、纹理管理、计算着色器或多通道后处理。未来需要这些能力时，在各端渲染层引入明确的渲染通道和资源声明；避免把平台条件和资源创建混入视觉公式。

## 文件职责

```text
design/
  effects/catalog.json                 特效稳定 ID、名称、描述及着色器名
  effects/<id>.shader                  每种特效的唯一视觉源文件
  shaders/common.shader                调色、散列、输出处理等公共函数
scripts/
  generate-shaders.py                   生成平台着色器和原生目录
  package-deliverables.py               校验安装成品、源码归档和交付清单
apple/
  macOS/App.swift                      应用入口与生命周期
  macOS/UI/                            窗口、控件、播放交互
  iOS/App.swift                        真机应用入口
  iOS/UI/                              UIKit 页面与交互
  Shared/EffectRenderer.swift          Metal 帧提交与时间、光强参数
  Shared/Effects/EffectPipelineStore.swift  编译队列及管线缓存
  Shared/Effects/EffectCatalog.generated.swift  生成的目录
  Resources/Effects/<Name>.metal       生成的独立着色器资源
android/app/src/main/
  java/.../MainActivity.kt             原生界面与 Activity 生命周期
  java/.../effects/EffectCatalog.kt    生成的目录
  java/.../rendering/                  帧调度、状态、渲染线程和 JNI 接口
  cpp/renderer.cpp                    JNI 转发，不承载界面与效果公式
  cpp/VulkanRenderer.h                Vulkan 设备、交换链、管线、同步
  cpp/effects.generated.h             生成的片元资源映射
  shaders/<id>.frag                   生成的独立 GLSL
windows/
  src/main.cpp                        Win32 界面、输入与播放状态
  src/rendering/D3D12Renderer.h        渲染器公共接口
  src/rendering/D3D12Renderer.cpp      D3D12 设备、交换链、管线、同步
  src/effects.generated.h             生成的目录与内嵌着色器
  shaders/<Name>.hlsl                 生成的独立 HLSL
```

新增效果不需要在各个渲染器中增加分支。目录由 `catalog.json` 统一生成；UI 读取目录，渲染器根据资源名或索引加载对应管线。效果 ID 必须稳定，不能将中文名当作程序标识。数组索引只在当前目录版本内使用；未来做跨版本持久化时按 ID 保存并迁移。

生成的 GLSL / MSL / HLSL 允许各端独立审阅，但修改应回到 `design/`。生成器仅处理当前约定的语法差异，并非任意着色器语言的完整编译器。

## 着色器契约

```c
float3 renderEffect(float2 pixel, float2 size, float time, float intensity, float4 audio, float4 motion)
```

`pixel` 和 `size` 使用实际渲染目标像素；`time` 单位为秒；`intensity` 为用户光强。返回不透明 RGB，输出由当前平台的 8 位 UNORM 目标承载，当前不是 HDR 输出。Apple 参数布局为 48 字节：resolution、time、intensity 占 16 字节，audio / motion 各占 16 字节；32 个 Float 频谱值另绑定到 fragment buffer(1)。Android / Windows 当前保留 16 字节基础参数，生成的入口向共享视觉函数传零音频参数。新效果使用规范化坐标，并按像素尺寸处理边缘，以适应分辨率和屏幕比例。

公共函数使用 `fx` 前缀，特效内部辅助函数保留在该特效文件。每个生成后的着色器单独编译，特效之间不会共享可变全局状态。

## 线程与生命周期

Apple：UI 与 MTKView 默认绘制回调位于主线程。管线存储使用独立串行队列编译和缓存，结果回到主线程；递增的选择序号防止快速点击后较旧的结果覆盖当前选择。初始化首个效果同步编译，后续首次选择异步编译。缓存持有已建立的管线，GPU 执行期间不会因切换释放它们。最多三个提交在途。后台或暂停停止持续提交，暂停时调节光强或切换仍可绘制一帧。

Android：主线程管理 Choreographer、时间、暂停、光强和选择状态；单个 HandlerThread 独占 JNI 句柄及全部 Vulkan 操作。帧请求合并，主线程不连续堆积绘制任务；有未提交状态变化时补绘一帧。Surface 销毁先排空已入队工作并释放原生窗口资源，再返回给系统；Activity 退出先释放资源再停止线程，关闭后的回调失效。交换链重建前等待 GPU 空闲；管线随交换链安全释放并按需重建。当前持久化索引只用于 Activity 状态恢复。

Windows：窗口线程持有播放状态与渲染器，首次选择时同步编译并缓存对应管线。失败时保留原管线并恢复选择。绘制使用 D3D12 fence、双缓冲和帧延迟等待对象；调整大小前等待 GPU，旧管线保留到渲染器释放。首次 HLSL 编译可能短暂停顿，后续切换复用缓存。随特效复杂度增大，可进一步把首次编译迁移到任务队列。

特效切换只改变管线和时间，复用设备、命令队列等基础资源；用户的暂停与光强状态保留。未使用无限制管线预加载，避免特效数量增加后启动时间随数量线性增长。

## 新增效果流程

1. 新建 `design/effects/<id>.shader`，实现契约；复用公共函数。
2. 在 `catalog.json` 注册唯一 ID、中文名、描述和大写开头的唯一 shader 名。
3. 执行 `python3 scripts/generate-shaders.py`，检查生成差异。
4. 执行 `python3 scripts/generate-shaders.py --check`，分别构建受影响的平台。
5. 在真机核对首次加载、来回切换、暂停时切换、快速连续选择、光强调节、窗口缩放及前后台切换。
6. 将性能验证与视觉验证分别记录。关注实际像素数量、GPU 帧时间和持续运行温度；增加粒子或循环时评估每像素开销。

当前 Apple 选择器适合少量效果。增多时将设置面板中的选择器改为菜单或分组列表；目录、独立着色器和 GPU 后端接口可继续沿用。若未来增加每效果参数，将参数定义加入目录或独立模型，由 UI 生成控件，统一传递到渲染层，避免在窗口控制器堆叠效果 ID 判断。

## 交付验证

生成文件检查 → 原生构建 → 安装成品资源与架构校验 → macOS 签名和 ZIP 解压校验 → 真机交互 → 源码归档与 SHA-256 清单。Android 和 Windows 的真机验证、iOS 开发描述文件就绪状态必须如实保留在交付清单，编译成功不能代替运行验证。

## 音频模块（macOS 0.3.0）

`Shared/Audio/AudioFeatures.swift` 定义与平台采集 API 无关的特征快照。`macOS/Audio/SystemAudioCapture.swift` 独占 Core Audio Tap、私有聚合设备、监听器、IOProc 和分析计时器；`PCMBuffer.swift` 是预分配的有界 PCM 窗口；`SpectrumAnalyzer.swift` 负责 Hann 窗、2048 点 FFT、32 段对数频谱、噪声门、攻击/释放包络和带最短间隔的瞬态检测。`AudioReactiveController.swift` 管理用户会话并使旧会话回调失效。macOS 的音频开关、灵敏度、频谱指示器和其他播放设置都由 `UI/EffectsWindowController.swift` 管理。

音频 IO 回调仅尝试非阻塞锁并复制有限样本；不能取得锁时丢弃可视化样本，不等待分析，也不修改播放器输出。Float32 交错 / 分离通道均可读取，选择能量最高的通道可避免反相立体声相加抵消。FFT、数据发布与 UI 全部在 IO 回调之外执行。分析窗口与 FFT setup 复用，最新特征合并发布，主线程最多保留一个待处理通知。原始 PCM 只保留在有限内存缓冲，不写入文件。

采集和分析在一个专用串行队列上完成；输出设备或 Tap 格式变化时先释放 IOProc、聚合设备和 Tap，再按新格式重建，复位分析状态。停止操作异步排队，进程结束则等待有序释放。关闭后主线程会话 token 阻止迟到回调恢复状态。

`audio = (整体能量, 低频, 中频, 高频)`；`motion = (瞬态鼓点包络, 音乐驱动的累计时间, 律动开关, 当前像素角度对应的频谱值)`。CPU 将最新音频特征平滑至显示帧率，并对过期输入衰减。音乐驱动时间通过积分计算，避免直接修改时间倍率造成视觉跳变。选择效果不销毁采集会话；暂停保留最后的音频视觉参数，而采集、频谱表继续工作。

Apple 当前注册的效果可消费同一音频特征契约，没有按效果 ID 写入音频采集分支。Android 和 Windows 的入口仍传入零音频值，因此只显示基础动画。后续可在 Windows 用系统回环采集、在其他平台接入各自授权的音频输入，并复用该特征与渲染契约；这些采集后端尚未实现。

窗口失去键盘焦点时继续渲染，以便用户操作音乐播放器；最小化、隐藏或完全遮挡时暂停持续绘制。音频分析本身不会改变系统默认输出设备。

音频分析自动测试通过；0.3.0 当前尚未完成真实系统音频、权限流程与实际 GPU 动态画面的验证。CPU 离线参考图只用于公式和构图核对。
