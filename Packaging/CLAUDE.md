# Packaging/
> L2 | 父级: [项目地图](../CLAUDE.md)

- build.sh 默认生成当前架构的发布包，--universal 合并两种架构，验证签名并写入摘要。
- Info.plist 使用 OpenTools 展示名，沿用旧版应用标识和局域网访问用途，明文例外限定在私网。
- Icon.swift 使用 AppKit 在构建时绘制图标集。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
