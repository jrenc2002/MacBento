# Virtual/
> L2 | 父级: [MacBento](../CLAUDE.md)

- VirtualProfile.swift 合并首选、自定和自动模式。VirtualLink 按设备 UUID 判断任一或全部关联屏在线。旧配置沿用既有尺寸和缩放规则。
- VirtualGeometry.swift 按首选渲染像素与英寸或 PPI 换算毫米尺寸。百分比步长保留旧取整行为。比例倍数只取边界内的整倍数，修改边界不改变档位。两者各限 64 档。
- VirtualDraft.swift 保留百分比与比例倍数的独立步长输入，转换尺寸单位。旋转首选模式时同步交换全部模式的宽高。
- VirtualAutomation.swift 与手动试用互斥。新建时核对首选模式。断开前保留独立实体桌面。重复请求保留连接来源。
- VirtualStartup.swift 与快捷指令共享设备匹配和首选模式。核对新建虚拟屏的身份和模式。只发一次切换请求，读回确认后退出。
- VirtualStore.swift 仅自动恢复或关联的配置要求后台启动。删除最后一项后移除偏好。向 VirtualBridge 传入毫米尺寸和模式。复用 Workspace 的屏幕快照与外接屏识别。条件失效只释放自动连接。手动断开或创建失败后，等待下一次条件成立。
- VirtualPanel.swift 展示首选模式、物理尺寸、关联成员与连接来源，支持将自动连接转为手动连接。
- VirtualMatch.swift 选取唯一实体屏的原生尺寸，按已知内屏型号提供摄像头下方比例。自定比例取最接近期望长边的整数倍。
- VirtualMatchControls.swift 创建页展开后复用工作区屏幕。只更新草稿，关联选项独立，切换来源时重置。
- VirtualEditor.swift 可展开匹配当前实体屏。用草稿编辑物理尺寸、百分比或比例倍数的生成范围、自定模式和关联设备。保留离线成员。关联条件优先于启动偏好。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
