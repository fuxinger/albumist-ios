// A263, only on the branch claude/project-thread-xvpuvb: hands Swift's concurrent jobs on in a random order, as a busy iPhone does once in a
// thousand times, so mistakes in the order show today. Only the global executor: the main actor keeps its order. CHAOS=<seed>.
// The hook is a variable of Swift's own runtime (Concurrency.h), the one Point-Free's tests use for the opposite, a fixed order.
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#define SC __attribute__((swiftcall))
typedef SC void (*next_t)(void *);
typedef SC void (*hook_t)(void *, next_t);
typedef struct { uint64_t when; void *job; next_t next; } Waiting;
static Waiting list[1 << 16];
static int count;
static uint64_t state, all;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t bell = PTHREAD_COND_INITIALIZER;
static uint64_t chance(void) { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state; }
static uint64_t now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000000ull + t.tv_nsec / 1000; }
static SC void hook(void *job, next_t next) {
    pthread_mutex_lock(&lock);
    if (count == 1 << 16) { pthread_mutex_unlock(&lock); next(job); return; }
    uint64_t kind = chance() % 100, delay = kind < 45 ? 0 : kind < 80 ? chance() % 300 : kind < 97 ? chance() % 3000 : chance() % 20000;
    list[count++] = (Waiting){ now() + delay, job, next };
    all++;
    pthread_cond_signal(&bell);
    pthread_mutex_unlock(&lock);
}
static void *hands_on(void *unused) {
    (void)unused;
    pthread_mutex_lock(&lock);
    for (;;) {
        while (!count) pthread_cond_wait(&bell, &lock);
        int first = 0;
        for (int i = 1; i < count; i++) if (list[i].when < list[first].when) first = i;
        uint64_t t = now();
        if (list[first].when > t) {
            uint64_t rest = list[first].when - t;
            struct timespec s = { rest / 1000000, (rest % 1000000) * 1000 };
#ifdef __APPLE__
            pthread_cond_timedwait_relative_np(&bell, &lock, &s);
#else
            struct timespec e; clock_gettime(CLOCK_REALTIME, &e); e.tv_nsec += s.tv_nsec; e.tv_sec += s.tv_sec + e.tv_nsec / 1000000000; e.tv_nsec %= 1000000000;
            pthread_cond_timedwait(&bell, &lock, &e);
#endif
            continue;
        }
        Waiting w = list[first];
        memmove(list + first, list + first + 1, sizeof(Waiting) * (size_t)(--count - first));
        if (all % 20000 == 0) fprintf(stderr, "A263_CHAOS jobs %llu\n", (unsigned long long)all);
        pthread_mutex_unlock(&lock);
        w.next(w.job);
        pthread_mutex_lock(&lock);
    }
    return 0;
}
__attribute__((constructor)) static void begin(void) {
    const char *seed = getenv("CHAOS");
    hook_t *place = seed ? (hook_t *)dlsym(RTLD_DEFAULT, "swift_task_enqueueGlobal_hook") : 0;
    fprintf(stderr, "A263_CHAOS seed %s hook %s\n", seed ? seed : "none", place ? "found" : "missing");
    if (!place) return;
    state = strtoull(seed, 0, 10) * 0x9E3779B97F4A7C15ull + 88172645463325252ull;
    pthread_t thread;
    if (!pthread_create(&thread, 0, hands_on, 0)) *place = hook;
}
