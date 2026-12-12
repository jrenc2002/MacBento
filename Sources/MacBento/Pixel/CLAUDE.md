# Pixel/
> L2 | 父级: [MacBento](../CLAUDE.md)

- PixelColor.swift 把 HEX、RGB 和采样分量统一为八位 sRGB。三种文本共享同一色值。最近十二色只在本次运行中保留。
- PixelPanel.swift 仅在用户点击后调用系统取色器或写入剪贴板。取色取消和手填失败均保留上次结果。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
