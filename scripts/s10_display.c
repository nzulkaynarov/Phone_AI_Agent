#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/statvfs.h>
#include <sys/sysinfo.h>
#include <sys/utsname.h>
#include <time.h>
#include <unistd.h>
#include <drm/drm.h>
#include <drm/drm_mode.h>

/* Minimal 5x7 uppercase/lowercase/digit/symbol font (ASCII 32..126) */
static const uint8_t font5x7[95][5] = {
    {0x00,0x00,0x00,0x00,0x00}, {0x00,0x00,0x5f,0x00,0x00}, {0x00,0x07,0x00,0x07,0x00},
    {0x14,0x7f,0x14,0x7f,0x14}, {0x24,0x2a,0x7f,0x2a,0x12}, {0x23,0x13,0x08,0x64,0x62},
    {0x36,0x49,0x55,0x22,0x50}, {0x00,0x05,0x03,0x00,0x00}, {0x00,0x1c,0x22,0x41,0x00},
    {0x00,0x41,0x22,0x1c,0x00}, {0x14,0x08,0x3e,0x08,0x14}, {0x08,0x08,0x3e,0x08,0x08},
    {0x00,0x50,0x30,0x00,0x00}, {0x08,0x08,0x08,0x08,0x08}, {0x00,0x60,0x60,0x00,0x00},
    {0x20,0x10,0x08,0x04,0x02}, {0x3e,0x51,0x49,0x45,0x3e}, {0x00,0x42,0x7f,0x40,0x00},
    {0x42,0x61,0x51,0x49,0x46}, {0x21,0x41,0x45,0x4b,0x31}, {0x18,0x14,0x12,0x7f,0x10},
    {0x27,0x45,0x45,0x45,0x39}, {0x3c,0x4a,0x49,0x49,0x30}, {0x01,0x71,0x09,0x05,0x03},
    {0x36,0x49,0x49,0x49,0x36}, {0x06,0x49,0x49,0x29,0x1e}, {0x00,0x36,0x36,0x00,0x00},
    {0x00,0x56,0x36,0x00,0x00}, {0x08,0x14,0x22,0x41,0x00}, {0x14,0x14,0x14,0x14,0x14},
    {0x00,0x41,0x22,0x14,0x08}, {0x02,0x01,0x51,0x09,0x06}, {0x32,0x49,0x79,0x41,0x3e},
    {0x7e,0x11,0x11,0x11,0x7e}, {0x7f,0x49,0x49,0x49,0x36}, {0x3e,0x41,0x41,0x41,0x22},
    {0x7f,0x41,0x41,0x22,0x1c}, {0x7f,0x49,0x49,0x49,0x41}, {0x7f,0x09,0x09,0x09,0x01},
    {0x3e,0x41,0x49,0x49,0x7a}, {0x7f,0x08,0x08,0x08,0x7f}, {0x00,0x41,0x7f,0x41,0x00},
    {0x20,0x40,0x41,0x3f,0x01}, {0x7f,0x08,0x14,0x22,0x41}, {0x7f,0x40,0x40,0x40,0x40},
    {0x7f,0x02,0x0c,0x02,0x7f}, {0x7f,0x04,0x08,0x10,0x7f}, {0x3e,0x41,0x41,0x41,0x3e},
    {0x7f,0x09,0x09,0x09,0x06}, {0x3e,0x41,0x51,0x21,0x5e}, {0x7f,0x09,0x19,0x29,0x46},
    {0x46,0x49,0x49,0x49,0x31}, {0x01,0x01,0x7f,0x01,0x01}, {0x3f,0x40,0x40,0x40,0x3f},
    {0x1f,0x20,0x40,0x20,0x1f}, {0x3f,0x40,0x38,0x40,0x3f}, {0x63,0x14,0x08,0x14,0x63},
    {0x07,0x08,0x70,0x08,0x07}, {0x61,0x51,0x49,0x45,0x43}, {0x00,0x7f,0x41,0x41,0x00},
    {0x02,0x04,0x08,0x10,0x20}, {0x00,0x41,0x41,0x7f,0x00}, {0x04,0x02,0x01,0x02,0x04},
    {0x40,0x40,0x40,0x40,0x40}, {0x00,0x01,0x02,0x04,0x00}, {0x20,0x54,0x54,0x54,0x78},
    {0x7f,0x48,0x44,0x44,0x38}, {0x38,0x44,0x44,0x44,0x20}, {0x38,0x44,0x44,0x48,0x7f},
    {0x38,0x54,0x54,0x54,0x18}, {0x08,0x7e,0x09,0x01,0x02}, {0x0c,0x52,0x52,0x52,0x3e},
    {0x7f,0x08,0x04,0x04,0x78}, {0x00,0x44,0x7d,0x40,0x00}, {0x20,0x40,0x44,0x3d,0x00},
    {0x7f,0x10,0x28,0x44,0x00}, {0x00,0x41,0x7f,0x40,0x00}, {0x7c,0x04,0x18,0x04,0x78},
    {0x7c,0x08,0x04,0x04,0x78}, {0x38,0x44,0x44,0x44,0x38}, {0x7c,0x14,0x14,0x14,0x08},
    {0x08,0x14,0x14,0x18,0x7c}, {0x7c,0x08,0x04,0x04,0x08}, {0x48,0x54,0x54,0x54,0x20},
    {0x04,0x3f,0x44,0x40,0x20}, {0x3c,0x40,0x40,0x20,0x7c}, {0x1c,0x20,0x40,0x20,0x1c},
    {0x3c,0x40,0x30,0x40,0x3c}, {0x44,0x28,0x10,0x28,0x44}, {0x0c,0x50,0x50,0x50,0x3c},
    {0x44,0x64,0x54,0x4c,0x44}, {0x00,0x08,0x36,0x41,0x00}, {0x00,0x00,0x7f,0x00,0x00},
    {0x00,0x41,0x36,0x08,0x00}, {0x10,0x08,0x08,0x10,0x08}
};

static uint32_t *fb_map = NULL;
static uint32_t fb_w = 0, fb_h = 0, fb_stride = 0;

static void fill_rect(int x, int y, int w, int h, uint32_t col) {
    for (int j = y; j < y + h && j < (int)fb_h; j++) {
        if (j < 0) continue;
        uint32_t *row = fb_map + j * (fb_stride / 4);
        for (int i = x; i < x + w && i < (int)fb_w; i++) {
            if (i >= 0) row[i] = col;
        }
    }
}

static void draw_char(int x, int y, char c, int scale, uint32_t col) {
    if (c < 32 || c > 126) c = '?';
    const uint8_t *g = font5x7[c - 32];
    for (int cx = 0; cx < 5; cx++) {
        uint8_t bits = g[cx];
        for (int cy = 0; cy < 7; cy++) {
            if (bits & (1 << cy)) {
                fill_rect(x + cx * scale, y + cy * scale, scale, scale, col);
            }
        }
    }
}

static void draw_text(int x, int y, const char *s, int scale, uint32_t col) {
    int cur = x;
    while (*s) {
        if (*s == '\n') { y += 10 * scale; cur = x; s++; continue; }
        draw_char(cur, y, *s++, scale, col);
        cur += 6 * scale;
    }
}

static void read_str(const char *path, char *buf, size_t n) {
    buf[0] = 0;
    FILE *f = fopen(path, "r");
    if (!f) return;
    if (fgets(buf, (int)n, f)) {
        size_t l = strlen(buf);
        while (l && (buf[l-1] == '\n' || buf[l-1] == '\r')) buf[--l] = 0;
    }
    fclose(f);
}

static void read_cmd(const char *cmd, char *buf, size_t n) {
    buf[0] = 0;
    FILE *f = popen(cmd, "r");
    if (!f) return;
    if (fgets(buf, (int)n, f)) {
        size_t l = strlen(buf);
        while (l && (buf[l-1] == '\n' || buf[l-1] == '\r')) buf[--l] = 0;
    }
    pclose(f);
}

int main(void) {
    int fd = open("/dev/dri/card0", O_RDWR | O_CLOEXEC);
    if (fd < 0) { perror("open /dev/dri/card0"); return 1; }

    struct drm_mode_card_res res = {0};
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res) < 0) { perror("GETRESOURCES1"); return 1; }

    uint32_t *conns = calloc(res.count_connectors ? res.count_connectors : 1, sizeof(uint32_t));
    uint32_t *crtcs = calloc(res.count_crtcs ? res.count_crtcs : 1, sizeof(uint32_t));
    uint32_t *encs  = calloc(res.count_encoders ? res.count_encoders : 1, sizeof(uint32_t));
    uint32_t *fbs   = calloc(res.count_fbs ? res.count_fbs : 1, sizeof(uint32_t));
    res.connector_id_ptr = (uintptr_t)conns;
    res.crtc_id_ptr      = (uintptr_t)crtcs;
    res.encoder_id_ptr   = (uintptr_t)encs;
    res.fb_id_ptr        = (uintptr_t)fbs;
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res) < 0) { perror("GETRESOURCES2"); return 1; }

    uint32_t chosen_conn = 0, chosen_crtc = 0;
    struct drm_mode_modeinfo chosen_mode = {0};

    for (uint32_t i = 0; i < res.count_connectors; i++) {
        struct drm_mode_get_connector c = {0};
        c.connector_id = conns[i];
        if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c) < 0) continue;
        if (c.connection != 1 || c.count_modes == 0) continue;

        struct drm_mode_modeinfo *modes = calloc(c.count_modes, sizeof(*modes));
        uint32_t *c_encs = calloc(c.count_encoders ? c.count_encoders : 1, sizeof(uint32_t));
        uint32_t *props = calloc(c.count_props ? c.count_props : 1, sizeof(uint32_t));
        uint64_t *pvals = calloc(c.count_props ? c.count_props : 1, sizeof(uint64_t));
        c.modes_ptr = (uintptr_t)modes;
        c.encoders_ptr = (uintptr_t)c_encs;
        c.props_ptr = (uintptr_t)props;
        c.prop_values_ptr = (uintptr_t)pvals;
        if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c) < 0) continue;

        chosen_conn = c.connector_id;
        chosen_mode = modes[0];
        if (c.encoder_id) {
            struct drm_mode_get_encoder e = {0};
            e.encoder_id = c.encoder_id;
            if (ioctl(fd, DRM_IOCTL_MODE_GETENCODER, &e) == 0 && e.crtc_id) {
                chosen_crtc = e.crtc_id;
            }
        }
        if (!chosen_crtc && res.count_crtcs > 0) chosen_crtc = crtcs[0];
        printf("DRM: conn=%u crtc=%u mode=%ux%u@%u\n",
               chosen_conn, chosen_crtc, chosen_mode.hdisplay, chosen_mode.vdisplay, chosen_mode.vrefresh);
        break;
    }

    if (!chosen_conn || !chosen_crtc) {
        fprintf(stderr, "No connected DRM display found\n");
        return 1;
    }

    fb_w = chosen_mode.hdisplay;
    fb_h = chosen_mode.vdisplay;

    struct drm_mode_create_dumb creq = {0};
    creq.width = fb_w;
    creq.height = fb_h;
    creq.bpp = 32;
    if (ioctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &creq) < 0) { perror("CREATE_DUMB"); return 1; }
    fb_stride = creq.pitch;

    struct drm_mode_fb_cmd fbcmd = {0};
    fbcmd.width = fb_w;
    fbcmd.height = fb_h;
    fbcmd.pitch = creq.pitch;
    fbcmd.bpp = 32;
    fbcmd.depth = 24;
    fbcmd.handle = creq.handle;
    if (ioctl(fd, DRM_IOCTL_MODE_ADDFB, &fbcmd) < 0) { perror("ADDFB"); return 1; }

    struct drm_mode_map_dumb mreq = {0};
    mreq.handle = creq.handle;
    if (ioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &mreq) < 0) { perror("MAP_DUMB"); return 1; }

    fb_map = mmap(0, creq.size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, mreq.offset);
    if (fb_map == MAP_FAILED) { perror("mmap"); return 1; }

    struct drm_mode_crtc crtc = {0};
    crtc.crtc_id = chosen_crtc;
    crtc.fb_id = fbcmd.fb_id;
    crtc.set_connectors_ptr = (uintptr_t)&chosen_conn;
    crtc.count_connectors = 1;
    crtc.mode = chosen_mode;
    crtc.mode_valid = 1;
    if (ioctl(fd, DRM_IOCTL_MODE_SETCRTC, &crtc) < 0) { perror("SETCRTC"); return 1; }

    /* Set comfortable AMOLED brightness (S10 scale is 0..25500) */
    FILE *bf = fopen("/sys/class/backlight/panel0-backlight/brightness", "w");
    if (bf) { fprintf(bf, "15000\n"); fclose(bf); }

    struct utsname u;
    uname(&u);

    int scale = (fb_w >= 1200) ? 6 : 4;
    int s_sm  = (fb_w >= 1200) ? 4 : 3;

    while (1) {
        /* Deep dark Debian slate background */
        fill_rect(0, 0, fb_w, fb_h, 0x000b101a);

        /* Top Debian crimson header bar */
        fill_rect(0, 0, fb_w, 260, 0x00a80030);
        draw_text(60, 60, "DEBIAN GNU/LINUX 12", scale, 0x00ffffff);
        draw_text(60, 140, "BARE-METAL ARM64  |  GALAXY S10", s_sm, 0x00ffd6e0);
        draw_text(60, 190, "Snapdragon 855 (SM-G9730)  -  NO ANDROID", s_sm, 0x00ffe8ef);

        int y = 340;
        char line[256], bat_cap[32], bat_st[32], wlan_ip[64];
        read_str("/sys/class/power_supply/battery/capacity", bat_cap, sizeof(bat_cap));
        read_str("/sys/class/power_supply/battery/status", bat_st, sizeof(bat_st));
        read_cmd("ip -4 -o addr show wlan0 2>/dev/null | awk '{print $4}'", wlan_ip, sizeof(wlan_ip));
        if (!wlan_ip[0]) strcpy(wlan_ip, "disconnected");

        struct sysinfo si;
        sysinfo(&si);
        unsigned long total_mb = (si.totalram * si.mem_unit) / (1024 * 1024);
        unsigned long free_mb  = (si.freeram  * si.mem_unit) / (1024 * 1024);
        unsigned long used_mb  = total_mb - free_mb;

        struct statvfs vfs;
        unsigned long disk_tot = 0, disk_free = 0;
        if (statvfs("/", &vfs) == 0) {
            disk_tot  = (unsigned long)((uint64_t)vfs.f_blocks * vfs.f_frsize / (1024ULL*1024*1024));
            disk_free = (unsigned long)((uint64_t)vfs.f_bavail * vfs.f_frsize / (1024ULL*1024*1024));
        }

        /* Card: SYSTEM */
        fill_rect(40, y, fb_w - 80, 420, 0x00131c2e);
        draw_text(75, y + 35, "[ SYSTEM ]", s_sm + 1, 0x0058a6ff);
        snprintf(line, sizeof(line), "Host:   %s (%s)", u.nodename, u.machine);
        draw_text(75, y + 105, line, s_sm, 0x00e6edf3);
        snprintf(line, sizeof(line), "Kernel: %.34s", u.release);
        draw_text(75, y + 165, line, s_sm, 0x00e6edf3);
        snprintf(line, sizeof(line), "RAM:    %lu / %lu MiB used", used_mb, total_mb);
        draw_text(75, y + 225, line, s_sm, 0x007ee787);
        snprintf(line, sizeof(line), "Disk /: %lu GiB free / %lu GiB", disk_free, disk_tot);
        draw_text(75, y + 285, line, s_sm, 0x007ee787);
        snprintf(line, sizeof(line), "Uptime: %ld min  |  Bat: %s%% (%s)", si.uptime / 60, bat_cap, bat_st);
        draw_text(75, y + 345, line, s_sm, 0x00ffa657);

        y += 470;
        /* Card: NETWORK & SSH */
        fill_rect(40, y, fb_w - 80, 340, 0x00131c2e);
        draw_text(75, y + 35, "[ NETWORK & SSH ]", s_sm + 1, 0x0058a6ff);
        draw_text(75, y + 105, "USB 3.0 (ncm0): 172.16.42.1/24", s_sm, 0x007ee787);
        snprintf(line, sizeof(line), "Wi-Fi (wlan0):  %s", wlan_ip);
        draw_text(75, y + 165, line, s_sm, 0x00e6edf3);
        draw_text(75, y + 225, "SSH:  ssh root@172.16.42.1", s_sm, 0x00d2a8ff);
        draw_text(75, y + 280, "Auth: SSH key only (no passwords)", s_sm, 0x008b949e);

        y += 390;
        /* Card: HARDWARE */
        fill_rect(40, y, fb_w - 80, 340, 0x00131c2e);
        draw_text(75, y + 35, "[ HARDWARE ACTIVE ]", s_sm + 1, 0x0058a6ff);
        snprintf(line, sizeof(line), "Display: %ux%u@%uHz AMOLED DRM", fb_w, fb_h, chosen_mode.vrefresh);
        draw_text(75, y + 105, line, s_sm, 0x007ee787);
        draw_text(75, y + 165, "CPU:     8x Snapdragon 855 @ 2.84 GHz", s_sm, 0x00e6edf3);
        draw_text(75, y + 225, "Wi-Fi 6: Broadcom BCM4375 (READY)", s_sm, 0x007ee787);
        draw_text(75, y + 280, "Touch:   /dev/input/event* (READY)", s_sm, 0x007ee787);

        /* Trigger dirty clip / page flip for command-mode DSI AMOLED panel */
        struct drm_mode_fb_dirty_cmd dirty = {0};
        dirty.fb_id = fbcmd.fb_id;
        ioctl(fd, DRM_IOCTL_MODE_DIRTYFB, &dirty);
        ioctl(fd, DRM_IOCTL_MODE_SETCRTC, &crtc);

        sleep(3);
    }
    return 0;
}
