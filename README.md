# GamepadMapper · LiveContainer 手柄触摸映射

目标：为通过 LiveContainer 运行、不原生支持手柄的 iOS 游戏提供按键和摇杆到应用内触摸的映射。无需越狱、设计不依赖 JIT、Substrate 或 ElleKit hook。**通过 GitHub Actions 构建真机 arm64 dylib；仍需在具体游戏及目标 iOS 上实测。**

## 第一版的功能

- 捕获系统 GameController 扩展手柄输入（兼容性取决于 iOS 能否识别该手柄）。支持 A/B/X/Y、LB/RB、LT/RT、方向键、L3/R3、Menu/View、左右摇杆。
- 在游戏窗口的 `GM` 浮层中编辑坐标：拖动标记自动启用，点击标记切换启用状态。点「收起」可以编辑被面板遮挡的标记，点「面板」重新展开。
- 单个按键持续触摸（按下开始、松开结束），左摇杆为固定中心虚拟摇杆，右摇杆可切换为滑动视角或固定中心摇杆。
- 多接触状态管理、摇杆死区、灵敏度、半径、扳机回差；离开前台、切换手柄、编辑、停用时取消已有触摸。
- 按游戏 bundle 与应用的 Documents 容器保存配置，横竖屏分别保存。默认只配置 A，且游戏映射关闭；手柄必须回到中位才开始映射，避免切换状态时误触。
- 内置 A 键自检：统计实际触发目标 UIButton 的合成触摸以及发送的事件帧数。物理手指点击不会计入自检成功次数。

## 构建（必须有 Xcode 的 iPhoneOS SDK）

从 macOS 终端运行 `bash test.sh` 和 `bash build.sh`。成功后在 `dist/` 生成 `GamepadMapper.dylib`、Mach-O 检查信息及 SHA256。目标为 **arm64 真机**，不是模拟器，最低部署目标 iOS 15.0（仅构建设置，不是实测兼容范围）。

`.github/workflows/build.yml` 是一个独立的 macOS GitHub Actions 构建流程，包含核心测试、编译和产物上传步骤；不需要将任何密码写在里面。若在有 macOS runner 的仓库执行，工作流产物名为 `GamepadMapper-arm64`。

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
- 云端构建及算法测试不等于真机验证。请以 Actions 对应提交的结果和实际游戏表现为准。

## 技术参考

- Apple Game Controller API: https://developer.apple.com/documentation/gamecontroller/gcextendedgamepad
- LiveContainer tweak guide: https://livecontainer.github.io/docs/guides/tweaks/
- 应用进程内触摸方法研究参考： https://github.com/xuanxt/PTFakeTouch ， https://github.com/kif-framework/KIF ， https://github.com/WebKit/WebKit/blob/main/Tools/WebKitTestRunner/ios/HIDEventGenerator.mm 。此处是独立编写的实现，不打包这些项目的源码或二进制。

## 1.0：摇杆输入及单机射击补偿

- 设置面板右上按钮依次切换按键设置、摇杆设置、压枪设置；按键布局、触摸修复、长按/极速点按、导入导出等原功能保留。
- 左右摇杆分别设置死区、灵敏度、半径和曲线。右摇杆可单独调整垂直灵敏度；共用外圈饱和阈值与轻量自适应平滑。默认 RS 曲线 1.45、外圈 97%、平滑 12ms，曲线 1.0 为线性。旧方案的共用死区、半径及灵敏度会迁移到右摇杆。
- 左右两个固定摇杆保持稳定接触身份，起始触摸与第一段移动在同一输入帧有序发送，松手立即归零。右侧滑屏保留原长滑程及同帧重新锚定，在边界强制发送剩余移动。时基使用实际帧间隔，在设备支持时请求最高 120Hz（不保证系统实际调度频率）。
- 自动压枪默认关闭，仅作为离线单机触摸输入辅助。配置 RS 为已启用的滑动映射；射击键（默认 RT，可切换）需要有启用的按住映射。按住射击时将补偿与手动 RS 位移合并，不创建额外触点；可调力度（每秒相对于短边的比例）、启动延迟、方向；每游戏/屏幕方向保存三个可切换的枪械补偿预设。松开扳机、切换游戏、失去前台等停止补偿。无法消除游戏内部随机散布，不追踪目标或读取游戏数据。
- 浮窗菜单页不扩大原有面板。新增字段纳入现有每游戏横竖屏配置及 JSON 导出（schema 4），旧方案仍可导入。
- 参考设计（独立编写 C 算法，未复制源码）：Godot 圆形死区及单位圆归一化：https://github.com/godotengine/godot/blob/master/core/input/input.cpp ；JoyShockMapper 的摇杆幂曲线、内外死区及独立轴向灵敏度：https://github.com/JibbSmart/JoyShockMapper/blob/master/README.md ；AntiMicroX 鼠标/视角精细操作响应曲线：https://github.com/AntiMicroX/antimicrox/wiki/Mouse-Settings 。
