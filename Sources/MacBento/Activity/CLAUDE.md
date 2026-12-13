# Activity/
> L2 | 父级: [MacBento](../CLAUDE.md)

- ProcessMeter.swift 按进程单次读取 CPU、记账内存和磁盘字节数。在原表更新一轮基线，按启动时刻识别编号复用。每个编号只试一次，缺测和退出即清除。批量退出后按现有规模缩小计数表。磁盘速率按实际间隔分方向换算。
- SystemMeter.swift 按请求采集整机 CPU、内存、交换空间、启动数据卷容量和 en 接口网速。仅保留一帧差分计数。
- ActivitySession.swift 只在可见且未暂停时创建后台采样器。保留一帧进程与最多 30 个趋势点。按 CPU、内存或磁盘读写排序。恢复后重建基线，隐藏时清空。
- WindowVisibility.swift 只在页面挂载期间接收所在窗口的遮挡、最小化与关闭事件。共用通知控制活动监控、电池详情、音频设备监听、铰链读数和 HDR 检测。
- ActivityPanel.swift 详情页独占会话。趋势图留出端点半径。进程名与编号共用一列，按需绘制每行的 CPU、内存、磁盘读写速率。搜索与排序仅读取快照。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
