# Network/
> L2 | 父级: [OpenTools](../CLAUDE.md)

- Receiver.swift 校验私网地址，建立拒绝重定向的临时会话。按 Yamaha 和 Philips 上报的音量范围生成 HTTP 请求。
- NetworkPanel.swift 在用户操作后连接指定设备。按设备类型展示 HTTP 控件或电视遥控。
- TVControls.swift 默认使用系统验证的加密连接。仅允许用户主动选择旧机型明文端口。
- TVProtocol.swift 编解码 LG 配对与状态报文、三星配对与按键事件。保留三星配对时的原客户端名。
- TVRemote.swift 按用户操作建立和释放单个 WebSocket 会话。超时后关闭，不自动降级。
- PairingVault.swift 沿用初版钥匙串服务名，按品牌、地址和端口隔离凭据。仅在用户配对或清除时访问。

HTTP 请求遵循 [Yamaha Extended Control v1](https://manuals.plus/m/88274905cc7408510f59bfb64641f911363f689dfa454f3dd9100a1dc141681e.pdf#page=48) 和 [Philips JointSpace v1](https://jointspace.sourceforge.net/projectdata/documentation/jasonApi/1/doc/API.html)。
[LG webOS](https://github.com/hobbyquaker/lgtv2) 和 [Samsung Tizen](https://github.com/pkapteijn/samsungtv-rc) 使用电视上的局域网遥控接口。系统无法验证证书时拒绝加密连接。配对和指令权限受固件限制。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
