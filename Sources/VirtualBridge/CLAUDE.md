# VirtualBridge/
> L2 | 父级: [Sources](../CLAUDE.md)

- [include/](include/CLAUDE.md) 公开连接类型，Swift 只接触输入参数和系统编号。
- VirtualBridge.m 在调用前比对运行时签名。逐项核对缩放上限后，一次提交所有模式。它把系统异常转成 NSError，并把屏幕生命周期绑定到连接。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
