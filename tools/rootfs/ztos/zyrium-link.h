// SPDX-License-Identifier: GPL-2.0-or-later
// Included by both ztMETRO and ztsettings. Do not query a physical Wi-Fi radio.
#pragma once
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <stdio.h>
#include <string.h>

struct zyrium_link {
    char device[IF_NAMESIZE], address[INET_ADDRSTRLEN], gateway[INET_ADDRSTRLEN];
};

static struct zyrium_link zyrium_ethernet(void) {
    struct zyrium_link link = {0};
    FILE *routes = fopen("/proc/net/route", "r");
    if (!routes) return link;
    char line[512], dev[IF_NAMESIZE];
    unsigned dest, gw, flags, mask;
    while (fgets(line, sizeof(line), routes)) {
        if (sscanf(line, "%15s %x %x %x %*u %*u %*u %x", dev, &dest, &gw, &flags, &mask) != 5 ||
            dest || mask || !(flags & 1) || !gw) continue;
        // Linux names the guest NIC eth0 or en*. Never count loopback or a Waydroid bridge.
        if (strncmp(dev, "eth", 3) && strncmp(dev, "en", 2)) continue;
        struct ifaddrs *list = NULL;
        if (getifaddrs(&list)) break;
        for (struct ifaddrs *it = list; it; it = it->ifa_next) {
            if (!it->ifa_addr || it->ifa_addr->sa_family != AF_INET ||
                strcmp(it->ifa_name, dev) || !(it->ifa_flags & IFF_UP) ||
                !(it->ifa_flags & IFF_RUNNING)) continue;
            struct sockaddr_in *addr = (struct sockaddr_in *)it->ifa_addr;
            if (!inet_ntop(AF_INET, &addr->sin_addr, link.address, sizeof(link.address))) continue;
            inet_ntop(AF_INET, &gw, link.gateway, sizeof(link.gateway));
            snprintf(link.device, sizeof(link.device), "%s", dev);
            break;
        }
        freeifaddrs(list);
        if (*link.device) break;
    }
    fclose(routes);
    return link;
}
