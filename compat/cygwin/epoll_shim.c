#if defined(__CYGWIN__) || defined(EPOLL_SHIM_TEST)

#include "epoll_shim.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

// epoll on top of poll().
//
// The descriptor returned by epoll_create() is the read end of a pipe, so the
// caller can close() it like a real epoll descriptor. The pipe is also used to
// wake a thread that sits in epoll_wait() when another thread changes the set
// of watched descriptors: poll() works on a snapshot and would not notice.
//
// close() can't be intercepted, so the state of a closed epoll descriptor is
// released by the next epoll_create().
//
// Differences to linux:
// - level triggered only
// - EPOLL_CTL_ADD of a descriptor that is already watched replaces the entry
//   instead of failing with EEXIST. Linux drops a descriptor from the set when
//   it is closed, here the old entry can still be present when its number is
//   used again.
// - with several threads in epoll_wait() on the same epoll descriptor, only one
//   of them is certain to notice a change of the set before its timeout.

struct watch {
    int fd;
    uint32_t events;
    epoll_data_t data;
    uint64_t id; // unique per EPOLL_CTL_ADD
};

struct instance {
    struct instance *next;
    int epfd; // read end of the pipe, owned by the caller
    int wakeFd; // write end of the pipe
    int waiters; // threads in epoll_wait()
    int dead; // epfd was closed, free this once waiters is zero
    int rotate; // where to start reporting, so that no descriptor is starved
    struct watch *watches;
    int count;
    int alloc;
};

// protects everything in this file, never held while in poll()
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static struct instance *instances;
static uint64_t nextId = 1;

static int fdIsOpen(int fd) {
    return fcntl(fd, F_GETFD) != -1;
}

static struct instance *findInstance(int epfd) {
    for (struct instance *in = instances; in; in = in->next) {
        if (in->epfd == epfd && !in->dead) {
            return in;
        }
    }
    return NULL;
}

static int findWatch(struct instance *in, int fd) {
    for (int i = 0; i < in->count; i++) {
        if (in->watches[i].fd == fd) {
            return i;
        }
    }
    return -1;
}

static void removeWatch(struct instance *in, int index) {
    in->count--;
    memmove(&in->watches[index], &in->watches[index + 1], (in->count - index) * sizeof(struct watch));
}

static void freeInstance(struct instance *in) {
    close(in->wakeFd);
    free(in->watches);
    free(in);
}

// release instances whose epoll descriptor was closed, newFd was just handed
// out by the system so an instance using that number must be a closed one
static void releaseClosed(int newFd) {
    struct instance **link = &instances;
    while (*link) {
        struct instance *in = *link;
        if (!in->dead && (in->epfd == newFd || !fdIsOpen(in->epfd))) {
            in->dead = 1;
        }
        if (in->dead && in->waiters == 0) {
            *link = in->next;
            freeInstance(in);
        } else {
            link = &in->next;
        }
    }
}

static void wakeWaiter(struct instance *in) {
    if (in->waiters > 0) {
        char c = 0;
        // a full pipe is fine, the waiter will wake up in that case as well
        ssize_t res = write(in->wakeFd, &c, 1);
        (void) res;
    }
}

int epoll_create1(int flags) {
    (void) flags;

    int fds[2];
    if (pipe(fds) != 0) {
        return -1;
    }
    for (int i = 0; i < 2; i++) {
        if (fcntl(fds[i], F_SETFL, fcntl(fds[i], F_GETFL, 0) | O_NONBLOCK) == -1
                || fcntl(fds[i], F_SETFD, FD_CLOEXEC) == -1) {
            goto fail;
        }
    }

    struct instance *in = calloc(1, sizeof(struct instance));
    if (!in) {
        errno = ENOMEM;
        goto fail;
    }
    in->epfd = fds[0];
    in->wakeFd = fds[1];

    pthread_mutex_lock(&lock);
    releaseClosed(in->epfd);
    in->next = instances;
    instances = in;
    pthread_mutex_unlock(&lock);

    return in->epfd;

fail:;
    int saved = errno;
    close(fds[0]);
    close(fds[1]);
    errno = saved;
    return -1;
}

int epoll_create(int size) {
    if (size <= 0) {
        errno = EINVAL;
        return -1;
    }
    return epoll_create1(0);
}

static int ctlAdd(struct instance *in, int fd, const struct epoll_event *event) {
    int index = findWatch(in, fd);
    if (index < 0) {
        if (in->count == in->alloc) {
            int alloc = in->alloc ? in->alloc * 2 : 16;
            struct watch *grown = realloc(in->watches, alloc * sizeof(struct watch));
            if (!grown) {
                return ENOMEM;
            }
            in->watches = grown;
            in->alloc = alloc;
        }
        index = in->count++;
    }
    struct watch *w = &in->watches[index];
    w->fd = fd;
    w->events = event->events;
    w->data = event->data;
    w->id = nextId++;
    return 0;
}

int epoll_ctl(int epfd, int op, int fd, struct epoll_event *event) {
    int err = 0;

    pthread_mutex_lock(&lock);

    struct instance *in = findInstance(epfd);
    int index = in ? findWatch(in, fd) : -1;

    if (!in || !fdIsOpen(epfd)) {
        err = EBADF;
    } else if (fd == epfd || (op != EPOLL_CTL_DEL && !event)) {
        err = EINVAL;
    } else if (op == EPOLL_CTL_DEL) {
        // also accept descriptors that are closed already
        if (index >= 0) {
            removeWatch(in, index);
        } else {
            err = fdIsOpen(fd) ? ENOENT : EBADF;
        }
    } else if (!fdIsOpen(fd)) {
        err = EBADF;
    } else if (op == EPOLL_CTL_ADD) {
        err = ctlAdd(in, fd, event);
    } else if (op == EPOLL_CTL_MOD) {
        if (index >= 0) {
            in->watches[index].events = event->events;
            in->watches[index].data = event->data;
        } else {
            err = ENOENT;
        }
    } else {
        err = EINVAL;
    }

    if (!err) {
        wakeWaiter(in);
    }

    pthread_mutex_unlock(&lock);

    if (err) {
        errno = err;
        return -1;
    }
    return 0;
}

static short toPoll(uint32_t events) {
    short res = 0;
    if (events & EPOLLIN) { res |= POLLIN; }
    if (events & EPOLLPRI) { res |= POLLPRI; }
    if (events & EPOLLOUT) { res |= POLLOUT; }
#ifdef POLLRDHUP
    if (events & EPOLLRDHUP) { res |= POLLRDHUP; }
#endif
    return res;
}

// Without POLLRDHUP (Cygwin, macOS) a peer that closed its side is reported as
// EPOLLIN and the following read returns 0.
static uint32_t fromPoll(short revents) {
    uint32_t res = 0;
    if (revents & POLLIN) { res |= EPOLLIN; }
    if (revents & POLLPRI) { res |= EPOLLPRI; }
    if (revents & POLLOUT) { res |= EPOLLOUT; }
    if (revents & POLLERR) { res |= EPOLLERR; }
    if (revents & POLLHUP) { res |= EPOLLHUP; }
#ifdef POLLRDHUP
    if (revents & POLLRDHUP) { res |= EPOLLRDHUP; }
#endif
    return res;
}

static int64_t monoMillis(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t) ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

int epoll_wait(int epfd, struct epoll_event *events, int maxevents, int timeout) {
    if (maxevents <= 0 || !events) {
        errno = EINVAL;
        return -1;
    }

    int64_t deadline = timeout > 0 ? monoMillis() + timeout : 0;
    int remaining = timeout;

    struct pollfd *pfds = NULL; // pfds[0] is the wake pipe, pfds[i + 1] belongs to ids[i]
    uint64_t *ids = NULL;
    int alloc = 0;

    int found = 0;
    int err = 0;

    pthread_mutex_lock(&lock);

    struct instance *in = findInstance(epfd);
    if (!in || !fdIsOpen(epfd)) {
        pthread_mutex_unlock(&lock);
        errno = EBADF;
        return -1;
    }
    in->waiters++;

    while (1) {
        int count = in->count;
        if (!pfds || count > alloc) {
            free(pfds);
            free(ids);
            alloc = count + 16;
            pfds = malloc((alloc + 1) * sizeof(struct pollfd));
            ids = malloc(alloc * sizeof(uint64_t));
            if (!pfds || !ids) {
                err = ENOMEM;
                break;
            }
        }
        pfds[0] = (struct pollfd) { .fd = epfd, .events = POLLIN };
        for (int i = 0; i < count; i++) {
            pfds[i + 1] = (struct pollfd) { .fd = in->watches[i].fd, .events = toPoll(in->watches[i].events) };
            ids[i] = in->watches[i].id;
        }
        int start = count > 0 ? in->rotate % count : 0;

        pthread_mutex_unlock(&lock);
        int res = poll(pfds, count + 1, remaining);
        int pollErrno = errno;
        pthread_mutex_lock(&lock);

        if (res < 0) {
            if (pollErrno == EBADF && !in->dead && fdIsOpen(epfd)) {
                // Cygwin fails the whole poll() when another thread closes one of the
                // descriptors while it runs (linux reports POLLNVAL for that one).
                // Drop what is closed and wait again with the current set.
                for (int i = in->count - 1; i >= 0; i--) {
                    if (!fdIsOpen(in->watches[i].fd)) {
                        removeWatch(in, i);
                    }
                }
                goto again;
            }
            err = pollErrno;
            break;
        }
        if (in->dead || (pfds[0].revents & POLLNVAL)) {
            // epoll descriptor closed while waiting
            err = EBADF;
            break;
        }
        if (pfds[0].revents) {
            char buf[64];
            while (read(epfd, buf, sizeof(buf)) == (ssize_t) sizeof(buf)) {
                // drain
            }
        }

        for (int k = 0; k < count && found < maxevents; k++) {
            int i = (start + k) % count;
            short revents = pfds[i + 1].revents;
            if (!revents) {
                continue;
            }
            int index = findWatch(in, pfds[i + 1].fd);
            if (index < 0 || in->watches[index].id != ids[i]) {
                continue; // removed or replaced while in poll()
            }
            if (revents & POLLNVAL) {
                // closed without EPOLL_CTL_DEL, linux drops these silently
                removeWatch(in, index);
                continue;
            }
            struct watch *w = &in->watches[index];
            // use the current event mask, it can have changed while in poll()
            uint32_t ready = fromPoll(revents) & (w->events | EPOLLERR | EPOLLHUP);
            if (ready) {
                events[found].events = ready;
                events[found].data = w->data;
                found++;
                in->rotate = i + 1;
            }
        }

again:
        if (found > 0 || timeout == 0) {
            break;
        }
        if (timeout > 0) {
            int64_t left = deadline - monoMillis();
            if (left <= 0) {
                break;
            }
            remaining = (int) left;
        }
    }

    in->waiters--;
    pthread_mutex_unlock(&lock);

    free(pfds);
    free(ids);

    if (err) {
        errno = err;
        return -1;
    }
    return found;
}

#else

// ISO C wants at least one declaration per file
typedef int epoll_shim_unused;

#endif /* __CYGWIN__ || EPOLL_SHIM_TEST */
