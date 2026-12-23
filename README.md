# GamepadMapper · LiveContainer 手柄触摸映射

目标：为通过 LiveContainer 运行、不原生支持手柄的 iOS 游戏提供按键和摇杆到应用内触摸的映射。无需越狱、设计不依赖 JIT、Substrate 或 ElleKit hook。**通过 GitHub Actions 构建真机 arm64 dylib；仍需在具体游戏及目标 iOS 上实测。**

## v1.4 映射编辑器

- 捕获系统 GameController 扩展手柄输入（兼容性取决于 iOS 能否识别该手柄）。支持 A/B/X/Y、LB/RB、LT/RT、方向键、L3/R3、Menu/View、左右摇杆。
- 在游戏窗口的 `GM` 浮层中编辑坐标：点击「+ 按键」选择需要的按键（ABXY 可追加多点），拖动映射点到游戏按键，点击映射点直接编辑属性。拖到编辑栏删除区或点击属性里的删除可移除映射。主编辑栏只有映射开关、添加、更多、收起、保存。
- 单个按键持续触摸（按下开始、松开结束），左摇杆为固定中心虚拟摇杆，右摇杆可切换为滑动视角或固定中心摇杆。
- 多接触状态管理、摇杆死区、灵敏度、半径、扳机回差；离开前台、切换手柄、编辑、停用时取消已有触摸。
- 按游戏 bundle 与应用的 Documents 容器保存配置，横竖屏分别保存。默认只配置 A，且游戏映射关闭；手柄必须回到中位才开始映射，避免切换状态时误触。
- 内置多点自检：统计 LS/RS 触摸阶段、实际触发目标 UIButton 的合成触摸以及发送的事件帧数。物理手指点击不会计入自检成功次数。

按键属性仅显示点按、长按、极速点按。左右摇杆按需显示范围/灵敏度，右摇杆可直接选虚拟摇杆或滑屏。已保存的内部摇杆调校参数不被更改；方案导入/导出、触摸修复、自检、归中和重置集中在「更多」。布局和交互由模拟器原生 UIKit 测试覆盖 iPhone 竖屏/横屏及 iPad 横屏测试尺寸，并保存测试画布截图（并非实际游戏里的设备验证）。

## 构建（必须有 Xcode 的 iPhoneOS SDK）

从 macOS 终端运行 `bash test.sh` 和 `bash build.sh`。成功后在 `dist/` 生成 `GamepadMapper.dylib`、Mach-O 检查信息及 SHA256。目标为 **arm64 真机**，不是模拟器，最低部署目标 iOS 15.0（仅构建设置，不是实测兼容范围）。

`.github/workflows/build.yml` 是一个独立的 macOS GitHub Actions 构建流程，包含核心测试、编译和产物上传步骤；不需要将任何密码写在里面。若在有 macOS runner 的仓库执行，工作流产物名为 `GamepadMapper-arm64`。

## 编译成功后，在 LiveContainer 内使用

1. 在 iOS 设置中连接手柄，确认系统可识别它。
2. 打开 LiveContainer 的 Tweaks 页面，创建专用于某个测试游戏的文件夹，导入 dylib；不要一开始就放到全局 Tweaks。
3. 长按目标游戏，进入 Settings，选择对应的 Tweak Folder，保持 TweakLoader 启用。必要时使用 Sign。
4. 运行游戏，屏幕应显示 `GM` 小按钮。第一次可点击 `GM` → `更多` → `多点自检`。
5. 松开手柄所有按键、将摇杆回中，再按下和松开 A 键。如果“已接收目标点击”增加，表示该次合成触摸至少成功经过 UIKit 控件。**这不等于所有游戏引擎都能收到触摸。**
6. 退出自检；拖动 A 到游戏的攻击按钮位置，点击「映射开启」和「保存」。有需要再为 LS、RS 与其他按钮定位。
7. 如果游戏崩溃、无浮层、无法点击，请先停用该游戏的 tweak 文件夹重新进入游戏。不要反复在重要存档中尝试未验证的版本。

建议先选一个离线、无需联网竞技的游戏。该工具设计为本应用进程内的输入辅助，不是系统级自动化或跨应用注入工具。

## 自检结果怎么判断

| 现象 | 判断 |
|---|---|
| 无 GM 小按钮 | dylib 可能尚未加载，或无法找到活动游戏窗口 |
| 未连接兼容手柄 | 系统没有提供 extendedGamepad profile |
| 事件帧为 0，显示 UIKit/IOKit 不可用 | 当前私有 API 不符合已有实现，需要进一步适配 |
| 事件帧增加，点击次数仍为 0 | sendEvent 被调用不代表经过 UIKit 可用派发路径，需要调试 |
| 自检点击增加，但游戏 A 无响应 | 游戏自身的输入路径可能不同，或坐标不对 |
| 自检成功且实际攻击成功 | A 键映射在这个游戏/设备上初步通过，接着测试按住、摇杆及同时操作 |

自检结束后写入 `Documents/GamepadMapper/<bundle>-diagnostic.txt`，配置写入对应 JSON 文件。若出现失败也会尝试写诊断日志；日志只保存在游戏自身数据目录。卸载或更换 tweak 不会自动删除配置。

## 工程结构

- `src/GamepadMapper.m`：启动入口、窗口内编辑器、手柄轮询、配置管理、自检和诊断。
- `src/GMTouchEngine.m`：基于 UIKit/IOKit 私有方法的进程内多触摸实验实现；不访问系统 HID 派发服务、不写入 UIKit 私有结构内存、不需要额外 entitlement。
- `src/GMCore.c`：独立的摇杆和扳机算法。
- `tests/test_core.c`：可在普通 Linux/macOS 上运行的算法测试。
- `build.sh`：标准 Xcode iPhoneOS 工具链构建脚本。

## 已知局限 / 风险

- 目标 iOS 27.0.1 的私有 UIKit/IOKit 方法签名、行为、触摸识别及 LiveContainer 兼容性都需要真机验证。私有 API 可能消失或改变；异常捕获不能防止所有底层崩溃。
- `sendEvent:` 被调用不代表系统实际接受触摸；使用自检计数及游戏动作判断。当前不保证 Unity、自研引擎、旧 OpenGL 或其他输入栈兼容。
- 不保证实体手指与合成触摸同时使用；应分开测试。显示帧轮询可能漏掉极短按键输入。右摇杆的连续短滑动会周期性抬起，部分游戏的视角操作可能需要调整。
- 只选择一个系统扩展手柄；不包含键盘/鼠标映射，不存在自动识别游戏 HUD 的功能。
- 云端构建及算法测试不等于真机验证。请以 Actions 对应提交的结果和实际游戏表现为准。

## 技术参考

- Apple Game Controller API: https://developer.apple.com/documentation/gamecontroller/gcextendedgamepad
- LiveContainer tweak guide: https://livecontainer.github.io/docs/guides/tweaks/
- 应用进程内触摸方法研究参考： https://github.com/xuanxt/PTFakeTouch ， https://github.com/kif-framework/KIF ， https://github.com/WebKit/WebKit/blob/main/Tools/WebKitTestRunner/ios/HIDEventGenerator.mm 。此处是独立编写的实现，不打包这些项目的源码或二进制。

## 1.1：左右摇杆重构

**已删除 1.0 的射击补偿 UI、算法、字段和预设。** 导入旧配置时会忽略旧补偿字段，保留所有按键坐标、开关和模式。导出的 JSON schema 更新为 5。

### 推荐使用

- GM 面板右上角依次打开「左摇杆」「右摇杆」「按键设置」。拖动 LS/RS 到游戏实际控制区域，先用推荐值。绿色圆圈或矩形表示触摸工作区，收起面板可以看到完整区域。
- LS：默认径向死区 12%、外圈 95%、低幅度起步 8%、平滑 8ms。若旧游戏移动偶尔失效，使用默认「起步:兼容」——先发送中心 Began，下一帧再移动；支持「起步:即时」用于可接受同帧开始和移动的游戏。固定摇杆独立保持触点，并周期性发送真实位置刷新。
- RS：选择「RS:滑动」用于任意位置滑屏镜头；「RS:摇杆」用于固定的第二个虚拟摇杆。滑动模式的滑速百分比是屏幕短边比例（乘以 4/秒），灵敏度和曲线控制轻推时的响应。水平、垂直反向单独设置。对细小移动不再进行 0.25pt 量化。
- RS 默认从用户标记的中心开始每段滑动。若持续转向存在周期性顿挫，确认绿色矩形内没有游戏按钮，再选「滑动:长程」：根据方向在区间另一端重建触点，尽量延长每段滑屏。候选起点必须与中心命中相同 UIKit 视图，并避开已配置的按键及 LS 区域；但无法识别游戏内所有未映射按钮，所以它默认关闭。
- 若某些早期游戏漏掉同帧 End/Began，选择「续滑:分帧」；它会让结束和重建出现在不同帧，牺牲少量连续速度以换取兼容性。默认即时模式保留剩余位移，不丢同帧滑动距离。
- 如摇杆回中仍轻微移动，点「归中校准」，松开两根摇杆约 0.75 秒。检测到明显运动时拒绝保存。校准仅匹配当前手柄名称，切换另一型号不套用。可清除校准。
- 「多点自检」现在包含两个独立的 UIKit 触摸探针及 A 按钮。可以同时推 LS、RS 并按 A，观察真实收到的 Began/Moved/Ended 次数与位置指示点。只有合成事件派发过程中收到的触摸计数；退出时写诊断。

### 调度和测试

- 双摇杆开始事件与按键一起批量派发，稳定的接触标识按建立顺序派发，同一视图仅第一个活跃触点标记 first touch。为两个摇杆预留触点容量。视图销毁时取消过期触点，失败的按住映射在下一帧重试。失去前台、断开手柄、切换窗口及进入编辑器时取消全部触点。
- 手柄连接通知加定期恢复检查，不覆盖游戏自身的 GameController 回调。输入仍由 CADisplayLink 读取（最高请求 120Hz），极短按键输入仍可能被漏采；系统或游戏主线程卡顿不能靠映射器消除。大于 100ms 的调度中断不会补发大段视角位移。
- 测试包括 30/60/120Hz 位移一致性、180 秒持续满推、50 万帧随机路径、校准、死区、回中、启动分帧及旧版坐标/极速点按回归。macOS 额外验证旧方案迁移与 JSON 往返；有 iPhone 模拟器时验证 GMMapper 与记录式触摸传输的多点调度。模拟器记录式传输不等于实际私有 UIKit/IOKit 注入验证。
- 参考：Android [TouchMapper](https://github.com/Shyri/TouchMapper) 的触摸映射思路、[OpenMapper](https://github.com/kinou-p/android-open-mapper) 的双摇杆与滑动模式、[Zploy](https://github.com/king0929zion/Zploy) 的输入/映射/触摸分层、[AntiMicroX](https://github.com/AntiMicroX/antimicrox/wiki/Mouse-Settings) 的响应曲线设计、Apple GameController。实现是独立编写的 iOS 适配，不打包这些 Android/Linux 项目的代码，不移植私有商业软件。

## 1.2: coexist with H5GG touch repair
- A repaired game UIWindow can also contain H5GG overlay views. Bypass all four current/previous/precise touch coordinate getters whenever the source or requested destination is inside an H5GG overlay. This covers legacy FloatMenu/FloatButton and explicitly tagged H5GG 8.4 button, menu, and modal views. Other game views in the same window still receive the configured repair.
- Simulator tests exercise mixed view hierarchies, child views, window-relative queries, legacy root classes, and separate windows. Real iOS game behavior still needs device verification.


## 1.3: LegacyHLE HD games
- A LegacyHLE 1.0.11 guest window publishes its real aspect-fitted game viewport.
  Button positions, stick radii, camera bounds and drag limits all use that exact
  content area instead of the phone's full physical window.
- Separate per-guest profiles prevent mappings for one imported game from
  overwriting another. Existing native-app profiles remain unchanged. Old
  LegacyHLE shared mappings are preserved; create/import a new guest mapping.
- Skip LegacyHLE's HUD/keyboard window and avoid double applying the traditional
  landscape touch repair when the emulator already performs a guest transform.
- Geometry changes cancel active touches and require neutral controller state.
  Games without the viewport protocol continue to use their standard window.

## 1.5: Joystick qualification and camera continuity

- Right-stick movement uses a bounded directional carry across contact warmup, transient transport failures and paced rollovers. It repays at most 25% of the current frame's requested displacement, never replays an old turn after a reversal, drops all carry on neutral or a geometry/lifecycle reset, and caps pending travel to three current-frame steps. A stall longer than 50 ms clears pending travel. It does not invent extra movement after neutral.
- Full-rim joystick input now filters small angular jitter while preserving full radius; large flicks, first push, reversal and release remain immediate. Camera input below the previous 0.001 threshold is preserved down to the numerical movement epsilon. If a marker sits directly on the end of its camera area, a rollover can reseed away from that boundary only when the new start is on the same UIKit hit surface and avoids configured controls.
- The portable stress suite runs 288 combinations of portrait/landscape/letterboxed iPad HD/iPad geometry, eight directions, 30/60/120 Hz, anchor/long-stroke/paced modes, each held 60 simulated seconds. It checks displacement, phase-independent bounds, no reverse motion, bounded carry, catch-up ceiling, 600 seconds of concurrent stick input and rim jitter. These are deterministic mathematical tests, not real-time input measurements.
- The simulator recording-transport suite exercises the actual GMMapper scheduling with the same device geometries and modes, simultaneous sticks + RT, sub-point input, injected begin/move failures, reference reversal, release, fixed RS and cancellation. UI screenshots retain the 1.4 visual design.
- A separate simulator test now uses the production GMTouchEngine to send touches to a real native multi-touch UIView over eight seconds of display-link ticks, comparing UIKit Begin/Move/End counts and actual received camera distance with accepted transport movement. It is a real simulator API reception test, not a recording mock. Missing simulator SDK, boot failure, missing test output, private API failure and phase/distance disagreement are not reported as a pass. Results are in GamepadMapper-native-touch-validation. Both simulation suites run on the same macOS runner, reusing its booted simulator.
- Physical controllers, LiveContainer on iOS 27.0.1, actual third-party SDL/Unity/Metal/game input pipelines and true physical input latency still require on-device verification. The implementation targets commercial-quality joystick handling but does not claim that qualification until those tests pass. Physical finger + synthetic touch coexistence is out of scope for this iteration.
