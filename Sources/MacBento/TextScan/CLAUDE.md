# TextScan/
> L2 | 父级: [MacBento](../CLAUDE.md)

- PlainTextPanel.swift 分类显示文本、JSON、URL 组件和 Base64 操作。输入停顿 150 毫秒后启动转换，离页取消并清空。失败时显示原因并禁用复制。
- PlainTextActions.swift 保留原有按行操作。编解码按 UTF-8 限制原文和结果各 1 MiB。只允许当前版本预览写入纯文本剪贴板。
- JSONText.swift 在单次扫描中校验 JSON，按原文复制数字、键和转义。保留同名键，限制 128 层，错误按完整字符报告行列。
- ScanImagePicker.swift 文字与二维码共用框选、选图和粘贴按钮。离页取消框选。仅点粘贴时读取剪贴板图片。
- TextScanner.swift 选区单帧直接送入 Vision。文件和粘贴图片按方向校正首帧。三者共用尺寸上限。文字和二维码共用后台 Vision 请求与取消逻辑。
- TextScanPanel.swift 接收图片或选区，用可编辑文本框展示识别结果。取消或失败时保留原文，离开页面后清空。
- QRCodeImage.swift 按 UTF-8 生成黑白二维码。以整倍数放大并保留白边。Vision 从选区或图片中提取二维码文字。
- QRCodePanel.swift 分开展示生成与识别，识别入口可直接框选屏幕。只在用户点击时复制或导出 PNG。识别结果按纯文本展示，离开页面后清空。

[Core Image](https://developer.apple.com/documentation/coreimage/ciqrcodegenerator) 使用 M 级纠错。按[最大二进制容量](https://www.qrcode.com/en/about/versionPage/versionPage31_40.html)限制输入。四周保留至少[四格白边](https://www.qrcode.com/en/howto/code.html)。

[JSON 语法](https://www.rfc-editor.org/rfc/rfc8259#section-2)只允许四种结构空白。额外拒绝未配对的代理项。[URL 组件](https://www.rfc-editor.org/rfc/rfc3986#section-2.3)只保留非保留字符，加号不表示空格。[Base64](https://www.rfc-editor.org/rfc/rfc4648#section-4)以回编码校验填充符与末位。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
