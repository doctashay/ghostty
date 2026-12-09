#include <sys/types.h>
#include <unistd.h>
#include <stdlib.h>
#include <errno.h>

/* Leopard malloc aligns to 16 bytes. valloc covers larger page alignments. */
int posix_memalign(void **result, size_t alignment, size_t size) {
    if (alignment < sizeof(void *) || (alignment & (alignment - 1)))
        return EINVAL;
    if (alignment > (size_t)getpagesize())
        return ENOMEM;
    void *ptr = alignment <= 16 ? malloc(size) : valloc(size);
    if (!ptr) return ENOMEM;
    *result = ptr;
    return 0;
}

#include <libkern/OSAtomic.h>
#include <pthread.h>
#include <stdint.h>

void os_unfair_lock_lock(OSSpinLock *lock) { OSSpinLockLock(lock); }
void os_unfair_lock_unlock(OSSpinLock *lock) { OSSpinLockUnlock(lock); }
int pthread_threadid_np(pthread_t thread, uint64_t *id) {
    *id = (uintptr_t)(thread ? thread : pthread_self());
    return 0;
}
