// Standalone test for the poll() based epoll shim, runs on any POSIX system:
//
//   cc -std=c11 -D_GNU_SOURCE -DEPOLL_SHIM_TEST -Wall -W -pthread \
//       compat/cygwin/test_epoll_shim.c compat/cygwin/epoll_shim.c -o test_epoll_shim
//   ./test_epoll_shim

#include "epoll_shim.h"

#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

static int failures;

#define CHECK(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: %s (errno: %s)\n", __LINE__, #cond, strerror(errno)); \
        failures++; \
    } \
} while (0)

static int64_t millis(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t) ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static void sleepMillis(int ms) {
    struct timespec ts = { .tv_sec = ms / 1000, .tv_nsec = (ms % 1000) * 1000000L };
    nanosleep(&ts, NULL);
}

static int ctl(int epfd, int op, int fd, uint32_t events) {
    struct epoll_event ev = { .events = events };
    ev.data.u64 = 0;
    ev.data.fd = fd;
    return epoll_ctl(epfd, op, fd, &ev);
}

static void testPipe(void) {
    int p[2];
    struct epoll_event ev[4];
    char c = 'x';
    int epfd = epoll_create(32);
    CHECK(epfd >= 0);
    CHECK(pipe(p) == 0);

    CHECK(ctl(epfd, EPOLL_CTL_ADD, p[0], EPOLLIN) == 0);
    CHECK(epoll_wait(epfd, ev, 4, 0) == 0);

    int64_t start = millis();
    CHECK(epoll_wait(epfd, ev, 4, 100) == 0);
    int64_t elapsed = millis() - start;
    CHECK(elapsed >= 90 && elapsed < 1000);

    CHECK(write(p[1], &c, 1) == 1);
    CHECK(epoll_wait(epfd, ev, 4, 1000) == 1);
    CHECK(ev[0].data.fd == p[0]);
    CHECK(ev[0].events == EPOLLIN);
    // level triggered: still there
    CHECK(epoll_wait(epfd, ev, 4, 1000) == 1);
    CHECK(read(p[0], &c, 1) == 1);
    CHECK(epoll_wait(epfd, ev, 4, 0) == 0);

    // writer gone: must be reported, as hangup and / or as readable (end of file)
    close(p[1]);
    CHECK(epoll_wait(epfd, ev, 4, 1000) == 1);
    CHECK(ev[0].events & (EPOLLHUP | EPOLLIN));
    CHECK(read(p[0], &c, 1) == 0);

    CHECK(epoll_ctl(epfd, EPOLL_CTL_DEL, p[0], NULL) == 0);
    CHECK(epoll_wait(epfd, ev, 4, 0) == 0);
    close(p[0]);
    close(epfd);
}

static void testSocketpair(void) {
    int s[2];
    struct epoll_event ev[4];
    char c = 'x';
    int epfd = epoll_create1(0);
    CHECK(epfd >= 0);
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, s) == 0);

    // idle socket is writable, not readable
    CHECK(ctl(epfd, EPOLL_CTL_ADD, s[0], EPOLLIN | EPOLLOUT | EPOLLRDHUP | EPOLLERR | EPOLLHUP) == 0);
    CHECK(epoll_wait(epfd, ev, 4, 1000) == 1);
    CHECK(ev[0].events == EPOLLOUT);

    // EPOLLOUT no longer wanted
    CHECK(ctl(epfd, EPOLL_CTL_MOD, s[0], EPOLLIN) == 0);
    CHECK(epoll_wait(epfd, ev, 4, 0) == 0);

    CHECK(write(s[1], &c, 1) == 1);
    CHECK(epoll_wait(epfd, ev, 4, 1000) == 1);
    CHECK(ev[0].events == EPOLLIN);
    CHECK(ctl(epfd, EPOLL_CTL_MOD, s[0], EPOLLIN | EPOLLOUT) == 0);
    CHECK(epoll_wait(epfd, ev, 4, 1000) == 1);
    CHECK(ev[0].events == (EPOLLIN | EPOLLOUT));
    CHECK(read(s[0], &c, 1) == 1);

    // peer closed: readsb relies on being told and then reading 0 bytes
    CHECK(ctl(epfd, EPOLL_CTL_MOD, s[0], EPOLLIN | EPOLLRDHUP) == 0);
    close(s[1]);
    CHECK(epoll_wait(epfd, ev, 4, 1000) == 1);
    CHECK(ev[0].events & (EPOLLIN | EPOLLRDHUP | EPOLLHUP));
    CHECK(read(s[0], &c, 1) == 0);

    CHECK(ctl(epfd, EPOLL_CTL_DEL, s[0], 0) == 0);
    close(s[0]);
    close(epfd);
}

static void testErrors(void) {
    int p[2];
    struct epoll_event ev[1];
    int epfd = epoll_create(1);
    CHECK(pipe(p) == 0);

    CHECK(epoll_create(0) == -1 && errno == EINVAL);
    CHECK(ctl(epfd, EPOLL_CTL_MOD, p[0], EPOLLIN) == -1 && errno == ENOENT);
    CHECK(ctl(epfd, EPOLL_CTL_DEL, p[0], 0) == -1 && errno == ENOENT);
    CHECK(ctl(epfd, EPOLL_CTL_ADD, -1, EPOLLIN) == -1 && errno == EBADF);
    CHECK(ctl(epfd, EPOLL_CTL_ADD, epfd, EPOLLIN) == -1 && errno == EINVAL);
    CHECK(ctl(epfd, 77, p[0], EPOLLIN) == -1 && errno == EINVAL);
    CHECK(epoll_wait(epfd, ev, 0, 0) == -1 && errno == EINVAL);
    CHECK(ctl(p[0], EPOLL_CTL_ADD, p[1], EPOLLOUT) == -1 && errno == EBADF);

    // closing a watched descriptor removes it, and must not cause a busy loop
    CHECK(ctl(epfd, EPOLL_CTL_ADD, p[0], EPOLLIN) == 0);
    close(p[0]);
    int64_t start = millis();
    CHECK(epoll_wait(epfd, ev, 1, 100) == 0);
    CHECK(millis() - start >= 90);
    close(p[1]);

    // closed epoll descriptor
    close(epfd);
    CHECK(epoll_wait(epfd, ev, 1, 0) == -1 && errno == EBADF);
}

// descriptors of closed instances have to be released
static void testReuse(void) {
    int highest = 0;
    for (int i = 0; i < 2000; i++) {
        int epfd = epoll_create1(0);
        if (epfd < 0) {
            CHECK(epfd >= 0);
            return;
        }
        if (epfd > highest) {
            highest = epfd;
        }
        close(epfd);
    }
    CHECK(highest < 100);
}

// more ready descriptors than maxevents: all of them get their turn
static void testFairness(void) {
    int p[8][2];
    int seen[8] = { 0 };
    char c = 'x';
    int epfd = epoll_create1(0);
    for (int i = 0; i < 8; i++) {
        CHECK(pipe(p[i]) == 0);
        CHECK(write(p[i][1], &c, 1) == 1);
        struct epoll_event ev = { .events = EPOLLIN };
        ev.data.ptr = &seen[i];
        CHECK(epoll_ctl(epfd, EPOLL_CTL_ADD, p[i][0], &ev) == 0);
    }
    for (int k = 0; k < 4; k++) {
        struct epoll_event ev[2];
        CHECK(epoll_wait(epfd, ev, 2, 1000) == 2);
        for (int i = 0; i < 2; i++) {
            (*(int *) ev[i].data.ptr)++;
        }
    }
    for (int i = 0; i < 8; i++) {
        CHECK(seen[i] == 1);
        close(p[i][0]);
        close(p[i][1]);
    }
    close(epfd);
}

struct shared {
    int epfd;
    int fd;
};

static void *addLater(void *arg) {
    struct shared *s = arg;
    sleepMillis(100);
    CHECK(ctl(s->epfd, EPOLL_CTL_ADD, s->fd, EPOLLIN) == 0);
    return NULL;
}

// a descriptor added while another thread waits has to wake that thread
static void testWake(void) {
    int p[2];
    char c = 'x';
    struct epoll_event ev[1];
    CHECK(pipe(p) == 0);
    CHECK(write(p[1], &c, 1) == 1);
    struct shared s = { .epfd = epoll_create1(0), .fd = p[0] };
    pthread_t t;
    CHECK(pthread_create(&t, NULL, addLater, &s) == 0);
    int64_t start = millis();
    CHECK(epoll_wait(s.epfd, ev, 1, 5000) == 1);
    CHECK(ev[0].data.fd == p[0]);
    CHECK(millis() - start < 2000);
    pthread_join(t, NULL);
    close(p[0]);
    close(p[1]);
    close(s.epfd);
}

static void *churn(void *arg) {
    struct shared *s = arg;
    for (int i = 0; i < 5000; i++) {
        int p[2];
        if (pipe(p) != 0) {
            CHECK(0);
            break;
        }
        CHECK(ctl(s->epfd, EPOLL_CTL_ADD, p[0], EPOLLIN) == 0);
        CHECK(ctl(s->epfd, EPOLL_CTL_MOD, p[0], EPOLLIN | EPOLLPRI) == 0);
        CHECK(ctl(s->epfd, EPOLL_CTL_DEL, p[0], 0) == 0);
        close(p[0]);
        close(p[1]);
    }
    char c = 'x';
    CHECK(write(s->fd, &c, 1) == 1);
    return NULL;
}

// one thread keeps changing the set while the other one waits
static void testChurn(void) {
    int p[2];
    CHECK(pipe(p) == 0);
    struct shared s = { .epfd = epoll_create1(0), .fd = p[1] };
    CHECK(ctl(s.epfd, EPOLL_CTL_ADD, p[0], EPOLLIN) == 0);
    pthread_t t;
    CHECK(pthread_create(&t, NULL, churn, &s) == 0);
    struct epoll_event ev[4];
    int n = epoll_wait(s.epfd, ev, 4, 60000);
    CHECK(n == 1);
    CHECK(ev[0].data.fd == p[0]);
    pthread_join(t, NULL);
    close(p[0]);
    close(p[1]);
    close(s.epfd);
}

int main(void) {
    signal(SIGPIPE, SIG_IGN);
    testPipe();
    testSocketpair();
    testErrors();
    testReuse();
    testFairness();
    testWake();
    testChurn();
    if (failures) {
        fprintf(stderr, "epoll shim: %d checks failed\n", failures);
        return 1;
    }
    printf("epoll shim: all tests passed\n");
    return 0;
}
