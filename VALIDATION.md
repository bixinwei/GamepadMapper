# 0.1 原型验证报告

日期：2026-12-20

| 项目 | 结果 |
|---|---|
| C 核心测试 (GCC -Wall -Wextra -Werror) | PASS |
| C 核心 UndefinedBehaviorSanitizer | PASS |
| C 核心 AddressSanitizer（容器限制，关闭泄漏扫描） | PASS |
| Objective-C 语法/类型的有限静态检查 | libclang 19，arm64-apple-ios15.0；自编写的最小 SDK 声明；0 个 error；不代表 Apple SDK 编译通过 |
| Bash 构建与测试脚本语法 | PASS |
| iPhoneOS SDK 实际构建 | PASS：GitHub Actions macOS 编译、ad-hoc 签名与上传均成功 |
| LiveContainer 注入 | NOT RUN |
| iOS 27.0.1 真机 A -> UIKit 触摸 | NOT RUN |
| 真实游戏多点触摸 | NOT RUN |

已提取 ZIP 根目录的真实 Mach-O 64-bit ARM64 MH_DYLIB，确认 iPhoneOS 平台、iOS 15.0 最低部署版本、178032 字节、签名命令和 SHA256 校验一致。下一步是将 dylib 导入用户的 LiveContainer，在 iOS 27.0.1 真机执行 A 键自检。

构建记录：https://github.com/bixinwei/GamepadMapper/actions/runs/50602718485

## v0.2 置顶改动

- 独立、非 key 的同场景悬浮窗，动态层级高于可见应用窗口；非编辑模式透明区域触摸穿透。
- 每 3 秒前台检查和必要时修复层级、隐藏、透明度和窗口几何，切换前后台立即恢复。
- 游戏触摸目标仍为实际游戏窗口；自检使用独立悬浮窗。映射坐标跨窗口转换。
- 核心 C 算法测试及 Bash 语法检查通过；新版本真机显示和触摸仍需验收。

## v0.3

- 默认短触摸按下触发；多点独立触摸、拖动 GM、JSON 方案导入导出及剪贴板回退已实现。C 核心测试及脚本语法检查通过。
- iPhoneOS 编译通过后再以最终二进制的 Mach-O 与 SHA256 验证；真机 UI、触摸分发和文件选取目前仍未验证。

## v0.4

- C 测试覆盖长滑程的裁剪、对角线余量、边缘向内/向外，以及持续满杆 600 帧的重启位移连续性，已通过。
- 默认滑程从短边 11.5% 的旧摇杆半径独立为短边 55%，同帧重新锚定；可在编辑器独立调节。真机游戏视角兼容性仍需验证。

## v0.5

- C 核心测试通过：新增 30/60/120Hz 的短触摸与极速点按截止时间检查；保留摇杆、扳机与连续视角滑动测试。
- Bash 脚本语法和 git diff --check 通过。真机游戏的极速点按响应仍需测试。

## v0.6

- C 核心测试通过：180° 位置变换、非居中坐标中心的逆转换、可视摇杆方向；保留此前摇杆与点按测试。
- Bash 构建脚本语法及 diff 检查通过。游戏画面旋转、触摸命中和实际摇杆控制需真机验证。
