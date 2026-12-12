---
alwaysApply: true
---

# MacBento

- 从根目录的 `CLAUDE.md` 进入目标模块。先读模块地图和文件头部契约。职责或接口变更后同步更新两处说明。
- 界面沿用 SwiftUI 和 AppKit。系统调用放在对应功能模块。读不到设备状态时显示未知。
- 修复故障时，先在 `Tests/MacBentoTests` 复现。修复后在 Mac 上用 `swift test --jobs 1 --filter <测试名>` 重跑同一用例。
- 默认用模拟数据验证显示器操作。断开实体屏、切换模式或触发睡眠前，先确认用户授权和恢复方式。
- 提交前核对暂存的改动和 Git 身份。README 的中文与英文说明保持一致。
