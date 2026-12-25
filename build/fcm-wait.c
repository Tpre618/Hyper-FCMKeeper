// Wait for a settings replacement or WebUI reload, without reading the settings database.
#include <errno.h>
#include <limits.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define USER_DIR "/data/system/users/0"
#define SETTINGS USER_DIR "/settings_system.xml"

static long long now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_BOOTTIME, &ts);
    return ts.tv_sec * 1000LL + ts.tv_nsec / 1000000;
}

// Carry the last observed revision across shell work, including the gap between watches.
static int revision(char *out, size_t size) {
    struct stat st;
    if (stat(SETTINGS, &st) != 0) return -1;
    snprintf(out, size, "%llu:%lld:%ld", (unsigned long long)st.st_ino,
             (long long)st.st_mtim.tv_sec, st.st_mtim.tv_nsec);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 4 || chdir(argv[1]) != 0) return 1;
    char *end;
    long seconds = strtol(argv[2], &end, 10);
    if (*end || seconds < 1 || seconds > 3600) return 1;
    int fd = inotify_init1(IN_CLOEXEC | IN_NONBLOCK);
    unsigned mask = IN_MOVED_TO | IN_CLOSE_WRITE | IN_CREATE | IN_DELETE | IN_DELETE_SELF | IN_MOVE_SELF;
    if (fd < 0 || inotify_add_watch(fd, USER_DIR, mask) < 0 ||
        inotify_add_watch(fd, ".", mask) < 0) return 1;

    long long deadline = now_ms() + seconds * 1000LL;
    struct pollfd pfd = {fd, POLLIN, 0};
    for (;;) {
        char stamp[96];
        if (revision(stamp, sizeof(stamp))) return 1;
        long long left = deadline - now_ms();
        if (left <= 0 || strcmp(stamp, argv[3]) || !access("reload", F_OK)) {
            puts(stamp);
            return 0;
        }
        int n = poll(&pfd, 1, (int)left);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 || (pfd.revents & (POLLERR | POLLHUP | POLLNVAL))) return 1;
        if (n > 0) {
            char buf[4096];
            if (read(fd, buf, sizeof(buf)) < 0 && errno != EAGAIN) return 1;
        }
    }
}
