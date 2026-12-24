#ifndef CYGWIN_EPOLL_SHIM_H
#define CYGWIN_EPOLL_SHIM_H

// Minimal epoll replacement on top of poll() for Cygwin, which has no epoll.
// EPOLL_SHIM_TEST builds it on other systems for compat/cygwin/test_epoll_shim.c.
#if defined(__CYGWIN__) || defined(EPOLL_SHIM_TEST)

#include <stdint.h>

/* same values as linux */
#define EPOLLIN    0x001
#define EPOLLPRI   0x002
#define EPOLLOUT   0x004
#define EPOLLERR   0x008
#define EPOLLHUP   0x010
#define EPOLLRDHUP 0x2000
/* EPOLLET and EPOLLONESHOT are not supported and deliberately not defined */

#define EPOLL_CTL_ADD 1
#define EPOLL_CTL_DEL 2
#define EPOLL_CTL_MOD 3

typedef union epoll_data {
    void    *ptr;
    int      fd;
    uint32_t u32;
    uint64_t u64;
} epoll_data_t;

struct epoll_event {
    uint32_t     events;
    epoll_data_t data;
};

int epoll_create(int size);
int epoll_create1(int flags);
int epoll_ctl(int epfd, int op, int fd, struct epoll_event *event);
int epoll_wait(int epfd, struct epoll_event *events, int maxevents, int timeout);

#endif /* __CYGWIN__ || EPOLL_SHIM_TEST */
#endif /* CYGWIN_EPOLL_SHIM_H */
