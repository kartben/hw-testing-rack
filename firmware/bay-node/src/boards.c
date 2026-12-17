/*
 * The Zephyr board target of each slot (the bay's one DUT, or a DATA board's
 * ports), for the CI host's hardware map: board, west runner, probe id,
 * console, and whether twister uses it; and the board's nickname and icon, for
 * the page.  Set from the page, saved in settings ("brd/<port>") with the USB identity of the device it was set for: another
 * board in the slot shows up as a mismatch.  tools/bayctl.py hwmap reads them
 * from every node (GET /api/boards).
 *
 * A record follows its board, known by its vendor id and serial number: the
 * board plugged into another port takes its record there.  A record another
 * board's took the place of is put away ("brd/k<n>", the last KNOWN_MAX), and
 * comes back when its board shows up again on any port.  A board without a
 * serial number stays with its port.
 *
 * In a rack the hub keeps them too (docs/rack-protocol.md › Board memory): a
 * board that comes in without a record here gets the one another bay set for
 * it, and that bay lets its own go.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include <ctype.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <zephyr/kernel.h>
#include <zephyr/data/json.h>
#include <zephyr/settings/settings.h>
#include <zephyr/logging/log.h>

#include "bay.h"

LOG_MODULE_REGISTER(boards, CONFIG_BAY_LOG_LEVEL);

#define REC_VERSION 1
#define BOARD_LEN   64
#define RUNNER_LEN  24
#define PROBE_LEN   48
#define CONSOLE_LEN 8
#define NICK_LEN    28 /* UTF-8 bytes, with the NUL: 20 characters and a few accents */
#define ICON_LEN    12
#define KNOWN_MAX   16 /* records put away, for boards off their port */

struct board_rec {
	uint8_t version; /* 0: no target */
	uint8_t map;     /* in twister's hardware map */
	uint8_t pinned;  /* vid, pid, serial: the device it was set for */
	uint8_t pad;
	uint16_t vid;
	uint16_t pid;
	char board[BOARD_LEN];
	char runner[RUNNER_LEN];
	char probe_id[PROBE_LEN];
	char console[CONSOLE_LEN];
	char serial[USB_STR_LEN];
	/* Added later: a record saved before has none (shorter, still read) */
	char nick[NICK_LEN];
	char icon[ICON_LEN];
};

#define REC_V1_LEN offsetof(struct board_rec, nick)

/* As saved while a nickname had 15 bytes: still read */
#define V2_NICK_LEN 16
struct board_rec_v2 {
	uint8_t version;
	uint8_t map;
	uint8_t pinned;
	uint8_t pad;
	uint16_t vid;
	uint16_t pid;
	char board[BOARD_LEN];
	char runner[RUNNER_LEN];
	char probe_id[PROBE_LEN];
	char console[CONSOLE_LEN];
	char serial[USB_STR_LEN];
	char nick[V2_NICK_LEN];
	char icon[ICON_LEN];
};

BUILD_ASSERT(offsetof(struct board_rec_v2, nick) == REC_V1_LEN);

/* A record put away, its board not on any port it had one on */
struct known_rec {
	struct board_rec rec;
	uint32_t stamp; /* when: the oldest is the first to go */
};

struct known_rec_v2 {
	struct board_rec_v2 rec;
	uint32_t stamp;
};

/* The icons the page draws (web/index.html BOARD_ICONS) */
static const char *const icons[] = {
	"arduino", "nordic", "st", "rpi", "espressif", "nxp",
	"silabs", "renesas", "adafruit", "ti", "microchip", "infineon", "m5stack",
};

static BAY_EXT_RAM struct board_rec recs[BOARDS_MAX];
static BAY_EXT_RAM struct known_rec known[KNOWN_MAX];
static uint32_t stamp; /* the newest known[].stamp */
static BAY_EXT_RAM struct usb_dev_info devs[USB_INFO_MAX];
static K_MUTEX_DEFINE(lock);

/* --- Settings: "brd/1" .. "brd/6", "brd/k0" .. "brd/k15" ---------------------- */

static void terminate(struct board_rec *r)
{
	r->board[BOARD_LEN - 1] = '\0';
	r->runner[RUNNER_LEN - 1] = '\0';
	r->probe_id[PROBE_LEN - 1] = '\0';
	r->console[CONSOLE_LEN - 1] = '\0';
	r->serial[USB_STR_LEN - 1] = '\0';
	r->nick[NICK_LEN - 1] = '\0';
	r->icon[ICON_LEN - 1] = '\0';
}

/* A v2 record read into r: its icon moves up, past the longer nickname */
static void widen(struct board_rec *r)
{
	memmove(r->icon, (char *)r + offsetof(struct board_rec_v2, icon), ICON_LEN);
	memset(&r->nick[V2_NICK_LEN], 0, NICK_LEN - V2_NICK_LEN);
}

/* "k<n>": a record put away; -1 for any other name */
static int known_index(const char *name)
{
	char *end;
	unsigned long k;

	if (name[0] != 'k' || !isdigit((int)name[1])) {
		return -1;
	}
	k = strtoul(name + 1, &end, 10);

	return *end == '\0' && k < KNOWN_MAX ? (int)k : -1;
}

static int known_settings_set(int k, size_t len, settings_read_cb read_cb, void *cb_arg)
{
	struct known_rec r;
	ssize_t n;

	if (len != sizeof(r) && len != sizeof(struct known_rec_v2)) {
		return 0;
	}
	memset(&r, 0, sizeof(r));
	n = read_cb(cb_arg, &r, len);
	if (n == (ssize_t)len && len == sizeof(struct known_rec_v2)) {
		memcpy(&r.stamp, (uint8_t *)&r + offsetof(struct known_rec_v2, stamp), sizeof(r.stamp));
		widen(&r.rec);
	}
	if (n == (ssize_t)len && r.rec.version == REC_VERSION) {
		terminate(&r.rec);
		known[k] = r;
		stamp = MAX(stamp, r.stamp);
	}

	return n < 0 ? (int)n : 0;
}

static int boards_settings_set(const char *name, size_t len, settings_read_cb read_cb,
			       void *cb_arg)
{
	struct board_rec r;
	ssize_t n;

	if (name != NULL && known_index(name) >= 0) {
		return known_settings_set(known_index(name), len, read_cb, cb_arg);
	}
	if (name == NULL || name[0] < '1' || name[0] > '0' + BOARDS_MAX || name[1] != '\0') {
		return -ENOENT;
	}
	/* A record from another firmware layout is ignored */
	if (len != sizeof(r) && len != REC_V1_LEN && len != sizeof(struct board_rec_v2)) {
		return 0;
	}
	memset(&r, 0, sizeof(r));
	n = read_cb(cb_arg, &r, len);
	if (n == (ssize_t)len && len == sizeof(struct board_rec_v2)) {
		widen(&r);
	}
	if (n == (ssize_t)len && r.version == REC_VERSION) {
		terminate(&r);
		recs[name[0] - '1'] = r;
	}

	return n < 0 ? (int)n : 0;
}

SETTINGS_STATIC_HANDLER_DEFINE(boards, "brd", NULL, boards_settings_set, NULL, NULL);

int boards_slots(void)
{
	return ports_count() > 0 ? ports_count() : 1;
}

/* --- The device in a slot ----------------------------------------------------- */

/* busid is 1-1.<hub_port> or behind it (a board with its own hub) */
static bool on_hub_port(const char *busid, uint8_t hub_port)
{
	char prefix[12];
	size_t n = snprintf(prefix, sizeof(prefix), "1-1.%u", hub_port);

	return strncmp(busid, prefix, n) == 0 && (busid[n] == '\0' || busid[n] == '.');
}

/* A device a CI host flashes or reads a console through */
static bool useful(const struct usb_dev_info *u)
{
	return u->tty_n > 0 || (u->classes & USB_CLS_PROBE);
}

/*
 * What is in a slot now: of its devices (a board with a hub shows several),
 * the first with a tty or a probe, else the first; NULL when empty
 */
static const struct usb_dev_info *slot_device(int port, int n)
{
	const struct usb_dev_info *best = NULL;
	struct port_info pi;
	bool multi = ports_count() > 0;

	if (multi && ports_info(port, &pi) != 0) {
		return NULL;
	}
	for (int i = 0; i < n; i++) {
		const struct usb_dev_info *u = &devs[i];
		if ((u->classes & USB_CLS_HUB) || (multi && !on_hub_port(u->busid, pi.hub_port))) {
			continue;
		}
		if (best == NULL || (useful(u) && !useful(best))) {
			best = u;
		}
	}

	return best;
}

/*
 * A record set for this board: its vendor and serial number, or its USB ID
 * when it had no serial number
 */
static bool pinned_to(const struct board_rec *r, uint16_t vid, uint16_t pid, const char *serial)
{
	if (r->serial[0] != '\0') {
		return r->vid == vid && strcmp(r->serial, serial) == 0;
	}

	return r->vid == vid && r->pid == pid;
}

static bool is_board(const struct board_rec *r, const struct usb_dev_info *u)
{
	return pinned_to(r, u->vid, u->pid, u->serial);
}

static bool mismatch(const struct board_rec *r, const struct usb_dev_info *u)
{
	return r->version != 0 && r->pinned && u != NULL && !is_board(r, u);
}

/* A record whose board can be found again on another port: by its serial number */
static bool followable(const struct board_rec *r)
{
	return r->version != 0 && r->pinned && r->serial[0] != '\0';
}

static bool same_board(const struct board_rec *a, const struct board_rec *b)
{
	return followable(a) && followable(b) && a->vid == b->vid &&
	       strcmp(a->serial, b->serial) == 0;
}

static const char *label(const struct board_rec *r)
{
	return r->board[0] ? r->board : r->nick;
}

/* --- JSON ------------------------------------------------------------------------ */

static char *put(char *p, char *end, const char *fmt, ...)
{
	va_list ap;
	int n;

	if (p >= end) {
		return end;
	}
	va_start(ap, fmt);
	n = vsnprintf(p, end - p, fmt, ap);
	va_end(ap);

	return n < 0 || n >= end - p ? end : p + n;
}

/* A string field, null when empty */
static char *str_or_null(char *p, char *end, const char *s)
{
	return p >= end ? end : bay_json_str(p, end, s);
}

static char *slot_json(char *p, char *end, int port, const struct usb_dev_info *u)
{
	const struct board_rec *r = &recs[port - 1];
	bool set = r->version != 0 && r->board[0] != '\0';
	char name[24];

	bay_slot_name(ports_count() > 0 ? port : 0, name, sizeof(name));
	p = put(p, end, "{\"slot\":\"%s\",\"port\":%d,\"board\":", name, port);
	p = str_or_null(p, end, set ? r->board : "");
	p = put(p, end, ",\"runner\":");
	p = str_or_null(p, end, set ? r->runner : "");
	p = put(p, end, ",\"probe_id\":");
	p = str_or_null(p, end, set ? r->probe_id : "");
	p = put(p, end, ",\"console\":\"%s\",\"map\":%s,\"pinned\":", set ? r->console : "usb",
		!set || r->map ? "true" : "false");
	if (r->version != 0 && r->pinned) {
		p = put(p, end, "{\"vid\":\"%04x\",\"pid\":\"%04x\",\"serial\":", r->vid, r->pid);
		p = str_or_null(p, end, r->serial);
		p = put(p, end, "}");
	} else {
		p = put(p, end, "null");
	}

	p = put(p, end, ",\"device\":");
	if (u != NULL) {
		p = put(p, end, "{\"busid\":\"%s\",\"vid\":\"%04x\",\"pid\":\"%04x\",",
			u->busid, u->vid, u->pid);
		p = put(p, end, "\"manufacturer\":");
		p = str_or_null(p, end, u->manufacturer);
		p = put(p, end, ",\"product\":");
		p = str_or_null(p, end, u->product);
		p = put(p, end, ",\"serial\":");
		p = str_or_null(p, end, u->serial);
		p = put(p, end, ",\"strings\":%s,\"ttys\":[", u->strings ? "true" : "false");
		for (int i = 0; i < u->tty_n; i++) {
			/* As udev numbers them: ID_USB_INTERFACE_NUM, a serial chip's port 0 */
			p = put(p, end, "%s{\"if\":\"%02x\"%s}", i ? "," : "", u->tty_if[i],
				u->tty_bridge ? ",\"port\":0" : "");
		}
		p = put(p, end, "]}");
	} else {
		p = put(p, end, "null");
	}

	p = put(p, end, ",\"nick\":");
	p = str_or_null(p, end, r->version ? r->nick : "");
	p = put(p, end, ",\"icon\":");
	p = str_or_null(p, end, r->version ? r->icon : "");

	return put(p, end, ",\"mismatch\":%s}", mismatch(r, u) ? "true" : "false");
}

int boards_json(char *buf, size_t size)
{
	char *p = buf, *end = buf + size;
	int n;

	k_mutex_lock(&lock, K_FOREVER);
	n = usb_info_list(devs, ARRAY_SIZE(devs));
	p = put(p, end, "{\"slots\":[");
	for (int port = 1; port <= boards_slots(); port++) {
		p = put(p, end, port > 1 ? "," : "");
		p = slot_json(p, end, port, slot_device(port, MAX(n, 0)));
	}
	p = put(p, end, "]}");
	k_mutex_unlock(&lock);

	return p < end ? p - buf : -ENOMEM;
}

int boards_slot_json(char *buf, size_t size, int port)
{
	char *p;
	int n;

	if (port < 1 || port > boards_slots()) {
		return -ENOENT;
	}
	k_mutex_lock(&lock, K_FOREVER);
	n = usb_info_list(devs, ARRAY_SIZE(devs));
	p = slot_json(buf, buf + size, port, slot_device(port, MAX(n, 0)));
	k_mutex_unlock(&lock);

	return p < buf + size ? p - buf : -ENOMEM;
}

/* --- PUT /api/ports/<n>/board ---------------------------------------------------- */

struct pin_req {
	char *vid;
	char *pid;
	char *serial;
};

struct board_req {
	char *board;
	char *runner;
	char *probe_id;
	char *console;
	bool map;
	struct pin_req pin;
	char *nick;
	char *icon;
};

static const struct json_obj_descr pin_descr[] = {
	JSON_OBJ_DESCR_PRIM(struct pin_req, vid, JSON_TOK_STRING),
	JSON_OBJ_DESCR_PRIM(struct pin_req, pid, JSON_TOK_STRING),
	JSON_OBJ_DESCR_PRIM(struct pin_req, serial, JSON_TOK_STRING),
};

/* Null values are skipped: as if the field were not there */
static const struct json_obj_descr board_descr[] = {
	JSON_OBJ_DESCR_PRIM(struct board_req, board, JSON_TOK_STRING),
	JSON_OBJ_DESCR_PRIM(struct board_req, runner, JSON_TOK_STRING),
	JSON_OBJ_DESCR_PRIM(struct board_req, probe_id, JSON_TOK_STRING),
	JSON_OBJ_DESCR_PRIM(struct board_req, console, JSON_TOK_STRING),
	JSON_OBJ_DESCR_PRIM(struct board_req, map, JSON_TOK_TRUE),
	JSON_OBJ_DESCR_OBJECT(struct board_req, pin, pin_descr),
	JSON_OBJ_DESCR_PRIM(struct board_req, nick, JSON_TOK_STRING),
	JSON_OBJ_DESCR_PRIM(struct board_req, icon, JSON_TOK_STRING),
};

#define F_BOARD   BIT(0)
#define F_RUNNER  BIT(1)
#define F_PROBE   BIT(2)
#define F_CONSOLE BIT(3)
#define F_MAP     BIT(4)
#define F_PIN     BIT(5)
#define F_NICK    BIT(6)
#define F_ICON    BIT(7)

/* 1 to max characters, each one ok() */
static bool made_of(const char *s, size_t max, bool (*ok)(char c))
{
	size_t n = strlen(s);

	if (n == 0 || n > max) {
		return false;
	}
	for (size_t i = 0; i < n; i++) {
		if (!ok(s[i])) {
			return false;
		}
	}

	return true;
}

static bool alnum(char c)
{
	return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
}

/* Zephyr board targets: nucleo_g474re, mimxrt1060_evk@B/mimxrt1062/qspi */
static bool board_char(char c)
{
	return alnum(c) || strchr("_@./+-", c) != NULL;
}

static bool runner_char(char c)
{
	return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
}

/* A probe's serial number: printable, no space, quote or backslash (JSON as is) */
static bool probe_char(char c)
{
	return c > ' ' && c <= '~' && c != '"' && c != '\\';
}

static bool serial_char(char c)
{
	return c >= ' ' && c <= '~' && c != '"' && c != '\\';
}

/* A nickname: UTF-8 text, no control character, quote or backslash */
static bool nick_char(char c)
{
	unsigned char u = c;

	return u >= 0x80 || (u >= ' ' && u != 0x7f && c != '"' && c != '\\');
}

static bool icon_valid(const char *s)
{
	for (size_t i = 0; i < ARRAY_SIZE(icons); i++) {
		if (strcmp(s, icons[i]) == 0) {
			return true;
		}
	}

	return false;
}

static bool hex4(const char *s, uint16_t *v)
{
	char *e;
	unsigned long n = strtoul(s, &e, 16);

	if (strlen(s) != 4 || *e != '\0') {
		return false;
	}
	*v = (uint16_t)n;

	return true;
}

static bool console_valid(const char *c)
{
	return strcmp(c, "usb") == 0 || strcmp(c, "aux") == 0 || strcmp(c, "none") == 0 ||
	       (strncmp(c, "usb:", 4) == 0 && strlen(c) == 6 && isxdigit((int)c[4]) &&
		isxdigit((int)c[5]) && !isupper((int)c[4]) && !isupper((int)c[5]));
}

static int save(int port)
{
	char key[8];

	snprintf(key, sizeof(key), "brd/%d", port);

	return recs[port - 1].version != 0
		       ? settings_save_one(key, &recs[port - 1], sizeof(recs[port - 1]))
		       : settings_delete(key);
}

static int save_known(int k)
{
	char key[16];

	snprintf(key, sizeof(key), "brd/k%d", k);

	return known[k].rec.version != 0 ? settings_save_one(key, &known[k], sizeof(known[k]))
					 : settings_delete(key);
}

/* --- Records put away ------------------------------------------------------------ */

static int known_find(const struct board_rec *r)
{
	for (int k = 0; k < KNOWN_MAX; k++) {
		if (same_board(&known[k].rec, r)) {
			return k;
		}
	}

	return -1;
}

/* The record put away for the board in a slot, or -1 */
static int known_of(const struct usb_dev_info *u)
{
	for (int k = 0; k < KNOWN_MAX; k++) {
		if (followable(&known[k].rec) && is_board(&known[k].rec, u)) {
			return k;
		}
	}

	return -1;
}

/* Put away a record (one with a serial number), over its board's older one or the oldest */
static void remember(const struct board_rec *r)
{
	int k = known_find(r);

	if (!followable(r)) {
		return;
	}
	for (int i = 0; k < 0 && i < KNOWN_MAX; i++) {
		if (known[i].rec.version == 0) {
			k = i;
		}
	}
	if (k < 0) {
		k = 0;
		for (int i = 1; i < KNOWN_MAX; i++) {
			if (known[i].stamp < known[k].stamp) {
				k = i;
			}
		}
	}
	known[k] = (struct known_rec){.rec = *r, .stamp = ++stamp};
	(void)save_known(k);
}

/* A board's record put away is out of date once its board has one on a port */
static void forget(const struct board_rec *r)
{
	int k = known_find(r);

	if (k >= 0) {
		memset(&known[k], 0, sizeof(known[k]));
		(void)save_known(k);
	}
}

/* --- The rack's board memory, on the hub (docs/rack-protocol.md) ---------------- */

BUILD_ASSERT(RACK_SERIAL_LEN == USB_STR_LEN &&
	     SIZEOF_FIELD(struct rack_board, board) == BOARD_LEN &&
	     SIZEOF_FIELD(struct rack_board, runner) == RUNNER_LEN &&
	     SIZEOF_FIELD(struct rack_board, probe_id) == PROBE_LEN &&
	     SIZEOF_FIELD(struct rack_board, console) == CONSOLE_LEN &&
	     SIZEOF_FIELD(struct rack_board, nick) == NICK_LEN &&
	     SIZEOF_FIELD(struct rack_board, icon) == ICON_LEN);

/* Under the lock, as everything that uses them */
static BAY_EXT_RAM struct rack_board msg_board;
static BAY_EXT_RAM uint8_t msg_buf[RACK_MSG_MAX];
static BAY_EXT_RAM struct board_rec msg_rec;

static void to_rack(const struct board_rec *r, struct rack_board *b)
{
	memset(b, 0, sizeof(*b));
	b->key.vid = r->vid;
	b->pid = r->pid;
	b->map = r->map;
	strcpy(b->key.serial, r->serial);
	strcpy(b->board, r->board);
	strcpy(b->runner, r->runner);
	strcpy(b->probe_id, r->probe_id);
	strcpy(b->console, r->console);
	strcpy(b->nick, r->nick);
	strcpy(b->icon, r->icon);
}

static void from_rack(const struct rack_board *b, struct board_rec *r)
{
	memset(r, 0, sizeof(*r));
	r->version = REC_VERSION;
	r->pinned = 1;
	r->vid = b->key.vid;
	r->pid = b->pid;
	r->map = b->map;
	strcpy(r->serial, b->key.serial);
	strcpy(r->board, b->board);
	strcpy(r->runner, b->runner);
	strcpy(r->probe_id, b->probe_id);
	strcpy(r->console, b->console);
	strcpy(r->nick, b->nick);
	strcpy(r->icon, b->icon);
}

/* --- The boards the hub was told are plugged in here ---------------------------- */

/* Their vid and serial number (a hash of it) */
static struct {
	uint16_t vid;
	uint32_t serial;
} told[BOARDS_MAX];
static int n_told;

static uint32_t serial_hash(const char *s)
{
	uint32_t h = 2166136261u; /* FNV-1a */

	for (; *s != '\0'; s++) {
		h = (h ^ (uint8_t)*s) * 16777619u;
	}

	return h;
}

static int told_find(const struct board_rec *r)
{
	uint32_t h = serial_hash(r->serial);

	for (int t = 0; t < n_told; t++) {
		if (told[t].vid == r->vid && told[t].serial == h) {
			return t;
		}
	}

	return -1;
}

static void told_set(const struct board_rec *r, bool in)
{
	int t = told_find(r);

	if (in && t < 0 && n_told < ARRAY_SIZE(told)) {
		told[n_told].vid = r->vid;
		told[n_told].serial = serial_hash(r->serial);
		n_told++;
	} else if (!in && t >= 0) {
		told[t] = told[--n_told];
	}
}

/* A message to the hub about a record's board (only its key, but for PUT) */
static void tell_hub(uint8_t op, uint8_t flags, const struct board_rec *r)
{
	int len;

	if (op == RACK_MEM_PUT || op == RACK_MEM_FORGET) {
		told_set(r, op == RACK_MEM_PUT && (flags & RACK_MEM_PRESENT));
	}
	to_rack(r, &msg_board);
	len = rack_mem_enc(msg_buf, sizeof(msg_buf), op, flags, &msg_board);
	if (len > 0) {
		(void)bay_rack_mem_send(msg_buf, len);
	}
}

static void ask_hub(const struct usb_dev_info *u)
{
	memset(&msg_rec, 0, sizeof(msg_rec));
	msg_rec.vid = u->vid;
	strcpy(msg_rec.serial, u->serial);
	tell_hub(RACK_MEM_GET, 0, &msg_rec);
}

/*
 * After the ports changed: tell the hub of each board plugged in or out since
 * it last heard, with its record (on a port, or put away).  in[]: the device
 * in each slot.
 */
static void tell_plugged(const struct usb_dev_info *const in[], int slots)
{
	for (int t = n_told - 1; t >= 0; t--) {
		const struct board_rec *r = NULL;
		bool still = false;

		for (int port = 1; port <= slots && r == NULL; port++) {
			const struct board_rec *p = &recs[port - 1];

			if (followable(p) && p->vid == told[t].vid &&
			    serial_hash(p->serial) == told[t].serial) {
				r = p;
				still = in[port - 1] != NULL && is_board(p, in[port - 1]);
			}
		}
		for (int k = 0; k < KNOWN_MAX && r == NULL; k++) {
			const struct board_rec *p = &known[k].rec;

			if (followable(p) && p->vid == told[t].vid &&
			    serial_hash(p->serial) == told[t].serial) {
				r = p;
			}
		}
		if (r == NULL) {
			/* Its record went (another bay holds it now): nothing to tell */
			told[t] = told[--n_told];
		} else if (!still) {
			tell_hub(RACK_MEM_PUT, 0, r);
		}
	}
	for (int port = 1; port <= slots; port++) {
		const struct board_rec *r = &recs[port - 1];

		if (followable(r) && in[port - 1] != NULL && is_board(r, in[port - 1]) &&
		    told_find(r) < 0) {
			tell_hub(RACK_MEM_PUT, RACK_MEM_PRESENT, r);
		}
	}
}

/* --- A board on another port -------------------------------------------------- */

/*
 * The record of the board in a port that has none of its own: on a port the
 * board left (that port's own board is not in it), else put away.  The
 * record it replaces is put away.  A port whose record no serial number
 * identifies keeps it: "another board in the slot".  Two ports with a record
 * for the board (two boards with one serial number): neither moves.
 * -EBUSY: the USB host is busy, nothing done.
 */
int boards_follow(void)
{
	const struct usb_dev_info *in[BOARDS_MAX];
	int slots = boards_slots();
	int n;

	/* A DATA board the node does not know: which port is which is unknown */
	if (ports_board() == DATA_UNKNOWN) {
		return 0;
	}
	k_mutex_lock(&lock, K_FOREVER);
	n = usb_info_list(devs, ARRAY_SIZE(devs));
	if (n < 0) {
		k_mutex_unlock(&lock);
		return n;
	}
	for (int port = 1; port <= slots; port++) {
		in[port - 1] = slot_device(port, n);
	}
	for (int port = 1; port <= slots; port++) {
		const struct usb_dev_info *u = in[port - 1];
		struct board_rec *r = &recs[port - 1];
		struct board_rec found;
		int from = 0, count = 0, k = -1;

		if (u == NULL || !u->strings || u->serial[0] == '\0' ||
		    (r->version != 0 && (!mismatch(r, u) || !followable(r)))) {
			continue;
		}
		for (int q = 1; q <= slots; q++) {
			const struct board_rec *o = &recs[q - 1];

			if (q != port && followable(o) && is_board(o, u) &&
			    (in[q - 1] == NULL || !is_board(o, in[q - 1]))) {
				from = q;
				count++;
			}
		}
		if (count > 1) {
			LOG_WRN("port %d: %04x:%04x S/N %s: %d ports have a target for it", port, u->vid,
				u->pid, u->serial, count);
			continue;
		}
		if (count == 0) {
			k = known_of(u);
			if (k < 0) {
				/* Not here: another bay's, perhaps */
				ask_hub(u);
				continue;
			}
		}
		if (from != 0) {
			found = recs[from - 1];
			memset(&recs[from - 1], 0, sizeof(recs[from - 1]));
			(void)save(from);
		} else {
			found = known[k].rec;
			memset(&known[k], 0, sizeof(known[k]));
			(void)save_known(k);
		}
		remember(r);
		*r = found;
		(void)save(port);
		if (from != 0) {
			LOG_INF("port %d: %s follows its board from port %d", port, label(r), from);
		} else {
			LOG_INF("port %d: %s, its board back", port, label(r));
		}
		/* Held here, its board in: the hub's own is newer if another bay had it since */
		tell_hub(RACK_MEM_PUT, RACK_MEM_PRESENT, r);
	}
	tell_plugged(in, slots);
	k_mutex_unlock(&lock);

	return 0;
}

static void follow_handler(struct k_work *work);
static K_WORK_DELAYABLE_DEFINE(follow_work, follow_handler);

static void follow_handler(struct k_work *work)
{
	ARG_UNUSED(work);
	if (boards_follow() == -EBUSY) {
		k_work_reschedule(&follow_work, K_SECONDS(1));
	}
}

void boards_usb_changed(void)
{
	k_work_reschedule(&follow_work, K_NO_WAIT);
}

/* The record for a board in a port here, from the hub: in the port, as a local one would be */
static void on_record(const struct rack_board *b)
{
	struct board_rec *r = &msg_rec;
	int n = usb_info_list(devs, ARRAY_SIZE(devs));

	from_rack(b, r);
	for (int port = 1; port <= boards_slots() && n >= 0; port++) {
		const struct usb_dev_info *u = slot_device(port, n);
		struct board_rec *cur = &recs[port - 1];

		/* A record that stays with its port: no serial number tells its board */
		if (u == NULL || !is_board(r, u) ||
		    (cur->version != 0 && !is_board(cur, u) && !followable(cur))) {
			continue;
		}
		if (cur->version != 0 && is_board(cur, u)) {
			struct rack_board now;

			to_rack(cur, &now);
			if (memcmp(&now, b, sizeof(now)) == 0) {
				return;
			}
		} else {
			remember(cur);
		}
		forget(r);
		*cur = *r;
		(void)save(port);
		/* The hub took it as plugged in here when this bay asked */
		told_set(cur, true);
		LOG_INF("port %d: %s, its target from the rack", port, label(cur));
		return;
	}
}

/* Another bay holds the record now: this one's copy goes, unless its board is here */
static void on_drop(const struct rack_board *b)
{
	int n = usb_info_list(devs, ARRAY_SIZE(devs));
	int k;

	for (int port = 1; port <= boards_slots() && n >= 0; port++) {
		const struct usb_dev_info *u = slot_device(port, n);
		struct board_rec *cur = &recs[port - 1];

		if (!followable(cur) || cur->vid != b->key.vid ||
		    strcmp(cur->serial, b->key.serial) != 0 || (u != NULL && is_board(cur, u))) {
			continue;
		}
		LOG_INF("port %d: %s, its board in another bay now", port, label(cur));
		memset(cur, 0, sizeof(*cur));
		(void)save(port);
	}
	from_rack(b, &msg_rec);
	k = known_find(&msg_rec);
	if (k >= 0) {
		memset(&known[k], 0, sizeof(known[k]));
		(void)save_known(k);
	}
}

void boards_rack_handle(const uint8_t *msg, size_t len)
{
	static BAY_EXT_RAM struct rack_board b;
	uint8_t op, flags;

	k_mutex_lock(&lock, K_FOREVER);
	if (rack_mem_dec(msg, len, &op, &flags, &b) == 0) {
		if (op == RACK_MEM_RECORD) {
			on_record(&b);
		} else if (op == RACK_MEM_DROP) {
			on_drop(&b);
		}
	}
	k_mutex_unlock(&lock);
}

struct rack_msg_buf {
	uint16_t len;
	uint8_t data[RACK_MSG_MAX];
};

K_MSGQ_DEFINE(rack_msgq, sizeof(struct rack_msg_buf), 4, 4);

static void rack_handler(struct k_work *work)
{
	static struct rack_msg_buf m;

	ARG_UNUSED(work);
	while (k_msgq_get(&rack_msgq, &m, K_NO_WAIT) == 0) {
		boards_rack_handle(m.data, m.len);
	}
}

static K_WORK_DEFINE(rack_work, rack_handler);

void boards_rack_rx(const uint8_t *msg, size_t len)
{
	struct rack_msg_buf m = {.len = (uint16_t)MIN(len, sizeof(m.data))};

	memcpy(m.data, msg, m.len);
	if (k_msgq_put(&rack_msgq, &m, K_NO_WAIT) != 0) {
		LOG_WRN("a board memory message from the hub dropped");
	}
	k_work_submit(&rack_work);
}

/* Tell the hub the next record held here, from *next on: false once there are none left */
static bool sync_step(int *next)
{
	bool sent = false;
	int n;

	k_mutex_lock(&lock, K_FOREVER);
	n = usb_info_list(devs, ARRAY_SIZE(devs));
	for (; *next < BOARDS_MAX + KNOWN_MAX && !sent; (*next)++) {
		int i = *next;

		if (i < BOARDS_MAX) {
			const struct usb_dev_info *u =
				i < boards_slots() && n >= 0 ? slot_device(i + 1, n) : NULL;

			if (i < boards_slots() && followable(&recs[i])) {
				tell_hub(RACK_MEM_PUT,
					 u != NULL && is_board(&recs[i], u) ? RACK_MEM_PRESENT : 0,
					 &recs[i]);
				sent = true;
			}
		} else if (followable(&known[i - BOARDS_MAX].rec)) {
			tell_hub(RACK_MEM_PUT, 0, &known[i - BOARDS_MAX].rec);
			sent = true;
		}
	}
	k_mutex_unlock(&lock);

	return sent;
}

static int sync_next;

static void sync_handler(struct k_work *work)
{
	if (sync_step(&sync_next)) {
		k_work_reschedule(k_work_delayable_from_work(work), K_MSEC(20));
	}
}

static K_WORK_DELAYABLE_DEFINE(sync_work, sync_handler);

void boards_rack_joined(uint8_t id)
{
	/* Once the boards in the ports are enumerated; the nodes one after the other */
	sync_next = 0;
	k_work_reschedule(&sync_work,
			  K_MSEC(5000 + 100 * (RACK_NODE_ROW(id) * RACK_POSITIONS + RACK_NODE_POS(id))));
}

void boards_rack_sync(void)
{
	int next = 0;

	while (sync_step(&next)) {
	}
}

/* The device in the slot now, as a record's pin; false when the slot is empty */
static bool pin_to_slot(int port, struct board_rec *r)
{
	const struct usb_dev_info *u;
	int n;

	k_mutex_lock(&lock, K_FOREVER);
	n = usb_info_list(devs, ARRAY_SIZE(devs));
	u = slot_device(port, MAX(n, 0));
	if (u != NULL) {
		r->pinned = 1;
		r->vid = u->vid;
		r->pid = u->pid;
		strcpy(r->serial, u->serial);
	}
	k_mutex_unlock(&lock);

	return u != NULL;
}

/* Nothing left in a record: no target, nickname or icon */
static bool rec_empty(const struct board_rec *r)
{
	return r->board[0] == '\0' && r->nick[0] == '\0' && r->icon[0] == '\0';
}

/*
 * A port's new record.  put_away: the one it replaces, another board's, is
 * put away for when that board shows up again (a target cleared is not).
 * about: the board a record cleared was for, which the rack forgets too.
 */
static const char *store(int port, const struct board_rec *r, bool put_away,
			 const struct board_rec *about)
{
	const struct usb_dev_info *u;
	int ret, n;

	k_mutex_lock(&lock, K_FOREVER);
	if (put_away && !same_board(&recs[port - 1], r)) {
		remember(&recs[port - 1]);
	}
	forget(r);
	recs[port - 1] = *r;
	ret = save(port);

	/* The rack's memory: the board's new record, or none for it any more */
	if (followable(r)) {
		n = usb_info_list(devs, ARRAY_SIZE(devs));
		u = slot_device(port, MAX(n, 0));
		tell_hub(RACK_MEM_PUT,
			 RACK_MEM_EDIT | (u != NULL && is_board(r, u) ? RACK_MEM_PRESENT : 0), r);
	} else if (r->version == 0 && about != NULL && about->pinned && about->serial[0] != '\0') {
		tell_hub(RACK_MEM_FORGET, 0, about);
	}
	k_mutex_unlock(&lock);

	return ret == 0 ? NULL : "not saved";
}

/*
 * The body's nickname and icon over the record's (absent: kept, "": none).
 * With neither a board nor a pin in the body, only they change.
 */
static const char *put_name(int fields, const struct board_req *req, struct board_rec *r)
{
	if ((fields & F_NICK) && req->nick[0] != '\0' &&
	    !made_of(req->nick, NICK_LEN - 1, nick_char)) {
		return "nick: 1-27 bytes of text, no quote or backslash";
	}
	if ((fields & F_ICON) && req->icon[0] != '\0' && !icon_valid(req->icon)) {
		return "icon: arduino, nordic, st, rpi, espressif, nxp, silabs, renesas, adafruit, ti, "
		       "microchip, infineon or m5stack";
	}
	if (fields & F_NICK) {
		strcpy(r->nick, req->nick);
	}
	if (fields & F_ICON) {
		strcpy(r->icon, req->icon);
	}

	return NULL;
}

/* A body's pin: false when it is not one */
static bool pin_of(const struct pin_req *pin, struct board_rec *r)
{
	if (pin->vid == NULL || pin->pid == NULL || !hex4(pin->vid, &r->vid) ||
	    !hex4(pin->pid, &r->pid) ||
	    (pin->serial != NULL && pin->serial[0] != '\0' &&
	     !made_of(pin->serial, USB_STR_LEN - 1, serial_char))) {
		return false;
	}
	strcpy(r->serial, pin->serial != NULL ? pin->serial : "");
	r->pinned = 1;

	return true;
}

const char *boards_put(int port, char *body, size_t len)
{
	static struct board_req req;
	struct board_rec r = {.version = REC_VERSION, .map = 1};
	struct board_rec old, pin = {0};
	bool target, mine;
	const char *err;
	int fields;

	if (port < 1 || port > boards_slots()) {
		return "no such port";
	}
	memset(&req, 0, sizeof(req));
	fields = json_obj_parse(body, len, board_descr, ARRAY_SIZE(board_descr), &req);
	if (fields < 0) {
		return "bad JSON";
	}
	target = (fields & F_BOARD) && req.board[0] != '\0';

	/* The board the record is for: the body's pin (a restore), else the one in the slot now */
	if (target && (fields & F_PIN)) {
		if (!pin_of(&req.pin, &pin)) {
			return "pin: {\"vid\": \"0483\", \"pid\": \"374b\", \"serial\": \"...\"}";
		}
	} else {
		(void)pin_to_slot(port, &pin);
	}
	k_mutex_lock(&lock, K_FOREVER);
	old = recs[port - 1];
	k_mutex_unlock(&lock);

	/* The slot's record is that board's (or no board's in particular): its name stays */
	mine = old.version != 0 &&
	       !(followable(&old) && pin.pinned && !pinned_to(&old, pin.vid, pin.pid, pin.serial));
	strcpy(r.nick, mine ? old.nick : "");
	strcpy(r.icon, mine ? old.icon : "");
	err = put_name(fields, &req, &r);
	if (err != NULL) {
		return err;
	}

	/* Only a nickname or an icon: the target stays */
	if (!(fields & (F_BOARD | F_PIN)) && (fields & (F_NICK | F_ICON))) {
		if (mine) {
			strcpy(old.nick, r.nick);
			strcpy(old.icon, r.icon);
			r = old;
		} else if (pin.pinned) {
			r.pinned = 1;
			r.vid = pin.vid;
			r.pid = pin.pid;
			strcpy(r.serial, pin.serial);
		}
		if (rec_empty(&r)) {
			memset(&r, 0, sizeof(r));
		}
		return store(port, &r, !mine, mine ? &old : &pin);
	}

	/* No board: the slot has no target any more (its nickname and icon stay) */
	if (!target) {
		const struct board_rec *to = mine ? &old : &pin;

		if (r.nick[0] == '\0' && r.icon[0] == '\0') {
			memset(&r, 0, sizeof(r));
		} else if (to->pinned) {
			r.pinned = 1;
			r.vid = to->vid;
			r.pid = to->pid;
			strcpy(r.serial, to->serial);
		}
		return store(port, &r, !mine, to);
	}
	if (!made_of(req.board, BOARD_LEN - 1, board_char)) {
		return "board: a Zephyr board target, 1-63 of A-Z a-z 0-9 _ @ . / + -";
	}
	strcpy(r.board, req.board);
	if ((fields & F_RUNNER) && req.runner[0] != '\0') {
		if (!made_of(req.runner, RUNNER_LEN - 1, runner_char)) {
			return "runner: a west runner, 1-23 of a-z 0-9 _ -";
		}
		strcpy(r.runner, req.runner);
	}
	if ((fields & F_PROBE) && req.probe_id[0] != '\0') {
		if (!made_of(req.probe_id, PROBE_LEN - 1, probe_char)) {
			return "probe_id: 1-47 printable characters, no space, quote or backslash";
		}
		strcpy(r.probe_id, req.probe_id);
	}
	strcpy(r.console, "usb");
	if ((fields & F_CONSOLE) && req.console[0] != '\0') {
		if (!console_valid(req.console)) {
			return "console: usb, usb:<interface, 2 hex digits>, aux or none";
		}
		if (strcmp(req.console, "aux") == 0 && ports_count() > 0) {
			return "console: a DATA x4 port has no AUX UART: its board's USB, or none";
		}
		strcpy(r.console, req.console);
	}
	if (fields & F_MAP) {
		r.map = req.map;
	}
	if (pin.pinned) {
		r.pinned = 1;
		r.vid = pin.vid;
		r.pid = pin.pid;
		strcpy(r.serial, pin.serial);
	}

	LOG_INF("port %d: board %s", port, r.board);

	return store(port, &r, true, NULL);
}
