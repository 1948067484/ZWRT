'use strict';
'require view';
'require dom';
'require uci';
'require ui';
'require form';
'require prism_sb.api as api';

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('prism_sb'),
			api.listProfiles().catch(function() { return { profiles: [] }; }),
			api.status().catch(function() { return {}; })
		]).then(function(res) {
			var profInfo = res[1] || {};
			var activePath = uci.get('prism_sb', 'config', 'active_profile') ||
				profInfo.active_profile ||
				'/etc/prism-sb/profiles/default.json';
			return api.loadProfileText(activePath).then(function(loaded) {
				return {
					profInfo: profInfo,
					status: res[2] || {},
					activePath: activePath,
					initialText: (loaded && loaded.content) || ''
				};
			});
		});
	},

	render: function(ctx) {
		ctx = ctx || {};
		var profInfo = ctx.profInfo || {};
		var profiles = Array.isArray(profInfo.profiles) ? profInfo.profiles : [];
		var curPath = ctx.activePath || '/etc/prism-sb/profiles/default.json';
		var editorArea = null;
		var pathBadgeWrap = E('span', {});
		var fileInput = E('input', {
			'type': 'file',
			'accept': '.json,application/json',
			'style': 'display:none;'
		});

		var getSelectedProfilePath = function() {
			var inputEl = document.getElementById('widget.cbid.prism_sb.config.active_profile');
			if (inputEl && inputEl.value && inputEl.value.trim())
				return inputEl.value.trim();
			return uci.get('prism_sb', 'config', 'active_profile') || curPath;
		};

		var updateEditorMeta = function(pathStr, contentStr) {
			curPath = pathStr || curPath;
			var byteLen = new Blob([ contentStr || '' ]).size;
			dom.content(pathBadgeWrap, [
				api.badge('notice', curPath),
				api.badge(byteLen > 0 ? 'success' : 'warning',
					byteLen > 0 ? (_('大小：') + api.formatBytes(byteLen)) : _('空文件 / 尚未写入'))
			]);
		};

		var reloadEditorFromDisk = function(targetPath, showDoneModal) {
			var p = targetPath || getSelectedProfilePath();
			if (showDoneModal)
				api.showBusyModal(_('读取配置文件'), _('正在加载 ') + p + ' …');
			return api.loadProfileText(p).then(function(res) {
				var txt = (res && res.content) || '';
				if (editorArea)
					editorArea.value = txt;
				updateEditorMeta(p, txt);
				if (showDoneModal) {
					api.showResultModal(_('配置文件已载入'), true,
						_('已从 ') + p + _(' 读取 ') + api.formatBytes(new Blob([ txt ]).size) + _(' 内容。'));
				}
			}).catch(function(err) {
				if (showDoneModal)
					api.showResultModal(_('读取失败'), false, String(err && err.message || err));
			});
		};

		var m = new form.Map('prism_sb', _('配置文件管理'),
			_('管理本地 sing-box JSON 配置文件（Profile）与远程订阅同步。Profile 只需提供 outbounds / endpoints（可附带 route.rules、route.rule_set、route.final）；开启“配置参数覆写”时，日志、DNS、入站（TUN / TPROXY / mixed / DNS）、clash_api 与 cache_file 由本插件统一生成。'));

		var s = m.section(form.NamedSection, 'config', 'main', _('配置源与激活文件'));
		s.addremove = false;
		s.anonymous = true;

		var o;

		o = s.option(form.Value, 'active_profile', _('当前启用配置文件'),
			_('可从已有配置文件中选择，或输入 /etc/prism-sb/profiles/ 下的新文件名 (.json)。'));
		o.default = '/etc/prism-sb/profiles/default.json';
		o.rmempty = false;
		var seenPaths = {};
		profiles.forEach(function(item) {
			if (item && item.path && !seenPaths[item.path]) {
				seenPaths[item.path] = true;
				o.value(item.path, item.name + ' (' + api.formatBytes(item.bytes || 0) + ')');
			}
		});
		if (!seenPaths['/etc/prism-sb/profiles/default.json'])
			o.value('/etc/prism-sb/profiles/default.json', 'default.json');
		o.validate = function(section_id, value) {
			var v = String(value || '').trim();
			if (!/^\/etc\/prism-sb\/profiles\/[A-Za-z0-9._-]+\.json$/.test(v))
				return _('路径须位于 /etc/prism-sb/profiles/ 目录下并以 .json 结尾');
			return true;
		};

		o = s.option(form.Value, 'sub_url', _('远程配置源地址 (URL)'),
			_('推荐填写 sing-box JSON 订阅地址（原样使用）。也接受 Clash / mihomo YAML 订阅与 Base64 分享链接订阅（ss / vmess / vless / trojan / hysteria2 / tuic / socks），但只做轻量转换：仅转换节点，自动生成“Proxy”选择组与“Auto”测速组，原订阅的策略组与分流规则不会被转换，不支持的协议（如 snell、wireguard）会被跳过。'));
		o.optional = true;
		o.placeholder = _('填写标准 HTTP 或 HTTPS 远程配置链接');
		o.validate = api.validateHttpUrlOpt;

		o = s.option(form.Value, 'sub_ua', _('同步请求标识 (User-Agent)'),
			_('拉取远程订阅时发送的客户端标识。多数机场据此决定下发格式：sing-box 返回 sing-box JSON，clash.meta 返回 Clash YAML（将被轻量转换），v2rayN 返回 Base64 分享链接。'));
		o.default = 'sing-box';
		o.value('sing-box', 'sing-box (推荐，下发 JSON)');
		o.value('sing-box/1.14.8', 'sing-box/1.14.8');
		o.value('clash.meta', 'clash.meta (下发 YAML，轻量转换)');
		o.value('v2rayN/7.0', 'v2rayN (下发分享链接，轻量转换)');

		o = s.option(form.Flag, 'sub_auto_update', _('每日自动同步远程配置'),
			_('开启后在指定整点自动拉取远程配置并平滑重载运行服务。'));
		o.default = '0';

		o = s.option(form.Value, 'sub_update_hour', _('定时同步整点 (0-23 时)'));
		o.datatype = 'range(0,23)';
		o.default = '4';
		o.depends('sub_auto_update', '1');

		o = s.option(form.DummyValue, '_profile_actions', _('快捷同步与导入'));
		o.rawhtml = true;
		o.cfgvalue = function() {
			return E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:6px;align-items:center;' }, [
				fileInput,
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function(ev) {
						ev.preventDefault();
						api.showBusyModal(_('正在同步远程配置'), _('正在保存当前地址参数并从远程配置源下载校验，请稍候…'));
						api.savePendingFormToUci(m).then(function() {
							var proxy = uci.get('prism_sb', 'config', 'github_proxy') || '';
							return api.action('update_sub', '', proxy);
						}).then(function(res) {
							if (!res || res.ok === false) {
								api.showResultModal(_('远程配置同步失败'), false,
									(res && res.error) || _('请检查远程配置源地址、网络连接或证书状态。'));
								return;
							}
							var target = res.path || res.profile || getSelectedProfilePath();
							return reloadEditorFromDisk(target, false).then(function() {
								api.showResultModal(_('远程配置同步成功'), true,
									_('已更新配置文件：') + target +
									(res.bytes ? (_('（') + api.formatBytes(res.bytes) + _('）')) : '') +
									(res.format ? (_('，格式：') + res.format + _('，节点 ') + (res.nodes || 0) + _(' 个') + (res.skipped ? (_('（跳过不支持 ') + res.skipped + _(' 个）')) : '')) : '') +
									(res.reloaded ? _('，运行中服务已自动热重载。') : _('。')));
							});
						}).catch(function(err) {
							api.showResultModal(_('同步异常'), false, String(err && err.message || err));
						});
					}
				}, _('立即拉取远程配置')),
				E('button', {
					'class': 'btn cbi-button cbi-button-neutral',
					'click': function(ev) {
						ev.preventDefault();
						fileInput.value = '';
						fileInput.click();
					}
				}, _('导入本地 JSON 文件')),
				E('button', {
					'class': 'btn cbi-button cbi-button-neutral',
					'click': function(ev) {
						ev.preventDefault();
						reloadEditorFromDisk(getSelectedProfilePath(), true);
					}
				}, _('读取选中文件到编辑器')),
				E('button', {
					'class': 'btn cbi-button cbi-button-negative',
					'click': function(ev) {
						ev.preventDefault();
						var target = getSelectedProfilePath();
						api.showConfirmModal(
							_('删除配置文件'),
							_('确认永久删除配置文件 ') + target + _(' 吗？当前激活文件与 default.json 不可删除。'),
							_('确认删除'),
							function() {
								api.showBusyModal(_('正在删除'), _('正在移除配置文件…'));
								api.deleteProfile(target).then(function(res) {
									if (!res || res.ok === false) {
										api.showResultModal(_('删除失败'), false, (res && res.error) || _('无法删除指定配置文件。'));
										return;
									}
									var nextActive = res.active_profile || '/etc/prism-sb/profiles/default.json';
									uci.set('prism_sb', 'config', 'active_profile', nextActive);
									var inputEl = document.getElementById('widget.cbid.prism_sb.config.active_profile');
									if (inputEl)
										inputEl.value = nextActive;
									return reloadEditorFromDisk(nextActive, false).then(function() {
										api.showResultModal(_('已删除配置文件'), true,
											_('文件已移除，当前激活路径为：') + nextActive);
									});
								}).catch(function(err) {
									api.showResultModal(_('删除异常'), false, String(err && err.message || err));
								});
							}
						);
					}
				}, _('删除选中文件'))
			]);
		};

		fileInput.addEventListener('change', function(ev) {
			var file = ev.target.files && ev.target.files[0];
			if (!file)
				return;
			var reader = new FileReader();
			reader.onload = function(loadEv) {
				var content = String((loadEv.target && loadEv.target.result) || '');
				var target = getSelectedProfilePath();
				api.showBusyModal(_('正在导入配置文件'), _('正在上传并写入 ') + target + ' …');
				api.stageAndSaveProfileText(target, content, false).then(function(res) {
					if (!res || res.ok === false) {
						api.showResultModal(_('导入失败'), false, (res && res.error) || _('文件校验或写入未通过。'));
						return;
					}
					if (editorArea)
						editorArea.value = content;
					updateEditorMeta(target, content);
					api.showResultModal(_('本地配置导入成功'), true,
						_('已导入 ') + file.name + _(' 至 ') + target + _('（') + api.formatBytes(new Blob([ content ]).size) + _('）。'));
				}).catch(function(err) {
					api.showResultModal(_('导入异常'), false, String(err && err.message || err));
				});
			};
			reader.readAsText(file);
		});

		editorArea = E('textarea', {
			'class': 'cbi-input-textarea',
			'style': 'width:100%;font-family:monospace;font-size:12px;line-height:1.45;min-height:360px;',
			'rows': '20',
			'spellcheck': 'false',
			'placeholder': _('在此粘贴或编辑 sing-box JSON 配置（至少包含 "outbounds" 数组，例如节点、selector、urltest）…')
		}, ctx.initialText || '');

		editorArea.addEventListener('input', function() {
			updateEditorMeta(getSelectedProfilePath(), editorArea.value);
		});

		updateEditorMeta(curPath, ctx.initialText || '');

		var saveEditorAction = function(reloadAfter) {
			var target = getSelectedProfilePath();
			var content = editorArea ? editorArea.value : '';
			if (!content || !content.trim()) {
				api.showResultModal(_('内容为空'), false, _('编辑器内容为空，请先填写或导入有效的 sing-box JSON 配置。'));
				return;
			}
			try {
				JSON.parse(content);
			} catch (e) {
				api.showResultModal(_('JSON 语法错误'), false, String(e && e.message || e));
				return;
			}
			api.showBusyModal(
				reloadAfter ? _('保存并重载服务') : _('保存配置文件'),
				_('正在写入 ') + target + (reloadAfter ? _(' 并热重载运行配置…') : ' …')
			);
			api.savePendingFormToUci(m).then(function() {
				return api.stageAndSaveProfileText(target, content, reloadAfter);
			}).then(function(res) {
				if (!res || res.ok === false) {
					api.showResultModal(_('保存失败'), false, (res && res.error) || _('写入配置文件失败。'));
					return;
				}
				updateEditorMeta(target, content);
				api.showResultModal(
					reloadAfter ? _('已保存并生效') : _('配置文件已保存'),
					true,
					_('已成功写入 ') + target + _('（') + api.formatBytes(new Blob([ content ]).size) + _('）') +
					(reloadAfter ? _('，核心配置已完成同步。') : _('。'))
				);
			}).catch(function(err) {
				api.showResultModal(_('保存异常'), false, String(err && err.message || err));
			});
		};

		var editorSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('在线 JSON 配置编辑器')),
			E('div', {
				'style': 'display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px;align-items:center;margin-bottom:10px;'
			}, [
				pathBadgeWrap,
				E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:6px;' }, [
					E('button', {
						'class': 'btn cbi-button cbi-button-save',
						'click': function(ev) {
							ev.preventDefault();
							saveEditorAction(false);
						}
					}, _('仅保存文件')),
					E('button', {
						'class': 'btn cbi-button cbi-button-apply',
						'click': function(ev) {
							ev.preventDefault();
							saveEditorAction(true);
						}
					}, _('保存并热重载服务')),
					E('button', {
						'class': 'btn cbi-button cbi-button-neutral',
						'click': function(ev) {
							ev.preventDefault();
							var target = getSelectedProfilePath();
							var content = editorArea ? editorArea.value : '';
							api.showBusyModal(_('正在执行语法校验'), _('正在暂存并调用 sing-box check 校验合成后的运行配置…'));
							Promise.resolve(content && content.trim()
								? api.stageAndSaveProfileText(target, content, false)
								: null
							).then(function() {
								return api.validateProfile(target);
							}).then(function(res) {
								var ok = !!(res && res.ok);
								var detail = (res && (res.message || res.output || res.error)) || (ok ? _('配置文件语法与覆写合成校验通过。') : _('校验未通过，请检查节点参数或规则格式。'));
								api.showResultModal(
									ok ? _('配置校验通过') : _('配置校验未通过'),
									ok,
									E('pre', {
										'style': 'max-height:240px;overflow:auto;font-size:12px;white-space:pre-wrap;margin:6px 0 0 0;'
									}, detail)
								);
							}).catch(function(err) {
								api.showResultModal(_('校验异常'), false, String(err && err.message || err));
							});
						}
					}, _('校验配置 (sing-box check)'))
				])
			]),
			editorArea
		]);

		return m.render().then(function(formEl) {
			return E('div', {}, [ formEl, editorSection ]);
		});
	}
});
