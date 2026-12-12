# TextScan/
> L2 | 父级: [MacBento](../CLAUDE.md)

- PlainTextPanel.swift 分开展示原文与只读预览。输入停顿 150 毫秒后启动转换，离页取消并清空。
- PlainTextActions.swift 按完整字符和原始行尾转换。只允许当前版本预览写入纯文本剪贴板。
- ScanImagePicker.swift 文字与二维码共用选图和粘贴按钮。只接受用户选择的图片或明确粘贴的图片字节。
- TextScanner.swift 读取首帧，按方向校正并限制识别尺寸。文字和二维码共用后台 Vision 请求与取消逻辑。
- TextScanPanel.swift 用可编辑文本框展示识别结果。取消或失败时保留原文，离开页面后清空。
- QRCodeImage.swift 按 UTF-8 生成黑白二维码。以整倍数放大并保留白边。Vision 只提取二维码中的文字。
- QRCodePanel.swift 分开展示生成和识别。只在用户点击时复制或导出 PNG。识别结果按纯文本展示，离开页面后清空。

[Core Image](https://developer.apple.com/documentation/coreimage/ciqrcodegenerator) 使用 M 级纠错。按[最大二进制容量](https://www.qrcode.com/en/about/versionPage/versionPage31_40.html)限制输入。四周保留至少[四格白边](https://www.qrcode.com/en/howto/code.html)。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
