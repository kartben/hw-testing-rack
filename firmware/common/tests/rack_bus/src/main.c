/*
 * The rack bus protocol on a simulated rack: one hub, nodes in rows, every
 * frame delivered to every other participant, the POS token wired from the
 * hub through each row's nodes (docs/rack-protocol.md).
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include <string.h>

#include <zephyr/ztest.h>

#include <hwtr/rack_hub.h>
#include <hwtr/rack_node.h>

#define MAX_NODES 16
#define QUEUE_LEN 256
#define HUB       (-1)
/* a is later than b, across the wrap */
#define AFTER(a, b) ((int32_t)((a) - (b)) > 0)

struct sim_node {
	bool present;  /* plugged in and powered */
	bool firmware; /* runs the rack bus (else: holds POS_OUT low, says nothing) */
	bool mute;     /* its frames get lost */
	int row;
	int pos;
	bool pos_out;
	struct rack_node rn;
	int executed;
	uint8_t id_seen;
	int grants;
	struct rack_grant grant;
	/* A node busy elsewhere (flash work at boot): frames wait in its queue, the newest
	 * lost once it holds queue_len, until then
	 */
	uint32_t busy_until;
	struct rack_frame backlog[8];
	int backlogged;
	int queue_len;
	int mems; /* board memory messages from the hub */
	uint8_t mem[RACK_MSG_MAX];
	size_t mem_len;
};

static struct {
	uint32_t now;
	bool hub_pos[RACK_ROWS];
	struct rack_hub hub;
	struct sim_node nodes[MAX_NODES];
	struct {
		int from;
		struct rack_frame f;
	} queue[QUEUE_LEN];
	int head, tail;
	int drop_next_hello;
	int drop_next_reply;
	int drop_piece; /* this MEM_UP piece (index + 1) gets lost */
	int events[RACK_HUB_EV_MEM + 1];
	uint8_t mem_from; /* the last board memory message the hub got */
	uint8_t mem[RACK_MSG_MAX];
	size_t mem_len;
} sim;

static void enqueue(int from, const struct rack_frame *f)
{
	zassert_true(((sim.tail + 1) % QUEUE_LEN) != sim.head, "bus queue overflow");
	sim.queue[sim.tail].from = from;
	sim.queue[sim.tail].f = *f;
	sim.tail = (sim.tail + 1) % QUEUE_LEN;
}

/* --- Hub I/O ------------------------------------------------------------ */

static int hub_send(void *ctx, const struct rack_frame *f)
{
	ARG_UNUSED(ctx);
	enqueue(HUB, f);
	return 0;
}

static void hub_set_pos(void *ctx, int row, bool high)
{
	ARG_UNUSED(ctx);
	sim.hub_pos[row] = high;
}

static void hub_event(void *ctx, enum rack_hub_event ev, uint8_t node, const void *arg)
{
	ARG_UNUSED(ctx);
	sim.events[ev]++;
	if (ev == RACK_HUB_EV_MEM) {
		const struct rack_msg *m = arg;

		sim.mem_from = node;
		memcpy(sim.mem, m->data, m->len);
		sim.mem_len = m->len;
	}
}

static const struct rack_hub_ops hub_ops = {
	.send = hub_send, .set_pos = hub_set_pos, .event = hub_event,
};

/* --- Node I/O ------------------------------------------------------------ */

static struct sim_node *at(int row, int pos)
{
	for (int i = 0; i < MAX_NODES; i++) {
		if (sim.nodes[i].present && sim.nodes[i].row == row && sim.nodes[i].pos == pos) {
			return &sim.nodes[i];
		}
	}
	return NULL;
}

static int node_send(void *ctx, const struct rack_frame *f)
{
	struct sim_node *n = ctx;
	uint8_t node, mac[6], proto;
	struct rack_reply r;

	if (n->mute) {
		return 0;
	}
	if (sim.drop_next_hello > 0 && rack_dec_hello(f, &node, mac, &proto) == 0) {
		sim.drop_next_hello--;
		return 0;
	}
	if (sim.drop_next_reply > 0 && rack_dec_reply(f, &node, &r) == 0) {
		sim.drop_next_reply--;
		return 0;
	}
	if (sim.drop_piece > 0 && rack_dec_piece(f, RACK_FN_MEM_UP, &node) == 0 &&
	    (f->data[0] & ~RACK_PIECE_LAST) == sim.drop_piece - 1) {
		sim.drop_piece = 0;
		return 0;
	}
	enqueue((int)(n - sim.nodes), f);
	return 0;
}

static bool node_pos_in(void *ctx)
{
	struct sim_node *n = ctx;
	struct sim_node *prev;

	if (n->pos == 1) {
		return sim.hub_pos[n->row];
	}
	prev = at(n->row, n->pos - 1);
	return prev != NULL && prev->pos_out;
}

static void node_set_pos_out(void *ctx, bool high)
{
	struct sim_node *n = ctx;

	n->pos_out = high;
}

static void node_address(void *ctx, uint8_t id)
{
	struct sim_node *n = ctx;

	n->id_seen = id;
}

static void node_status(void *ctx, struct rack_status *st)
{
	ARG_UNUSED(ctx);
	st->flags = RACK_ST_DUT_ON | RACK_ST_NET;
	st->dut_mv = 5050;
	st->dut_ma = 120;
}

static void node_info(void *ctx, struct rack_info *info)
{
	struct sim_node *n = ctx;

	info->ipv4[0] = 192;
	info->ipv4[1] = 168;
	info->ipv4[2] = 1;
	info->ipv4[3] = (uint8_t)(100 + (n - sim.nodes));
	info->fw[0] = 0;
	info->fw[1] = 5;
}

static uint8_t node_command(void *ctx, const struct rack_cmd *cmd, uint16_t *err)
{
	struct sim_node *n = ctx;

	ARG_UNUSED(err);
	if (cmd->op != RACK_CMD_IDENTIFY && cmd->op != RACK_CMD_POWER) {
		return RACK_UNKNOWN;
	}
	n->executed++;
	return RACK_OK;
}

static void node_grant(void *ctx, const struct rack_grant *g)
{
	struct sim_node *n = ctx;

	n->grants++;
	n->grant = *g;
}

static void node_mem(void *ctx, const uint8_t *msg, size_t len)
{
	struct sim_node *n = ctx;

	n->mems++;
	memcpy(n->mem, msg, len);
	n->mem_len = len;
}

static const struct rack_node_ops node_ops = {
	.send = node_send, .pos_in = node_pos_in, .set_pos_out = node_set_pos_out,
	.address = node_address, .status = node_status, .info = node_info,
	.command = node_command, .grant = node_grant, .mem = node_mem,
};

/* --- Simulation ---------------------------------------------------------- */

static struct sim_node *plug(int row, int pos, bool firmware)
{
	for (int i = 0; i < MAX_NODES; i++) {
		struct sim_node *n = &sim.nodes[i];

		if (!n->present) {
			uint8_t mac[6] = {0x34, 0xB7, 0xDA, (uint8_t)row, (uint8_t)pos, (uint8_t)(i * 37)};

			memset(n, 0, sizeof(*n));
			n->present = true;
			n->firmware = firmware;
			n->row = row;
			n->pos = pos;
			if (firmware) {
				rack_node_init(&n->rn, &node_ops, n, mac, sim.now);
			}
			return n;
		}
	}
	zassert_unreachable("too many nodes");
	return NULL;
}

/* A node reboots: firmware restarts, POS_OUT low, no address */
static void reboot(struct sim_node *n)
{
	uint8_t mac[6];

	memcpy(mac, n->rn.mac, 6);
	n->pos_out = false;
	n->id_seen = 0;
	rack_node_init(&n->rn, &node_ops, n, mac, sim.now);
}

static void deliver(void)
{
	while (sim.head != sim.tail) {
		int from = sim.queue[sim.head].from;
		struct rack_frame f = sim.queue[sim.head].f;

		sim.head = (sim.head + 1) % QUEUE_LEN;
		if (from != HUB) {
			rack_hub_rx(&sim.hub, &f, sim.now);
		}
		for (int i = 0; i < MAX_NODES; i++) {
			struct sim_node *n = &sim.nodes[i];

			if (i == from || !n->present || !n->firmware) {
				continue;
			}
			if (AFTER(n->busy_until, sim.now)) {
				if (n->backlogged < n->queue_len) {
					n->backlog[n->backlogged++] = f;
				}
				continue;
			}
			rack_node_rx(&n->rn, &f, sim.now);
		}
	}
}

static void run(uint32_t ms)
{
	for (uint32_t t = 0; t < ms; t++) {
		sim.now++;
		rack_hub_tick(&sim.hub, sim.now);
		deliver();
		for (int i = 0; i < MAX_NODES; i++) {
			struct sim_node *n = &sim.nodes[i];

			if (!n->present || !n->firmware || AFTER(n->busy_until, sim.now)) {
				continue;
			}
			for (int b = 0; b < n->backlogged; b++) {
				rack_node_rx(&n->rn, &n->backlog[b], sim.now);
			}
			n->backlogged = 0;
			rack_node_tick(&n->rn, sim.now);
		}
		deliver();
	}
}

static uint8_t rows_mask(void)
{
	uint8_t mask = 0;

	for (int i = 0; i < MAX_NODES; i++) {
		if (sim.nodes[i].present) {
			mask |= 1U << sim.nodes[i].row;
		}
	}
	return mask;
}

static void before(void *fixture)
{
	ARG_UNUSED(fixture);
	memset(&sim, 0, sizeof(sim));
	sim.now = 100000;
	rack_hub_init(&sim.hub, &hub_ops, NULL);
}

static void assert_ids(void)
{
	for (int i = 0; i < MAX_NODES; i++) {
		struct sim_node *n = &sim.nodes[i];

		if (n->present && n->firmware) {
			zassert_equal(n->rn.id, RACK_NODE_ID(n->row, n->pos), "node %c%d has id 0x%02x",
				      'A' + n->row, n->pos, n->rn.id);
			zassert_true(n->pos_out, "node %c%d holds POS_OUT low", 'A' + n->row, n->pos);
		}
	}
}

/* --- Tests ---------------------------------------------------------------- */

ZTEST(rack_bus, test_frames)
{
	const uint8_t mac[6] = {1, 2, 3, 4, 5, 6};
	struct rack_status st = {.flags = 0xA5, .counter = 7, .dut_mv = 5012, .dut_ma = 1499,
				 .flags2 = RACK_ST2_RESERVED | RACK_ST2_CAMERA |
					   (RACK_DATA_X6 << RACK_ST2_DATA_SHIFT),
				 .waiting = 2};
	struct rack_status st2;
	struct rack_grant g = {.mw = 5400, .flags = RACK_GRANT_ROW}, g2;
	struct rack_info info;
	struct rack_cmd c ={.op = RACK_CMD_POWER, .seq = 9, .nargs = 3, .arg = {2, 0xE8, 0x03}};
	struct rack_cmd c2;
	struct rack_frame f;
	uint8_t node, mac2[6], proto, why;
	char name[4];

	rack_enc_status(&f, 0x23, &st);
	zassert_equal(f.id, 0x280 + 0x23);
	zassert_ok(rack_dec_status(&f, &node, &st2));
	zassert_equal(node, 0x23);
	zassert_equal(st2.flags, st.flags);
	zassert_equal(st2.counter, st.counter);
	zassert_equal(st2.dut_mv, st.dut_mv);
	zassert_equal(st2.dut_ma, st.dut_ma);
	zassert_equal(st2.flags2, st.flags2);
	zassert_equal(RACK_ST2_DATA(st2.flags2), RACK_DATA_X6);
	zassert_true(st2.flags2 & RACK_ST2_CAMERA, "the DATA bits leave the camera's alone");
	zassert_equal(st2.waiting, 2);
	zassert_equal(rack_dec_info(&f, &node, &info), -1, "a STATUS is not an INFO");
	/* An older node's STATUS of 7 bytes: nothing waits */
	f.len = 7;
	zassert_ok(rack_dec_status(&f, &node, &st2));
	zassert_equal(st2.waiting, 0);

	rack_enc_grant(&f, 0x23, &g);
	zassert_equal(f.id, 0x380 + 0x23);
	zassert_ok(rack_dec_grant(&f, &node, &g2));
	zassert_equal(node, 0x23);
	zassert_equal(g2.mw, 5400);
	zassert_equal(g2.flags, RACK_GRANT_ROW);
	zassert_equal(rack_dec_cmd(&f, &node, &c2), -1, "a GRANT is not a CMD");

	rack_enc_cmd(&f, 0x05, &c);
	zassert_equal(f.id, 0x105);
	zassert_equal(f.len, 5);
	zassert_ok(rack_dec_cmd(&f, &node, &c2));
	zassert_equal(c2.arg[1] | (c2.arg[2] << 8), 1000);

	rack_enc_req(&f, mac, RACK_WHY_BOOT);
	zassert_equal(f.id & 0x780, 0x700, "ENUM_REQ in 0x700-0x77F");
	zassert_ok(rack_dec_req(&f, mac2, &proto, &why));
	zassert_mem_equal(mac, mac2, 6);
	zassert_equal(why, RACK_WHY_BOOT);
	zassert_equal(proto, RACK_PROTO_VERSION);

	rack_enc_assign(&f, mac, 0x31);
	zassert_equal(rack_dec_hello(&f, &node, mac2, &proto), -1, "ASSIGN is not a HELLO");

	zassert_str_equal(rack_node_name(0x23, name), "C3");
	zassert_str_equal(rack_node_name(0x0C, name), "A12");
	zassert_str_equal(rack_node_name(0x40, name), "-");
}

ZTEST(rack_bus, test_enumerate)
{
	plug(0, 1, true);
	plug(0, 2, true);
	plug(0, 3, true);
	plug(1, 1, true);
	plug(1, 2, true);
	plug(3, 1, true);

	/* The hub's four rows on, C with nothing on it */
	rack_hub_enumerate(&sim.hub, 0xf, 0, sim.now);
	run(3000);

	zassert_equal(sim.hub.phase, RACK_HUB_IDLE);
	zassert_equal(rack_hub_count(&sim.hub), 6);
	zassert_equal(sim.hub.count[0], 3);
	zassert_equal(sim.hub.count[1], 2);
	zassert_equal(sim.hub.count[2], 0);
	zassert_equal(sim.hub.count[3], 1);
	assert_ids();
	zassert_true(sim.hub_pos[0] && sim.hub_pos[1] && sim.hub_pos[2] && sim.hub_pos[3],
		     "POS up on the rows");

	/* STATUS and INFO arrive */
	run(1500);
	zassert_true(rack_hub_node(&sim.hub, 0x12)->have_status);
	zassert_true(rack_hub_node(&sim.hub, 0x12)->have_info);
	zassert_equal(rack_hub_node(&sim.hub, 0x31)->status.dut_ma, 120);
}

ZTEST(rack_bus, test_grant)
{
	struct sim_node *a1 = plug(0, 1, true);
	struct sim_node *a2 = plug(0, 2, true);
	struct rack_grant g = {.mw = 5400, .flags = RACK_GRANT_ROW};

	/* No address yet: a node ignores grants */
	rack_hub_grant(&sim.hub, 0x01, &g);
	run(10);
	zassert_equal(a1->grants, 0);

	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);
	assert_ids();

	/* To A1 only, kept in the hub's node table */
	rack_hub_grant(&sim.hub, 0x01, &g);
	run(10);
	zassert_equal(a1->grants, 1);
	zassert_equal(a1->grant.mw, 5400);
	zassert_equal(a1->grant.flags, RACK_GRANT_ROW);
	zassert_equal(a2->grants, 0);
	zassert_true(rack_hub_node(&sim.hub, 0x01)->have_grant);
	zassert_equal(rack_hub_node(&sim.hub, 0x01)->grant.mw, 5400);
	zassert_false(rack_hub_node(&sim.hub, 0x02)->have_grant);

	/* An id that is not a node's: nothing sent */
	rack_hub_grant(&sim.hub, 0x40, &g);
	run(10);
	zassert_equal(a1->grants + a2->grants, 1);
}

ZTEST(rack_bus, test_node_reboot)
{
	struct sim_node *b1;

	plug(0, 1, true);
	b1 = plug(1, 1, true);
	plug(1, 2, true);
	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);
	assert_ids();

	/* B1 restarts: it sees POS_IN high at boot and asks; the hub re-enumerates */
	reboot(b1);
	run(3000);

	zassert_equal(sim.events[RACK_HUB_EV_UNSOLICITED] > 0, true);
	zassert_equal(sim.hub.enumerations, 2);
	zassert_equal(rack_hub_count(&sim.hub), 3);
	assert_ids();
}

/*
 * A2 restarts, asks, then is busy while the hub enumerates again (on the bench: flash work
 * on the first boot of a new firmware): its queue fills, the last call (ENUM_POLL) is lost,
 * and it has not seen POS_IN go low. The hub enumerates again, as the node that asked got
 * no address.
 */
ZTEST(rack_bus, test_busy_node)
{
	struct sim_node *a2;

	plug(0, 1, true);
	a2 = plug(0, 2, true);
	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(3000);
	assert_ids();

	reboot(a2);
	run(5);
	zassert_equal(sim.events[RACK_HUB_EV_UNSOLICITED], 1);
	/* 4 frames: on the bench the queue holds 8, but the bus carries more than here */
	a2->busy_until = sim.now + 1500;
	a2->queue_len = 4;
	run(1400);
	zassert_equal(sim.hub.enumerations, 2);
	zassert_equal(sim.hub.count[0], 1, "A2 missed it");
	zassert_equal(a2->backlogged, 4);

	run(3000);
	zassert_equal(sim.hub.enumerations, 3);
	zassert_equal(sim.hub.count[0], 2);
	assert_ids();

	/* Never there: three more tries, then the hub stops */
	reboot(a2);
	run(5);
	a2->firmware = false;
	run(10000);
	zassert_equal(sim.hub.enumerations, 3 + 1 + RACK_HUB_ASKED_TRIES);
	zassert_equal(sim.hub.count[0], 1);
}

ZTEST(rack_bus, test_late_node)
{
	struct sim_node *a2;

	plug(0, 1, true);
	a2 = plug(0, 2, true);
	/* A2 boots slowly: absent during the enumeration */
	a2->firmware = false;
	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);
	zassert_equal(sim.hub.count[0], 1);

	/* It comes up later, sees POS_IN high (A1 is addressed), asks: re-enumeration */
	a2->firmware = true;
	reboot(a2);
	run(3000);
	zassert_equal(sim.hub.count[0], 2);
	assert_ids();
}

ZTEST(rack_bus, test_dead_node)
{
	struct sim_node *a3;

	plug(0, 1, true);
	plug(0, 2, false); /* no rack bus firmware: holds POS_OUT low */
	a3 = plug(0, 3, true);
	plug(1, 1, true);
	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);

	zassert_equal(sim.hub.count[0], 1, "row A stops at the dead node");
	zassert_equal(a3->rn.id, 0);
	zassert_equal(sim.hub.count[1], 1, "row B is not affected");
}

ZTEST(rack_bus, test_lost_node)
{
	struct sim_node *a2;

	plug(0, 1, true);
	a2 = plug(0, 2, true);
	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);

	a2->mute = true;
	run(RACK_HUB_LOST_MS + 1500);
	zassert_equal(rack_hub_node(&sim.hub, 0x02)->state, RACK_NODE_LOST);
	zassert_equal(sim.events[RACK_HUB_EV_NODE_LOST], 1);

	a2->mute = false;
	run(1500);
	zassert_equal(rack_hub_node(&sim.hub, 0x02)->state, RACK_NODE_OK);
	zassert_equal(sim.events[RACK_HUB_EV_NODE_BACK], 1);
	zassert_equal(sim.hub.enumerations, 1, "no re-enumeration for a lost node");
}

ZTEST(rack_bus, test_hello_lost)
{
	plug(0, 1, true);
	plug(0, 2, true);
	sim.drop_next_hello = 1;
	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);

	zassert_equal(sim.hub.count[0], 2, "ENUM_ASSIGN was sent again");
	assert_ids();
}

ZTEST(rack_bus, test_cmd_retry)
{
	struct sim_node *b1;
	uint8_t secs = 5;
	int seq;

	plug(0, 1, true);
	b1 = plug(1, 1, true);
	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);

	sim.drop_next_reply = 1;
	seq = rack_hub_cmd(&sim.hub, 0x11, RACK_CMD_IDENTIFY, &secs, 1, sim.now);
	zassert_true(seq > 0);
	run(500);

	zassert_equal(b1->executed, 1, "a retried command runs once");
	zassert_equal(sim.events[RACK_HUB_EV_REPLY], 1);
	zassert_equal(sim.events[RACK_HUB_EV_NO_REPLY], 0);

	/* Nobody there: no reply after the retries */
	seq = rack_hub_cmd(&sim.hub, 0x25, RACK_CMD_IDENTIFY, &secs, 1, sim.now);
	run(500);
	zassert_equal(sim.events[RACK_HUB_EV_NO_REPLY], 1);
}

ZTEST(rack_bus, test_row_off)
{
	plug(0, 1, true);
	plug(1, 1, true);
	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);

	/* Row B's eFuse goes off: its nodes disappear, POS goes low */
	rack_hub_row_off(&sim.hub, 1);
	sim.nodes[1].present = false;
	run(5000);
	zassert_false(sim.hub_pos[1]);
	zassert_equal(rack_hub_count(&sim.hub), 1);
	zassert_equal(sim.events[RACK_HUB_EV_NODE_LOST], 0, "a row turned off is not a lost node");
}

/* --- Board memory ------------------------------------------------------------- */

static const struct rack_board frdm = {
	.key = {.vid = 0x1fc9, .serial = "3ZQ1J4ZBMTNKS"},
	.pid = 0x0143,
	.map = 1,
	.board = "frdm_mcxn947/mcxn947/cpu0",
	.runner = "linkserver",
	.probe_id = "3ZQ1J4ZBMTNKS",
	.console = "usb:01",
	.nick = "FRDM \xe2\x9c\x93",
	.icon = "nxp",
};

ZTEST(rack_bus, test_mem_codec)
{
	uint8_t buf[RACK_MSG_MAX], op, flags;
	struct rack_board b, big;
	int len;

	len = rack_mem_enc(buf, sizeof(buf), RACK_MEM_PUT, RACK_MEM_EDIT, &frdm);
	zassert_true(len > 0 && len < 128, "a record in %d bytes", len);
	zassert_ok(rack_mem_dec(buf, len, &op, &flags, &b));
	zassert_equal(op, RACK_MEM_PUT);
	zassert_equal(flags, RACK_MEM_EDIT);
	zassert_mem_equal(&b, &frdm, sizeof(b));
	zassert_true(rack_board_key_eq(&b.key, &frdm.key));

	/* A key alone, whatever else the struct holds */
	len = rack_mem_enc(buf, sizeof(buf), RACK_MEM_GET, 0, &frdm);
	zassert_equal(len, 4 + (int)strlen(frdm.key.serial) + 1);
	zassert_ok(rack_mem_dec(buf, len, &op, &flags, &b));
	zassert_equal(op, RACK_MEM_GET);
	zassert_true(rack_board_key_eq(&b.key, &frdm.key));
	zassert_equal(b.board[0], '\0');

	/* Cut short, or a string without its end: not a message */
	len = rack_mem_enc(buf, sizeof(buf), RACK_MEM_RECORD, 0, &frdm);
	zassert_equal(rack_mem_dec(buf, len - 1, &op, &flags, &b), -1);
	zassert_equal(rack_mem_dec(buf, 3, &op, &flags, &b), -1);
	zassert_equal(rack_mem_enc(buf, 20, RACK_MEM_RECORD, 0, &frdm), -1);

	/* Every field full: still one message */
	memset(&big, 'x', sizeof(big));
	big.key.serial[sizeof(big.key.serial) - 1] = '\0';
	big.board[sizeof(big.board) - 1] = '\0';
	big.runner[sizeof(big.runner) - 1] = '\0';
	big.probe_id[sizeof(big.probe_id) - 1] = '\0';
	big.console[sizeof(big.console) - 1] = '\0';
	big.nick[sizeof(big.nick) - 1] = '\0';
	big.icon[sizeof(big.icon) - 1] = '\0';
	len = rack_mem_enc(buf, sizeof(buf), RACK_MEM_PUT, 0, &big);
	zassert_true(len > 0 && len <= RACK_MSG_MAX, "a full record in %d bytes", len);
	zassert_ok(rack_mem_dec(buf, len, &op, &flags, &b));
	zassert_mem_equal(b.board, big.board, sizeof(b.board));
	zassert_mem_equal(b.icon, big.icon, sizeof(b.icon));
}

static size_t msg(uint8_t *buf, uint8_t op)
{
	int len = rack_mem_enc(buf, RACK_MSG_MAX, op, 0, &frdm);

	zassert_true(len > 0);
	return (size_t)len;
}

ZTEST(rack_bus, test_mem_messages)
{
	struct sim_node *a1 = plug(0, 1, true);
	struct sim_node *a2 = plug(0, 2, true);
	uint8_t buf[RACK_MSG_MAX];
	size_t len = msg(buf, RACK_MEM_PUT);

	/* Without an address a node has nobody to tell */
	zassert_equal(rack_node_mem_send(&a1->rn, buf, len), -1);
	zassert_equal(rack_hub_mem_send(&sim.hub, RACK_NODE_ID(0, 1), buf, len), -1);

	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);
	assert_ids();

	zassert_ok(rack_node_mem_send(&a1->rn, buf, len));
	run(5);
	zassert_equal(sim.events[RACK_HUB_EV_MEM], 1);
	zassert_equal(sim.mem_from, RACK_NODE_ID(0, 1));
	zassert_equal(sim.mem_len, len);
	zassert_mem_equal(sim.mem, buf, len);
	zassert_equal(a2->mems, 0, "a node's message is for the hub");

	len = msg(buf, RACK_MEM_RECORD);
	zassert_ok(rack_hub_mem_send(&sim.hub, RACK_NODE_ID(0, 2), buf, len));
	run(5);
	zassert_equal(a2->mems, 1);
	zassert_equal(a2->mem_len, len);
	zassert_mem_equal(a2->mem, buf, len);
	zassert_equal(a1->mems, 0, "the hub's message is for A2 only");
}

ZTEST(rack_bus, test_mem_interleaved)
{
	struct sim_node *n[2] = {plug(0, 1, true), plug(1, 1, true)};
	uint8_t put[RACK_MSG_MAX], get[RACK_MSG_MAX];
	size_t put_len = msg(put, RACK_MEM_PUT), get_len;
	struct rack_frame f;
	int pieces;

	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);
	assert_ids();

	/* A long and a short message on the bus at once, piece by piece */
	get_len = msg(get, RACK_MEM_GET);
	pieces = rack_pieces(put_len);
	zassert_true(pieces > rack_pieces(get_len));
	for (int i = 0; i < pieces; i++) {
		rack_enc_piece(&f, RACK_FN_MEM_UP, n[0]->rn.id, put, put_len, i);
		enqueue(0, &f);
		if (i < rack_pieces(get_len)) {
			rack_enc_piece(&f, RACK_FN_MEM_UP, n[1]->rn.id, get, get_len, i);
			enqueue(1, &f);
		}
	}
	deliver();
	zassert_equal(sim.events[RACK_HUB_EV_MEM], 2);
	zassert_equal(sim.mem_from, RACK_NODE_ID(0, 1), "the long one ends last");
	zassert_mem_equal(sim.mem, put, put_len);
}

ZTEST(rack_bus, test_mem_lost_piece)
{
	struct sim_node *a1 = plug(0, 1, true);
	uint8_t buf[RACK_MSG_MAX];
	size_t len = msg(buf, RACK_MEM_PUT);

	rack_hub_enumerate(&sim.hub, rows_mask(), 0, sim.now);
	run(2000);

	/* Piece 1 lost: the rest does not make a message */
	sim.drop_piece = 2;
	zassert_ok(rack_node_mem_send(&a1->rn, buf, len));
	run(5);
	zassert_equal(sim.events[RACK_HUB_EV_MEM], 0);

	/* The next one comes through whole */
	zassert_ok(rack_node_mem_send(&a1->rn, buf, len));
	run(5);
	zassert_equal(sim.events[RACK_HUB_EV_MEM], 1);
	zassert_mem_equal(sim.mem, buf, len);
}

ZTEST_SUITE(rack_bus, NULL, NULL, before, NULL, NULL);
