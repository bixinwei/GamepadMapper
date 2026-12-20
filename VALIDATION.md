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
