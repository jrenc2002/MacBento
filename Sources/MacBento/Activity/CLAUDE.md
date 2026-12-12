# Activity/
> L2 | 父级: [MacBento](../CLAUDE.md)

- ProcessMeter.swift 只读系统进程名和内核记账内存。按进程启动时刻区分复用的编号，只保留一轮 CPU 计数器。
- SystemMeter.swift 按请求采集整机 CPU、内存、交换空间、启动数据卷容量和 en 接口网速。仅保留一帧差分计数。
- ActivitySession.swift 只在页面可见且未暂停时创建后台采样器。保存一帧进程和最多 30 个整机趋势点。隐藏时清空。
- WindowVisibility.swift 只在页面挂载期间接收所在窗口的遮挡、最小化与关闭事件。共用通知控制活动监控、铰链读数和 HDR 检测。
- ActivityPanel.swift 详情页独占会话，按需绘制进程行。趋势图留出端点半径。可暂停或调整间隔，搜索仅在当次快照中进行。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
