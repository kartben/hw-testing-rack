/*
 * Board targets follow their board (src/boards.c), on a DATA x4's four ports:
 * the ports and the USB devices plugged in them are stubs, the records go to
 * ZMS on the simulated flash.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include <stdio.h>
#include <string.h>

#include <zephyr/ztest.h>
#include <zephyr/storage/flash_map.h>
#include <zephyr/settings/settings.h>

#include "bay.h"

#define PORTS 4

/* The boards: a serial number each, but C (none) and E1/E2 (one for two) */
static const struct usb_dev_info A = {.vid = 0x1fc9, .pid = 0x0143, .serial = "3ZQ1J4ZBMTNKS"};
static const struct usb_dev_info B = {.vid = 0x0483, .pid = 0x374b, .serial = "066DFF49515"};
static const struct usb_dev_info C = {.vid = 0x1a86, .pid = 0x7523};
static const struct usb_dev_info D = {.vid = 0x303a, .pid = 0x1001, .serial = "34:85:18:9A:3C:10"};
static const struct usb_dev_info E1 = {.vid = 0x10c4, .pid = 0xea60, .serial = "0001"};
static const struct usb_dev_info E2 = {.vid = 0x10c4, .pid = 0xea60, .serial = "0001"};
/* Boards the tests above never set: nothing of theirs on this node yet */
static const struct usb_dev_info G = {.vid = 0x2341, .pid = 0x0069, .serial = "G0001"};
static const struct usb_dev_info H = {.vid = 0x239a, .pid = 0x80f4, .serial = "H0001"};

static const struct usb_dev_info *plugged[PORTS + 1];
static bool unknown_board;

/* What the node told the hub, while it is in a rack */
static bool racked;
static struct {
	uint8_t op;
	uint8_t flags;
	struct rack_board b;
} told[64];
static int n_told;

/* --- What boards.c asks of the rest of the node --------------------------- */

int ports_count(void)
{
	return PORTS;
}

enum data_board ports_board(void)
{
	return unknown_board ? DATA_UNKNOWN : DATA_X4;
}

int ports_info(int slot, struct port_info *pi)
{
	memset(pi, 0, sizeof(*pi));
	pi->slot = slot;
	pi->hub_port = slot;

	return 0;
}

/* The DATA x4's hub at 1-1, each board behind it on 1-1.<port> */
int usb_info_list(struct usb_dev_info *out, int max)
{
	int n = 0;

	if (max > 0) {
		out[n++] = (struct usb_dev_info){.busid = "1-1", .vid = 0x0424, .pid = 0x2517,
						 .classes = USB_CLS_HUB, .strings = true};
	}
	for (int port = 1; port <= PORTS && n < max; port++) {
		if (plugged[port] != NULL) {
			out[n] = *plugged[port];
			snprintf(out[n].busid, sizeof(out[n].busid), "1-1.%d", port);
			out[n].strings = true;
			out[n].tty_n = 1;
			n++;
		}
	}

	return n;
}

void bay_slot_name(int port, char *buf, size_t size)
{
	snprintf(buf, size, "b3.%d", port);
}

char *bay_json_str(char *p, char *end, const char *s)
{
	return p + snprintf(p, end - p, s == NULL || s[0] == '\0' ? "null" : "\"%s\"", s);
}

int bay_rack_mem_send(const uint8_t *msg, size_t len)
{
	if (!racked) {
		return -ENOTCONN;
	}
	zassert_true(n_told < ARRAY_SIZE(told));
	zassert_ok(rack_mem_dec(msg, len, &told[n_told].op, &told[n_told].flags, &told[n_told].b));
	n_told++;

	return 0;
}

/* --- Helpers -------------------------------------------------------------- */

static void plug(int port, const struct usb_dev_info *u)
{
	plugged[port] = u;
}

static void put(int port, const char *json)
{
	char body[256];
	const char *err;

	strcpy(body, json);
	err = boards_put(port, body, strlen(body));
	zassert_is_null(err, "port %d: %s: %s", port, json, err);
}

/* A field of port n's record, as GET /api/ports/<n>/board gives it: "null" when unset */
static const char *field(int port, const char *name)
{
	static char doc[1024];
	static char value[64];
	char key[24];
	const char *p, *q;

	zassert_true(boards_slot_json(doc, sizeof(doc), port) > 0);
	snprintf(key, sizeof(key), "\"%s\":", name);
	p = strstr(doc, key);
	zassert_not_null(p, "%s: no %s", doc, name);
	p += strlen(key);
	if (*p == '"') {
		q = strchr(++p, '"');
	} else {
		q = p + strcspn(p, ",}");
	}
	snprintf(value, sizeof(value), "%.*s", (int)(q - p), p);

	return value;
}

static void clear_all(void)
{
	for (int port = 1; port <= PORTS; port++) {
		put(port, "{\"board\": \"\", \"nick\": \"\", \"icon\": \"\"}");
		plug(port, NULL);
	}
}

/* The stored records: the board target of each key under brd/ */
struct stored {
	char board[PORTS + 1][64];
	int known;
	char known_boards[256];
};

static int stored_cb(const char *key, size_t len, settings_read_cb read_cb, void *cb_arg,
		     void *param)
{
	struct stored *s = param;
	uint8_t rec[512];
	ssize_t n = read_cb(cb_arg, rec, MIN(len, sizeof(rec)));
	/* version, map, pinned, pad, vid, pid: the board target starts at 8 */
	const char *board = (const char *)&rec[8];

	if (n < 8 + 64) {
		return 0;
	}
	if (key[0] == 'k') {
		s->known++;
		strncat(s->known_boards, board, sizeof(s->known_boards) - strlen(s->known_boards) - 2);
		strcat(s->known_boards, " ");
	} else if (key[0] >= '1' && key[0] <= '0' + PORTS) {
		snprintf(s->board[key[0] - '0'], sizeof(s->board[0]), "%.63s", board);
	}

	return 0;
}

static void stored(struct stored *s)
{
	memset(s, 0, sizeof(*s));
	zassert_ok(settings_load_subtree_direct("brd", stored_cb, s));
}

/* --- Tests ---------------------------------------------------------------- */

static void *setup(void)
{
	const struct flash_area *fa;

	zassert_ok(flash_area_open(PARTITION_ID(storage_partition), &fa));
	zassert_ok(flash_area_erase(fa, 0, fa->fa_size));
	flash_area_close(fa);
	zassert_ok(settings_subsys_init());
	zassert_ok(settings_load());

	return NULL;
}

static void before(void *f)
{
	ARG_UNUSED(f);
	unknown_board = false;
	racked = false;
	clear_all();
	n_told = 0;
}

ZTEST_SUITE(boards, NULL, setup, before, NULL, NULL);

/* A board moved to another port takes its target, nickname and icon there */
ZTEST(boards, test_moved)
{
	plug(1, &A);
	plug(2, &B);
	put(1, "{\"board\": \"frdm_mcxn947/mcxn947/cpu0\", \"runner\": \"linkserver\"}");
	put(2, "{\"board\": \"nucleo_g474re\", \"nick\": \"Nucleo\", \"icon\": \"st\"}");

	plug(2, NULL);
	plug(4, &B);
	zassert_ok(boards_follow());
	zassert_str_equal(field(4, "board"), "nucleo_g474re");
	zassert_str_equal(field(4, "nick"), "Nucleo");
	zassert_str_equal(field(4, "icon"), "st");
	zassert_str_equal(field(4, "mismatch"), "false");
	zassert_str_equal(field(2, "board"), "null");
	zassert_str_equal(field(2, "nick"), "null");

	/* Two boards swapped: each takes its own along */
	plug(1, &B);
	plug(4, &A);
	zassert_ok(boards_follow());
	zassert_str_equal(field(1, "board"), "nucleo_g474re");
	zassert_str_equal(field(1, "nick"), "Nucleo");
	zassert_str_equal(field(4, "board"), "frdm_mcxn947/mcxn947/cpu0");
	zassert_str_equal(field(4, "runner"), "linkserver");

	/* In flash as in memory: brd/2 gone, neither put away */
	struct stored s;

	stored(&s);
	zassert_str_equal(s.board[1], "nucleo_g474re");
	zassert_str_equal(s.board[2], "");
	zassert_str_equal(s.board[4], "frdm_mcxn947/mcxn947/cpu0");
	zassert_is_null(strstr(s.known_boards, "nucleo"), "%s", s.known_boards);
	zassert_is_null(strstr(s.known_boards, "frdm"), "%s", s.known_boards);
}

/* A board without a serial number stays with its port */
ZTEST(boards, test_no_serial)
{
	plug(3, &C);
	put(3, "{\"board\": \"arduino_uno_r4\"}");
	plug(3, NULL);
	plug(2, &C);
	zassert_ok(boards_follow());
	zassert_str_equal(field(2, "board"), "null");
	zassert_str_equal(field(3, "board"), "arduino_uno_r4");

	/* nor does a board take the place of its record */
	plug(3, &D);
	zassert_ok(boards_follow());
	zassert_str_equal(field(3, "board"), "arduino_uno_r4");
	zassert_str_equal(field(3, "mismatch"), "true");
}

/* A board replaced by another: its record put away, back when it shows up again, on any port */
ZTEST(boards, test_put_away)
{
	struct stored s;

	plug(1, &B);
	put(1, "{\"board\": \"nucleo_g474re\", \"nick\": \"Nucleo\"}");
	plug(1, &D);
	zassert_str_equal(field(1, "mismatch"), "true");
	put(1, "{\"board\": \"xiao_esp32c6/esp32c6/hpcore\"}");
	zassert_str_equal(field(1, "nick"), "null", "the Nucleo's name stays with it");
	stored(&s);
	zassert_not_null(strstr(s.known_boards, "nucleo_g474re"), "%s", s.known_boards);

	plug(1, NULL);
	plug(3, &B);
	zassert_ok(boards_follow());
	zassert_str_equal(field(3, "board"), "nucleo_g474re");
	zassert_str_equal(field(3, "nick"), "Nucleo");
	zassert_str_equal(field(1, "board"), "xiao_esp32c6/esp32c6/hpcore", "the XIAO's stays");
	stored(&s);
	zassert_is_null(strstr(s.known_boards, "nucleo"), "%s", s.known_boards);

	/* The XIAO back, in port 3: the Nucleo's is put away again */
	plug(3, &D);
	zassert_ok(boards_follow());
	zassert_str_equal(field(3, "board"), "xiao_esp32c6/esp32c6/hpcore");
	zassert_str_equal(field(1, "board"), "null");
	stored(&s);
	zassert_not_null(strstr(s.known_boards, "nucleo_g474re"), "%s", s.known_boards);

	/* A target cleared is forgotten, not put away */
	put(3, "{\"board\": \"\"}");
	stored(&s);
	zassert_is_null(strstr(s.known_boards, "xiao"), "%s", s.known_boards);
}

/* A name of 20 characters, some accented: up to 27 bytes */
ZTEST(boards, test_long_nick)
{
	char body[80] = "{\"nick\": \"Carte d'\xc3\xa9valuation nRF54 \xc3\xa9\"}"; /* 28 bytes */

	plug(1, &A);
	put(1, "{\"nick\": \"Carte d'\xc3\xa9val nRF54 \xe2\x9c\x93\"}"); /* 20 characters */
	zassert_str_equal(field(1, "nick"), "Carte d'\xc3\xa9val nRF54 \xe2\x9c\x93");
	put(1, "{\"nick\": \"Carte d'\xc3\xa9valuation nRF5 \xc3\xa9\"}"); /* 27 bytes */
	zassert_str_equal(field(1, "nick"), "Carte d'\xc3\xa9valuation nRF5 \xc3\xa9");
	zassert_not_null(boards_put(1, body, strlen(body)));
	zassert_str_equal(field(1, "nick"), "Carte d'\xc3\xa9valuation nRF5 \xc3\xa9");
	put(1, "{\"icon\": \"m5stack\"}");
	zassert_str_equal(field(1, "icon"), "m5stack");
}

/* Records saved while a nickname had 15 bytes: read, each icon in its place */
ZTEST(boards, test_v2_records)
{
	struct rec_v2 {
		uint8_t version;
		uint8_t map;
		uint8_t pinned;
		uint8_t pad;
		uint16_t vid;
		uint16_t pid;
		char board[64];
		char runner[24];
		char probe_id[48];
		char console[8];
		char serial[64];
		char nick[16];
		char icon[12];
	};
	struct rec_v2 r = {.version = 1, .map = 1, .pinned = 1, .vid = A.vid, .pid = A.pid,
			   .board = "frdm_mcxn947/mcxn947/cpu0", .runner = "linkserver",
			   .console = "usb:01", .nick = "FRDM-MCXN947", .icon = "nxp"};
	struct {
		struct rec_v2 rec;
		uint32_t stamp;
	} k = {.rec = {.version = 1, .map = 1, .pinned = 1, .vid = B.vid, .pid = B.pid,
		       .board = "nucleo_g474re", .console = "usb", .nick = "Nucleo G474RE",
		       .icon = "st"},
	       .stamp = 1};

	BUILD_ASSERT(sizeof(r) == 244 && sizeof(k) == 248, "as the node saved them");
	strcpy(r.serial, A.serial);
	strcpy(k.rec.serial, B.serial);
	zassert_ok(settings_save_one("brd/2", &r, sizeof(r)));
	zassert_ok(settings_save_one("brd/k0", &k, sizeof(k)));
	zassert_ok(settings_load_subtree("brd"));

	plug(2, &A);
	zassert_str_equal(field(2, "board"), "frdm_mcxn947/mcxn947/cpu0");
	zassert_str_equal(field(2, "runner"), "linkserver");
	zassert_str_equal(field(2, "console"), "usb:01");
	zassert_str_equal(field(2, "nick"), "FRDM-MCXN947");
	zassert_str_equal(field(2, "icon"), "nxp");
	zassert_str_equal(field(2, "mismatch"), "false");

	/* The one put away comes back with its board */
	plug(3, &B);
	zassert_ok(boards_follow());
	zassert_str_equal(field(3, "board"), "nucleo_g474re");
	zassert_str_equal(field(3, "nick"), "Nucleo G474RE");
	zassert_str_equal(field(3, "icon"), "st");
}

/* Two boards with one serial number: neither record moves */
ZTEST(boards, test_shared_serial)
{
	plug(1, &E1);
	plug(2, &E2);
	put(1, "{\"board\": \"one\"}");
	put(2, "{\"board\": \"two\"}");
	zassert_ok(boards_follow());
	zassert_str_equal(field(1, "board"), "one");
	zassert_str_equal(field(2, "board"), "two");
	plug(1, NULL);
	plug(2, NULL);
	plug(3, &E1);
	zassert_ok(boards_follow());
	zassert_str_equal(field(3, "board"), "null");
	zassert_str_equal(field(1, "board"), "one");
	zassert_str_equal(field(2, "board"), "two");
}

/* The last 16 put away are kept, the oldest goes first (whatever was put away before) */
ZTEST(boards, test_oldest_goes)
{
	static struct usb_dev_info boards[18];
	char body[64];
	struct stored s;

	for (int i = 0; i < ARRAY_SIZE(boards); i++) {
		boards[i] = (struct usb_dev_info){.vid = 0x2e8a, .pid = 0x000a};
		snprintf(boards[i].serial, sizeof(boards[i].serial), "PICO%02d", i);
		plug(4, &boards[i]);
		snprintf(body, sizeof(body), "{\"board\": \"pico%02d\"}", i);
		put(4, body);
	}
	stored(&s);
	zassert_equal(s.known, 16, "%s", s.known_boards);
	zassert_is_null(strstr(s.known_boards, "pico00"), "%s", s.known_boards);

	plug(4, &boards[0]);
	zassert_ok(boards_follow());
	zassert_str_equal(field(4, "board"), "pico17", "pico00's is gone");
	plug(4, &boards[1]);
	zassert_ok(boards_follow());
	zassert_str_equal(field(4, "board"), "pico01");
}

/* A DATA board the node does not know: nothing moves */
ZTEST(boards, test_unknown_data_board)
{
	plug(1, &A);
	put(1, "{\"board\": \"frdm_mcxn947/mcxn947/cpu0\"}");
	plug(1, NULL);
	plug(2, &A);
	unknown_board = true;
	zassert_ok(boards_follow());
	zassert_str_equal(field(2, "board"), "null");
	unknown_board = false;
	zassert_ok(boards_follow());
	zassert_str_equal(field(2, "board"), "frdm_mcxn947/mcxn947/cpu0");
}

/* --- The rack's board memory ------------------------------------------------- */

/* The last message about a board (NULL: none) */
static const struct rack_board *told_last(uint8_t op, const struct usb_dev_info *u, uint8_t *flags)
{
	for (int i = n_told - 1; i >= 0; i--) {
		if (told[i].op == op && told[i].b.key.vid == u->vid &&
		    strcmp(told[i].b.key.serial, u->serial) == 0) {
			if (flags != NULL) {
				*flags = told[i].flags;
			}
			return &told[i].b;
		}
	}

	return NULL;
}

/* The hub sends a message about a board */
static void hub_says(uint8_t op, const struct usb_dev_info *u, const char *board, const char *nick)
{
	struct rack_board b = {.key.vid = u->vid, .pid = u->pid, .map = 1, .console = "usb"};
	uint8_t buf[RACK_MSG_MAX];
	int len;

	strcpy(b.key.serial, u->serial);
	strcpy(b.board, board);
	strcpy(b.nick, nick);
	len = rack_mem_enc(buf, sizeof(buf), op, 0, &b);
	zassert_true(len > 0);
	boards_rack_handle(buf, len);
}

/* Set, renamed, cleared: the hub hears of each, and of nothing outside a rack */
ZTEST(boards, test_rack_told)
{
	const struct rack_board *b;
	uint8_t flags;

	plug(1, &A);
	put(1, "{\"board\": \"frdm_mcxn947/mcxn947/cpu0\"}");
	zassert_equal(n_told, 0);

	racked = true;
	put(1, "{\"board\": \"frdm_mcxn947/mcxn947/cpu0\", \"runner\": \"linkserver\"}");
	b = told_last(RACK_MEM_PUT, &A, &flags);
	zassert_not_null(b);
	zassert_equal(flags, RACK_MEM_EDIT | RACK_MEM_PRESENT);
	zassert_str_equal(b->board, "frdm_mcxn947/mcxn947/cpu0");
	zassert_str_equal(b->runner, "linkserver");
	zassert_equal(b->pid, A.pid);

	put(1, "{\"nick\": \"FRDM\"}");
	zassert_str_equal(told_last(RACK_MEM_PUT, &A, NULL)->nick, "FRDM");

	put(1, "{\"board\": \"\", \"nick\": \"\"}");
	zassert_not_null(told_last(RACK_MEM_FORGET, &A, NULL), "a target cleared is forgotten");

	/* A board without a serial number stays out of it */
	n_told = 0;
	plug(2, &C);
	put(2, "{\"board\": \"arduino_uno_r4\"}");
	zassert_equal(n_told, 0);
}

/* A board without a record here: the node asks, the hub's record goes to its port */
ZTEST(boards, test_rack_record)
{
	struct stored s;

	racked = true;
	plug(2, &G);
	zassert_ok(boards_follow());
	zassert_not_null(told_last(RACK_MEM_GET, &G, NULL));
	zassert_str_equal(field(2, "board"), "null");

	hub_says(RACK_MEM_RECORD, &G, "arduino_uno_r4@wifi", "Uno");
	zassert_str_equal(field(2, "board"), "arduino_uno_r4@wifi");
	zassert_str_equal(field(2, "nick"), "Uno");
	zassert_str_equal(field(2, "mismatch"), "false");
	stored(&s);
	zassert_str_equal(s.board[2], "arduino_uno_r4@wifi");

	/* Newer from the hub: it replaces the board's own */
	hub_says(RACK_MEM_RECORD, &G, "arduino_uno_r4@wifi", "Uno 2");
	zassert_str_equal(field(2, "nick"), "Uno 2");

	/* For a board that is not here (any more): nothing */
	hub_says(RACK_MEM_RECORD, &H, "adafruit_feather_rp2040", "Feather");
	for (int port = 1; port <= PORTS; port++) {
		zassert_str_equal(field(port, "nick"), port == 2 ? "Uno 2" : "null");
	}

	/* Over another board's record: that one is put away */
	plug(3, &D);
	put(3, "{\"board\": \"xiao_esp32s3/esp32s3/procpu\"}");
	plug(3, &H);
	zassert_ok(boards_follow());
	zassert_not_null(told_last(RACK_MEM_GET, &H, NULL));
	hub_says(RACK_MEM_RECORD, &H, "adafruit_feather_rp2040", "Feather");
	zassert_str_equal(field(3, "board"), "adafruit_feather_rp2040");
	stored(&s);
	zassert_not_null(strstr(s.known_boards, "xiao_esp32s3"), "%s", s.known_boards);
}

/* Another bay took the record: the copy here goes, unless its board is in */
ZTEST(boards, test_rack_drop)
{
	static const struct usb_dev_info F = {.vid = 0x2fe3, .pid = 0x0100, .serial = "F00D"};
	struct stored s;

	racked = true;
	plug(1, &A);
	put(1, "{\"board\": \"frdm_mcxn947/mcxn947/cpu0\"}");
	hub_says(RACK_MEM_DROP, &A, "", "");
	zassert_str_equal(field(1, "board"), "frdm_mcxn947/mcxn947/cpu0", "its board is here");

	plug(1, NULL);
	hub_says(RACK_MEM_DROP, &A, "", "");
	zassert_str_equal(field(1, "board"), "null");
	stored(&s);
	zassert_str_equal(s.board[1], "");

	/* A record put away goes too */
	plug(4, &F);
	put(4, "{\"board\": \"nrf52840dk/nrf52840\"}");
	plug(4, &D);
	put(4, "{\"board\": \"xiao_esp32s3/esp32s3/procpu\"}");
	stored(&s);
	zassert_not_null(strstr(s.known_boards, "nrf52840dk"), "%s", s.known_boards);
	hub_says(RACK_MEM_DROP, &F, "", "");
	stored(&s);
	zassert_is_null(strstr(s.known_boards, "nrf52840dk"), "%s", s.known_boards);
	zassert_str_equal(field(4, "board"), "xiao_esp32s3/esp32s3/procpu");
}

/* On joining a rack, the node tells every record it holds; a board moved here tells too */
ZTEST(boards, test_rack_sync)
{
	uint8_t flags;

	plug(1, &A);
	put(1, "{\"board\": \"frdm_mcxn947/mcxn947/cpu0\"}");
	plug(2, &B);
	put(2, "{\"board\": \"nucleo_g474re\"}");
	plug(2, NULL);
	plug(3, &C);
	put(3, "{\"board\": \"arduino_uno_r4\"}");

	racked = true;
	boards_rack_sync();
	zassert_not_null(told_last(RACK_MEM_PUT, &A, &flags));
	zassert_equal(flags, RACK_MEM_PRESENT);
	zassert_str_equal(told_last(RACK_MEM_PUT, &B, &flags)->board, "nucleo_g474re");
	zassert_equal(flags, 0, "B is not plugged in");
	zassert_is_null(told_last(RACK_MEM_PUT, &C, NULL), "no serial number");

	/* B back in another port: it follows, and the hub hears it is here */
	n_told = 0;
	plug(4, &B);
	zassert_ok(boards_follow());
	zassert_str_equal(field(4, "board"), "nucleo_g474re");
	zassert_not_null(told_last(RACK_MEM_PUT, &B, &flags));
	zassert_equal(flags, RACK_MEM_PRESENT);
	zassert_is_null(told_last(RACK_MEM_GET, &B, NULL), "found here, not asked for");
}


/* A board plugged out and back in: the hub hears each, once */
ZTEST(boards, test_rack_plugged)
{
	uint8_t flags;

	racked = true;
	plug(1, &A);
	put(1, "{\"board\": \"frdm_mcxn947/mcxn947/cpu0\"}");
	zassert_ok(boards_follow());
	n_told = 0;
	zassert_ok(boards_follow());
	zassert_equal(n_told, 0, "the hub knows it is in");

	plug(1, NULL);
	zassert_ok(boards_follow());
	zassert_not_null(told_last(RACK_MEM_PUT, &A, &flags));
	zassert_equal(flags, 0);
	zassert_equal(n_told, 1);
	zassert_ok(boards_follow());
	zassert_equal(n_told, 1, "told once");

	plug(1, &A);
	zassert_ok(boards_follow());
	zassert_not_null(told_last(RACK_MEM_PUT, &A, &flags));
	zassert_equal(flags, RACK_MEM_PRESENT);
	zassert_equal(n_told, 2);

	/* Another board in its place: A is out */
	plug(1, &D);
	zassert_ok(boards_follow());
	zassert_not_null(told_last(RACK_MEM_PUT, &A, &flags));
	zassert_equal(flags, 0);
}
