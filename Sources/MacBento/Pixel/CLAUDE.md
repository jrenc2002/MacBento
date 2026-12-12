# Pixel/
> L2 | 父级: [MacBento](../CLAUDE.md)

- PixelColor.swift 把 HEX、RGB 和采样分量统一为八位 sRGB。三种文本共享同一色值。最近十二色只在本次运行中保留。
- PixelContrast.swift 按 W3C [相对亮度](https://www.w3.org/TR/WCAG22/#dfn-relative-luminance)和[对比度](https://www.w3.org/TR/WCAG22/#dfn-contrast-ratio)公式计算两色比值。用原始值判断[普通与大文本 AA](https://www.w3.org/TR/WCAG22/#contrast-minimum) 和 [AAA](https://www.w3.org/TR/WCAG22/#contrast-enhanced)。
- PixelPanel.swift 仅在用户点击时取色或写入剪贴板。展开文字对比度后，手填、最近颜色和取色共用前景或背景选择。交换颜色只改预览顺序。[判定前不舍入](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html)。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
