/* msync-waits-test.c: when a semaphore release may leave out its wake call, and when a wait reads
   the clock (msync_waits.h, from patches/ntdll-msync-waits.patch), tested without Wine on the
   system's own wait calls (__ulock_* on macOS, futexes on Linux). take() and release() follow
   msync_wait_objs, msync_wait_single and msync_release_semaphore_obj. scripts/test-wine-waits.sh
   builds and runs it, and builds it again with each STUB_*, which must fail.
   A lost wake is a wait that never ends: with no progress for WATCHDOG_S seconds the test fails.
   Prints one line per failed check and exits 1 if any failed. */
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef WATCHDOG_S
#define WATCHDOG_S 60
#endif

/* what the block needs of msync.c, ntdll and the system */
#define UL_COMPARE_AND_WAIT_SHARED  0x3
#define ULF_WAKE_ALL                0x00000100
#define ULF_NO_ERRNO                0x01000000
#ifdef __APPLE__
extern int __ulock_wake( uint32_t operation, void *addr, uint64_t wake_value );
extern int __ulock_wait2( uint32_t operation, void *addr, uint64_t value, uint64_t timeout_ns, uint64_t value2 );
static int ulock_wait( uint32_t operation, void *addr, uint64_t value, uint64_t timeout_ns )
{
    return __ulock_wait2( operation, addr, value, timeout_ns, 0 );
}
#else
#include <limits.h>
#include <linux/futex.h>
#include <sys/syscall.h>
static int ulock_wait( uint32_t operation, void *addr, uint64_t value, uint64_t timeout_ns )
{
    struct timespec ts = { timeout_ns / 1000000000, timeout_ns % 1000000000 };
    (void)operation;
    return syscall( SYS_futex, addr, FUTEX_WAIT, (int)value, timeout_ns ? &ts : NULL, NULL, 0 ) < 0 ? -errno : 0;
}
static int __ulock_wake( uint32_t operation, void *addr, uint64_t wake_value )
{
    (void)operation; (void)wake_value;
    return syscall( SYS_futex, addr, FUTEX_WAKE, INT_MAX, NULL, NULL, 0 );
}
#endif

typedef int BOOL;
typedef long long LONGLONG;
typedef unsigned long long ULONGLONG;
typedef union { LONGLONG QuadPart; } LARGE_INTEGER;
#define FALSE 0
#define TRUE 1
#define TIMEOUT_INFINITE 0x7fffffffffffffffLL

struct semaphore
{
    int count;
    int max;
    unsigned short msync_type;
    unsigned short refcount;
    int multiple_waiters;
};

static ULONGLONG now_100ns( void )
{
    struct timespec ts;
    clock_gettime( CLOCK_MONOTONIC, &ts );
    return ts.tv_sec * 10000000ULL + ts.tv_nsec / 100;
}

static int clock_reads;
static void NtQuerySystemTime( LARGE_INTEGER *now )
{
    clock_reads++;
    now->QuadPart = now_100ns();
}

#include "msync_waits.h"

static int failures, checks;
#define CHECK( cond, what ) do { checks++; if (!(cond)) { failures++; printf( "FAIL line %d: %s\n", __LINE__, what ); } } while (0)

static int wakes, server_messages;
static void server_signal( void );

static BOOL needs_wake( unsigned int obj, const struct semaphore *s )
{
#if defined(STUB_ALWAYS_WAKE)
    (void)semaphore_may_have_sleepers( obj, s );
    return TRUE;
#elif defined(STUB_IGNORE_REFCOUNT)
    struct semaphore own = *s;
    own.refcount = 2;
    return semaphore_may_have_sleepers( obj, &own );
#else
    return semaphore_may_have_sleepers( obj, s );
#endif
}

static void release( unsigned int obj, struct semaphore *s )
{
    BOOL wake;
#ifdef STUB_READ_SLEEPERS_FIRST
    wake = needs_wake( obj, s );
    sched_yield();
#endif
    __sync_fetch_and_add( &s->count, 1 );
#ifndef STUB_READ_SLEEPERS_FIRST
    wake = needs_wake( obj, s );
#endif
    if (wake)
    {
        __atomic_add_fetch( &wakes, 1, __ATOMIC_RELAXED );
        __ulock_wake( UL_COMPARE_AND_WAIT_SHARED | ULF_WAKE_ALL, s, 0 );
    }
#ifdef STUB_DROP_SERVER_MESSAGE
    else return;
#endif
    if (__atomic_load_n( &s->multiple_waiters, __ATOMIC_SEQ_CST )) server_signal();
}

static BOOL try_take( struct semaphore *s )
{
    int current = __atomic_load_n( &s->count, __ATOMIC_SEQ_CST );
    while (current)
        if (__atomic_compare_exchange_n( &s->count, &current, current - 1, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST ))
            return TRUE;
    return FALSE;
}

/* FALSE: timed out */
static BOOL take( unsigned int obj, struct semaphore *s, const LARGE_INTEGER *timeout )
{
    LONGLONG relative;
    ULONGLONG end, ns = 0;
    int ret;

    if (!parse_timeout( timeout, &end, &relative )) timeout = NULL;
#ifdef STUB_CLOCK_FIRST
    start_timeout( &end, &relative );
#endif
    for (;;)
    {
        if (try_take( s )) return TRUE;
        if (timeout && !timeout->QuadPart) return FALSE;
        start_timeout( &end, &relative );
        do
        {
            if (__atomic_load_n( &s->count, __ATOMIC_ACQUIRE )) break;
            if (timeout)
            {
                ULONGLONG now = now_100ns();
                if (now >= end) return FALSE;
                ns = (end - now) * 100;
            }
#ifdef STUB_SKIP_SLEEPER_COUNT
            (void)semaphore_sleep; (void)obj;
            ret = ulock_wait( UL_COMPARE_AND_WAIT_SHARED | ULF_NO_ERRNO, s, 0, ns );
#else
            ret = semaphore_sleep( obj, s, ns );
#endif
            if (ret == -ETIMEDOUT) return FALSE;
        } while (ret == -EINTR || ret == -EFAULT);
    }
}

/* ---- the watchdog ---- */
static const char *phase = "start";
static unsigned int progress;
static pid_t child;

static void step( void ) { __atomic_add_fetch( &progress, 1, __ATOMIC_RELAXED ); }

static void *watchdog( void *arg )
{
    unsigned int last = 0, idle = 0;
    (void)arg;
    for (;;)
    {
        unsigned int cur = __atomic_load_n( &progress, __ATOMIC_RELAXED );
        idle = cur == last ? idle + 1 : 0;
        last = cur;
        if (idle > WATCHDOG_S * 10)
        {
            printf( "FAIL lost wake: %s\n", __atomic_load_n( &phase, __ATOMIC_RELAXED ) );
            fflush( stdout );
            if (child > 0) kill( child, SIGKILL );
            _exit( 1 );
        }
        usleep( 100000 );
    }
    return NULL;
}

static void begin( const char *name ) { __atomic_store_n( &phase, name, __ATOMIC_RELAXED ); step(); }

/* A pause of 0 to a few microseconds, so that releases meet waits at every point of both. */
static void jitter( unsigned int *seed )
{
    volatile int i;
    for (i = rand_r( seed ) % 2000; i > 0; i--) ;
}

/* ---- a wait and a release in turn, in one process and in two ---- */
#define ROUNDS 100000

struct pair { struct semaphore ping, pong; };
enum { PING = 7, PONG = 8 };

static void echo( struct pair *p, BOOL joins )
{
    unsigned int i, seed = 1;
    for (i = 0; i < ROUNDS; i++)
    {
        /* joins: looks the handle up before each wait, which raises the count first, and closes it */
        if (joins) __atomic_add_fetch( &p->ping.refcount, 1, __ATOMIC_SEQ_CST );
        take( PING, &p->ping, NULL );
        if (joins) __atomic_sub_fetch( &p->ping.refcount, 1, __ATOMIC_SEQ_CST );
        jitter( &seed );
        release( PONG, &p->pong );
    }
}

static void *echo_thread( void *arg ) { echo( arg, FALSE ); return NULL; }

static void call( struct pair *p )
{
    unsigned int i, seed = 2;
    for (i = 0; i < ROUNDS; i++)
    {
        jitter( &seed );
        release( PING, &p->ping );
        take( PONG, &p->pong, NULL );
        step();
    }
}

static void test_one_process( void )
{
    static struct pair p = { { .refcount = 2 }, { .refcount = 2 } };
    pthread_t t;

    begin( "one process, in turn" );
    pthread_create( &t, NULL, echo_thread, &p );
    call( &p );
    pthread_join( t, NULL );
    CHECK( !p.ping.count && !p.pong.count, "one process: every release was taken once" );
}

/* The child's sleepers aren't in this process's counters; only refcount tells of them. */
static void test_two_processes( pthread_t *dog )
{
    struct pair *p = mmap( NULL, sizeof(*p), PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANON, -1, 0 );
    int status = -1;

    p->ping.refcount = 2;
    p->pong.refcount = 3;
    if (!(child = fork())) { echo( p, TRUE ); _exit( 0 ); }
    begin( "two processes" );
    pthread_create( dog, NULL, watchdog, NULL );
    call( p );
    waitpid( child, &status, 0 );
    child = 0;
    CHECK( !status && !p->ping.count && !p->pong.count, "two processes: every release was taken once" );
    munmap( p, sizeof(*p) );
}

/* ---- many threads on one semaphore ---- */
#define THREADS 3
#define TOKENS 100000

static struct semaphore busy = { .refcount = 2 };

static void *producer( void *arg )
{
    unsigned int i, seed = (uintptr_t)arg;
    for (i = 0; i < TOKENS; i++)
    {
        if (!(i % 64)) jitter( &seed );
        release( PING, &busy );
    }
    return NULL;
}

static void *consumer( void *arg )
{
    unsigned int i;
    (void)arg;
    for (i = 0; i < TOKENS; i++) { take( PING, &busy, NULL ); step(); }
    return NULL;
}

static void test_contention( void )
{
    pthread_t t[2 * THREADS];
    uintptr_t i;

    begin( "contention" );
    for (i = 0; i < THREADS; i++)
    {
        pthread_create( &t[i], NULL, consumer, NULL );
        pthread_create( &t[THREADS + i], NULL, producer, (void *)(i + 1) );
    }
    for (i = 0; i < 2 * THREADS; i++) pthread_join( t[i], NULL );
    CHECK( !busy.count, "contention: every release was taken once" );
}

/* ---- a wait on two semaphores: it sleeps on its own word, and the server wakes it ---- */
static struct semaphore multi[2] = { { .refcount = 2 }, { .refcount = 2 } };
static struct semaphore multi_ack = { .refcount = 2 };
static pthread_mutex_t server_lock = PTHREAD_MUTEX_INITIALIZER;
static BOOL registered;
static int thread_word;

static void server_signal( void )
{
    __atomic_add_fetch( &server_messages, 1, __ATOMIC_RELAXED );
    pthread_mutex_lock( &server_lock );
    if (registered)
    {
        registered = FALSE;
        __atomic_store_n( &thread_word, 0, __ATOMIC_SEQ_CST );
        __ulock_wake( UL_COMPARE_AND_WAIT_SHARED | ULF_WAKE_ALL, &thread_word, 0 );
    }
    pthread_mutex_unlock( &server_lock );
}

static void *multi_waiter( void *arg )
{
    int i, j;
    (void)arg;
    for (i = 0; i < ROUNDS / 4; i++)
    {
        while (!try_take( &multi[0] ) && !try_take( &multi[1] ))
        {
            __atomic_store_n( &thread_word, 1, __ATOMIC_SEQ_CST );
            for (j = 0; j < 2; j++) __atomic_add_fetch( &multi[j].multiple_waiters, 1, __ATOMIC_SEQ_CST );
            pthread_mutex_lock( &server_lock );
            registered = TRUE;
            pthread_mutex_unlock( &server_lock );
            if (!__atomic_load_n( &multi[0].count, __ATOMIC_SEQ_CST ) && !__atomic_load_n( &multi[1].count, __ATOMIC_SEQ_CST ))
                ulock_wait( UL_COMPARE_AND_WAIT_SHARED | ULF_NO_ERRNO, &thread_word, 1, 0 );
            pthread_mutex_lock( &server_lock );
            registered = FALSE;
            pthread_mutex_unlock( &server_lock );
            for (j = 0; j < 2; j++) __atomic_sub_fetch( &multi[j].multiple_waiters, 1, __ATOMIC_SEQ_CST );
        }
        release( PONG, &multi_ack );
    }
    return NULL;
}

static void test_multiple( void )
{
    unsigned int i, seed = 3;
    pthread_t t;

    begin( "wait on two semaphores" );
    pthread_create( &t, NULL, multi_waiter, NULL );
    for (i = 0; i < ROUNDS / 4; i++)
    {
        jitter( &seed );
        release( PING + i % 2, &multi[i % 2] );
        take( PONG, &multi_ack, NULL );
        step();
    }
    pthread_join( t, NULL );
    CHECK( server_messages > 0, "two semaphores: the wait slept and the server was told" );
}

/* ---- the calls the patch saves ---- */
static void test_wakes_saved( void )
{
    struct semaphore s = { .refcount = 2 };
    int i;

    begin( "no sleeper" );
    wakes = 0;
    for (i = 0; i < 1000; i++) { release( PING, &s ); take( PING, &s, NULL ); }
    CHECK( wakes == 0, "a release with no thread asleep makes no wake call" );
    s.refcount = 3;
    wakes = 0;
    for (i = 0; i < 1000; i++) { release( PING, &s ); take( PING, &s, NULL ); }
    CHECK( wakes == 1000, "a release of a semaphore another process has always makes one" );
}

static struct semaphore timed = { .refcount = 2 };
static int nudging;

/* Wakes the wait without a release, as a release another thread takes does. */
static void *nudge( void *arg )
{
    (void)arg;
    while (__atomic_load_n( &nudging, __ATOMIC_RELAXED ))
    {
        __ulock_wake( UL_COMPARE_AND_WAIT_SHARED | ULF_WAKE_ALL, &timed, 0 );
        usleep( 2000 );
    }
    return NULL;
}

static BOOL timed_take( LONGLONG timeout, BOOL signaled )
{
    LARGE_INTEGER t = { timeout };
    clock_reads = 0;
    timed.count = signaled;
    return take( PING, &timed, &t );
}

static void test_clock( void )
{
    ULONGLONG start;
    pthread_t t;

    begin( "timeouts" );
    CHECK( !timed_take( 0, FALSE ) && !clock_reads, "a zero timeout that finds nothing: times out, no clock read" );
    CHECK( timed_take( 0, TRUE ) && !clock_reads, "a zero timeout that takes: no clock read" );
    CHECK( timed_take( TIMEOUT_INFINITE, TRUE ) && !clock_reads, "an infinite timeout: no clock read" );
    CHECK( timed_take( -200000, TRUE ) && !clock_reads, "a relative timeout that takes at once: no clock read" );
    CHECK( !timed_take( now_100ns() + 50000, FALSE ) && !clock_reads, "an absolute timeout: no clock read" );

    start = now_100ns();
    CHECK( !timed_take( -200000, FALSE ) && clock_reads == 1, "a relative timeout that sleeps: one clock read" );
    CHECK( now_100ns() - start >= 200000, "and it lasts the whole timeout" );

    nudging = 1;
    pthread_create( &t, NULL, nudge, NULL );
    start = now_100ns();
    CHECK( !timed_take( -500000, FALSE ) && clock_reads == 1, "woken for nothing, it keeps its deadline" );
    CHECK( now_100ns() - start >= 500000, "and still lasts the whole timeout" );
    __atomic_store_n( &nudging, 0, __ATOMIC_RELAXED );
    pthread_join( t, NULL );
}

int main( void )
{
    pthread_t dog;

    test_two_processes( &dog );  /* first: it forks */
    test_wakes_saved();
    test_clock();
    test_multiple();
    test_one_process();
    test_contention();
    if (!failures) printf( "msync waits: %d checks passed\n", checks );
    return failures != 0;
}
