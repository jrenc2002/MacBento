# Images/
> L2 | 父级: [MacBento](../CLAUDE.md)

- ImageExport.swift 按系统编码器列出格式。只接受单帧，按原方向和最长边缩小。用独立的八位 sRGB 位图隔离原图元数据。截图标注可在交付前直接绘入该位图。PNG 保留透明度，其余格式合成白底。
- ImageExportBatch.swift 复用 PinnedImage 的本地读取。串行转换，逐张释放图像。只在所选目录内写入临时文件，完成后独占改名。只向页面传回名称、字节数和错误。
- ImageExportPanel.swift 进入页面先取得完整格式列表再布局分段按钮。页面持有本批文件地址、选项和进度。用户确认导出目录后才读取图片。取消保留已完成的文件，离页取消并释放记录。

[Image I/O 方向变换](https://developer.apple.com/documentation/imageio/kcgimagesourcecreatethumbnailwithtransform)在解码阶段应用。[目标编码器](https://developer.apple.com/documentation/imageio/cgimagedestinationcopytypeidentifiers%28%29)由当前系统提供。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
