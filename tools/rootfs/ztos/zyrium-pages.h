// SPDX-License-Identifier: GPL-2.0-or-later
// The actual Settings pages use the same text, scrolling and hit-testing as ztOS.
#include <librsvg/rsvg.h>
#include "../zyrium-link.h"

static void zyrium_tick(void) {
    if (zmc.page == PAGE_WIFI || zmc.page == PAGE_MAIN) zmc_redraw();
}

static double zyrium_line(cairo_t *cr, double y, const char *key, const char *value) {
    const double width = zmc.width - 2 * MARGIN;
    zmc_fg(cr);
    zmc_text(cr, key, FONT_REGULAR, 14, MARGIN, y + 2, width * .31);
    zmc_set_rgb(cr, 0x9F82F9);
    double h = zmc_text(cr, value, FONT_SEMILIGHT, 16, MARGIN + width * .33, y, width * .67);
    return y + fmax(h, 20) + 10;
}

static double zyrium_ethernet_page(cairo_t *cr) {
    double y = zmc_header(cr, "ethernet");
    struct zyrium_link net = zyrium_ethernet();
    char dns[64] = "", line[256];
    FILE *f = fopen("/etc/resolv.conf", "r");
    if (f) {
        while (fgets(line, sizeof(line), f))
            if (sscanf(line, " nameserver %63s", dns) == 1) break;
        fclose(f);
    }
    zmc_set_rgb(cr, 0x9F82F9);
    y += zmc_text(cr, *net.device ? "Connected to iPhone" : "Waiting for Ethernet",
                  FONT_SEMILIGHT, 23, MARGIN, y, zmc.width - 2 * MARGIN) + 8;
    zmc_fg(cr);
    y += zmc_text(cr, "Choose Wi-Fi in iPhone Settings. The virtual cable follows the active iOS connection, including mobile data.",
                  FONT_REGULAR, 15, MARGIN, y, zmc.width - 2 * MARGIN) + 22;
    y = zyrium_line(cr, y, "Interface", *net.device ? net.device : "No active route");
    y = zyrium_line(cr, y, "IPv4", *net.address ? net.address : "Waiting for DHCP");
    y = zyrium_line(cr, y, "Gateway", *net.gateway ? net.gateway : "Unavailable");
    y = zyrium_line(cr, y, "DNS", *dns ? dns : "Unavailable");
    y = zmc_button(cr, MARGIN, y + 12, zmc.width - 2 * MARGIN,
                   app.wifi_loading ? "Reconnecting…" : "Reconnect Ethernet", ACT_WIFI_RESCAN, 0);
    zmc_fg(cr);
    y += zmc_text(cr, app.wifi_status, FONT_REGULAR, 14, MARGIN, y, zmc.width - 2 * MARGIN);
    return y + 18;
}

static double zyrium_about(cairo_t *cr) {
    double y = zmc_header(cr, "about");
    const double width = zmc.width - 2 * MARGIN;
    static RsvgHandle *mark;
    if (!mark) mark = rsvg_handle_new_from_file("/usr/share/icons/hicolor/scalable/apps/zyrium.svg", NULL);
    if (mark) {
        RsvgRectangle rect = {MARGIN - 10, y - 7, 86, 86};
        cairo_save(cr);
        rsvg_handle_render_document(mark, cr, &rect, NULL);
        cairo_restore(cr);
    }
    zmc_fg(cr);
    zmc_text(cr, "Zyrium", FONT_SEMILIGHT, 32, MARGIN + 82, y, width - 82);
    zmc_set_rgb(cr, 0x9F82F9);
    zmc_text(cr, "DKLabs  ·  Horizon", FONT_REGULAR, 15, MARGIN + 84, y + 41, width - 84);
    y += 87;
    y = zyrium_line(cr, y, "Release", "0.2.1 Alpha  /  Fuji");
    y = zyrium_line(cr, y, "System", "ztOS 0.2.3-BETA-1.3");
    y = zyrium_line(cr, y, "Base", "Arch Linux ARM");
    y = zyrium_line(cr, y, "Desktop", "ztMETRO  ·  Wayland");
    struct utsname uts;
    char value[256];
    if (!uname(&uts)) {
        y = zyrium_line(cr, y, "Kernel", uts.release);
        snprintf(value, sizeof(value), "%s  ·  %ld vCPU", uts.machine, sysconf(_SC_NPROCESSORS_ONLN));
        y = zyrium_line(cr, y, "Machine", value);
    }
    struct sysinfo si;
    if (!sysinfo(&si)) {
        snprintf(value, sizeof(value), "%llu MiB usable", (unsigned long long)si.totalram * si.mem_unit >> 20);
        y = zyrium_line(cr, y, "Memory", value);
        snprintf(value, sizeof(value), "%ld h  %ld min", si.uptime / 3600, si.uptime / 60 % 60);
        y = zyrium_line(cr, y, "Uptime", value);
    }
    FILE *render = fopen("/run/toucharium-renderer", "r");
    if (render) {
        if (fgets(value, sizeof(value), render))
            y = zyrium_line(cr, y, "Graphics", !strncasecmp(value, "virgl", 5) ? "Mesa  ·  VirGL" : "Mesa  ·  llvmpipe");
        fclose(render);
    }
    y = zmc_button(cr, MARGIN, y + 8, width, app.about_show_repo ? "Hide credits" : "Credits and source", ACT_ABOUT_REPO, 0);
    if (app.about_show_repo) {
        zmc_fg(cr);
        y += zmc_text(cr, "Zyrium by DKLabs\ngithub.com/ViahIsGit/Lomirium\n\nztOS by Zerone Laboratories\nZerone Brianstorm (Ometh Abeyrathne)\ngithub.com/Zerone-Laboratories/ztOS\n\nKernarium and Andarium\ngithub.com/imxieyi/Kernarium",
                      FONT_REGULAR, 14, MARGIN, y, width);
    }
    return y + 20;
}
