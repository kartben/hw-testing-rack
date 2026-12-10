/*
 * The time of day, from an NTP server (CONFIG_HUB_NTP_SERVER) once Wi-Fi is
 * up, then again every few hours: when the board memory last saw each board.
 * Unknown (0) until the server answers.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include <zephyr/kernel.h>
#include <zephyr/sys/atomic.h>
#include <zephyr/logging/log.h>

#include "hub.h"

LOG_MODULE_REGISTER(clock, CONFIG_HUB_LOG_LEVEL);

/* The Unix time at uptime 0, in seconds; 0: not known yet */
static atomic_t boot_s;

uint32_t clock_now(void)
{
	uint32_t b = (uint32_t)atomic_get(&boot_s);

	return b != 0 ? b + (uint32_t)(k_uptime_get() / MSEC_PER_SEC) : 0;
}

#ifdef CONFIG_HUB_NTP

#include <zephyr/net/sntp.h>
#include <hwtr/net.h>

#define STACK_SIZE   3072
#define PRIORITY     K_PRIO_PREEMPT(12)
#define TIMEOUT_MS   3000
#define AGAIN_S      (6 * 3600)
#define RETRY_S      30
#define RETRY_MAX_S  600

static void clock_thread(void *p1, void *p2, void *p3)
{
	uint32_t retry_s = RETRY_S;

	ARG_UNUSED(p1);
	ARG_UNUSED(p2);
	ARG_UNUSED(p3);

	while (true) {
		struct sntp_time ts;
		int ret;

		if (!hwtr_net_connected()) {
			k_sleep(K_SECONDS(5));
			continue;
		}
		ret = sntp_simple(CONFIG_HUB_NTP_SERVER, TIMEOUT_MS, &ts);
		if (ret != 0) {
			LOG_WRN("clock: no answer from %s (%d)", CONFIG_HUB_NTP_SERVER, ret);
			k_sleep(K_SECONDS(retry_s));
			retry_s = MIN(2 * retry_s, RETRY_MAX_S);
			continue;
		}
		retry_s = RETRY_S;
		if (atomic_set(&boot_s,
			       (atomic_val_t)(ts.seconds - k_uptime_get() / MSEC_PER_SEC)) == 0) {
			LOG_INF("clock: set from %s", CONFIG_HUB_NTP_SERVER);
			mem_clock_set();
		}
		k_sleep(K_SECONDS(AGAIN_S));
	}
}

K_THREAD_DEFINE(clock_tid, STACK_SIZE, clock_thread, NULL, NULL, NULL, PRIORITY, 0, 0);

#endif /* CONFIG_HUB_NTP */
