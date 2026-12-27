#include "LocalPeer.h"
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>
#include <libproc.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>

static int endpoint(const char *path, bool server) {
    struct sockaddr_un addr = { .sun_len = sizeof(addr), .sun_family = AF_UNIX };
    if (strlcpy(addr.sun_path, path, sizeof(addr.sun_path)) >= sizeof(addr.sun_path)) return -1;
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    if (server) {
        struct stat s;
        if (lstat(path, &s) == 0) {
            if (!S_ISSOCK(s.st_mode) || s.st_uid != getuid()) goto fail;
            if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0 || errno != ECONNREFUSED) goto fail;
            if (unlink(path) < 0) goto fail;
        }
        if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0 ||
            chmod(path, 0600) < 0 || listen(fd, 8) < 0) goto fail;
    } else if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) goto fail;
    return fd;
fail:
    close(fd);
    return -1;
}

int mm_listen(const char *path) { return endpoint(path, true); }
int mm_connect(const char *path) { return endpoint(path, false); }

bool mm_verify(int fd, const char *executable) {
    uid_t uid;
    gid_t gid;
    pid_t pid;
    socklen_t size = sizeof(pid);
    char actual[PROC_PIDPATHINFO_MAXSIZE], expected[PATH_MAX];
    if (getpeereid(fd, &uid, &gid) || uid != getuid() ||
        getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) ||
        proc_pidpath(pid, actual, sizeof(actual)) <= 0 ||
        !realpath(executable, expected) || strcmp(actual, expected)) return false;
    int yes = 1;
    struct timeval timeout = {.tv_sec = 2};
    return setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes)) == 0 &&
           setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout)) == 0;
}

char *mm_executable(pid_t pid) {
    char path[PROC_PIDPATHINFO_MAXSIZE];
    return proc_pidpath(pid, path, sizeof(path)) > 0 ? strdup(path) : NULL;
}
