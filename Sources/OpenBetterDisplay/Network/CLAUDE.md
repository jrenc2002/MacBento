# Network/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- Receiver.swift 把手动输入的内网地址与协议绑定。按设备上报的主区能力和音量范围生成请求。拒绝重定向，不发现设备。
- NetworkPanel.swift 只在用户操作时请求数据。切换地址后丢弃旧读数。每次写入后再次读取设备状态。

按 [Yamaha Extended Control v1](https://manuals.plus/m/88274905cc7408510f59bfb64641f911363f689dfa454f3dd9100a1dc141681e.pdf#page=48) 和 [Philips JointSpace v1](https://jointspace.sourceforge.net/projectdata/documentation/jasonApi/1/doc/API.html) 生成请求。设备须支持局域网 HTTP 接口。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
