// A path's device and inode, read with stat(2) for `semu mods migrate`: the device tells a rename from a copy,
// and the inode shows that a moved entry is the one that was there. btrc's file system reports a path's type
// and size, but keeps both of these to itself.
#ifndef SEMU_FILE_IDENTITY_H
#define SEMU_FILE_IDENTITY_H

#include <sys/stat.h>

static long semu_file_device(const char *path, int follow) {  // -1 when there is nothing there
    struct stat information;
    int found = follow ? stat(path, &information) : lstat(path, &information);
    return found == 0 ? (long)information.st_dev : -1;
}

static long semu_file_inode(const char *path) {  // of the entry itself, never of what a link names; -1 when there is nothing there
    struct stat information;
    return lstat(path, &information) == 0 ? (long)information.st_ino : -1;
}

#endif
