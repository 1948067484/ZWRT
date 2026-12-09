# luci-app-prism-sb

`luci-app-prism-sb` 是 Prism 的 sing-box 版本，原始安装包为 `luci-app-prism-sb-2.0.0-r4.apk`（aarch64），本目录按安装包的实际文件树整理为 OpenWrt 包。

## 与上游安装包的差异

- 订阅转换器 `prism-sb-gen.uc` 增加了广告/占位节点过滤：tag 含 `官网`、`没网更新订阅使用`、`电报群`，或以 `-----`、`CN-` 开头的节点不会进入 profile。
- 默认订阅 UA 从 `sing-box` 改为 `v2rayN/7.0`，使订阅走 share-links 转换路径，过滤规则才会生效。
- 安装包中的 3 个 nftables 链符号链接改由 Makefile 创建，指向运行时 `/var/run/prism-sb/fw4-*.nft`。
- 安装包中的 APK 元数据（`lib/apk/packages/*`）未纳入仓库。
- `prism-sb-mem` 和 sing-box 核心为 aarch64 预编译二进制；核心拆分为独立包 `sing-box-zte-core`，便于单独升级/替换。

## 构建选择

`luci-app-prism-sb` 与 `sing-box-zte-core` 默认都不选。需要时在 `.config` 中增加：

```text
CONFIG_PACKAGE_sing-box-zte-core=y
CONFIG_PACKAGE_luci-app-prism-sb=y
# CONFIG_PACKAGE_luci-app-prism is not set
```

不要同时启用 `luci-app-prism`（mihomo 版）和 `luci-app-prism-sb`：两者会争用 TUN 设备、混合端口和 nftables 链，运行时启动脚本会拒绝启动。

## 目录

```text
root/     → 安装到根文件系统的 /etc、/lib、/usr
htdocs/   → 安装到 /www
```

`htdocs/luci-static/resources/view/prism_sb/` 是 LuCI 视图，`htdocs/luci-static/resources/prism_sb/api.js` 是前端 API 封装。

## 说明

- 许可证：MIT，见 `root/usr/share/licenses/luci-app-prism-sb/LICENSE`。
- 该包来自现有安装包整理，不含可重新编译 `prism-sb-mem` 的 C 源码；如果后续要换架构，需要替换该二进制。
- 订阅中的节点、token、密码不写入本包；`etc/config/prism_sb` 只保留空 `sub_url` 和空 `ctrl_secret`。
