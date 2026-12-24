#ifndef CYGWIN_COMPAT_H
#define CYGWIN_COMPAT_H

#ifdef __CYGWIN__

#include <alloca.h>
#include <termios.h>

#include "epoll_shim.h"

/* Baud rates Cygwin has no constant for: B0 makes get_baud() reject them */
#ifndef B3500000
#define B3500000 B0
#endif

#ifndef B4000000
#define B4000000 B0
#endif

#endif /* __CYGWIN__ */
#endif /* CYGWIN_COMPAT_H */
