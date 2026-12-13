# Activity/
> L2 | 父级: [MacBento](../CLAUDE.md)

- ProcessMeter.swift 每个编号只试一次，读取 CPU、记账内存和磁盘字节数。复用基线表标记已读编号，仅失败时单独去重。按启动时刻识别编号复用。沿用上轮缺测数预留快照和计数表。满表时按未读数量预留待删除编号，先排除已退出编号。可读数量不足表容量一半时按实际数量重建。磁盘速率按实际间隔分方向换算。进程行在对齐空隙标记两项缺测，每行占 64 字节。
- SystemMeter.swift 按请求采集整机 CPU、内存、交换空间、启动数据卷容量和 en 接口网速。仅保留一帧差分计数。
- ActivitySession.swift 只在可见且未暂停时创建后台采样器。每帧只标记一次采样时刻。保留一帧进程与整机趋势。整机和进程共用 30 帧上限。按 CPU、内存或磁盘读写排序。恢复后重建基线，隐藏时清空。
- WindowVisibility.swift 只在页面挂载期间接收所在窗口的遮挡、最小化与关闭事件。共用通知控制活动监控、电池详情、音频设备监听、铰链读数和 HDR 检测。
- ActivityPanel.swift 活动页独占会话。整机和进程共用 ActivityPlot。按采样轮次对齐，缺测断线，单点保留。进程名与编号共用一列。搜索与排序仅用快照。ActivityNavigation 最多保留 32 组编号与启动时刻。返回时复核身份，保留搜索、排序和暂停状态。
- ProcessDetail.swift 用列表的启动时刻在读取前后识别编号复用。仅对选中进程查线程、运行时长、父进程与至多 16 个子进程。亲属身份不符只显示编号。
- ProcessTrend.swift 仅详情页持有。每帧只取当前行的 CPU、记账内存和磁盘读写速率，按列计算峰值。换编号或启动时刻即清空。暂停时不追加。
- ActivityDetailView.swift 按帧时刻和进程身份读取详情。四项趋势分别按峰值缩放。只有本帧已核验的父子进程能跳转。暂停仅用本帧读数，返回原进程可再看已读详情。逐层返回或直接回到列表。隐藏后取消读取，清空详情和趋势。

[苹果活动监视器](https://support.apple.com/guide/activity-monitor/view-information-about-processes-actmntr1001/mac)按进程查看详情与父子关系。[内核列表](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/proc_info.c)按父进程编号筛选，返回长度以字节为单位。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
