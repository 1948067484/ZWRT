'use strict';
'require view';
'require dom';
'require uci';
'require form';
'require prism_sb.api as api';

function dportSummary(mode) {
	if (mode === 'common')
		return _('常用端口策略');
	if (mode === 'custom')
		return _('自定义受管端口');
	return _('全端口接管');
}

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('prism_sb'),
			api.status().catch(function() { return {}; })
		]);
	},

	render: function(res) {
		var latestSt = (res && res[1]) || {};
		var geoTableWrap = E('div', {});
		var m = null;

		var refreshStatusBox = function() {
			return api.status().then(function(nextSt) {
				if (nextSt) {
					latestSt = nextSt;
					dom.content(geoTableWrap, renderGeoTable(nextSt));
				}
				return nextSt;
			}).catch(function() { return latestSt; });
		};

		var runGeoUpdate = function(actName, actArg, busyTitle, busyDesc, formatSuccess) {
			api.showBusyModal(busyTitle, busyDesc);
			return api.savePendingFormToUci(m).then(function() {
				var proxy = uci.get('prism_sb', 'config', 'github_proxy') || '';
				return api.action(actName, actArg || '', proxy);
			}).then(function(r) {
				return refreshStatusBox().then(function(stNow) {
					var ok = !!(r && r.ok !== false && !r.failed);
					var msg = ok
						? formatSuccess(r || {}, stNow || {})
						: ((r && (r.error || (r.failed ? (_('失败项：') + r.failed) : ''))) || _('下载或校验未通过，请检查自定义地址或网络连通性。'));
					api.showResultModal(ok ? (busyTitle + _('完成')) : (busyTitle + _('失败')), ok, msg);
				});
			}).catch(function(err) {
				api.showResultModal(_('更新请求异常'), false, String(err && err.message || err));
			});
		};

		var renderGeoTable = function(st) {
			st = st || {};
			var hasGeoIp = !!st.geodata_geoip;
			var hasGeoSite = !!st.geodata_geosite;
			var v4Cnt = Number(st.cn_v4_count || 0);
			var v6Cnt = Number(st.cn_v6_count || 0);
			var dpMode = st.dport_mode || uci.get('prism_sb', 'config', 'dport_mode') || 'all';

			return E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('规则集 (.srs) 与区域路由表状态')),
				E('table', { 'class': 'table' }, [
					E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td left', 'width': '22%' }, E('strong', {}, _('sing-box 规则集'))),
						E('td', { 'class': 'td left' }, [
							hasGeoIp
								? api.badge('success', 'geoip-cn.srs')
								: api.badge('warning', _('geoip-cn.srs 未就绪')),
							hasGeoSite
								? api.badge('success', 'geosite-cn.srs')
								: api.badge('warning', _('geosite-cn.srs 未就绪')),
							E('span', {}, _('磁盘占用：') + api.formatBytes(st.geodata_bytes || 0))
						])
					]),
					E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td left' }, E('strong', {}, _('区域直连地址集'))),
						E('td', { 'class': 'td left' }, [
							api.badge(v4Cnt > 0 ? 'success' : 'warning', _('IPv4 聚合段：') + v4Cnt + _(' 条')),
							api.badge(v6Cnt > 0 ? 'success' : 'neutral', _('IPv6 聚合段：') + v6Cnt + _(' 条')),
							api.badge('info', dportSummary(dpMode))
						])
					]),
					E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td left' }, E('strong', {}, _('立即同步更新'))),
						E('td', { 'class': 'td left' }, E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:6px;align-items:center;' }, [
							E('button', {
								'class': 'btn cbi-button cbi-button-action',
								'click': function(ev) {
									ev.preventDefault();
									runGeoUpdate(
										'update_geodata',
										'',
										_('更新规则集'),
										_('正在自动保存下方自定义地址并拉取 geoip-cn.srs / geosite-cn.srs …'),
										function(r, sNow) {
											return _('规则集已更新 ') + (r.updated || 0) + _(' 个') +
												(r.failed ? (_('，失败：') + r.failed) : '') +
												_('（当前总占用 ') + api.formatBytes(sNow.geodata_bytes || 0) + _('）。需重启服务后生效。');
										}
									);
								}
							}, _('更新 geoip-cn / geosite-cn 规则集')),
							E('button', {
								'class': 'btn cbi-button cbi-button-reload',
								'click': function(ev) {
									ev.preventDefault();
									runGeoUpdate(
										'update_chnroute',
										'both',
										_('更新区域地址表'),
										_('正在拉取区域 IPv4 与 IPv6 聚合路由表并热刷新内核集合…'),
										function(r, sNow) {
											return _('区域地址表更新完成：IPv4 共 ') + (r.v4_count || sNow.cn_v4_count || 0) +
												_(' 条，IPv6 共 ') + (r.v6_count || sNow.cn_v6_count || 0) + _(' 条。');
										}
									);
								}
							}, _('更新区域 IPv4 / IPv6 地址表'))
						]))
					])
				])
			]);
		};

		dom.content(geoTableWrap, renderGeoTable(latestSt));

		m = new form.Map('prism_sb', _('路由与规则集设置'),
			_('配置区域地址内核直连、目标端口策略、sing-box 规则集 (.srs) 地址源及分层 DNS 解析参数。'));

		var s = m.section(form.NamedSection, 'config', 'main', _('策略与数据源配置'));
		s.addremove = false;
		s.anonymous = true;

		s.tab('geodata', _('规则集与地址源'));
		s.tab('route', _('流量与目标端口策略'));
		s.tab('dns', _('DNS 解析与映射'));

		var o;

		/* Tab 1: Geodata & Custom URLs */
		o = s.taboption('geodata', form.Value, 'geoip_url', _('geoip-cn 规则集下载地址'),
			_('sing-box 二进制规则集（.srs），保存为 geodata/geoip-cn.srs，用于“区域 IP 直连”路由规则。留空使用 SagerNet/sing-geoip 默认源。'));
		o.optional = true;
		api.GEOIP_PRESETS.forEach(function(pair) {
			o.value(pair[0], pair[1]);
		});
		o.placeholder = _('留空使用默认源，或填写自定义 .srs 地址');
		o.validate = api.validateHttpUrlOpt;

		o = s.taboption('geodata', form.Value, 'geosite_url', _('geosite-cn 规则集下载地址'),
			_('sing-box 二进制规则集（.srs），保存为 geodata/geosite-cn.srs，用于区域域名走本地 DNS（不分配 Fake-IP）并直连。'));
		o.optional = true;
		api.GEOSITE_PRESETS.forEach(function(pair) {
			o.value(pair[0], pair[1]);
		});
		o.placeholder = _('留空使用默认源，或填写自定义 .srs 地址');
		o.validate = api.validateHttpUrlOpt;

		o = s.taboption('geodata', form.Value, 'chnroute_url', _('区域 IPv4 路由表下载地址'),
			_('用于生成内核 nftables 区域直连集合，命中流量保持硬件快转直通；留空使用默认聚合源。'));
		o.optional = true;
		api.CHN4_PRESETS.forEach(function(pair) {
			o.value(pair[0], pair[1]);
		});
		o.placeholder = _('留空使用默认源，或填写自定义 IPv4 CIDR 列表地址');
		o.validate = api.validateHttpUrlOpt;

		o = s.taboption('geodata', form.Value, 'chnroute6_url', _('区域 IPv6 前缀表下载地址'),
			_('用于生成 IPv6 区域直连集合；支持自定义聚合 CIDR 文本源。'));
		o.optional = true;
		api.CHN6_PRESETS.forEach(function(pair) {
			o.value(pair[0], pair[1]);
		});
		o.placeholder = _('留空使用默认源，或填写自定义 IPv6 CIDR 列表地址');
		o.validate = api.validateHttpUrlOpt;

		o = s.taboption('geodata', form.Flag, 'geo_auto_update', _('每日自动更新规则集'),
			_('开启后按“配置文件”页设定的整点自动拉取最新 geoip-cn / geosite-cn 规则集并重载服务。'));
		o.default = '0';

		/* Tab 2: Traffic & Destination Port Policy */
		o = s.taboption('route', form.Flag, 'override_enable', _('启用配置参数覆写'),
			_('开启后由本插件统一生成 log / dns / inbounds / route（前置规则）/ experimental，并合并 Profile 中的 outbounds、endpoints 与路由规则；关闭则完全按原始 JSON 运行（须自行保证 TUN 名称、端口与本页一致）。'));
		o.default = '1';

		o = s.taboption('route', form.Flag, 'bypass_cn', _('启用区域 IP 内核直连优化'),
			_('在进入核心前由 nftables 集合直接放行区域 IPv4/IPv6 地址，完整保留硬件流表与 NPU 线速转发。'));
		o.default = '1';

		o = s.taboption('route', form.ListValue, 'dport_mode', _('受管目标端口范围'),
			_('在“常用端口”或“自定义端口”模式下，非列表端口（如大流量 P2P 高位端口）将直接在内核层放行，不占用核心连接表。'));
		o.value('all', _('全端口接管（默认，适合全场景应用）'));
		o.value('common', _('仅常用 Web 与通讯端口（80 / 443 / 8080 / 8443 / 5228 等）'));
		o.value('custom', _('自定义受管目标端口列表'));
		o.default = 'all';

		o = s.taboption('route', form.DynamicList, 'proxy_dports', _('自定义受管目标端口'),
			_('填写需要进入路由核心的目标端口或端口范围（例如 80、443、8000-8080）。'));
		o.datatype = 'portrange';
		o.placeholder = '443';
		o.depends('dport_mode', 'custom');

		o = s.taboption('route', form.DynamicList, 'bypass_ports', _('直连豁免目标端口'),
			_('命中这些目标端口的 TCP/UDP 流量始终直连放行（例如 NTP 123 或特定实时业务端口；前 16 个单端口将同步下发至 NPU 硬件旁路表）。'));
		o.datatype = 'portrange';
		o.placeholder = '123';

		o = s.taboption('route', form.Flag, 'bypass_quic', _('抑制 UDP 443 (QUIC) 协议'),
			_('在 sing-box 路由中拒绝 UDP 443（QUIC），促使客户端回退为 TCP TLS；同时 UDP 443 也加入内核直连豁免与 NPU 旁路表（与原版行为一致）。'));
		o.default = '0';

		o = s.taboption('route', form.Flag, 'sniffer_enable', _('启用协议域名嗅探'),
			_('在路由规则前插入 sniff 动作，自动识别 TLS SNI / HTTP Host / QUIC / DNS 等协议，提升纯 IP 连接的域名规则匹配精度。'));
		o.default = '1';
		o.depends('override_enable', '1');

		o = s.taboption('route', form.DynamicList, 'custom_rules', _('自定义高优先级路由规则'),
			_('插入到 Profile 规则之前。支持 Clash 风格 TYPE,VALUE,POLICY（DOMAIN / DOMAIN-SUFFIX / DOMAIN-KEYWORD / DOMAIN-REGEX / DOMAIN-WILDCARD / IP-CIDR(6) / SRC-IP-CIDR / DST-PORT / SRC-PORT / NETWORK / PROCESS-NAME / GEOSITE / GEOIP / RULE-SET / IN-PORT；POLICY 为 DIRECT、REJECT、PROXY 或 Profile 中的出站 tag），也可直接写一行 sing-box 路由规则 JSON，例如 {"domain_suffix":["example.com"],"outbound":"direct"}。'));
		o.placeholder = 'DOMAIN-SUFFIX,internal.lan,DIRECT';
		o.depends('override_enable', '1');

		/* Tab 3: DNS */
		o = s.taboption('dns', form.Flag, 'dns_hijack', _('接管局域网 DNS 请求'),
			_('将局域网终端发往 53 端口的解析请求重定向至 sing-box DNS 入站（direct 入站 + hijack-dns）。'));
		o.default = '1';

		o = s.taboption('dns', form.Value, 'dns_port', _('内置 DNS 监听端口'));
		o.datatype = 'port';
		o.default = '1053';
		o.depends('override_enable', '1');

		o = s.taboption('dns', form.DynamicList, 'cn_dns', _('本地递归 DNS 服务器'),
			_('用于解析本地、直连及节点服务器域名的上游 DNS。支持 IP、udp:// tcp:// tls:// https:// h3:// quic:// 地址；sing-box 每个服务器单独成组，按列表顺序第一个为主用。'));
		o.placeholder = '223.5.5.5';
		o.depends('override_enable', '1');

		o = s.taboption('dns', form.DynamicList, 'proxy_dns', _('上游安全 DNS 服务器'),
			_('非 Fake-IP 查询（如非 A/AAAA 记录）的默认上游，经代理出站发送（DoH / DoT / H3）。'));
		o.placeholder = 'tls://8.8.8.8';
		o.depends('override_enable', '1');

		o = s.taboption('dns', form.Value, 'fakeip_v4', _('虚拟映射地址池 (IPv4)'));
		o.datatype = 'cidr4';
		o.default = '198.18.0.0/15';
		o.depends('override_enable', '1');

		o = s.taboption('dns', form.Value, 'fakeip_v6', _('虚拟映射地址池 (IPv6)'));
		o.datatype = 'cidr6';
		o.default = 'fc00::/18';
		o.depends('override_enable', '1');

		o = s.taboption('dns', form.DynamicList, 'fakeip_filter', _('真实 IP 解析豁免域名 (Fake-IP Filter)'),
			_('匹配的域名直接用本地 DNS 返回真实 IP，不分配 Fake-IP。支持 +.example.com（含子域）、*.example.com、ntp.*.com 通配与 geosite:xxx（需对应 .srs 已下载）。'));
		o.placeholder = '+.lan';
		o.depends('override_enable', '1');

		return m.render().then(function(formEl) {
			return E('div', {}, [ geoTableWrap, formEl ]);
		});
	}
});
