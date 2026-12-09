'use strict';
'require view';
'require dom';
'require poll';
'require uci';
'require prism_sb.api as api';

/*
 * Prism-SB: ZTE ZX279133 SEC hardware crypto + NPU direct-TUN telemetry.
 * Reads GET /zxsec from the local sing-box clash_api (via rpcd, so the
 * controller secret never reaches the browser) and the NPU direct-TUN
 * counters from the prism-sb-mem ioctl bridge.
 */

var ALG_LABELS = [
	[ 'aes_gcm', 'AES-GCM' ],
	[ 'aes_ccm', 'AES-CCM' ],
	[ 'aes_ctr', 'AES-CTR' ],
	[ 'aes_cbc', 'AES-CBC' ],
	[ 'aes_ecb', 'AES-ECB' ],
	[ 'sm4', 'SM4' ],
	[ 'hmac', 'HMAC' ]
];

function num(v) {
	var n = Number(v || 0);
	return isFinite(n) ? n : 0;
}

function fmtInt(v) {
	return String(num(v)).replace(/\B(?=(\d{3})+(?!\d))/g, ',');
}

function kvTable(rows) {
	return E('table', { 'class': 'table' }, rows.map(function(r) {
		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left', 'width': '30%' }, E('strong', {}, r[0])),
			E('td', { 'class': 'td left' }, r[1])
		]);
	}));
}

function dirFallbacks(d) {
	d = d || {};
	return num(d.sw_fallback_short) + num(d.sw_fallback_oversize) + num(d.sw_fallback_slot_busy) +
		num(d.sw_fallback_closed) + num(d.sw_fallback_ioctl_err);
}

function renderDataplane(dp) {
	dp = dp || {};
	var head = E('tr', { 'class': 'tr table-titles' }, [
		E('th', { 'class': 'th' }, _('算法')),
		E('th', { 'class': 'th' }, _('方向')),
		E('th', { 'class': 'th' }, _('硬件 ops')),
		E('th', { 'class': 'th' }, _('硬件字节')),
		E('th', { 'class': 'th' }, _('软件 ops')),
		E('th', { 'class': 'th' }, _('软件字节')),
		E('th', { 'class': 'th' }, _('回落次数'))
	]);
	var rows = [ head ];
	var any = false;
	ALG_LABELS.forEach(function(pair) {
		var a = dp[pair[0]] || {};
		[ 'tx', 'rx' ].forEach(function(dir) {
			var d = a[dir] || {};
			var total = num(d.hw_ops) + num(d.sw_ops) + dirFallbacks(d);
			if (!total)
				return;
			any = true;
			rows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, pair[1]),
				E('td', { 'class': 'td' }, dir.toUpperCase()),
				E('td', { 'class': 'td' }, fmtInt(d.hw_ops)),
				E('td', { 'class': 'td' }, api.formatBytes(d.hw_bytes)),
				E('td', { 'class': 'td' }, fmtInt(d.sw_ops)),
				E('td', { 'class': 'td' }, api.formatBytes(d.sw_bytes)),
				E('td', { 'class': 'td' }, fmtInt(dirFallbacks(d)))
			]));
		});
	});
	if (!any)
		rows.push(E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td', 'colspan': '7' }, _('暂无加解密计数（尚无经过 SEC 路径的连接，或硬件未启用）。'))
		]));
	var b = dp.batch || {};
	return E('div', {}, [
		E('table', { 'class': 'table' }, rows),
		E('p', { 'style': 'margin-top:6px;' }, [
			api.badge('info', _('批量提交 ') + fmtInt(b.submits)),
			api.badge('info', _('总 ops ') + fmtInt(b.total_ops)),
			api.badge('info', _('合并批次 ') + fmtInt(b.coalesced_batches)),
			api.badge('info', _('合并 ops ') + fmtInt(b.coalesced_ops)),
			api.badge('info', _('最大批量 ') + fmtInt(b.max_batch_size))
		])
	]);
}

function renderQuic(z) {
	var q = z.quic;
	var borrow = (z.dataplane || {}).borrow;
	var rows = [];
	if (borrow) {
		rows.push([ _('SEC 接收借用：获取 / 释放 / 活动'), fmtInt(borrow.acquired) + ' / ' + fmtInt(borrow.released) + ' / ' + fmtInt(borrow.active) ]);
		rows.push([ _('SEC 接收借用字节'), api.formatBytes(borrow.bytes) ]);
	}
	if (q) {
		rows.push([ _('QUIC 活动 / 累计分配 / 释放硬件 AEAD'), fmtInt(q.active_hw_aeads) + ' / ' + fmtInt(q.allocated_hw_aeads) + ' / ' + fmtInt(q.released_hw_aeads) ]);
		rows.push([ _('QUIC AES-128 / AES-256 / ChaCha 套件方向'), fmtInt(q.aes128_key_directions) + ' / ' + fmtInt(q.aes256_key_directions) + ' / ' + fmtInt(q.chacha_key_directions) ]);
		rows.push([ _('QUIC 普通 SEC AEAD 解密 / 加密包（不含 TX arena）'), fmtInt(q.sec_aead_open_packets) + ' / ' + fmtInt(q.sec_aead_seal_packets) ]);
		rows.push([ _('QUIC 普通 SEC AEAD 解密 / 加密字节（不含 TX arena）'), api.formatBytes(q.sec_aead_open_bytes) + ' / ' + api.formatBytes(q.sec_aead_seal_bytes) ]);
		rows.push([ _('QUIC 密钥更新'), fmtInt(q.key_updates) ]);
		if (q.sec_batch_prepared_packets != null)
			rows.push([ _('QUIC 批量预处理 / 消费包'), fmtInt(q.sec_batch_prepared_packets) + ' / ' + fmtInt(q.sec_batch_consumed_packets) ]);
		if (q.stream_borrow_readers != null)
			rows.push([ _('Hysteria 2 流借用读取器'), fmtInt(q.stream_borrow_readers) ]);
		if (q.sec_tx_arena) {
			var a = q.sec_tx_arena;
			rows.push([ _('TX arena 获取 / 释放 / 活动'), fmtInt(a.acquired) + ' / ' + fmtInt(a.released) + ' / ' + fmtInt(a.active) ]);
			rows.push([ _('TX arena 加密包 / 批次 / 失败'), fmtInt(a.packets) + ' / ' + fmtInt(a.batches) + ' / ' + fmtInt(a.failed) ]);
		}
	}
	return E('div', { 'class': 'cbi-section' }, [
		E('h3', {}, _('QUIC SEC 与借用内存')),
		rows.length ? kvTable(rows) : E('p', {}, _('当前核心未提供 QUIC / 借用内存遥测。旧核心仍可正常使用。')),
		E('p', { 'style': 'opacity:.8;' }, _('套件方向数不代表硬件执行次数；ChaCha 不属于 SEC AES 卸载。计数为 0 不等于功能不受支持，请结合流量、环境参数和硬件计数判断。'))
	]);
}

function renderQuicSettings(st) {
	var names = [ [ 'quic_rx_batch', 'QUIC RX batch' ], [ 'quic_stream_borrow', _('下载：STREAM 缓冲借用＋批量交付') ], [ 'quic_tx_arena', _('上传：SEC arena 组包＋批量加密') ] ];
	var active = st.quic_runtime || {};
	var saved = st.quic_config || {};
	return E('div', { 'class': 'cbi-section' }, [
		E('h3', {}, _('QUIC 实验参数（配置 / 运行进程）')),
		kvTable(names.map(function(pair) {
			var configured = saved[pair[0]] ? _('开') : _('关');
			var runtime = !st.running ? _('未运行') : (!active.readable ? _('无法读取') : (active[pair[0]] ? _('已传入') : _('未传入')));
			return [ pair[1], configured + ' / ' + runtime ];
		})),
		E('p', { 'style': 'opacity:.8;' }, _('这些开关默认关闭，位于“基本设置 → 接口与高级参数”。需要匹配的定制核心与 SEC 驱动，修改后保存并应用；传入环境参数不代表硬件路径已执行。'))
	]);
}

function renderZxsec(res, st) {
	st = st || {};
	if (!res || res.ok === false || !res.zxsec) {
		return E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('SEC 硬件加密卸载 (/zxsec)')),
			E('p', {}, [
				api.badge('warning', _('不可用')),
				E('span', {}, (res && res.error) || _('sing-box 未运行或 clash_api 未就绪。'))
			]),
			E('p', { 'style': 'opacity:.8;' },
				st.sec_dev_present
					? _('检测到 /dev/zx279133-sec，启动服务后即可查看计数。')
					: _('未检测到 /dev/zx279133-sec：本机型无 SEC 引擎时 sing-box 自动全部走软件加密。'))
		]);
	}

	var z = res.zxsec;
	var dev = z.device || null;
	var ses = z.sessions || {};
	var tls = z.tls || {};

	var stateBadges = [
		z.enabled ? api.badge('success', _('硬件卸载已启用')) : api.badge('neutral', _('硬件卸载未启用')),
		z.disabled_by_env ? api.badge('warning', _('已被环境变量关闭 (NPU 与硬件加速开关为关)')) : '',
		z.ktls_available ? api.badge('info', _('内核 kTLS 可用')) : '',
		z.aes_priority_preferred ? api.badge('info', _('TLS 套件优先 AES')) : ''
	];

	var devRows = dev ? [
		[ _('设备'), (dev.path || '-') + '  (ABI v' + (dev.abi_version != null ? dev.abi_version : '?') + ')' ],
		[ _('队列'), (dev.queue_mode || ('Q' + (dev.queue_id || 0))) ],
		[ _('会话槽'), fmtInt(dev.slots) + _(' 个 × ') + fmtInt(dev.slot_kib) + ' KiB' + _('（arena ') + fmtInt(dev.arena_kib) + ' KiB）' ],
		[ _('最大会话'), fmtInt(dev.max_sessions) ],
		[ _('硬件最小报文'), fmtInt(dev.min_hw_bytes) + ' B' ],
		[ _('支持算法'), (dev.algorithms || []).join(', ') + '  (' + (dev.alg_mask || '-') + ')' ]
	] : [
		[ _('设备'), _('未探测到 SEC 设备 (/dev/zx279133-sec)') ]
	];

	var sesRows = [
		[ _('活动硬件会话'), fmtInt(ses.active_sessions) ],
		[ _('累计分配 / 释放'), fmtInt(ses.total_allocated) + ' / ' + fmtInt(ses.total_released) ],
		[ _('槽位不足回落 (ENOSPC)'), fmtInt(ses.enospc_fallbacks) ],
		[ _('分配明细'), 'GCM ' + fmtInt(ses.alloc_aes_gcm) + ' · CCM ' + fmtInt(ses.alloc_aes_ccm) +
			' · CTR ' + fmtInt(ses.alloc_aes_ctr) + ' · CBC ' + fmtInt(ses.alloc_aes_cbc) + ' · HMAC ' + fmtInt(ses.alloc_hmac) ]
	];

	var tlsRows = [
		[ _('TLS 升级尝试'), fmtInt(tls.upgrade_attempts) ],
		[ _('升级成功'), 'GCM ' + fmtInt(tls.upgrade_ok_gcm) + ' · CBC ' + fmtInt(tls.upgrade_ok_cbc) ],
		[ _('跳过原因'), _('非硬件套件 ') + fmtInt(tls.skip_non_hw_suite) + ' · ' + _('不支持类型 ') + fmtInt(tls.skip_unsupported_type) +
			' · ' + _('密钥提取失败 ') + fmtInt(tls.skip_key_extract) + ' · ENOSPC ' + fmtInt(tls.skip_enospc) +
			' · ' + _('已禁用 ') + fmtInt(tls.skip_disabled) ],
		[ _('KeyUpdate 重新升级 / 失败'), fmtInt(tls.key_update_reupgrades) + ' / ' + fmtInt(tls.key_update_failures) ],
		[ _('Vision 直连释放 TX / RX'), fmtInt(tls.vision_direct_tx_releases) + ' / ' + fmtInt(tls.vision_direct_rx_releases) ]
	];

	return E('div', {}, [
		E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('SEC 硬件加密卸载 (/zxsec)')),
			E('p', {}, stateBadges),
			kvTable(devRows)
		]),
		E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('会话与 TLS 升级')),
			kvTable(sesRows.concat(tlsRows))
		]),
		E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('数据面计数（按算法）')),
			renderDataplane(z.dataplane)
		]),
		renderQuic(z)
	]);
}

function renderNpu(st) {
	st = st || {};
	var npu = api.parseKvLine(st.npu_tun || '');
	var hw = st.hw || {};
	var sec = hw.sec || {};
	if (!st.npu_tun) {
		return E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('NPU 直通 TUN')),
			E('p', {}, [ api.badge('neutral', _('NPU 直通接口不可用（非 ZX279133 或未加载 kmod-npu-tun）')) ])
		]);
	}
	return E('div', { 'class': 'cbi-section' }, [
		E('h3', {}, _('NPU 直通 TUN (') + (st.tun_device || 'prismsb0') + ')'),
		E('p', {}, [
			npu.enabled === '1' ? api.badge('success', _('已启用')) : api.badge('neutral', _('未启用')),
			npu.active === '1' ? api.badge('success', _('活动')) : api.badge('neutral', _('空闲')),
			npu.route === '1' ? api.badge('info', _('FIB 路由直通')) : '',
			npu.ppu_armed === '1' ? api.badge('info', _('PPU 已布防')) : '',
			sec.available ? api.badge('info', _('SEC 队列 Q') + (sec.queue_id != null ? sec.queue_id : 0)) : ''
		]),
		kvTable([
			[ _('直灌报文 / 字节'), fmtInt(npu.rx_xmit_packets) + ' / ' + api.formatBytes(npu.rx_xmit_bytes) ],
			[ _('路由命中 / 旁路命中'), fmtInt(npu.rx_route_hits) + ' / ' + fmtInt(npu.rx_bypass_hits) ],
			[ _('校验和有效'), fmtInt(npu.rx_csum_valid) ],
			[ _('环形队列丢弃 / 软件回落'), fmtInt(npu.rx_ring_drops) + ' / ' + fmtInt(npu.rx_fallbacks) ]
		])
	]);
}

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('prism_sb'),
			api.status().catch(function() { return {}; }),
			api.zxsec().catch(function(e) { return { ok: false, error: String(e && e.message || e) }; })
		]);
	},

	render: function(res) {
		var st = (res && res[1]) || {};
		var zx = (res && res[2]) || {};
		var npuWrap = E('div', {});
		var secWrap = E('div', {});
		var busy = false;

		var refresh = function() {
			if (busy)
				return Promise.resolve();
			busy = true;
			return Promise.all([
				api.status().catch(function() { return st; }),
				api.zxsec().catch(function(e) { return { ok: false, error: String(e && e.message || e) }; })
			]).then(function(r) {
				st = r[0] || {};
				dom.content(npuWrap, E('div', {}, [ renderNpu(st), renderQuicSettings(st) ]));
				dom.content(secWrap, renderZxsec(r[1], st));
			}).finally(function() {
				busy = false;
			});
		};

		dom.content(npuWrap, E('div', {}, [ renderNpu(st), renderQuicSettings(st) ]));
		dom.content(secWrap, renderZxsec(zx, st));
		poll.add(refresh, 5);

		var toolbar = E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:6px;margin-bottom:10px;' }, [
			E('button', {
				'class': 'btn cbi-button cbi-button-neutral',
				'click': function(ev) {
					ev.preventDefault();
					refresh();
				}
			}, _('立即刷新')),
			E('button', {
				'class': 'btn cbi-button cbi-button-negative',
				'click': function(ev) {
					ev.preventDefault();
					api.showConfirmModal(_('重置 SEC 计数'), _('确认将 /zxsec 的累计计数清零吗？（POST /zxsec/reset，不影响活动会话）'), _('确认重置'), function() {
						api.showBusyModal(_('重置计数'), _('正在调用 /zxsec/reset …'));
						api.zxsecReset().then(function(r) {
							var ok = !!(r && r.ok !== false);
							return refresh().then(function() {
								api.showResultModal(ok ? _('计数已重置') : _('重置失败'), ok,
									ok ? _('SEC 累计计数已清零。') : ((r && r.error) || _('clash_api 不可达。')));
							});
						}).catch(function(err) {
							api.showResultModal(_('请求异常'), false, String(err && err.message || err));
						});
					});
				}
			}, _('重置 SEC 计数'))
		]);

		return E('div', {}, [
			E('h2', {}, _('SEC 硬件加密与 NPU 直通')),
			E('div', { 'class': 'cbi-map-descr' },
				_('数据来自 sing-box ZTE 定制核心的 clash_api /zxsec（与 mihomo-zte 相同 JSON 结构）及 NPU 直通 TUN 计数，每 5 秒刷新。只有 enabled 为真且硬件 ops 持续增长，才说明连接确实在使用 SEC 硬件。')),
			toolbar,
			npuWrap,
			secWrap
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
