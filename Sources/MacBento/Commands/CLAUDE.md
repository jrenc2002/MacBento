# Commands/
> L2 | 父级: [MacBento](../CLAUDE.md)

- SystemColorCommand.swift 读取或设置夜览、色温与原彩显示。拒绝设备选择器，写入后核对结果。
- LidCommand.swift 从同一份合盖快照输出角度、判定结果及电源标志。缺测时保留未知，不推断开盖。
- DisplayCommand.swift 区分结构化请求与普通命令。提供主屏 JSON 快照。帮助列出位深查询。普通主屏查询仅在需要列表时枚举主屏模式一次。前后核实屏幕身份与当前模式，跳过窗口枚举。混合查询、组合筛选和写入保留完整选屏。
- JSONInput.swift 识别 json -request 与 -json。按输入顺序解码两层对象，先拒绝重复键、非法参数名、混合入口与冲突操作。
- JSONCommand.swift 将有序参数交给已有命令校验。复用桌面查询范围。逐项读取，组合写入仅提交一次。重新枚举时按原设备编号与 UUID 读回。模式编号与请求值使用整数。结构化模式列表额外请求渲染报告。
- JSONReply.swift 汇总逐项状态和传统文本，区分请求校验失败与执行失败。模式列表从已选屏快照生成。只返回已核实的渲染位数与系统标志。
- ScalingCommand.swift 用 ScalingTarget 查询直连屏。复用 ScalingAudit 输出已安装尺寸的可用性。指定草稿时区分宽度步长与放大率间隔，只导出 XML。
- DisplayRequest.swift 区分仅主屏读取和完整枚举。按编号读写始终读取模式列表。单查位深只请求当前模式的渲染报告。按系统名称、类型和硬件条件取交集。向 JSON 命令提供已验证的属性和写入确认规则。优先采用校验过的系统 EDID。内屏缺少 EDID 时查询系统记录的产品名。坐标、镜像与睡眠按需核对在线身份。写入要求唯一桌面。HDR 和旋转交给 DisplayTrial 读回确认。切换输入源时将原屏身份带入硬件队列。
- ModeCommand.swift 命令行可按当前列表编号切换，或指定尺寸、HiDPI 和刷新率。写入前重建列表，编号对应的完整模式变动时中止。系统快捷指令按完整模式匹配。核对身份与读回后才更新已启用的保护项。读回不符时复用原模式对象。
- DisplayLevel.swift 将 min、max 和 offset 转换为硬件比例，文本和 JSON 共用量程和选值规则。角度只接收偏移标记。
- DisplayProperty.swift 用 ModeMetric 统一模式输出。主屏直读与完整桌面共用模式列表、编号和刷新率格式。区分镜像组成员、主屏和布局坐标。按需读取产品名、渲染位深、色彩、背光、HDR、DDC 和 EDID。查询余量不点亮测试像素。
- DisplayQuery.swift 每次直读主屏快照，不缓存窗口和设备身份。其他工具复用显示器快照与硬件读数。命令行和 MCP 输出相同的 JSON 数据。
- DisplayMCP.swift 按行收发标准输入输出。参数校验与命令行共用选屏规则。仅公开 DisplayQuery 定义的查询，不开放写入和网络端口。
- README.md 解释脚本、结构化请求与输出、缩放方案 JSON、兼容命令和 MCP 的参数、量纲与限制。

协议依据为 [MCP 生命周期](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle)、[标准输入输出](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports)和[工具协议](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)。
按 [BetterDisplay 命令参考](https://betterdisplay.pro/guide/integration/cli-reference/)区分桌面名称和产品名。
[JSON 输入与输出](https://betterdisplay.pro/guide/integration/json-input/)说明请求字段、参数类型和响应分区。MacBento 只在本地 CLI 接受对应语法。
镜像取 [CGDisplayIsInMirrorSet](https://developer.apple.com/documentation/coregraphics/cgdisplayisinmirrorset(_:))，位置取 [CGDisplayBounds](https://developer.apple.com/documentation/coregraphics/cgdisplaybounds(_:))。
EDID 含设备识别信息。产品名查询只返回名称，不附带序列号或原始数据。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
