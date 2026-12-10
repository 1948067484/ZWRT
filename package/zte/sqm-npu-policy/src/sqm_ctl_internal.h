/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef SQM_CTL_INTERNAL_H
#define SQM_CTL_INTERNAL_H

#define _DEFAULT_SOURCE
#define _POSIX_C_SOURCE 200809L

#include "zte_core.h"

#include <arpa/inet.h>
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <math.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define AUTORATE_STATE_PATH	"/var/run/sqm-npu-autorate.state"
#define AUTORATE_ARGS_PATH	"/var/run/sqm-npu-autorate.args"
#define MAC_GUARD_FLAG_PATH	"/var/run/sqm-npu-mac-guard.enable"
#define MAC_GUARD_STATE_PATH	"/var/run/sqm-npu-mac-pol.state"
#define SQM_CTL_LOCK_PATH	"/var/run/sqm-npu-ctl.lock"
#define SQM_APPLY_STAMP_PATH	"/var/run/sqm-npu-apply.stamp"
#define CONN_PREV_PATH		"/tmp/sqm-npu-conn.prev"
#define DNSMASQ_SET_FILE	"sqm-npu-sets.conf"
#define DNSMASQ_SET_PATH	"/tmp/dnsmasq.d/" DNSMASQ_SET_FILE
#define DHCP_LEASES_PATH	"/tmp/dhcp.leases"
#define DHCP_UCI_PATH		"/etc/config/dhcp"
#define SQM_UCI_PATH		"/etc/config/sqm-npu"

extern const uint32_t g_default_weights[8];
extern const char * const g_counter_keys[16];

struct arp_entry {
	char ip[64];
	uint8_t mac[6];
};

struct lease_entry {
	uint8_t mac[6];
	char ip[64];
	char hostname[64];
};

struct dhcp_static_host {
	uint8_t mac[6];
	bool has_mac;
	bool conflict;
	char ip[64];
	char name[64];
};

struct parsed_mac_pol {
	uint8_t  mac[6];
	uint8_t  action; /* 1=block, 2=low, 3=vip, 4=queue */
	uint8_t  days_mask;
	uint8_t  target_q;
	uint8_t  flags;  /* BIT(3)=QUIC_DROP, BIT(4)=GUARD_DOH */
	uint16_t start_min;
	uint16_t end_min;
	uint16_t cat_mask;
	uint16_t app_ids[ZTE_NPU_SQM_RULE_APPS_MAX];
	uint32_t quota_min;
	uint32_t quota_mb;
	uint32_t up_kbps;
	uint32_t down_kbps;
	bool     active_now;
	bool     has_l7_or_quota;
	char     sec_id[40];
	char     name[48];
};

struct parsed_app_limit {
	char     sec_id[40];
	char     name[48];
	bool     has_mac;
	uint8_t  mac[6];
	uint8_t  cat_id;
	uint16_t app_id;
	uint32_t up_kbps;
	uint32_t down_kbps;
};

struct eff_mac_pol {
	uint8_t mac[6];
	uint8_t act;
	uint8_t target_q;
	bool    no_quic;
	bool    no_doh;
	uint32_t up_k;
	uint32_t dn_k;
};

struct rule_hit {
	char name[64];
	uint64_t pkts;
	uint64_t bytes;
};

const char *learn_reason_str(uint8_t r);
bool parse_mac_str(const char *s, uint8_t mac[6]);
void format_mac_str(const uint8_t mac[6], char out[20]);
void format_family_addr(uint8_t family, const uint8_t addr[16], char *out, size_t out_sz);
int local_tz_offset_minutes(struct tm *lt_out);
bool zc_valid_token_no_ctrl(const char *s, size_t max_len);
bool zc_parse_u32_strict(const char *s, uint32_t min_v, uint32_t max_v, uint32_t *out);
bool zc_valid_ifname(const char *s);
bool zc_valid_ip_or_cidr_ex(const char *s, bool allow_cidr, bool host_only_cidr, int *af_out);
bool zc_valid_ip_or_cidr(const char *s, bool allow_cidr);
bool zc_format_port_spec(const char *expr, char *norm_out, size_t norm_sz, bool *neg_out, bool *multi_out);
bool zc_valid_port_spec(const char *s);
bool zc_format_dscp(const char *s, char *out, size_t out_sz);
bool zc_valid_dscp(const char *s);
bool zc_valid_nft_addr_expr(const char *val, bool is_v6);
size_t load_dhcp_static_hosts(struct dhcp_static_host *out, size_t cap);
void resolve_client_hostname(const uint8_t mac[6], const char *ip_hint, const struct dhcp_static_host *dhosts, size_t ndhost, const struct lease_entry *leases, size_t nlease, const struct zc_uci_doc *sqm_doc, const char *fallback_host, char *out, size_t out_sz);
size_t load_arp_table(struct arp_entry *out, size_t cap);
size_t load_dhcp_leases(struct lease_entry *out, size_t cap);
size_t load_ipv6_neigh(struct arp_entry *out, size_t cap);
double parse_finite_double(const char *s, double fallback, bool non_neg);
bool resolve_mac_or_ip(const char *arg, uint8_t mac_out[6], char ip_out[64]);
bool parse_weights_str(const char *s, uint32_t weights[8]);
uint32_t count_custom_oaf_lines(const char *path);
size_t collect_uci_mac_policies(const struct zc_uci_doc *doc, int cur_wday, int cur_min, struct parsed_mac_pol *out, size_t cap);
void emit_kernel_mac_policy_line(struct zc_buf *kcmd, const struct parsed_mac_pol *mp);
void emit_kernel_app_limits(const struct zc_uci_doc *doc, struct zc_buf *kcmd);
void find_client_limit_entry(const struct zc_uci_doc *cl_doc, const uint8_t mac[6], uint64_t *up_bps_out, uint64_t *dn_bps_out, uint32_t *burst_out);
int reconcile_orphan_mac_policers(const struct zc_uci_doc *doc, const uint8_t (*skip_macs)[6], size_t nskip);
size_t dedup_effective_mac_policies(const struct parsed_mac_pol *pols, size_t npol, struct eff_mac_pol *eff, bool *has_block_out);
void compute_blocked_neigh_sig(const struct eff_mac_pol *eff, size_t neff, const struct arp_entry *arps, size_t narp, const struct lease_entry *leases, size_t nlease, const struct arp_entry *neigh6, size_t nneigh6, uint64_t *sum_out, uint64_t *xor_out);
void append_mac_nft_set_elements(struct zc_buf *nb, const struct eff_mac_pol *eff, size_t neff, const struct arp_entry *arps, size_t narp, const struct lease_entry *leases, size_t nlease, const struct arp_entry *neigh6, size_t nneigh6, bool include_vip);
void save_mac_guard_sig_file(const struct zc_buf *sig_buf);
void build_mac_guard_sig(struct zc_buf *sig_buf, bool wan_en, bool is_smart, int tz_min, uint64_t nh_sum, uint64_t nh_xor, const struct eff_mac_pol *eff, size_t neff, const struct parsed_mac_pol *pols, size_t npol);
int sync_mac_policy_collect_and_apply_policers(const struct zc_uci_doc *doc, const struct eff_mac_pol *eff, size_t neff);
uint32_t parse_ds_bt_mode_str(const char *s);
bool sqm_uci_profile_is_balanced(const struct zc_uci_sec *wan);
int sync_mac_policy_runtime(const struct zc_uci_doc *opt_doc, bool force_apply);
size_t collect_nft_rule_hits(struct rule_hit *out, size_t cap);
void append_host_limits_json(struct zc_buf *jb, const struct zte_npu_clients_resp *cl_resp);
void append_flow_caps_json(struct zc_buf *jb, const struct zc_oaf_catalog *app_cat, const struct zte_npu_sqm_flow_cap_entry *fcaps, uint32_t count);
void append_app_limits_json(struct zc_buf *jb, const struct zc_oaf_catalog *app_cat, const struct zc_uci_doc *opt_doc, const struct zte_npu_sqm_flow_cap_entry *fcaps, uint32_t fcap_cnt);
void sqm_sync_oaf_icons(bool en_oaf);
void sqm_ensure_oaf_icons_ready(bool en_oaf, const struct zc_oaf_db_info *dbi);
int cmd_status_json(void);
int cmd_hist_flush(bool force, bool emit_json, bool if_active);
int cmd_hist_clear(int argc, char **argv);
int cmd_mac_clear(int argc, char **argv);
int cmd_mac_snap_json(int argc, char **argv);
int cmd_connections_json(void);
void sqm_resolve_oaf_mode(const struct zc_uci_sec *wan, bool *en_oaf_db, bool *en_custom);

#endif /* SQM_CTL_INTERNAL_H */
