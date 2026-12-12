# VirtualBridge/
> L2 | 父级: [Sources](../CLAUDE.md)

- [include/](include/CLAUDE.md) 公开连接类型，Swift 只接触输入参数和系统编号。
- VirtualBridge.m 比对运行时签名，校验物理尺寸和缩放上限。使用 Swift 已换算的毫米宽高，一次提交所有模式。它把系统异常转成 NSError，并把屏幕生命周期绑定到连接。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
