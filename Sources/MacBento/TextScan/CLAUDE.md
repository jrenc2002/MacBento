# TextScan/
> L2 | 父级: [MacBento](../CLAUDE.md)

- TextScanner.swift 从用户指定的本地图片或粘贴的字节读取首帧。按方向校正并限制识别尺寸。后台串行调用 Vision，取消时中断请求。
- TextScanPanel.swift 仅在用户点击后读取文件或剪贴板。结果留在可编辑文本框。取消或失败时保留原文，离开页面后清空。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
