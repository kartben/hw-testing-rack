/*
 * Board memory, the rack's side (docs/rack-protocol.md › Board memory): what
 * each bay node set for a board (its Zephyr target, runner, probe, console,
 * nickname, icon), by the board's vendor id and serial number, and the node
 * that holds it now.  A board plugged into another bay takes its record
 * along: that node asks (GET), gets it (RECORD), and the node that had it
 * lets it go (DROP).
 *
 * The last CONFIG_HUB_MEM_BOARDS boards, in RAM and in settings
 * ("mem/<slot>"), with the date each was last seen plugged in (clock.c's
 * time of day; until it is known, the uptime).  The bus thread hands the
 * messages over (mem_rx); a thread of their own handles them, as they write
 * to flash.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <zephyr/kernel.h>
#include <zephyr/settings/settings.h>
#include <zephyr/logging/log.h>

#include "hub.h"

LOG_MODULE_REGISTER(memory, CONFIG_HUB_LOG_LEVEL);

#define MEM_MAX    CONFIG_HUB_MEM_BOARDS
#define STACK_SIZE 3072
#define PRIORITY   K_PRIO_PREEMPT(10)

struct mem_entry {
	uint32_t stamp;  /* last set or taken: the oldest goes first; 0: a free slot */
	uint8_t holder;  /* the node */
	uint8_t present; /* the board was plugged in there, last the hub heard */
	uint8_t pad[2];
	struct rack_board b;
	uint32_t seen;   /* Unix time the hub last heard of it plugged in; 0: unknown */
};

/*
 * As saved while a nickname had 15 bytes, with a date or (before .seen) none:
 * still read
 */
#define V2_NICK_LEN 16
struct rack_board_v2 {
	struct rack_board_key key;
	uint16_t pid;
	uint8_t map;
	char board[64];
	char runner[24];
	char probe_id[48];
	char console[8];
	char nick[V2_NICK_LEN];
	char icon[12];
};

struct mem_entry_v2 {
	uint32_t stamp;
	uint8_t holder;
	uint8_t present;
	uint8_t pad[2];
	struct rack_board_v2 b;
	uint32_t seen;
};

#define MEM_ENTRY_V2_NO_SEEN offsetof(struct mem_entry_v2, seen)

BUILD_ASSERT(offsetof(struct mem_entry_v2, b.nick) == offsetof(struct mem_entry, b.nick));

struct mem_msg {
	uint8_t node;
	uint16_t len;
	uint8_t data[RACK_MSG_MAX];
};

static struct mem_entry mem[MEM_MAX];
static uint32_t stamp; /* the newest mem[].stamp */
/* The uptime (s) + 1 when it was last seen plugged in, since the hub started; 0: not */
static uint32_t seen_up[MEM_MAX];
static K_MUTEX_DEFINE(lock);
K_MSGQ_DEFINE(mem_msgq, sizeof(struct mem_msg), 8, 4);

/* --- Settings: "mem/0" .. ------------------------------------------------------- */

static void terminate(struct rack_board *b)
{
	b->key.serial[sizeof(b->key.serial) - 1] = '\0';
	b->board[sizeof(b->board) - 1] = '\0';
	b->runner[sizeof(b->runner) - 1] = '\0';
	b->probe_id[sizeof(b->probe_id) - 1] = '\0';
	b->console[sizeof(b->console) - 1] = '\0';
	b->nick[sizeof(b->nick) - 1] = '\0';
	b->icon[sizeof(b->icon) - 1] = '\0';
}

/* A v2 entry read into e: its icon moves up, past the longer nickname, and its date to .seen */
static void widen(struct mem_entry *e, size_t len)
{
	uint32_t date = 0;

	if (len == sizeof(struct mem_entry_v2)) {
		memcpy(&date, (uint8_t *)e + offsetof(struct mem_entry_v2, seen), sizeof(date));
	}
	memmove(e->b.icon, (uint8_t *)e + offsetof(struct mem_entry_v2, b.icon), sizeof(e->b.icon));
	memset(&e->b.nick[V2_NICK_LEN], 0, sizeof(e->b.nick) - V2_NICK_LEN);
	e->seen = date;
}

static int mem_settings_set(const char *name, size_t len, settings_read_cb read_cb, void *cb_arg)
{
	struct mem_entry e;
	unsigned long i;
	char *end;
	ssize_t n;

	i = strtoul(name, &end, 10);
	if (end == name || *end != '\0' || i >= MEM_MAX) {
		return -ENOENT;
	}
	/* Another layout, or more boards than this build keeps: left out */
	if (len != sizeof(e) && len != sizeof(struct mem_entry_v2) && len != MEM_ENTRY_V2_NO_SEEN) {
		return 0;
	}
	memset(&e, 0, sizeof(e));
	n = read_cb(cb_arg, &e, len);
	if (n == (ssize_t)len && len != sizeof(e)) {
		widen(&e, len);
	}
	if (n == (ssize_t)len && e.stamp != 0 && RACK_NODE_VALID(e.holder)) {
		terminate(&e.b);
		mem[i] = e;
		seen_up[i] = 0;
		stamp = MAX(stamp, e.stamp);
	}

	return n < 0 ? (int)n : 0;
}

SETTINGS_STATIC_HANDLER_DEFINE(memory, "mem", NULL, mem_settings_set, NULL, NULL);

static void save(struct mem_entry *e)
{
	char key[16];
	int i = e - mem;
	int ret;

	snprintf(key, sizeof(key), "mem/%d", i);
	ret = e->stamp != 0 ? settings_save_one(key, e, sizeof(*e)) : settings_delete(key);
	if (ret != 0) {
		LOG_ERR("board memory: could not save %s (%d)", key, ret);
	}
}

/* --- The records ------------------------------------------------------------------ */

static struct mem_entry *find(const struct rack_board_key *k)
{
	for (int i = 0; i < MEM_MAX; i++) {
		if (mem[i].stamp != 0 && rack_board_key_eq(&mem[i].b.key, k)) {
			return &mem[i];
		}
	}

	return NULL;
}

static void wipe(struct mem_entry *e)
{
	memset(e, 0, sizeof(*e));
	seen_up[e - mem] = 0;
}

/* A free slot, or the one set or taken longest ago */
static struct mem_entry *new_entry(void)
{
	struct mem_entry *e = &mem[0];

	for (int i = 0; i < MEM_MAX; i++) {
		if (mem[i].stamp == 0) {
			e = &mem[i];
			break;
		}
		if (mem[i].stamp < e->stamp) {
			e = &mem[i];
		}
	}
	if (e->stamp != 0) {
		LOG_INF("board memory full: %04x:%s forgotten", e->b.key.vid, e->b.key.serial);
	}
	wipe(e);

	return e;
}

static uint32_t uptime_s(void)
{
	return (uint32_t)(k_uptime_get() / MSEC_PER_SEC);
}

/* Plugged in now, or until now: the hub heard of it */
static void seen(struct mem_entry *e)
{
	e->seen = clock_now();
	seen_up[e - mem] = uptime_s() + 1;
}

/* How long ago it was last seen plugged in (0: it is), -1 unknown */
static int32_t seen_age(int i)
{
	uint32_t now = clock_now();

	if (mem[i].present) {
		return 0;
	}
	if (now != 0 && mem[i].seen != 0) {
		return now > mem[i].seen ? (int32_t)MIN(now - mem[i].seen, INT32_MAX) : 0;
	}
	if (seen_up[i] != 0) {
		return (int32_t)(uptime_s() + 1 - seen_up[i]);
	}

	return -1;
}

static const char *label(const struct rack_board *b)
{
	return b->nick[0] ? b->nick : b->board[0] ? b->board : b->key.serial;
}

static void send(uint8_t node, uint8_t op, const struct rack_board *b)
{
	uint8_t buf[RACK_MSG_MAX];
	int len = rack_mem_enc(buf, sizeof(buf), op, 0, b);
	char name[4];

	if (len < 0 || bus_mem_send(node, buf, len) != 0) {
		LOG_WRN("board memory: could not send %s 0x%02x about %04x:%s",
			rack_node_name(node, name), op, b->key.vid, b->key.serial);
	}
}

/* Another node holds the record now: the one that had it lets its copy go */
static void move(struct mem_entry *e, uint8_t node)
{
	uint8_t old = e->holder;
	char from[4], to[4];

	e->holder = node;
	if (old == node) {
		return;
	}
	send(old, RACK_MEM_DROP, &e->b);
	hub_event(HUB_EV_NODE, "board %s moved from %s to %s", label(&e->b),
		  rack_node_name(old, from), rack_node_name(node, to));
}

/*
 * A node tells what it holds: when it joins, when a board is plugged in or
 * out, and (EDIT) when it was set there.  Set there: that record wins.  Otherwise
 * the hub's wins, unless it is only a copy a node told about with the board
 * not plugged in: a node with the board takes it over with its own copy.
 * A copy without the board on a node that does not hold the record goes.
 */
static void on_put(uint8_t node, uint8_t flags, const struct rack_board *b)
{
	struct mem_entry *e = find(&b->key);
	bool present = (flags & RACK_MEM_PRESENT) != 0;
	bool was = e != NULL && e->present;

	if (e != NULL && e->holder != node && !(flags & RACK_MEM_EDIT)) {
		if (!present) {
			send(node, RACK_MEM_DROP, b);
			return;
		}
		if (e->present) {
			send(node, RACK_MEM_RECORD, &e->b);
			seen(e);
			e->stamp = ++stamp;
			move(e, node);
			save(e);
			return;
		}
	}
	if (e != NULL && e->holder == node && memcmp(&e->b, b, sizeof(*b)) == 0) {
		/* Plugged in or out there: when, kept */
		if (present != was) {
			e->present = present;
			seen(e);
			save(e);
		}
		return;
	}
	if (e == NULL) {
		e = new_entry();
		e->holder = node;
	}
	e->b = *b;
	e->present = present;
	if (present || was) {
		seen(e);
	}
	e->stamp = ++stamp;
	move(e, node);
	save(e);
}

static void on_get(uint8_t node, const struct rack_board_key *k)
{
	struct mem_entry *e = find(k);

	if (e == NULL) {
		return;
	}
	send(node, RACK_MEM_RECORD, &e->b);
	if (e->holder == node && e->present) {
		return;
	}
	if (e->holder != node) {
		e->stamp = ++stamp;
	}
	e->present = true;
	seen(e);
	move(e, node);
	save(e);
}

static void on_forget(uint8_t node, const struct rack_board_key *k)
{
	struct mem_entry *e = find(k);

	if (e == NULL) {
		return;
	}
	if (e->holder != node) {
		send(e->holder, RACK_MEM_DROP, &e->b);
	}
	wipe(e);
	save(e);
}

void mem_handle(uint8_t node, const uint8_t *msg, size_t len)
{
	struct rack_board b;
	uint8_t op, flags;
	char name[4];

	if (rack_mem_dec(msg, len, &op, &flags, &b) != 0) {
		LOG_WRN("board memory: a bad message from %s", rack_node_name(node, name));
		return;
	}
	k_mutex_lock(&lock, K_FOREVER);
	switch (op) {
	case RACK_MEM_PUT:
		on_put(node, flags, &b);
		break;
	case RACK_MEM_GET:
		on_get(node, &b.key);
		break;
	case RACK_MEM_FORGET:
		on_forget(node, &b.key);
		break;
	default:
		break;
	}
	k_mutex_unlock(&lock);
}

/* --- From the bus thread ------------------------------------------------------- */

void mem_rx(uint8_t node, const uint8_t *msg, size_t len)
{
	struct mem_msg m = {.node = node, .len = (uint16_t)len};
	char name[4];

	memcpy(m.data, msg, MIN(len, sizeof(m.data)));
	if (k_msgq_put(&mem_msgq, &m, K_NO_WAIT) != 0) {
		LOG_WRN("board memory: a message from %s dropped", rack_node_name(node, name));
	}
}

static void mem_thread(void *p1, void *p2, void *p3)
{
	static struct mem_msg m;

	ARG_UNUSED(p1);
	ARG_UNUSED(p2);
	ARG_UNUSED(p3);

	while (k_msgq_get(&mem_msgq, &m, K_FOREVER) == 0) {
		mem_handle(m.node, m.data, m.len);
	}
}

K_THREAD_DEFINE(mem_tid, STACK_SIZE, mem_thread, NULL, NULL, NULL, PRIORITY, 0, 0);

/* --- What the page, the API and the shell show -------------------------------------- */

int mem_slots(void)
{
	return MEM_MAX;
}

int mem_get(int slot, struct hub_mem_board *out)
{
	int ret = -ENOENT;

	if (slot < 0 || slot >= MEM_MAX) {
		return -EINVAL;
	}
	k_mutex_lock(&lock, K_FOREVER);
	if (mem[slot].stamp != 0) {
		out->b = mem[slot].b;
		out->holder = mem[slot].holder;
		out->present = mem[slot].present != 0;
		out->stamp = mem[slot].stamp;
		out->seen_s = seen_age(slot);
		ret = 0;
	}
	k_mutex_unlock(&lock);

	return ret;
}

int mem_clear(void)
{
	int n = 0;

	k_mutex_lock(&lock, K_FOREVER);
	for (int i = 0; i < MEM_MAX; i++) {
		if (mem[i].stamp != 0) {
			wipe(&mem[i]);
			save(&mem[i]);
			n++;
		}
	}
	k_mutex_unlock(&lock);

	return n;
}

void mem_clock_set(void)
{
	uint32_t now = clock_now();
	uint32_t up = uptime_s() + 1;

	k_mutex_lock(&lock, K_FOREVER);
	for (int i = 0; i < MEM_MAX; i++) {
		if (mem[i].stamp != 0 && mem[i].seen == 0 && seen_up[i] != 0 && now != 0) {
			mem[i].seen = now - (up - seen_up[i]);
			save(&mem[i]);
		}
	}
	k_mutex_unlock(&lock);
}
