/*
 * The hub's board memory (src/memory.c): a board set on one bay, taken by
 * another (RECORD to it, DROP to the first), unknown boards, copies a node
 * tells about when it joins (with or without the board plugged in), a target
 * cleared, the oldest board going when the memory is full, when each board was
 * last seen plugged in, the records in ZMS on the simulated flash.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#include <zephyr/kernel.h>
#include <zephyr/ztest.h>
#include <zephyr/settings/settings.h>
#include <zephyr/storage/flash_map.h>

#include "hub.h"

#define A1 RACK_NODE_ID(0, 1)
#define A2 RACK_NODE_ID(0, 2)
#define B1 RACK_NODE_ID(1, 1)

/* --- What memory.c asks of the rest of the hub -------------------------------- */

static struct {
	uint8_t node;
	uint8_t op;
	struct rack_board b;
} sent[16];
static int n_sent;
static char last_event[80];
static uint32_t now; /* the time of day, 0: not known */

int bus_mem_send(uint8_t node, const uint8_t *msg, size_t len)
{
	uint8_t flags;

	zassert_true(n_sent < ARRAY_SIZE(sent));
	sent[n_sent].node = node;
	zassert_ok(rack_mem_dec(msg, len, &sent[n_sent].op, &flags, &sent[n_sent].b));
	n_sent++;

	return 0;
}

uint32_t clock_now(void)
{
	return now;
}

void hub_event(enum hub_ev_kind kind, const char *fmt, ...)
{
	va_list ap;

	ARG_UNUSED(kind);
	va_start(ap, fmt);
	vsnprintf(last_event, sizeof(last_event), fmt, ap);
	va_end(ap);
}

/* --- Helpers -------------------------------------------------------------- */

static struct rack_board board(const char *serial, const char *target, const char *nick)
{
	struct rack_board b = {.key.vid = 0x1fc9, .pid = 0x0143, .map = 1, .console = "usb"};

	strcpy(b.key.serial, serial);
	strcpy(b.board, target);
	strcpy(b.nick, nick);

	return b;
}

static void from(uint8_t node, uint8_t op, uint8_t flags, const struct rack_board *b)
{
	uint8_t buf[RACK_MSG_MAX];
	int len = rack_mem_enc(buf, sizeof(buf), op, flags, b);

	zassert_true(len > 0);
	mem_handle(node, buf, len);
}

/* What the hub sent a node about a board: its op, 0 if nothing */
static uint8_t sent_to(uint8_t node, const char *serial, struct rack_board *b)
{
	for (int i = n_sent - 1; i >= 0; i--) {
		if (sent[i].node == node && strcmp(sent[i].b.key.serial, serial) == 0) {
			if (b != NULL) {
				*b = sent[i].b;
			}
			return sent[i].op;
		}
	}

	return 0;
}

/* The board's record in the hub: its holder, 0 if none */
static uint8_t held_by(const char *serial, struct rack_board *b)
{
	struct hub_mem_board m;

	for (int i = 0; i < mem_slots(); i++) {
		if (mem_get(i, &m) == 0 && strcmp(m.b.key.serial, serial) == 0) {
			if (b != NULL) {
				*b = m.b;
			}
			return m.holder;
		}
	}

	return 0;
}

/* The board's record in the hub, with what the page shows: 0, or -ENOENT */
static int get(const char *serial, struct hub_mem_board *m)
{
	for (int i = 0; i < mem_slots(); i++) {
		if (mem_get(i, m) == 0 && strcmp(m->b.key.serial, serial) == 0) {
			return 0;
		}
	}

	return -ENOENT;
}

static int stored_cb(const char *key, size_t len, settings_read_cb read_cb, void *cb_arg,
		     void *param)
{
	int *n = param;

	ARG_UNUSED(key);
	ARG_UNUSED(len);
	ARG_UNUSED(read_cb);
	ARG_UNUSED(cb_arg);
	(*n)++;

	return 0;
}

static int stored(void)
{
	int n = 0;

	zassert_ok(settings_load_subtree_direct("mem", stored_cb, &n));

	return n;
}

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
	(void)mem_clear();
	n_sent = 0;
	last_event[0] = '\0';
	now = 0;
}

ZTEST_SUITE(memory, NULL, setup, before, NULL, NULL);

/* --- Tests ---------------------------------------------------------------- */

/* Set on A1, plugged into A2: A2 asks and gets it, A1 lets its copy go */
ZTEST(memory, test_moved)
{
	struct rack_board frdm = board("3ZQ1J4ZBMTNKS", "frdm_mcxn947/mcxn947/cpu0", "FRDM");
	struct rack_board got;

	from(A1, RACK_MEM_PUT, RACK_MEM_EDIT | RACK_MEM_PRESENT, &frdm);
	zassert_equal(held_by(frdm.key.serial, NULL), A1);
	zassert_equal(n_sent, 0);
	zassert_equal(stored(), 1);

	from(A2, RACK_MEM_GET, 0, &frdm);
	zassert_equal(sent_to(A2, frdm.key.serial, &got), RACK_MEM_RECORD);
	zassert_mem_equal(&got, &frdm, sizeof(got));
	zassert_equal(sent_to(A1, frdm.key.serial, NULL), RACK_MEM_DROP);
	zassert_equal(held_by(frdm.key.serial, NULL), A2);
	zassert_str_equal(last_event, "board FRDM moved from A1 to A2");

	/* Asked again by its holder: the record, no DROP */
	n_sent = 0;
	from(A2, RACK_MEM_GET, 0, &frdm);
	zassert_equal(n_sent, 1);
	zassert_equal(sent[0].op, RACK_MEM_RECORD);
}

/* A board the hub does not know: no answer */
ZTEST(memory, test_unknown)
{
	struct rack_board b = board("NOPE", "", "");

	from(A1, RACK_MEM_GET, 0, &b);
	zassert_equal(n_sent, 0);
	zassert_equal(held_by("NOPE", NULL), 0);
}

/* A node joins and tells its copies: whose wins */
ZTEST(memory, test_copies)
{
	struct rack_board v1 = board("066DFF49515", "nucleo_g474re", "Nucleo");
	struct rack_board v2 = board("066DFF49515", "nucleo_g474re", "Nucleo 2");
	struct rack_board got;

	/* On A2, plugged in, newer */
	from(A2, RACK_MEM_PUT, RACK_MEM_EDIT | RACK_MEM_PRESENT, &v2);

	/* A1's old copy, the board not there: it goes */
	from(A1, RACK_MEM_PUT, 0, &v1);
	zassert_equal(sent_to(A1, v1.key.serial, NULL), RACK_MEM_DROP);
	zassert_equal(held_by(v1.key.serial, &got), A2);
	zassert_str_equal(got.nick, "Nucleo 2");

	/* The board now in A1 (A1 found its old copy): A1 gets the newer one */
	n_sent = 0;
	from(A1, RACK_MEM_PUT, RACK_MEM_PRESENT, &v1);
	zassert_equal(sent_to(A1, v1.key.serial, &got), RACK_MEM_RECORD);
	zassert_str_equal(got.nick, "Nucleo 2");
	zassert_equal(sent_to(A2, v1.key.serial, NULL), RACK_MEM_DROP);
	zassert_equal(held_by(v1.key.serial, NULL), A1);

	/* Set on B1: that one wins, A1 lets go */
	n_sent = 0;
	from(B1, RACK_MEM_PUT, RACK_MEM_EDIT, &v1);
	zassert_equal(sent_to(A1, v1.key.serial, NULL), RACK_MEM_DROP);
	zassert_equal(held_by(v1.key.serial, &got), B1);
	zassert_str_equal(got.nick, "Nucleo");
}

/* What the hub only heard of from a node without the board gives way to a node with it */
ZTEST(memory, test_copy_with_the_board)
{
	struct rack_board old = board("34:85:18:9A:3C:10", "xiao_esp32s3/esp32s3/procpu", "old");
	struct rack_board here = board("34:85:18:9A:3C:10", "xiao_esp32s3/esp32s3/procpu", "here");
	struct rack_board got;

	from(A1, RACK_MEM_PUT, 0, &old);
	from(A2, RACK_MEM_PUT, RACK_MEM_PRESENT, &here);
	zassert_equal(held_by(here.key.serial, &got), A2);
	zassert_str_equal(got.nick, "here");
	zassert_equal(sent_to(A1, here.key.serial, NULL), RACK_MEM_DROP);
	zassert_equal(sent_to(A2, here.key.serial, NULL), 0);
}

/* A target cleared: forgotten, the holder told if it was another node */
ZTEST(memory, test_forget)
{
	struct rack_board b = board("F00D", "nrf52840dk/nrf52840", "");

	from(A1, RACK_MEM_PUT, RACK_MEM_EDIT, &b);
	from(A1, RACK_MEM_FORGET, 0, &b);
	zassert_equal(held_by("F00D", NULL), 0);
	zassert_equal(n_sent, 0);
	zassert_equal(stored(), 0);

	from(A1, RACK_MEM_PUT, RACK_MEM_EDIT, &b);
	from(A2, RACK_MEM_FORGET, 0, &b);
	zassert_equal(held_by("F00D", NULL), 0);
	zassert_equal(sent_to(A1, "F00D", NULL), RACK_MEM_DROP);
}

/* Full: the board set or taken longest ago goes */
ZTEST(memory, test_oldest_goes)
{
	char serial[8];

	for (int i = 0; i < 5; i++) {
		struct rack_board b;

		snprintf(serial, sizeof(serial), "PICO%d", i);
		b = board(serial, "rpi_pico", "");
		from(A1, RACK_MEM_PUT, RACK_MEM_EDIT, &b);
		if (i == 2) {
			/* PICO0 taken by A2: PICO1 is the oldest now */
			from(A2, RACK_MEM_GET, 0, &(struct rack_board){.key = {0x1fc9, "PICO0"}});
		}
	}
	zassert_equal(held_by("PICO0", NULL), A2);
	zassert_equal(held_by("PICO1", NULL), 0);
	for (int i = 2; i < 5; i++) {
		snprintf(serial, sizeof(serial), "PICO%d", i);
		zassert_equal(held_by(serial, NULL), A1, "%s", serial);
	}
	zassert_equal(stored(), 4);
}

/* Unchanged, told again (a node joining again): nothing sent, its place in the queue kept */
ZTEST(memory, test_told_again)
{
	struct rack_board b = board("3ZQ1J4ZBMTNKS", "frdm_mcxn947/mcxn947/cpu0", "FRDM");
	struct hub_mem_board m;
	uint32_t stamp = 0;

	from(A1, RACK_MEM_PUT, RACK_MEM_EDIT | RACK_MEM_PRESENT, &b);
	for (int i = 0; i < mem_slots(); i++) {
		if (mem_get(i, &m) == 0) {
			stamp = m.stamp;
		}
	}
	from(A1, RACK_MEM_PUT, RACK_MEM_PRESENT, &b);
	from(A1, RACK_MEM_PUT, 0, &b);
	for (int i = 0; i < mem_slots(); i++) {
		if (mem_get(i, &m) == 0) {
			zassert_equal(m.stamp, stamp);
		}
	}
	zassert_equal(n_sent, 0);
}

/* Plugged out: when, kept in flash; back in: seen now */
ZTEST(memory, test_seen)
{
	struct rack_board b = board("066DFF49515", "nucleo_g474re", "Nucleo");
	struct hub_mem_board m;

	now = 1765400000;
	from(A1, RACK_MEM_PUT, RACK_MEM_EDIT | RACK_MEM_PRESENT, &b);
	zassert_ok(get(b.key.serial, &m));
	zassert_true(m.present);
	zassert_equal(m.seen_s, 0);

	now += 600;
	from(A1, RACK_MEM_PUT, 0, &b);
	now += 3600;
	zassert_ok(get(b.key.serial, &m));
	zassert_false(m.present);
	zassert_equal(m.seen_s, 3600);
	zassert_equal(n_sent, 0);

	/* As the flash has it: the hub restarted */
	zassert_ok(settings_load_subtree("mem"));
	zassert_ok(get(b.key.serial, &m));
	zassert_false(m.present);
	zassert_equal(m.seen_s, 3600);

	/* Into another bay: seen there now */
	from(A2, RACK_MEM_GET, 0, &b);
	zassert_ok(get(b.key.serial, &m));
	zassert_true(m.present);
	zassert_equal(m.seen_s, 0);
	zassert_equal(m.holder, A2);
}

/* Before the clock is set: from the uptime, then dated once it is */
ZTEST(memory, test_seen_before_the_clock)
{
	struct rack_board b = board("F1F1", "nrf52840dk/nrf52840", "");
	struct hub_mem_board m;

	from(A1, RACK_MEM_PUT, RACK_MEM_EDIT | RACK_MEM_PRESENT, &b);
	from(A1, RACK_MEM_PUT, 0, &b);
	k_sleep(K_SECONDS(5));
	zassert_ok(get(b.key.serial, &m));
	zassert_equal(m.seen_s, 5);

	now = 1765400000;
	mem_clock_set();
	zassert_ok(get(b.key.serial, &m));
	zassert_equal(m.seen_s, 5);
	zassert_ok(settings_load_subtree("mem"));
	zassert_ok(get(b.key.serial, &m));
	zassert_equal(m.seen_s, 5, "dated in flash");
}

/* A board as the hub saved it while a nickname had 15 bytes */
struct board_v2 {
	struct rack_board_key key;
	uint16_t pid;
	uint8_t map;
	char board[64];
	char runner[24];
	char probe_id[48];
	char console[8];
	char nick[16];
	char icon[12];
};

#define BOARD_V2(sn) {.key = {.vid = 0x2e8a, .serial = sn}, .pid = 0x000c, .map = 1, \
			  .board = "rpi_pico", .console = "usb", .nick = "Pico", .icon = "rpi"}

static void v2_read(const char *serial, struct hub_mem_board *m)
{
	zassert_ok(settings_load_subtree("mem"));
	zassert_ok(get(serial, m));
	zassert_equal(m->holder, A2);
	zassert_str_equal(m->b.board, "rpi_pico");
	zassert_str_equal(m->b.console, "usb");
	zassert_str_equal(m->b.nick, "Pico");
	zassert_str_equal(m->b.icon, "rpi");
	zassert_false(m->present);
}

/* A record saved before the hub kept dates: read, with no date */
ZTEST(memory, test_old_record)
{
	struct {
		uint32_t stamp;
		uint8_t holder;
		uint8_t present;
		uint8_t pad[2];
		struct board_v2 b;
	} old = {.stamp = 1, .holder = A2, .b = BOARD_V2("OLD1")};
	struct hub_mem_board m;

	BUILD_ASSERT(sizeof(old) == 252, "as the hub saved it");
	now = 1765400000;
	zassert_ok(settings_save_one("mem/1", &old, sizeof(old)));
	v2_read("OLD1", &m);
	zassert_equal(m.seen_s, -1);
}

/* A record saved while a nickname had 15 bytes: read, its icon and date too */
ZTEST(memory, test_v2_record)
{
	struct {
		uint32_t stamp;
		uint8_t holder;
		uint8_t present;
		uint8_t pad[2];
		struct board_v2 b;
		uint32_t seen;
	} old = {.stamp = 1, .holder = A2, .b = BOARD_V2("V2"), .seen = 1765400000 - 600};
	struct hub_mem_board m;

	BUILD_ASSERT(sizeof(old) == 256, "as the hub saved it");
	now = 1765400000;
	zassert_ok(settings_save_one("mem/2", &old, sizeof(old)));
	v2_read("V2", &m);
	zassert_equal(m.seen_s, 600);
}

/* A name of 20 characters, some accented: kept whole, in flash too */
ZTEST(memory, test_long_nick)
{
	const char *nick = "Carte d'\xc3\xa9val nRF54 \xe2\x9c\x93"; /* 20 characters, 23 bytes */
	struct rack_board b = board("L1", "nrf54l15dk/nrf54l15/cpuapp", nick);
	struct hub_mem_board m;

	strcpy(b.icon, "nordic");
	from(A1, RACK_MEM_PUT, RACK_MEM_EDIT, &b);
	zassert_ok(settings_load_subtree("mem"));
	zassert_ok(get("L1", &m));
	zassert_str_equal(m.b.nick, nick);
	zassert_str_equal(m.b.icon, "nordic");
}
