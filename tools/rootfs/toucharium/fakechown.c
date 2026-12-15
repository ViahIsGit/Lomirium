/* SPDX-License-Identifier: GPL-2.0-or-later
 *
 * Zero-dependency build-time LD_PRELOAD shim for unprivileged Linux user-namespace
 * (unshare -Urm --map-root-user) rootfs builds where only UID/GID 0 is mapped.
 * Compiles with `-shared -fPIC -nostdlib -O2` for both x86_64 and aarch64 without
 * requiring cross-architecture libc headers.
 *
 * Real ownership and SUID/SGID modes are restored deterministically into the
 * final archive and EROFS image by finalize-tar.py. This library is compiled
 * into .build/ and never included in the shipped rootfs.
 */

typedef unsigned int u_id_t;

int chown(const char *pathname, u_id_t owner, u_id_t group) {
    (void)pathname; (void)owner; (void)group;
    return 0;
}

int lchown(const char *pathname, u_id_t owner, u_id_t group) {
    (void)pathname; (void)owner; (void)group;
    return 0;
}

int fchown(int fd, u_id_t owner, u_id_t group) {
    (void)fd; (void)owner; (void)group;
    return 0;
}

int fchownat(int dirfd, const char *pathname, u_id_t owner, u_id_t group, int flags) {
    (void)dirfd; (void)pathname; (void)owner; (void)group; (void)flags;
    return 0;
}
