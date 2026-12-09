#!/usr/bin/ucode
// SPDX-License-Identifier: MIT
// Prism-SB: sing-box 1.14 runtime configuration generator and profile helpers.
// Ported from luci-app-prism (fxfall / lecheng2018, MIT) mihomo YAML mixin.
//
// Usage:
//   prism-sb-gen.uc gen <profile.json> <out.json> [uci_confdir]
//   prism-sb-gen.uc check-profile <profile.json>
//   prism-sb-gen.uc convert-sub <downloaded_file> <out.json>
//   prism-sb-gen.uc proxy-tag <profile.json>

'use strict';

import * as fs from 'fs';

const PKG = 'prism_sb';
const TUN_ADDR4 = '172.19.0.1/30';
const TUN_ADDR6 = 'fdfe:dcba:9876::1/126';

function die(msg) {
	warn('prism-sb-gen: ' + msg + '\n');
	exit(1);
}

function is_obj(v) { return type(v) == 'object'; }
function is_arr(v) { return type(v) == 'array'; }

function as_list(v) {
	if (v == null || v === '')
		return [];
	if (is_arr(v))
		return filter(v, (x) => x != null && x !== '');
	return [ v ];
}

function uniq(arr) {
	let seen = {}, out = [];
	for (let v in arr) {
		let k = sprintf('%J', v);
		if (!seen[k]) {
			seen[k] = true;
			push(out, v);
		}
	}
	return out;
}

function read_json_file(path) {
	let raw = fs.readfile(path);
	if (raw == null)
		return null;
	raw = replace(raw, /^\xef\xbb\xbf/, '');
	let doc = null;
	try {
		doc = json(raw);
	}
	catch (e) {
		return null;
	}
	return doc;
}

function write_file_atomic(path, content) {
	let tmp = path + '.tmp.' + time();
	if (fs.writefile(tmp, content) == null)
		return false;
	if (!fs.rename(tmp, path)) {
		fs.unlink(tmp);
		return false;
	}
	return true;
}

/* ------------------------------------------------------------------ */
/* UCI                                                                */
/* ------------------------------------------------------------------ */

function load_uci(confdir) {
	let uci = require('uci');
	let c = confdir ? uci.cursor(confdir) : uci.cursor();
	let s = c.get_all(PKG, 'config') || {};
	let acl = [];
	c.foreach(PKG, 'acl_rule', (r) => { push(acl, r); });
	return { s: s, acl: acl };
}

function cfg_str(C, k, def) {
	let v = C.s[k];
	if (is_arr(v))
		v = join(' ', v);
	return (v == null || v === '') ? def : '' + v;
}

function cfg_bool(C, k, def) {
	let v = cfg_str(C, k, def ? '1' : '0');
	return (v == '1' || v == 'true' || v == 'yes' || v == 'on');
}

function cfg_int(C, k, def) {
	let v = int(cfg_str(C, k, '' + def));
	return (v == null || v != v) ? def : v;
}

function cfg_list(C, k) {
	return as_list(C.s[k]);
}

/* ------------------------------------------------------------------ */
/* Helpers: addresses, DNS URLs, mihomo-style domain wildcards        */
/* ------------------------------------------------------------------ */

function valid_v4(addr) {
	let m = match(addr, /^([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)$/);
	if (!m)
		return false;
	for (let i = 1; i <= 4; i++)
		if (int(m[i]) > 255)
			return false;
	return true;
}

function valid_v6(addr) {
	return !!match(addr, /^[0-9A-Fa-f:.]+$/) && index(addr, ':') >= 0 && addr != '::';
}

function is_private_v4(a) {
	return !!match(a, /^(127\.|0\.|10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2[0-9]|3[01])\.)/);
}

function is_private_v6(a) {
	let l = lc(a);
	return l == '::1' || !!match(l, /^fe[89ab][0-9a-f]:/) || !!match(l, /^f[cd][0-9a-f][0-9a-f]:/);
}

// Mirrors normalize_acl_cidr_token in prism-sb-ctl for WAN-scope rules.
function norm_cidr(raw, scope) {
	raw = trim('' + raw);
	if (raw === '' || match(raw, /['"\\$`;&|<> \t]/))
		return null;
	let parts = split(raw, '/');
	if (length(parts) > 2)
		return null;
	let addr = parts[0], pfx = (length(parts) == 2) ? parts[1] : null;
	if (index(addr, ':') >= 0) {
		if (!valid_v6(addr))
			return null;
		if (pfx != null && (!match(pfx, /^[0-9]+$/) || int(pfx) < 1 || int(pfx) > 128))
			return null;
		if (scope == 'wan' && is_private_v6(addr))
			return null;
		return { fam: 6, cidr: pfx != null ? raw : addr + '/128' };
	}
	if (!valid_v4(addr) || addr == '0.0.0.0')
		return null;
	if (pfx != null && (!match(pfx, /^[0-9]+$/) || int(pfx) < 1 || int(pfx) > 32))
		return null;
	if (scope == 'wan' && is_private_v4(addr))
		return null;
	return { fam: 4, cidr: pfx != null ? raw : addr + '/32' };
}

function is_ip_literal(h) {
	return valid_v4(h) || valid_v6(h);
}

// Parse a DNS upstream in mihomo / sing-box URL style into a sing-box
// 1.12+ "new format" server object. Returns null for unsupported input.
function parse_dns_server(raw, tag) {
	let s = trim('' + raw);
	s = replace(s, /#.*$/, '');
	if (s === '')
		return null;

	if (s == 'system' || s == 'local' || s == 'local://')
		return { type: 'local', tag: tag };
	if (match(s, /^dhcp:\/\//)) {
		let ifn = substr(s, 7);
		let o = { type: 'dhcp', tag: tag };
		if (ifn !== '' && ifn != 'auto' && ifn != 'system')
			o.interface = ifn;
		return o;
	}

	let scheme = 'udp', rest = s;
	let m = match(s, /^([A-Za-z0-9+]+):\/\/(.*)$/);
	if (m) {
		scheme = lc(m[1]);
		rest = m[2];
	}
	let path = null;
	let slash = index(rest, '/');
	if (slash >= 0) {
		path = substr(rest, slash);
		rest = substr(rest, 0, slash);
	}
	let host = rest, port = null;
	let m6 = match(rest, /^\[([^]]+)\](:([0-9]+))?$/);
	if (m6) {
		host = m6[1];
		if (m6[3])
			port = int(m6[3]);
	}
	else {
		let mp = match(rest, /^([^:]+):([0-9]+)$/);
		if (mp) {
			host = mp[1];
			port = int(mp[2]);
		}
		else if (index(rest, ':') >= 0 && valid_v6(rest)) {
			host = rest;
		}
	}
	if (host === '')
		return null;

	let typ = null;
	switch (scheme) {
	case 'udp': typ = 'udp'; break;
	case 'tcp': typ = 'tcp'; break;
	case 'tls': case 'dot': typ = 'tls'; break;
	case 'https': case 'doh': typ = 'https'; break;
	case 'h3': case 'http3': typ = 'h3'; break;
	case 'quic': case 'doq': typ = 'quic'; break;
	default: return null;
	}
	let o = { type: typ, tag: tag, server: host };
	if (port != null)
		o.server_port = port;
	if ((typ == 'https' || typ == 'h3') && path != null && path != '/dns-query')
		o.path = path;
	return o;
}

function regex_escape(s) {
	let out = '';
	for (let i = 0; i < length(s); i++) {
		let c = substr(s, i, 1);
		out += (index('.^$*+?()[]{}|\\/-', c) >= 0) ? '\\' + c : c;
	}
	return out;
}

// Convert one mihomo fake-ip-filter style pattern into sing-box rule fields.
// Supports "+.example.com", ".example.com", "*.example.com", "ntp.*.com",
// plain domains, and "geosite:xxx" (resolved by the caller).
function domain_pattern_into(acc, pat) {
	pat = trim('' + pat);
	if (pat === '')
		return;
	if (match(pat, /^geosite:/i)) {
		push(acc.geosite, lc(substr(pat, 8)));
		return;
	}
	if (substr(pat, 0, 2) == '+.') {
		push(acc.domain_suffix, substr(pat, 2));
		return;
	}
	if (substr(pat, 0, 1) == '.') {
		push(acc.domain_suffix, pat);
		return;
	}
	if (index(pat, '*') < 0 && index(pat, '+') < 0) {
		push(acc.domain, pat);
		return;
	}
	// mihomo: '*' matches exactly one label, '+' prefix handled above
	let labels = split(pat, '.');
	let re = [];
	for (let l in labels) {
		if (l == '*')
			push(re, '[^.]+');
		else if (l == '+')
			push(re, '(?:.+)');
		else
			push(re, regex_escape(l));
	}
	push(acc.domain_regex, '^' + join('\\.', re) + '$');
}

function new_domain_acc() {
	return { domain: [], domain_suffix: [], domain_regex: [], geosite: [] };
}

/* ------------------------------------------------------------------ */
/* Profile inspection                                                 */
/* ------------------------------------------------------------------ */

const NON_PROXY_TYPES = { direct: true, block: true, dns: true, selector: false, urltest: false };

function outbound_tags(prof) {
	let tags = [];
	for (let o in as_list(prof.outbounds))
		if (is_obj(o) && o.tag)
			push(tags, o.tag);
	for (let e in as_list(prof.endpoints))
		if (is_obj(e) && e.tag)
			push(tags, e.tag);
	return tags;
}

function pick_proxy_tag(prof) {
	let tags = outbound_tags(prof);
	let fin = is_obj(prof.route) ? prof.route.final : null;
	let obs = filter(as_list(prof.outbounds), is_obj);
	let direct_tags = map(filter(obs, (o) => o.type == 'direct' || o.type == 'block'), (o) => o.tag);

	if (fin && index(tags, fin) >= 0 && index(direct_tags, fin) < 0)
		return fin;
	for (let t in [ 'selector', 'urltest' ])
		for (let o in obs)
			if (o.type == t && o.tag)
				return o.tag;
	for (let o in obs)
		if (o.tag && !exists(NON_PROXY_TYPES, o.type))
			return o.tag;
	for (let e in as_list(prof.endpoints))
		if (is_obj(e) && e.tag)
			return e.tag;
	return 'direct';
}

function profile_ok(prof) {
	if (!is_obj(prof))
		return 'profile is not a JSON object';
	if (prof.outbounds != null && !is_arr(prof.outbounds))
		return '"outbounds" must be an array';
	if (prof.endpoints != null && !is_arr(prof.endpoints))
		return '"endpoints" must be an array';
	if (!length(as_list(prof.outbounds)) && !length(as_list(prof.endpoints)))
		return 'profile has no "outbounds" / "endpoints"';
	return null;
}

/* ------------------------------------------------------------------ */
/* Custom rules: Clash "TYPE,VALUE,POLICY" or raw sing-box JSON rule  */
/* ------------------------------------------------------------------ */

function policy_action(pol, tags) {
	let p = trim(pol || '');
	let u = uc(p);
	if (u == 'DIRECT')
		return { outbound: 'direct' };
	if (u == 'REJECT' || u == 'REJECT-DROP' || u == 'BLOCK')
		return { action: 'reject' };
	if (u == 'PROXY' && index(tags, p) < 0)
		return { outbound: '__PROXY__' };
	if (index(tags, p) >= 0)
		return { outbound: p };
	return null;
}

function convert_custom_rule(line, tags, ctx) {
	let s = trim('' + line);
	s = replace(s, /^-[ \t]+/, '');
	if ((substr(s, 0, 1) == '"' && substr(s, -1) == '"') || (substr(s, 0, 1) == "'" && substr(s, -1) == "'"))
		s = substr(s, 1, length(s) - 2);
	if (s === '')
		return null;

	if (substr(s, 0, 1) == '{') {
		let o = null;
		try { o = json(s); } catch (e) { o = null; }
		if (!is_obj(o)) {
			push(ctx.warnings, 'invalid JSON custom rule ignored: ' + s);
			return null;
		}
		/* map policy names the same way as text rules: PROXY / DIRECT /
		 * REJECT aliases, otherwise the outbound must exist in the profile,
		 * else sing-box aborts at startup ("outbound not found"). */
		if (type(o.outbound) == 'string') {
			let act = policy_action(o.outbound, tags);
			if (act == null) {
				push(ctx.warnings, 'custom rule policy not found in profile outbounds: ' + s);
				return null;
			}
			delete o.outbound;
			for (let k, v in act)
				o[k] = v;
		}
		return o;
	}

	let f = map(split(s, ','), (x) => trim(x));
	let typ = uc(f[0]);
	if (typ == 'MATCH' || typ == 'FINAL') {
		push(ctx.warnings, 'MATCH custom rule ignored (use route final / mode instead)');
		return null;
	}
	if (length(f) < 3) {
		push(ctx.warnings, 'custom rule needs TYPE,VALUE,POLICY: ' + s);
		return null;
	}
	let val = f[1];
	let act = policy_action(f[2], tags);
	if (act == null) {
		push(ctx.warnings, 'custom rule policy not found in profile outbounds: ' + s);
		return null;
	}
	let r = {};
	switch (typ) {
	case 'DOMAIN': r.domain = [ val ]; break;
	case 'DOMAIN-SUFFIX': r.domain_suffix = [ val ]; break;
	case 'DOMAIN-KEYWORD': r.domain_keyword = [ val ]; break;
	case 'DOMAIN-REGEX': r.domain_regex = [ val ]; break;
	case 'DOMAIN-WILDCARD': {
		let acc = new_domain_acc();
		domain_pattern_into(acc, val);
		for (let k in [ 'domain', 'domain_suffix', 'domain_regex' ])
			if (length(acc[k]))
				r[k] = acc[k];
		break;
	}
	case 'IP-CIDR': case 'IP-CIDR6': r.ip_cidr = [ val ]; break;
	case 'SRC-IP-CIDR': r.source_ip_cidr = [ val ]; break;
	case 'DST-PORT':
		if (index(val, '-') >= 0) r.port_range = [ replace(val, '-', ':') ];
		else r.port = [ int(val) ];
		break;
	case 'SRC-PORT':
		if (index(val, '-') >= 0) r.source_port_range = [ replace(val, '-', ':') ];
		else r.source_port = [ int(val) ];
		break;
	case 'NETWORK': r.network = [ lc(val) ]; break;
	case 'PROCESS-NAME': r.process_name = [ val ]; break;
	case 'GEOSITE': {
		let tag = 'geosite-' + lc(val);
		push(ctx.want_sets, { tag: tag, kind: 'geosite', name: lc(val) });
		r.rule_set = [ tag ];
		break;
	}
	case 'GEOIP': {
		if (lc(val) == 'lan' || lc(val) == 'private') {
			r.ip_is_private = true;
		}
		else {
			let tag = 'geoip-' + lc(val);
			push(ctx.want_sets, { tag: tag, kind: 'geoip', name: lc(val) });
			r.rule_set = [ tag ];
		}
		break;
	}
	case 'RULE-SET': r.rule_set = [ val ]; break;
	case 'IN-PORT': r.inbound = [ val ]; break;
	default:
		push(ctx.warnings, 'unsupported custom rule type ' + typ + ': ' + s);
		return null;
	}
	for (let k, v in act)
		r[k] = v;
	return r;
}

/* ------------------------------------------------------------------ */
/* Runtime config generation                                          */
/* ------------------------------------------------------------------ */

const SRS_URLS = {
	geosite: 'https://testingcf.jsdelivr.net/gh/SagerNet/sing-geosite@rule-set/geosite-%s.srs',
	geoip: 'https://testingcf.jsdelivr.net/gh/SagerNet/sing-geoip@rule-set/geoip-%s.srs'
};

function rule_set_entry(ctx, want) {
	let local = ctx.storage + '/geodata/' + want.tag + '.srs';
	if (fs.access(local, 'r'))
		return { type: 'local', tag: want.tag, format: 'binary', path: local };
	// Remote fallback only for sets explicitly referenced by custom rules.
	let url = sprintf(SRS_URLS[want.kind], want.name);
	if (ctx.gh_proxy) {
		url = (want.kind == 'geosite')
			? sprintf('%s/https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-%s.srs', ctx.gh_proxy, want.name)
			: sprintf('%s/https://raw.githubusercontent.com/SagerNet/sing-geoip/rule-set/geoip-%s.srs', ctx.gh_proxy, want.name);
	}
	return { type: 'remote', tag: want.tag, format: 'binary', url: url, download_detour: 'direct', update_interval: '1d' };
}

function fix_legacy_rule(r, legacy) {
	if (!is_obj(r))
		return r;
	if (r.outbound && legacy[r.outbound] && (r.action == null || r.action == 'route')) {
		let n = {};
		for (let k, v in r)
			if (k != 'outbound')
				n[k] = v;
		n.action = legacy[r.outbound];
		return n;
	}
	return r;
}

function log_level(v) {
	switch (v) {
	case 'silent': return null;
	case 'error': return 'error';
	case 'info': return 'info';
	case 'debug': return 'debug';
	case 'trace': return 'trace';
	default: return 'warn';
	}
}

function ui_download_url(ui_type, proxy) {
	let u = (ui_type == 'zashboard')
		? 'https://github.com/Zephyruso/zashboard/releases/latest/download/dist-no-fonts.zip'
		: 'https://github.com/MetaCubeX/metacubexd/archive/refs/heads/gh-pages.zip';
	return proxy ? (proxy + '/' + u) : u;
}

function gen(profile_path, out_path, confdir) {
	let C = load_uci(confdir);
	let prof = read_json_file(profile_path);
	let perr = profile_ok(prof);
	if (perr)
		die(profile_path + ': ' + perr);

	if (!cfg_bool(C, 'override_enable', true)) {
		if (!write_file_atomic(out_path, sprintf('%.2J\n', prof)))
			die('cannot write ' + out_path);
		return;
	}

	let mode = cfg_str(C, 'mode', 'rule');
	if (mode != 'global' && mode != 'direct')
		mode = 'rule';
	let ipv6 = cfg_bool(C, 'ipv6', true);
	let hybrid = (cfg_str(C, 'dataplane_mode', 'tun') == 'hybrid');
	let storage = replace(cfg_str(C, 'storage_dir', '/etc/prism-sb'), /\/+$/, '');
	let gh_proxy = replace(trim(cfg_str(C, 'github_proxy', '')), /\/+$/, '');
	if (!match(gh_proxy, /^https?:\/\/[^ ]+$/))
		gh_proxy = '';
	let bypass_cn = cfg_bool(C, 'bypass_cn', true) && mode != 'global';
	let listen = ipv6 ? '::' : '0.0.0.0';
	let fake4 = cfg_str(C, 'fakeip_v4', '198.18.0.0/15');
	let fake6 = cfg_str(C, 'fakeip_v6', 'fc00::/18');

	let ctx = { storage: storage, gh_proxy: gh_proxy, warnings: [], want_sets: [] };
	let tags = outbound_tags(prof);
	let proxy_tag = pick_proxy_tag(prof);

	let have_site_cn = !!fs.access(storage + '/geodata/geosite-cn.srs', 'r');
	let have_ip_cn = !!fs.access(storage + '/geodata/geoip-cn.srs', 'r');

	/* ---------------- outbounds ---------------- */
	let outbounds = [];
	let has_direct_tag = false;
	let legacy = {};
	for (let o in as_list(prof.outbounds)) {
		if (!is_obj(o))
			continue;
		// legacy special outbounds removed from sing-box >= 1.13:
		// rules pointing at them become reject / hijack-dns actions
		if (o.type == 'dns' || o.type == 'block') {
			if (o.tag)
				legacy[o.tag] = (o.type == 'dns') ? 'hijack-dns' : 'reject';
			continue;
		}
		if (o.tag == 'direct')
			has_direct_tag = true;
		push(outbounds, o);
	}
	if (!has_direct_tag)
		push(outbounds, { type: 'direct', tag: 'direct' });

	/* ---------------- DNS ---------------- */
	let servers = [];
	let cn_dns = cfg_list(C, 'cn_dns');
	if (!length(cn_dns))
		cn_dns = [ '223.5.5.5', '119.29.29.29' ];
	let proxy_dns = cfg_list(C, 'proxy_dns');
	if (!length(proxy_dns))
		proxy_dns = [ 'https://1.1.1.1/dns-query', 'tls://8.8.8.8:853' ];

	let boot = null;
	for (let d in cn_dns) {
		let p = parse_dns_server(d, 'dns-bootstrap');
		if (p && (p.type == 'udp' || p.type == 'tcp') && is_ip_literal(p.server)) {
			boot = p;
			break;
		}
	}
	if (!boot)
		boot = { type: 'udp', tag: 'dns-bootstrap', server: '223.5.5.5' };
	let boot_used = false;

	let add_group = function(list, base, detour) {
		let first = null, n = 0;
		for (let d in list) {
			let tag = n ? sprintf('%s-%d', base, n + 1) : base;
			let p = parse_dns_server(d, tag);
			if (!p) {
				push(ctx.warnings, 'unsupported DNS upstream ignored: ' + d);
				continue;
			}
			if (p.server && !is_ip_literal(p.server) && p.type != 'local' && p.type != 'dhcp') {
				p.domain_resolver = 'dns-bootstrap';
				boot_used = true;
			}
			if (detour && detour != 'direct' && p.type != 'local' && p.type != 'dhcp')
				p.detour = detour;
			push(servers, p);
			if (first == null)
				first = tag;
			n++;
		}
		return first;
	};

	let dns_direct = add_group(cn_dns, 'dns-direct', null) || 'dns-bootstrap';
	let dns_proxy = (mode == 'direct') ? dns_direct : (add_group(proxy_dns, 'dns-proxy', proxy_tag) || dns_direct);
	if (boot_used || dns_direct == 'dns-bootstrap')
		unshift(servers, boot);

	let use_fakeip = (mode != 'direct');
	if (use_fakeip) {
		let fk = { type: 'fakeip', tag: 'dns-fakeip', inet4_range: fake4 };
		if (ipv6 && fake6)
			fk.inet6_range = fake6;
		push(servers, fk);
	}

	let dns_rules = [];
	let filt = new_domain_acc();
	for (let p in cfg_list(C, 'fakeip_filter'))
		domain_pattern_into(filt, p);
	for (let p in [ '+.msftconnecttest.com', '+.msftncsi.com', 'ntp.*.com', 'time.*.com' ])
		domain_pattern_into(filt, p);
	let filt_rule = {};
	for (let k in [ 'domain', 'domain_suffix', 'domain_regex' ])
		if (length(filt[k]))
			filt_rule[k] = uniq(filt[k]);
	let filt_sets = [];
	for (let g in uniq(filt.geosite)) {
		let tag = 'geosite-' + g;
		if (fs.access(storage + '/geodata/' + tag + '.srs', 'r')) {
			push(ctx.want_sets, { tag: tag, kind: 'geosite', name: g });
			push(filt_sets, tag);
		}
	}
	if (length(keys(filt_rule))) {
		filt_rule.server = dns_direct;
		push(dns_rules, filt_rule);
	}
	if (length(filt_sets))
		push(dns_rules, { rule_set: filt_sets, server: dns_direct });

	if (bypass_cn) {
		push(dns_rules, { domain_suffix: [ 'cn', 'china' ], server: dns_direct });
		if (have_site_cn) {
			push(ctx.want_sets, { tag: 'geosite-cn', kind: 'geosite', name: 'cn' });
			push(dns_rules, { rule_set: [ 'geosite-cn' ], server: dns_direct });
		}
	}
	if (use_fakeip)
		push(dns_rules, { query_type: [ 'A', 'AAAA' ], server: 'dns-fakeip' });

	let dns = {
		servers: servers,
		rules: dns_rules,
		final: dns_proxy
	};
	if (!ipv6)
		dns.strategy = 'ipv4_only';

	/* ---------------- inbounds ---------------- */
	let tun = {
		type: 'tun',
		tag: 'tun-in',
		interface_name: cfg_str(C, 'tun_device', 'prismsb0'),
		address: ipv6 ? [ TUN_ADDR4, TUN_ADDR6 ] : [ TUN_ADDR4 ],
		mtu: cfg_int(C, 'tun_mtu', 1500),
		stack: cfg_str(C, 'tun_stack', 'system'),
		auto_route: false,
		strict_route: false
	};
	if (index([ 'system', 'gvisor', 'mixed' ], tun.stack) < 0)
		tun.stack = 'system';

	let inbounds = [ tun ];
	push(inbounds, { type: 'mixed', tag: 'mixed-in', listen: listen, listen_port: cfg_int(C, 'mixed_port', 7890) });
	if (hybrid)
		push(inbounds, { type: 'tproxy', tag: 'tproxy-in', listen: listen, listen_port: cfg_int(C, 'tproxy_port', 7893), network: 'tcp' });
	push(inbounds, { type: 'direct', tag: 'dns-in', listen: listen, listen_port: cfg_int(C, 'dns_port', 1053) });

	/* ---------------- route rules ---------------- */
	let rules = [];
	push(rules, { inbound: [ 'dns-in' ], action: 'hijack-dns' });
	if (cfg_bool(C, 'sniffer_enable', true))
		push(rules, { action: 'sniff' });
	push(rules, { type: 'logical', mode: 'or', rules: [ { port: [ 53 ] }, { protocol: [ 'dns' ] } ], action: 'hijack-dns' });
	push(rules, { ip_is_private: true, outbound: 'direct' });
	if (cfg_bool(C, 'bypass_quic', false))
		push(rules, { network: [ 'udp' ], port: [ 443 ], action: 'reject' });

	for (let line in cfg_list(C, 'custom_rules')) {
		let r = convert_custom_rule(line, tags, ctx);
		if (r) {
			if (r.outbound == '__PROXY__')
				r.outbound = proxy_tag;
			push(rules, r);
		}
	}

	/* ACL: WAN destination scope (LAN scope is enforced in nftables) */
	let acl_mode = cfg_str(C, 'acl_mode', 'disabled');
	if (acl_mode == 'blacklist' || acl_mode == 'whitelist') {
		let wan = [];
		for (let r in C.acl) {
			if ((r.enabled ?? '1') != '1' || r.scope != 'wan' || !r.cidr)
				continue;
			for (let tok in split(replace('' + r.cidr, /[,;]/g, ' '), /[ \t]+/)) {
				let n = norm_cidr(tok, 'wan');
				if (n)
					push(wan, n.cidr);
			}
		}
		wan = uniq(wan);
		if (length(wan)) {
			if (acl_mode == 'blacklist') {
				push(rules, { ip_cidr: wan, outbound: 'direct' });
			}
			else {
				push(rules, { ip_cidr: wan, outbound: proxy_tag });
				push(rules, { ip_cidr: ipv6 ? [ '0.0.0.0/0', '::/0' ] : [ '0.0.0.0/0' ], outbound: 'direct' });
			}
		}
	}

	push(rules, { clash_mode: 'Direct', outbound: 'direct' });
	push(rules, { clash_mode: 'Global', outbound: proxy_tag });

	let prof_route = is_obj(prof.route) ? prof.route : {};
	for (let r in as_list(prof_route.rules))
		if (is_obj(r))
			push(rules, fix_legacy_rule(r, legacy));

	if (bypass_cn) {
		if (have_site_cn) {
			push(ctx.want_sets, { tag: 'geosite-cn', kind: 'geosite', name: 'cn' });
			push(rules, { rule_set: [ 'geosite-cn' ], outbound: 'direct' });
		}
		if (have_ip_cn) {
			push(ctx.want_sets, { tag: 'geoip-cn', kind: 'geoip', name: 'cn' });
			push(rules, { rule_set: [ 'geoip-cn' ], outbound: 'direct' });
		}
	}

	/* ---------------- rule sets ---------------- */
	let rule_sets = [];
	let rs_seen = {};
	for (let rs in as_list(prof_route.rule_set)) {
		if (is_obj(rs) && rs.tag && !rs_seen[rs.tag]) {
			rs_seen[rs.tag] = true;
			push(rule_sets, rs);
		}
	}
	for (let w in ctx.want_sets) {
		if (rs_seen[w.tag])
			continue;
		rs_seen[w.tag] = true;
		push(rule_sets, rule_set_entry(ctx, w));
	}

	let final = prof_route.final;
	if (!final || index(tags, final) < 0 && final != 'direct')
		final = proxy_tag;
	if (mode == 'global')
		final = proxy_tag;
	else if (mode == 'direct')
		final = 'direct';

	let route = {};
	for (let k, v in prof_route)
		if (index([ 'rules', 'rule_set', 'final', 'auto_detect_interface', 'default_interface', 'default_mark' ], k) < 0)
			route[k] = v;
	route.rules = rules;
	if (length(rule_sets))
		route.rule_set = rule_sets;
	route.final = final;
	route.auto_detect_interface = false;
	route.default_mark = cfg_int(C, 'routing_mark', 1639);
	if (!route.default_domain_resolver)
		route.default_domain_resolver = dns_direct;

	/* The profile's own dns block is replaced above, so any DNS server tag it
	 * references (e.g. subscription "dns-local" / "dns-remote") would make
	 * sing-box abort with "domain resolver not found". Re-point every
	 * reference that is not one of our generated servers. */
	let dns_tags = {};
	for (let sv in servers)
		if (is_obj(sv) && sv.tag)
			dns_tags[sv.tag] = true;
	let fix_resolver = function(v, where) {
		if (type(v) == 'string') {
			if (dns_tags[v])
				return v;
			push(ctx.warnings, sprintf('%s: DNS server "%s" not in generated dns, using %s', where, v, dns_direct));
			return dns_direct;
		}
		if (is_obj(v) && type(v.server) == 'string' && !dns_tags[v.server]) {
			push(ctx.warnings, sprintf('%s: DNS server "%s" not in generated dns, using %s', where, v.server, dns_direct));
			v.server = dns_direct;
		}
		return v;
	};
	route.default_domain_resolver = fix_resolver(route.default_domain_resolver, 'route.default_domain_resolver');
	let fix_list = function(list, kind) {
		for (let i = 0; i < length(list); i++) {
			let o = list[i];
			if (is_obj(o) && o.domain_resolver != null)
				o.domain_resolver = fix_resolver(o.domain_resolver, sprintf('%s[%d]', kind, i));
		}
	};
	fix_list(outbounds, 'outbound');
	fix_list(as_list(prof.endpoints), 'endpoint');
	function fix_rules(list) {
		for (let r in list) {
			if (!is_obj(r))
				continue;
			if (r.action == 'resolve' && type(r.server) == 'string' && !dns_tags[r.server])
				r.server = fix_resolver(r.server, 'route rule resolve');
			if (r.type == 'logical')
				fix_rules(as_list(r.rules));
		}
	}
	fix_rules(rules);

	/* ---------------- experimental ---------------- */
	let clash = {
		external_controller: '0.0.0.0:' + cfg_int(C, 'ctrl_port', 9090),
		external_ui: 'ui',
		external_ui_download_url: ui_download_url(cfg_str(C, 'ui_type', 'metacubexd'), gh_proxy),
		external_ui_download_detour: 'direct',
		default_mode: (mode == 'global') ? 'Global' : ((mode == 'direct') ? 'Direct' : 'Rule'),
		access_control_allow_origin: [ '*' ],
		access_control_allow_private_network: true
	};
	let secret = cfg_str(C, 'ctrl_secret', '');
	if (secret !== '')
		clash.secret = secret;

	let experimental = {
		cache_file: { enabled: true, path: 'cache.db', store_fakeip: true },
		clash_api: clash
	};

	/* ---------------- assemble ---------------- */
	let lvl = log_level(cfg_str(C, 'log_level', 'warning'));
	let out = {
		log: lvl ? { level: lvl, timestamp: true } : { disabled: true },
		dns: dns,
		inbounds: inbounds
	};
	if (length(as_list(prof.endpoints)))
		out.endpoints = prof.endpoints;
	out.outbounds = outbounds;
	out.route = route;
	out.experimental = experimental;
	for (let k, v in prof)
		if (index([ 'log', 'dns', 'inbounds', 'outbounds', 'endpoints', 'route', 'experimental' ], k) < 0)
			out[k] = v;

	if (!write_file_atomic(out_path, sprintf('%.2J\n', out)))
		die('cannot write ' + out_path);
	for (let w in ctx.warnings)
		warn('prism-sb-gen: warning: ' + w + '\n');
}

/* ------------------------------------------------------------------ */
/* Lightweight subscription conversion                                */
/*   - Clash / mihomo YAML  "proxies:" list                           */
/*   - base64 / plain share links (ss, vmess, vless, trojan, hy2,     */
/*     tuic, socks)                                                   */
/* Proxy groups and rules are NOT converted.                          */
/* ------------------------------------------------------------------ */

function strip_comment(line) {
	let q = null, out = '';
	for (let i = 0; i < length(line); i++) {
		let c = substr(line, i, 1);
		if (q) {
			if (c == q)
				q = null;
			else if (c == '\\' && q == '"') {
				out += c + substr(line, i + 1, 1);
				i++;
				continue;
			}
		}
		else if (c == '"' || c == "'") {
			q = c;
		}
		else if (c == '#' && (i == 0 || match(substr(line, i - 1, 1), /[ \t]/))) {
			break;
		}
		out += c;
	}
	return replace(out, /[ \t]+$/, '');
}

function yaml_scalar(s) {
	s = trim(s);
	if (s === '' || s == '~' || s == 'null' || s == 'Null' || s == 'NULL')
		return null;
	let f = substr(s, 0, 1);
	if (f == '"' && substr(s, -1) == '"' && length(s) >= 2) {
		let inner = substr(s, 1, length(s) - 2);
		let v = null;
		try { v = json('"' + inner + '"'); } catch (e) { v = inner; }
		return v;
	}
	if (f == "'" && substr(s, -1) == "'" && length(s) >= 2)
		return replace(substr(s, 1, length(s) - 2), "''", "'");
	if (s == 'true' || s == 'True' || s == 'TRUE')
		return true;
	if (s == 'false' || s == 'False' || s == 'FALSE')
		return false;
	if (match(s, /^-?[0-9]+$/) && length(s) < 16)
		return int(s);
	if (match(s, /^-?[0-9]+\.[0-9]+$/))
		return +s;
	return s;
}

// Flow-style YAML ({...} / [...]) parser over a string with position.
function flow_parse(str) {
	let pos = 0;
	let n = length(str);
	let skip_ws = function() {
		while (pos < n && match(substr(str, pos, 1), /[ \t\r\n]/))
			pos++;
	};
	let parse_value;
	let parse_token = function(stops) {
		skip_ws();
		let c = substr(str, pos, 1);
		if (c == '"' || c == "'") {
			let q = c, start = pos;
			pos++;
			while (pos < n) {
				let d = substr(str, pos, 1);
				if (q == '"' && d == '\\') { pos += 2; continue; }
				if (d == q) {
					if (q == "'" && substr(str, pos + 1, 1) == "'") { pos += 2; continue; }
					pos++;
					break;
				}
				pos++;
			}
			return yaml_scalar(substr(str, start, pos - start));
		}
		let start = pos;
		while (pos < n && index(stops, substr(str, pos, 1)) < 0)
			pos++;
		return yaml_scalar(substr(str, start, pos - start));
	};
	parse_value = function() {
		skip_ws();
		let c = substr(str, pos, 1);
		if (c == '{') {
			pos++;
			let o = {};
			while (pos < n) {
				skip_ws();
				if (substr(str, pos, 1) == '}') { pos++; break; }
				let k = parse_token(':,}');
				skip_ws();
				let v = null;
				if (substr(str, pos, 1) == ':') {
					pos++;
					skip_ws();
					let d = substr(str, pos, 1);
					v = (d == '{' || d == '[') ? parse_value() : parse_token(',}');
				}
				if (k != null)
					o['' + k] = v;
				skip_ws();
				if (substr(str, pos, 1) == ',') pos++;
			}
			return o;
		}
		if (c == '[') {
			pos++;
			let a = [];
			while (pos < n) {
				skip_ws();
				if (substr(str, pos, 1) == ']') { pos++; break; }
				let d = substr(str, pos, 1);
				push(a, (d == '{' || d == '[') ? parse_value() : parse_token(',]'));
				skip_ws();
				if (substr(str, pos, 1) == ',') pos++;
			}
			return a;
		}
		return parse_token('');
	};
	return parse_value();
}

function split_key(s) {
	// "key: value" with key possibly quoted; returns [key, rest] or null
	let m = match(s, /^("[^"]*"|'[^']*'|[^]:'"{}[]+)[ \t]*:([ \t]+(.*))?$/);
	if (!m)
		return null;
	let k = yaml_scalar(trim(m[1]));
	return [ '' + k, m[3] ?? '' ];
}

// Minimal block-style YAML parser (indentation based). Enough for Clash
// "proxies:" sections; multi-line scalars and anchors are not supported.
function yaml_parse(text) {
	let lines = [];
	for (let raw in split(replace(text, /\r/g, ''), '\n')) {
		if (match(raw, /^[ \t]*(#.*)?$/) || match(raw, /^(---|\.\.\.)/))
			continue;
		let l = strip_comment(raw);
		if (trim(l) === '')
			continue;
		let ind = length(match(l, /^ */)[0]);
		push(lines, { ind: ind, text: substr(l, ind) });
	}
	let i = 0;
	let parse_block;
	let parse_inline_or_nested = function(rest, parent_ind) {
		rest = trim(rest);
		if (rest !== '') {
			let c = substr(rest, 0, 1);
			if (c == '{' || c == '[')
				return flow_parse(rest);
			if (rest == '|' || rest == '>' || match(rest, /^[|>][-+]?$/)) {
				// collect folded/literal block
				let buf = [];
				while (i < length(lines) && lines[i].ind > parent_ind) {
					push(buf, lines[i].text);
					i++;
				}
				return join(rest[0] == '|' ? '\n' : ' ', buf);
			}
			return yaml_scalar(rest);
		}
		if (i < length(lines) && (lines[i].ind > parent_ind ||
		    (lines[i].ind == parent_ind && substr(lines[i].text, 0, 1) == '-')))
			return parse_block(lines[i].ind);
		return null;
	};
	parse_block = function(ind) {
		if (i >= length(lines))
			return null;
		let is_list = (substr(lines[i].text, 0, 1) == '-' &&
		               (length(lines[i].text) == 1 || match(substr(lines[i].text, 1, 1), /[ \t]/)));
		if (is_list) {
			let arr = [];
			while (i < length(lines) && lines[i].ind == ind && substr(lines[i].text, 0, 1) == '-') {
				let rest = trim(substr(lines[i].text, 1));
				let item_ind = ind + 1 + length(match(substr(lines[i].text, 1), /^[ \t]*/)[0]);
				i++;
				if (rest === '') {
					push(arr, parse_inline_or_nested('', ind));
					continue;
				}
				let c = substr(rest, 0, 1);
				let kv = (c != '{' && c != '[' && c != '"' && c != "'") ? split_key(rest) : null;
				if (kv == null && (c == '"' || c == "'")) {
					kv = split_key(rest);
				}
				if (kv) {
					// mapping inside list item: first key inline, rest at item_ind
					let obj = {};
					obj[kv[0]] = parse_inline_or_nested(kv[1], item_ind);
					while (i < length(lines) && lines[i].ind == item_ind && substr(lines[i].text, 0, 1) != '-') {
						let kv2 = split_key(lines[i].text);
						i++;
						if (!kv2)
							continue;
						obj[kv2[0]] = parse_inline_or_nested(kv2[1], item_ind);
					}
					push(arr, obj);
				}
				else {
					push(arr, (c == '{' || c == '[') ? flow_parse(rest) : yaml_scalar(rest));
				}
			}
			return arr;
		}
		let obj = {};
		while (i < length(lines) && lines[i].ind == ind) {
			let kv = split_key(lines[i].text);
			i++;
			if (!kv)
				continue;
			obj[kv[0]] = parse_inline_or_nested(kv[1], ind);
		}
		// skip any stray deeper lines
		while (i < length(lines) && lines[i].ind > ind)
			i++;
		return obj;
	};
	let root = {};
	while (i < length(lines)) {
		let blk = parse_block(lines[i].ind);
		if (is_obj(blk))
			for (let k, v in blk)
				root[k] = v;
		else
			break;
	}
	return root;
}

function to_int(v) {
	if (v == null)
		return null;
	let m = match('' + v, /^[ \t]*([0-9]+)/);
	return m ? int(m[1]) : null;
}

function to_bool(v) {
	return v === true || v == 'true' || v == 1 || v == '1';
}

function tls_from_clash(p, force) {
	let on = force || to_bool(p.tls);
	if (!on)
		return null;
	let t = { enabled: true };
	let sni = p.servername ?? p.sni;
	if (sni)
		t.server_name = '' + sni;
	if (to_bool(p['skip-cert-verify']))
		t.insecure = true;
	if (p.alpn)
		t.alpn = map(as_list(p.alpn), (x) => '' + x);
	let fp = p['client-fingerprint'];
	if (fp)
		t.utls = { enabled: true, fingerprint: '' + fp };
	let ro = p['reality-opts'];
	if (is_obj(ro) && ro['public-key']) {
		t.reality = { enabled: true, public_key: '' + ro['public-key'] };
		if (ro['short-id'] != null)
			t.reality.short_id = '' + ro['short-id'];
		if (!t.utls)
			t.utls = { enabled: true, fingerprint: 'chrome' };
	}
	return t;
}

// Xray-style "?ed=2048" in a WebSocket path -> sing-box early data fields
function ws_early_data(t) {
	let m = t.path ? match(t.path, /^(.*)[?&]ed=([0-9]+)$/) : null;
	if (m) {
		t.path = (m[1] === '') ? '/' : m[1];
		t.max_early_data = int(m[2]);
		t.early_data_header_name = 'Sec-WebSocket-Protocol';
	}
	return t;
}

function transport_from_clash(p) {
	let net = p.network;
	if (!net || net == 'tcp')
		return null;
	if (net == 'ws') {
		let o = p['ws-opts'] || {};
		let t = { type: 'ws' };
		if (o.path) t.path = '' + o.path;
		if (is_obj(o.headers)) t.headers = o.headers;
		if (o['max-early-data']) {
			t.max_early_data = to_int(o['max-early-data']);
			t.early_data_header_name = o['early-data-header-name'] || 'Sec-WebSocket-Protocol';
		}
		return ws_early_data(t);
	}
	if (net == 'grpc') {
		let o = p['grpc-opts'] || {};
		return { type: 'grpc', service_name: '' + (o['grpc-service-name'] ?? '') };
	}
	if (net == 'h2') {
		let o = p['h2-opts'] || {};
		let t = { type: 'http' };
		if (o.host) t.host = map(as_list(o.host), (x) => '' + x);
		if (o.path) t.path = '' + o.path;
		return t;
	}
	if (net == 'http') {
		let o = p['http-opts'] || {};
		let t = { type: 'http', method: o.method || 'GET' };
		if (o.path) t.path = '' + as_list(o.path)[0];
		if (is_obj(o.headers) && o.headers.Host) t.host = map(as_list(o.headers.Host), (x) => '' + x);
		return t;
	}
	if (net == 'httpupgrade') {
		let o = p['http-upgrade-opts'] || p['ws-opts'] || {};
		let t = { type: 'httpupgrade' };
		if (o.path) t.path = '' + o.path;
		if (o.host) t.host = '' + o.host;
		return t;
	}
	return false; // unsupported
}

function clash_proxy_to_outbound(p) {
	if (!is_obj(p) || !p.name || !p.type || !p.server)
		return null;
	let typ = lc('' + p.type);
	let o = { tag: '' + p.name, server: '' + p.server, server_port: to_int(p.port) };
	if (o.server_port == null && typ != 'hysteria2')
		return null;
	let tr = null;
	switch (typ) {
	case 'ss':
		o.type = 'shadowsocks';
		o.method = '' + p.cipher;
		o.password = '' + p.password;
		if (p.plugin == 'obfs' || p.plugin == 'simple-obfs') {
			let po = p['plugin-opts'] || {};
			o.plugin = 'obfs-local';
			o.plugin_opts = 'obfs=' + (po.mode || 'http') + (po.host ? ';obfs-host=' + po.host : '');
		}
		else if (p.plugin == 'v2ray-plugin') {
			let po = p['plugin-opts'] || {};
			let parts = [ 'mode=' + (po.mode || 'websocket') ];
			if (to_bool(po.tls)) push(parts, 'tls');
			if (po.host) push(parts, 'host=' + po.host);
			if (po.path) push(parts, 'path=' + po.path);
			o.plugin = 'v2ray-plugin';
			o.plugin_opts = join(';', parts);
		}
		else if (p.plugin) {
			return null;
		}
		if (to_bool(p['udp-over-tcp']))
			o.udp_over_tcp = true;
		break;
	case 'vmess':
		o.type = 'vmess';
		o.uuid = '' + p.uuid;
		o.alter_id = to_int(p.alterId) || 0;
		o.security = p.cipher ? '' + p.cipher : 'auto';
		break;
	case 'vless':
		o.type = 'vless';
		o.uuid = '' + p.uuid;
		if (p.flow) o.flow = '' + p.flow;
		break;
	case 'trojan':
		o.type = 'trojan';
		o.password = '' + p.password;
		break;
	case 'hysteria2': case 'hy2':
		o.type = 'hysteria2';
		o.password = '' + (p.password ?? p.auth ?? '');
		if (p.ports) {
			o.server_ports = map(split('' + p.ports, ','), (x) => replace(trim(x), '-', ':'));
			if (o.server_port == null) delete o.server_port;
		}
		if (o.server_port == null && !o.server_ports)
			return null;
		if (p.up) o.up_mbps = to_int(p.up);
		if (p.down) o.down_mbps = to_int(p.down);
		if (p.obfs) {
			o.obfs = { type: '' + p.obfs };
			if (p['obfs-password']) o.obfs.password = '' + p['obfs-password'];
		}
		break;
	case 'tuic':
		o.type = 'tuic';
		o.uuid = '' + p.uuid;
		if (p.password != null) o.password = '' + p.password;
		if (p['congestion-controller']) o.congestion_control = '' + p['congestion-controller'];
		if (p['udp-relay-mode']) o.udp_relay_mode = '' + p['udp-relay-mode'];
		break;
	case 'socks5':
		o.type = 'socks';
		o.version = '5';
		if (p.username != null) o.username = '' + p.username;
		if (p.password != null) o.password = '' + p.password;
		break;
	case 'http':
		o.type = 'http';
		if (p.username != null) o.username = '' + p.username;
		if (p.password != null) o.password = '' + p.password;
		break;
	default:
		return null;
	}
	let need_tls = (typ == 'trojan' || typ == 'hysteria2' || typ == 'hy2' || typ == 'tuic');
	let tls = tls_from_clash(p, need_tls);
	if (tls) {
		if (typ == 'tuic' && !tls.alpn) tls.alpn = [ 'h3' ];
		o.tls = tls;
	}
	if (typ == 'vmess' || typ == 'vless' || typ == 'trojan') {
		tr = transport_from_clash(p);
		if (tr === false)
			return null;
		if (tr)
			o.transport = tr;
	}
	return o;
}

function url_decode(s) {
	s = replace('' + s, /\+/g, ' ');
	return replace(s, /%([0-9A-Fa-f][0-9A-Fa-f])/g, (m, h) => chr(hex(h)));
}

function b64_any(s) {
	s = replace(trim('' + s), /[\r\n \t]/g, '');
	s = replace(s, /-/g, '+');
	s = replace(s, /_/g, '/');
	while (length(s) % 4)
		s += '=';
	return b64dec(s);
}

function parse_query(q) {
	let r = {};
	for (let kv in split(q || '', '&')) {
		if (kv === '')
			continue;
		let e = index(kv, '=');
		if (e < 0)
			r[url_decode(kv)] = '';
		else
			r[url_decode(substr(kv, 0, e))] = url_decode(substr(kv, e + 1));
	}
	return r;
}

// scheme://userinfo@host:port?query#name
function parse_link(u) {
	let m = match(u, /^([a-z0-9]+):\/\/([^#]*)(#(.*))?$/i);
	if (!m)
		return null;
	let body = m[2], name = m[4] ? url_decode(m[4]) : null;
	let q = '', qi = index(body, '?');
	if (qi >= 0) {
		q = substr(body, qi + 1);
		body = substr(body, 0, qi);
	}
	body = replace(body, /\/$/, '');
	let user = null, at = rindex(body, '@');
	if (at >= 0) {
		user = substr(body, 0, at);
		body = substr(body, at + 1);
	}
	let host = body, port = null;
	let m6 = match(body, /^\[([^]]+)\]:([0-9]+)$/);
	let m4 = match(body, /^([^:]+):([0-9,\-]+)$/);
	if (m6) { host = m6[1]; port = m6[2]; }
	else if (m4) { host = m4[1]; port = m4[2]; }
	return { scheme: lc(m[1]), user: user, host: host, port: port, q: parse_query(q), name: name };
}

function link_tls(q, force) {
	let sec = q.security;
	if (!force && sec != 'tls' && sec != 'reality')
		return null;
	let t = { enabled: true };
	let sni = q.sni || q.peer || q.host;
	if (sni && sec != 'none') t.server_name = sni;
	if (q.allowInsecure == '1' || q.insecure == '1') t.insecure = true;
	if (q.alpn) t.alpn = split(q.alpn, ',');
	if (q.fp) t.utls = { enabled: true, fingerprint: q.fp };
	if (sec == 'reality') {
		t.reality = { enabled: true, public_key: q.pbk || '' };
		if (q.sid) t.reality.short_id = q.sid;
		if (!t.utls) t.utls = { enabled: true, fingerprint: 'chrome' };
	}
	return t;
}

function link_transport(net, q) {
	switch (net || 'tcp') {
	case 'tcp': case '': return (q.headerType == 'http') ? { type: 'http', path: q.path || '/', host: q.host ? split(q.host, ',') : null } : null;
	case 'ws': {
		let t = { type: 'ws', path: q.path || '/' };
		if (q.host) t.headers = { Host: q.host };
		return ws_early_data(t);
	}
	case 'grpc': return { type: 'grpc', service_name: q.serviceName || q.path || '' };
	case 'h2': case 'http': return { type: 'http', path: q.path || '/', host: q.host ? split(q.host, ',') : null };
	case 'httpupgrade': return { type: 'httpupgrade', path: q.path || '/', host: q.host || null };
	default: return false;
	}
}

function share_link_to_outbound(line) {
	line = trim(line);
	if (match(line, /^vmess:\/\//i)) {
		let j = null;
		try { j = json(b64_any(substr(line, 8))); } catch (e) { j = null; }
		if (!is_obj(j) || !j.add || !j.port || !j.id)
			return null;
		let o = { type: 'vmess', tag: '' + (j.ps || j.add), server: '' + j.add, server_port: to_int(j.port),
		          uuid: '' + j.id, alter_id: to_int(j.aid) || 0, security: j.scy || 'auto' };
		let q = { security: j.tls == 'tls' ? 'tls' : 'none', sni: j.sni || j.host, alpn: j.alpn, fp: j.fp,
		          host: j.host, path: j.path, serviceName: j.path, headerType: j.type };
		let t = link_tls(q, false);
		if (t) o.tls = t;
		let tr = link_transport(j.net, q);
		if (tr === false) return null;
		if (tr) o.transport = tr;
		return o;
	}
	let L = parse_link(line);
	if (!L || !L.host)
		return null;
	let tag = L.name || (L.host + ':' + L.port);
	let o = null;
	switch (L.scheme) {
	case 'ss': {
		let user = L.user, host = L.host, port = L.port;
		if (user == null) {
			// legacy: ss://base64(method:pass@host:port)
			let dec = b64_any(L.host + (L.port ? ':' + L.port : ''));
			let mm = dec ? match(dec, /^([^:]+):(.*)@([^@:]+):([0-9]+)$/) : null;
			if (!mm) return null;
			return { type: 'shadowsocks', tag: tag, server: mm[3], server_port: int(mm[4]), method: mm[1], password: mm[2] };
		}
		user = url_decode(user);
		let method, pass;
		let ci = index(user, ':');
		if (ci >= 0 && !match(user, /^[A-Za-z0-9+\/=_-]+$/)) {
			method = substr(user, 0, ci); pass = substr(user, ci + 1);
		}
		else {
			let dec = b64_any(user);
			if (dec && index(dec, ':') >= 0) {
				let di = index(dec, ':');
				method = substr(dec, 0, di); pass = substr(dec, di + 1);
			}
			else if (ci >= 0) {
				method = substr(user, 0, ci); pass = substr(user, ci + 1);
			}
			else return null;
		}
		o = { type: 'shadowsocks', tag: tag, server: host, server_port: to_int(port), method: method, password: pass };
		if (L.q.plugin) {
			let pl = split(L.q.plugin, ';');
			o.plugin = (pl[0] == 'simple-obfs') ? 'obfs-local' : pl[0];
			o.plugin_opts = join(';', slice(pl, 1));
		}
		return o;
	}
	case 'vless':
		o = { type: 'vless', tag: tag, server: L.host, server_port: to_int(L.port), uuid: url_decode(L.user || '') };
		if (L.q.flow) o.flow = L.q.flow;
		break;
	case 'trojan':
		o = { type: 'trojan', tag: tag, server: L.host, server_port: to_int(L.port), password: url_decode(L.user || '') };
		if (!L.q.security) L.q.security = 'tls';
		break;
	case 'hysteria2': case 'hy2':
		o = { type: 'hysteria2', tag: tag, server: L.host, password: url_decode(L.user || '') };
		if (match(L.port || '', /^[0-9]+$/)) o.server_port = int(L.port);
		else if (L.port) o.server_ports = map(split(L.port, ','), (x) => replace(x, '-', ':'));
		else o.server_port = 443;
		if (L.q.obfs) { o.obfs = { type: L.q.obfs }; if (L.q['obfs-password']) o.obfs.password = L.q['obfs-password']; }
		o.tls = link_tls(L.q, true);
		return o;
	case 'tuic': {
		let u = url_decode(L.user || ''), ci = index(u, ':');
		o = { type: 'tuic', tag: tag, server: L.host, server_port: to_int(L.port),
		      uuid: ci >= 0 ? substr(u, 0, ci) : u };
		if (ci >= 0) o.password = substr(u, ci + 1);
		if (L.q.congestion_control) o.congestion_control = L.q.congestion_control;
		if (L.q.udp_relay_mode) o.udp_relay_mode = L.q.udp_relay_mode;
		o.tls = link_tls(L.q, true);
		if (!o.tls.alpn) o.tls.alpn = [ 'h3' ];
		return o;
	}
	case 'socks': case 'socks5': {
		o = { type: 'socks', tag: tag, server: L.host, server_port: to_int(L.port), version: '5' };
		if (L.user) {
			let u = url_decode(L.user), dec = (index(u, ':') < 0) ? b64_any(u) : u;
			if (dec && index(dec, ':') >= 0) {
				o.username = substr(dec, 0, index(dec, ':'));
				o.password = substr(dec, index(dec, ':') + 1);
			}
		}
		return o;
	}
	default:
		return null;
	}
	let t = link_tls(L.q, L.scheme == 'trojan');
	if (t) o.tls = t;
	let tr = link_transport(L.q.type, L.q);
	if (tr === false) return null;
	if (tr) {
		for (let k in keys(tr)) if (tr[k] == null) delete tr[k];
		o.transport = tr;
	}
	return o;
}

function is_junk_node(o) {
	let t = (o && o.tag) ? o.tag : '';
	return match(t, /官网|没网更新订阅使用|电报群|^-----|^CN-/) != null;
}

function build_profile_from_nodes(nodes, source) {
	let seen = {}, tags = [], obs = [];
	for (let o in nodes) {
		if (is_junk_node(o))
			continue;
		if (!o || o.server_port == null && !o.server_ports)
			continue;
		let base = o.tag, t = base, n = 2;
		while (seen[t] || t == 'direct' || t == 'Proxy' || t == 'Auto')
			t = sprintf('%s-%d', base, n++);
		seen[t] = true;
		o.tag = t;
		push(tags, t);
		push(obs, o);
	}
	if (!length(obs))
		return null;
	let prof = {
		outbounds: [
			{ type: 'selector', tag: 'Proxy', outbounds: [ 'Auto', ...tags, 'direct' ], default: 'Auto' },
			{ type: 'urltest', tag: 'Auto', outbounds: tags, url: 'https://www.gstatic.com/generate_204', interval: '10m', tolerance: 50 },
			...obs,
			{ type: 'direct', tag: 'direct' }
		],
		route: { final: 'Proxy' }
	};
	return prof;
}

function convert_sub(in_path, out_path) {
	let raw = fs.readfile(in_path);
	if (raw == null || trim(raw) === '')
		die('subscription payload is empty');
	raw = replace(raw, /^\xef\xbb\xbf/, '');
	let t = trim(raw);
	let res = { ok: true, format: null, nodes: 0, skipped: 0 };

	if (substr(t, 0, 1) == '{') {
		let prof = null;
		try { prof = json(t); } catch (e) { prof = null; }
		let err = profile_ok(prof);
		if (err)
			die('JSON subscription is not a usable sing-box config: ' + err);
		res.format = 'sing-box';
		res.nodes = length(as_list(prof.outbounds));
		if (!write_file_atomic(out_path, sprintf('%.2J\n', prof)))
			die('cannot write ' + out_path);
		print(sprintf('%J\n', res));
		return;
	}

	let nodes = [], total = 0;
	if (match(t, /(^|\n)[ \t]*proxies[ \t]*:/)) {
		res.format = 'clash-yaml';
		let doc = yaml_parse(t);
		for (let p in as_list(doc.proxies)) {
			total++;
			let o = clash_proxy_to_outbound(p);
			if (o) push(nodes, o);
		}
	}
	else {
		let text = t;
		if (!match(text, /:\/\//)) {
			let dec = b64_any(text);
			if (dec == null)
				die('unrecognised subscription format (not sing-box JSON, Clash YAML or share links)');
			text = dec;
		}
		res.format = 'share-links';
		for (let line in split(replace(text, /\r/g, ''), '\n')) {
			line = trim(line);
			if (line === '' || !match(line, /^[a-z0-9]+:\/\//i))
				continue;
			total++;
			let o = share_link_to_outbound(line);
			if (o) push(nodes, o);
		}
	}
	let prof = build_profile_from_nodes(nodes, res.format);
	if (!prof)
		die(sprintf('no supported nodes found in %s subscription (%d entries)', res.format, total));
	res.nodes = length(nodes);
	res.skipped = total - length(nodes);
	if (!write_file_atomic(out_path, sprintf('%.2J\n', prof)))
		die('cannot write ' + out_path);
	print(sprintf('%J\n', res));
}

/* ------------------------------------------------------------------ */

let cmd = ARGV[0];
switch (cmd) {
case 'gen':
	if (length(ARGV) < 3)
		die('usage: gen <profile> <out> [confdir]');
	gen(ARGV[1], ARGV[2], ARGV[3]);
	break;
case 'check-profile': {
	let prof = read_json_file(ARGV[1]);
	if (prof == null)
		die('invalid JSON (syntax error or unreadable file)');
	let err = profile_ok(prof);
	if (err)
		die(err);
	print(sprintf('%J\n', { ok: true, outbounds: length(as_list(prof.outbounds)),
		endpoints: length(as_list(prof.endpoints)), proxy_tag: pick_proxy_tag(prof) }));
	break;
}
case 'proxy-tag': {
	let prof = read_json_file(ARGV[1]);
	print((prof ? pick_proxy_tag(prof) : 'direct') + '\n');
	break;
}
case 'yaml-dump':
	print(sprintf('%.2J\n', yaml_parse(fs.readfile(ARGV[1]))));
	break;
case 'convert-sub':
	if (length(ARGV) < 3)
		die('usage: convert-sub <in> <out>');
	convert_sub(ARGV[1], ARGV[2]);
	break;
default:
	die('unknown command: ' + (cmd ?? '(none)'));
}
