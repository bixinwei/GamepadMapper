# GamepadMapper 0.5 · LiveContainer 手柄触摸映射（实验原型）

目标：为通过 LiveContainer 运行、不原生支持手柄的 iOS 游戏提供按键和摇杆到应用内触摸的映射。无需越狱、设计不依赖 JIT、Substrate 或 ElleKit hook。**v0.5 新增逐映射点的「极速点按」模式：按下开始，下一输入帧自动松开（60Hz 约 16.7ms），不等待实体键释放。旧配置默认模式不变。v0.4 优化右摇杆连续视角滑动，延长滑程并在同一帧内完成回零续滑。保留 v0.3 的多点、长按、拖动浮窗、JSON 导入导出及置顶。没有在 iOS 27.0.1 真机完成验证。**

## 第一版的功能

- 捕获系统 GameController 扩展手柄输入（兼容性取决于 iOS 能否识别该手柄）。支持 A/B/X/Y、LB/RB、LT/RT、方向键、L3/R3、Menu/View、左右摇杆。
- 在与游戏同场景的独立高层窗口中显示 `GM` 浮层；每 3 秒检测可见窗口层级、隐藏状态与透明度，必要时恢复显示和置顶。普通模式空白区域触摸穿透，不改变游戏的 keyWindow。
- 在 `GM` 浮层中编辑坐标：拖动标记自动启用，点击标记选择后使用「启用/停用」「点按/极速点按/按住」「删除」按钮。点「收起」可以编辑被面板遮挡的标记，点「面板」重新展开。
- 普通按钮按下立即开始短触摸，约 30ms 后自动抬起、无需等待实体键松开；可按标记切换持续按住模式，左摇杆为固定中心虚拟摇杆，右摇杆可切换为滑动视角或固定中心摇杆。
- 多接触状态管理、摇杆死区、灵敏度、半径、扳机回差；离开前台、切换手柄、编辑、停用时取消已有触摸。
- 按游戏 bundle 与应用的 Documents 容器保存配置，横竖屏分别保存。默认只配置 A，且游戏映射关闭；手柄必须回到中位才开始映射，避免切换状态时误触。
- 内置 A 键自检：统计实际触发目标 UIButton 的合成触摸以及发送的事件帧数。物理手指点击不会计入自检成功次数。

## v0.3 新操作

- GM 浮窗可以直接拖动，位置按游戏与横竖屏保存。
- 在编辑面板按 +A / +B / +X / +Y，创建同一实体键的额外触摸点，每个键最多 8 个；拖动任一点到目标位置，选中后可单独启用、停用、切换点按/按住，或删除新增点。
- 点按默认在按下时启动、约 30ms 自动结束；LT/RT 默认按住，其余数字键默认点按。一次按键的各启用点同时产生独立触摸；底层最多 16 个活跃触摸。
- 「保存关闭」自动保存本游戏和朝向。「导出方案」写出 JSON、复制到剪贴板并尝试打开文件保存窗口；「文件导入」选 JSON，或「粘贴导入」读剪贴板，兼容旧版横/竖屏 JSON；导入后默认停用，核对位置再启用。文件选择依赖游戏的 UIViewController，不能打开时使用剪贴板备选。

## 构建（必须有 Xcode 的 iPhoneOS SDK）

从 macOS 终端运行 `bash test.sh` 和 `bash build.sh`。成功后在 `dist/` 生成 `GamepadMapper.dylib`、Mach-O 检查信息及 SHA256。目标为 **arm64 真机**，不是模拟器，最低部署目标 iOS 15.0（仅构建设置，不是实测兼容范围）。

`.github/workflows/build.yml` 是一个独立的 macOS GitHub Actions 构建流程，包含核心测试、编译和产物上传步骤；构建已在 GitHub Actions 实际成功执行，不需要将任何密码写在里面。若在有 macOS runner 的仓库执行，工作流产物名为 `GamepadMapper-arm64`。

## 编译成功后，在 LiveContainer 内使用

1. 在 iOS 设置中连接手柄，确认系统可识别它。
2. 打开 LiveContainer 的 Tweaks 页面，创建专用于某个测试游戏的文件夹，导入 dylib；不要一开始就放到全局 Tweaks。
3. 长按目标游戏，进入 Settings，选择对应的 Tweak Folder，保持 TweakLoader 启用。必要时使用 Sign。
4. 运行游戏，屏幕应显示 `GM` 小按钮。第一次先点击 `GM` → `A 键自检`。
5. 松开手柄所有按键、将摇杆回中，再按下和松开 A 键。如果“已接收目标点击”增加，表示该次合成触摸至少成功经过 UIKit 控件。**这不等于所有游戏引擎都能收到触摸。**
6. 退出自检；拖动 A 到游戏的攻击按钮位置，点击「启用」和「保存关闭」。有需要再为 LS、RS 与其他按钮定位。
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
- 不保证实体手指与合成触摸同时使用；应分开测试。60Hz 轮询可能漏掉极短按键输入。右摇杆的连续短滑动会周期性抬起，部分游戏的视角操作可能需要调整。
- 只选择一个系统扩展手柄；不包含键盘/鼠标映射，不存在自动识别游戏 HUD 的功能。
- 已通过 GitHub macOS runner 完成编译（非 Linux 交叉构建）。当前没有连接真实 iPhone，需真机验证。参见 `VALIDATION.md`。

## 技术参考

- Apple Game Controller API: https://developer.apple.com/documentation/gamecontroller/gcextendedgamepad
- LiveContainer tweak guide: https://livecontainer.github.io/docs/guides/tweaks/
- 应用进程内触摸方法研究参考： https://github.com/xuanxt/PTFakeTouch ， https://github.com/kif-framework/KIF ， https://github.com/WebKit/WebKit/blob/main/Tools/WebKitTestRunner/ios/HIDEventGenerator.mm 。此处是独立编写的实现，不打包这些项目的源码或二进制。

## v0.1 历史构建产物

- [成功的 GitHub Actions 构建](https://github.com/bixinwei/GamepadMapper/actions/runs/50602718485)
- [GamepadMapper-arm64 ZIP（需登录 GitHub）](https://github.com/bixinwei/GamepadMapper/actions/runs/50602718485/artifacts/17355979956)
- ZIP 根目录的 `GamepadMapper.dylib` 是 iPhoneOS arm64 动态库。SHA256: `64581b03e561e73a5116bd2c9655b4eba5962a17b086a7f842ce854a3e94f58b`。

## v0.4 右摇杆平滑滑动

- 右摇杆滑动模式的滑程与虚拟摇杆半径分开设置（默认屏幕短边 55%，可调 15%–90%），原滑动速度不变。触摸到当前区域或屏幕边缘时，在同一个输入帧中顺序发送最终 Moved、Ended、新 Began，并把剩余位移带入新触摸。不会再固定空掉数帧。
- 如果仍有顿挫，先把 RS 映射中心拖到游戏空白视角区，远离屏幕边缘，然后提高「滑程」。用较小滑程可以避免游戏在超长触摸时触发其他手势。部分引擎在每次抬手时仍可能短暂重置视角，因此不能保证完全无顿挫。RS 摇杆模式未改变。

## v0.5 极速点按

- 选中任意非摇杆标记，点击模式按钮，在「点按」→「极速点按」→「按住」之间循环。
- 极速点按在下一输入帧发送抬起事件，普通点按保留约 30ms 的最短触摸时间，按住仍随实体键释放。不自动连发。
- 映射点独立保存模式，支持 JSON 导入/导出。A 键自检会遵循 A 主标记的极速点按设置；其他模式自检仍为普通点按。
- 实际延迟依赖控制器轮询、主线程和游戏帧率；如果游戏漏识别超短触摸，请恢复普通点按。
