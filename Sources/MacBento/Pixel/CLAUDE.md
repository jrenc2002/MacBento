# Pixel/
> L2 | 父级: [MacBento](../CLAUDE.md)

- PixelColor.swift 将手填与采样结果统一为八位 sRGB。导出 HEX、RGB、HSL、CSS 声明、SwiftUI、AppKit 和 [0–1 RGB](https://sindresorhus.com/system-color-picker)。最近十二色只在本次运行中保留。
- ColorSwatch.swift 在独立版本键中按保存顺序存放至多 32 个名称与六位 HEX。保存前拒绝重名，删除前复核原色。无法读取时保留原始偏好。
- ColorSwatchSection.swift 页面显示时读取常用色。手动命名保存，删除需确认。点按色块经 PixelPanel 选用。离页释放名称草稿和列表。
- PixelContrast.swift 按 W3C [相对亮度](https://www.w3.org/TR/WCAG22/#dfn-relative-luminance)和[对比度](https://www.w3.org/TR/WCAG22/#dfn-contrast-ratio)公式计算两色比值。用原始值判断[普通与大文本 AA](https://www.w3.org/TR/WCAG22/#contrast-minimum) 和 [AAA](https://www.w3.org/TR/WCAG22/#contrast-enhanced)。
- ImagePalette.swift 复用 [PinnedImage](../Capture/PinnedImage.swift) 核对本地文件、大小、方向与首帧。预览和取样共享八位 sRGB 字节。忽略全透明像素，先还原预乘分量，再按不透明度加权生成至多五种主色。仅在串行解码时分配分组表。
- ImagePaletteSection.swift 只在用户选图后读取。页面独占读取任务。点击预览固定 9 × 9 网格，点击邻格可继续逐像素取色。移除或离页时取消任务，丢弃迟到的结果。
- PixelPanel.swift 手填、最近使用、常用颜色、屏幕与图片共用选色入口。色值与代码共用复制按钮，点击才写剪贴板。展开文字对比度后可指定前景或背景。交换颜色只改预览顺序。[判定前不舍入](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html)。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
