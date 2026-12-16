/*
 * USB host state for the status LED and the shell, and the SERVICE-mode PHY
 * handover.
 *
 * The USB/IP service (subsys/usb/host/usbip.c) owns the host: it defines the
 * usbh context on zephyr_uhc0, starts it at boot and serves port 3240.  We
 * only look at that context, stop/start it around SERVICE mode, and tell the
 * service which devices it reads ahead.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include <string.h>

#include <zephyr/kernel.h>
#include <zephyr/devicetree.h>
#include <zephyr/drivers/usb/uhc.h>
#include <zephyr/usb/usbh.h>
#include <zephyr/usb/usbip.h>
#include <zephyr/sys/byteorder.h>
#include <zephyr/net/net_context.h>
#include <zephyr/net/net_ip.h>
#include <zephyr/logging/log.h>

#if defined(CONFIG_BAY_SERVICE_PHY_HANDOVER)
#include <hal/usb_serial_jtag_ll.h>
#endif

#include "bay.h"

#if defined(CONFIG_USBIP)

LOG_MODULE_REGISTER(usb_host, CONFIG_BAY_LOG_LEVEL);

#define UHC_DEV DEVICE_DT_GET(DT_NODELABEL(zephyr_uhc0))

static bool phy_released;

static struct usbh_context *host_ctx(void)
{
	STRUCT_SECTION_FOREACH(usbh_context, ctx) {
		if (ctx->dev == UHC_DEV) {
			return ctx;
		}
	}

	return NULL;
}

bool usb_host_running(void)
{
	struct usbh_context *ctx = host_ctx();

	return ctx != NULL && uhc_is_enabled(ctx->dev);
}

int usb_host_device_count(void)
{
	struct usbh_context *ctx = host_ctx();
	sys_dnode_t *node;
	int n = 0;

	/* The device list is only set up once the host is initialized */
	if (ctx == NULL || !uhc_is_initialized(ctx->dev)) {
		return 0;
	}

	if (k_mutex_lock(&ctx->mutex, K_MSEC(20)) != 0) {
		return -EBUSY;
	}
	SYS_DLIST_FOR_EACH_NODE(&ctx->udevs, node) {
		n++;
	}
	k_mutex_unlock(&ctx->mutex);

	return n;
}

int usb_host_port_device(uint8_t hub_port, uint16_t *vid, uint16_t *pid)
{
	struct usbh_context *ctx = host_ctx();
	struct usb_device *udev;
	int ret = -ENODEV;

	if (ctx == NULL || !uhc_is_initialized(ctx->dev)) {
		return -ENODEV;
	}
	if (k_mutex_lock(&ctx->mutex, K_MSEC(20)) != 0) {
		return -EBUSY;
	}
	/* Behind the hub on the root port: its hub is a root device */
	SYS_DLIST_FOR_EACH_CONTAINER(&ctx->udevs, udev, node) {
		if (udev->hub != NULL && udev->hub->hub == NULL && udev->hub_port == hub_port) {
			*vid = sys_le16_to_cpu(udev->dev_desc.idVendor);
			*pid = sys_le16_to_cpu(udev->dev_desc.idProduct);
			ret = 0;
			break;
		}
	}
	k_mutex_unlock(&ctx->mutex);

	return ret;
}

static void count_usbip_session(struct net_context *context, void *user_data)
{
	int *n = user_data;

	if (net_context_get_proto(context) != NET_IPPROTO_TCP ||
	    net_context_get_state(context) != NET_CONTEXT_CONNECTED) {
		return;
	}

	if (net_sin(&context->local)->sin_port == net_htons(CONFIG_USBIP_SERVICE_PORT)) {
		(*n)++;
	}
}

int usb_host_usbip_sessions(void)
{
	int n = 0;

	net_context_foreach(count_usbip_session, &n);

	return n;
}

int usb_host_usbip_client(const char *busid, uint32_t *ip, uint32_t *since_s)
{
	static struct usbip_session_info sessions[CONFIG_USBIP_DEVICES_COUNT];
	static K_MUTEX_DEFINE(lock);
	int ret = -ENOENT;
	int n;

	k_mutex_lock(&lock, K_FOREVER);
	n = usbip_get_sessions(sessions, ARRAY_SIZE(sessions));
	for (int i = 0; i < n; i++) {
		if (strcmp(sessions[i].busid, busid) == 0 &&
		    sessions[i].peer.sa_family == NET_AF_INET) {
			*ip = net_ntohl(net_sin(&sessions[i].peer)->sin_addr.s_addr);
			*since_s = (k_uptime_get() - sessions[i].since_ms) / MSEC_PER_SEC;
			ret = 0;
			break;
		}
	}
	k_mutex_unlock(&lock);

	return ret;
}

/*
 * USB serial converters are read ahead: their small receive FIFO overflows
 * while the client's next read crosses the network.  An FTDI converter frames
 * each packet with two status bytes; the others send plain data.  Only these
 * chips: the same vendors make mass storage bridges and debug probes, whose
 * replies are messages that must not be merged.
 */
static const struct {
	uint16_t vid;
	uint16_t pid; /* 0: any */
	enum usbip_read_ahead mode;
} read_ahead_devices[] = {
	{0x0403, 0, USBIP_READ_AHEAD_FTDI},		/* FTDI */
	{0x10c4, 0xea60, USBIP_READ_AHEAD_STREAM},	/* CP2102, CP2104, CP2109 */
	{0x10c4, 0xea70, USBIP_READ_AHEAD_STREAM},	/* CP2105 */
	{0x10c4, 0xea71, USBIP_READ_AHEAD_STREAM},	/* CP2108 */
	{0x067b, 0x2303, USBIP_READ_AHEAD_STREAM},	/* PL2303 */
	{0x067b, 0x23a3, USBIP_READ_AHEAD_STREAM},	/* PL2303G */
	{0x067b, 0x23b3, USBIP_READ_AHEAD_STREAM},
	{0x067b, 0x23c3, USBIP_READ_AHEAD_STREAM},
	{0x067b, 0x23d3, USBIP_READ_AHEAD_STREAM},
	{0x067b, 0x23e3, USBIP_READ_AHEAD_STREAM},
	{0x067b, 0x23f3, USBIP_READ_AHEAD_STREAM},
	{0x1a86, 0x7523, USBIP_READ_AHEAD_STREAM},	/* CH340 */
	{0x1a86, 0x5523, USBIP_READ_AHEAD_STREAM},	/* CH341 */
	{0x1a86, 0x55d2, USBIP_READ_AHEAD_STREAM},	/* CH342 */
	{0x1a86, 0x55d3, USBIP_READ_AHEAD_STREAM},	/* CH343 */
	{0x1a86, 0x55d4, USBIP_READ_AHEAD_STREAM},	/* CH9102 */
};

static enum usbip_read_ahead serial_bridge(const struct usb_device_descriptor *desc)
{
	ARRAY_FOR_EACH_PTR(read_ahead_devices, d) {
		if (d->vid == desc->idVendor && (d->pid == 0 || d->pid == desc->idProduct)) {
			return d->mode;
		}
	}

	return USBIP_READ_AHEAD_NONE;
}

bool usb_host_serial_bridge(const struct usb_device_descriptor *desc)
{
	return serial_bridge(desc) != USBIP_READ_AHEAD_NONE;
}

#if defined(CONFIG_USBIP_READ_AHEAD)

/*
 * Boards with a USB serial port of their own, read ahead on its CDC data
 * interface only: their other interfaces carry messages (a JTAG probe's).
 * The ESP32's USB-Serial-JTAG sends each byte the console writes in a packet
 * of its own, which ends a request of the client: one network round trip per
 * byte without the read-ahead, and the board drops its output once the host
 * has not read for 50 ms (Zephyr's serial_esp32_usb.c).
 * An ST-LINK's virtual COM port sends what its UART got in the last
 * millisecond (11 bytes at 115200 baud) in packets of 16 bytes at most, and
 * Linux's cdc_acm reads it 32 bytes at a time, 16 reads in flight: they last
 * 16 ms, and the probe drops what it cannot send.
 * A J-Link's virtual COM ports do the same in packets of 64 bytes at most,
 * read 128 bytes at a time, and keep no more than about 100 bytes.
 * A product ID of 0 stands for all of a vendor's.
 */
static const struct {
	uint16_t vid;
	uint16_t pid;
} read_ahead_cdc[] = {
	{0x303a, 0x1001},	/* Espressif USB-Serial-JTAG (ESP32-S3, -C3, -C6, -H2) */
	{0x0483, 0x374b},	/* ST-LINK/V2-1 */
	{0x0483, 0x3752},	/* ST-LINK/V2-1, no mass storage */
	{0x0483, 0x374e},	/* STLINK-V3E */
	{0x0483, 0x374f},	/* STLINK-V3 */
	{0x0483, 0x3753},	/* STLINK-V3, two VCPs */
	{0x0483, 0x3754},	/* STLINK-V3, no mass storage */
	{0x1366, 0},		/* SEGGER J-Link */
};

static bool cdc_read_ahead(const struct usb_device_descriptor *desc)
{
	ARRAY_FOR_EACH_PTR(read_ahead_cdc, d) {
		if (d->vid == desc->idVendor && (d->pid == 0 || d->pid == desc->idProduct)) {
			return true;
		}
	}

	return false;
}

static enum usbip_read_ahead read_ahead_policy(const struct usb_device_descriptor *desc,
					       const struct usb_if_descriptor *iface)
{
	enum usbip_read_ahead mode = serial_bridge(desc);

	if (mode == USBIP_READ_AHEAD_NONE && iface != NULL &&
	    iface->bInterfaceClass == USB_BCC_CDC_DATA && cdc_read_ahead(desc)) {
		mode = USBIP_READ_AHEAD_STREAM;
	}

	return mode;
}

static int read_ahead_init(void)
{
	usbip_set_read_ahead_cb(read_ahead_policy);

	return 0;
}

SYS_INIT(read_ahead_init, APPLICATION, 0);

int usb_host_read_ahead(const struct usb_device_descriptor *desc)
{
	enum usbip_read_ahead mode = serial_bridge(desc);

	return mode != USBIP_READ_AHEAD_NONE ? mode
	       : cdc_read_ahead(desc)        ? USBIP_READ_AHEAD_STREAM
					     : USBIP_READ_AHEAD_NONE;
}

#else

int usb_host_read_ahead(const struct usb_device_descriptor *desc)
{
	ARG_UNUSED(desc);
	return 0;
}

#endif /* CONFIG_USBIP_READ_AHEAD */

#if defined(CONFIG_BAY_SERVICE_PHY_HANDOVER)

int usb_host_release_phy(void)
{
	struct usbh_context *ctx = host_ctx();
	int ret;

	if (ctx == NULL) {
		return -ENODEV;
	}
	if (phy_released) {
		return 0;
	}

	(void)usbh_disable(ctx);
	/* Let the bus thread process the device removal before the shutdown */
	k_sleep(K_MSEC(100));

	if (uhc_is_initialized(ctx->dev)) {
		ret = usbh_shutdown(ctx);
		if (ret != 0) {
			return ret;
		}
	}

	/* Internal FS PHY -> USB-Serial-JTAG (the OTG controller had it) */
	usb_serial_jtag_ll_phy_enable_external(false);
	phy_released = true;

	LOG_INF("USB host stopped, PHY handed to USB-Serial-JTAG");

	return 0;
}

int usb_host_claim_phy(void)
{
	struct usbh_context *ctx = host_ctx();
	int ret;

	if (ctx == NULL) {
		return -ENODEV;
	}
	if (!phy_released) {
		return 0;
	}

	/* uhc init routes the internal PHY back to the OTG controller */
	ret = usbh_init(ctx);
	if (ret != 0 && ret != -EALREADY) {
		return ret;
	}

	ret = usbh_enable(ctx);
	if (ret != 0 && ret != -EALREADY) {
		return ret;
	}

	ret = uhc_sof_enable(ctx->dev);
	if (ret != 0) {
		return ret;
	}

	phy_released = false;
	LOG_INF("USB host running again");

	return 0;
}

#else

int usb_host_release_phy(void)
{
	return -ENOTSUP;
}

int usb_host_claim_phy(void)
{
	return -ENOTSUP;
}

#endif /* CONFIG_BAY_SERVICE_PHY_HANDOVER */

#else /* !CONFIG_USBIP */

/*
 * No USB host: a stand-in board whose only USB PHY carries its console
 * (m5stack_stamps3).  Nothing enumerates, nothing to hand over.
 */

bool usb_host_running(void)
{
	return false;
}

int usb_host_device_count(void)
{
	return 0;
}

int usb_host_usbip_sessions(void)
{
	return 0;
}

int usb_host_usbip_client(const char *busid, uint32_t *ip, uint32_t *since_s)
{
	ARG_UNUSED(busid);
	ARG_UNUSED(ip);
	ARG_UNUSED(since_s);
	return -ENOENT;
}

int usb_host_release_phy(void)
{
	return -ENOTSUP;
}

int usb_host_claim_phy(void)
{
	return -ENOTSUP;
}

int usb_host_port_device(uint8_t hub_port, uint16_t *vid, uint16_t *pid)
{
	ARG_UNUSED(hub_port);
	ARG_UNUSED(vid);
	ARG_UNUSED(pid);
	return -ENODEV;
}

int usb_host_read_ahead(const struct usb_device_descriptor *desc)
{
	ARG_UNUSED(desc);
	return 0;
}

bool usb_host_serial_bridge(const struct usb_device_descriptor *desc)
{
	ARG_UNUSED(desc);
	return false;
}

int usb_info_list(struct usb_dev_info *out, int max)
{
	ARG_UNUSED(out);
	ARG_UNUSED(max);
	return 0;
}

#endif /* CONFIG_USBIP */
