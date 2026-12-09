# sing-box-zte-core

`luci-app-prism-sb` 使用的 sing-box 核心，版本 `1.14.8`，带 ZTE `stream-borrow` / NPU SEC 扩展。

- 文件：`files/sing-box-zte`
- 安装路径：`/usr/bin/sing-box-zte`
- 架构：aarch64，静态链接（Go）
- 许可证：GPL-3.0-only，见 `LICENSE`

该核心从现有安装包中提取，未在仓库内提供源码。升级时替换 `files/sing-box-zte` 并提升 `PKG_VERSION` / `PKG_RELEASE` 即可。
