/* raw-mouse-test.c: the raw mouse-look decisions and statistics of the app's Mac driver
   (raw_mouse.h, from patches/winemac-swtor-mouse.patch), tested without AppKit.
   scripts/test-wine-waits.sh builds and runs it, and builds it again with each STUB_*, which must
   fail. Prints one line per failed check and exits 1 if any failed. */
#define _GNU_SOURCE
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/* what the blocks need of the driver (macdrv_cocoa.h) */
typedef uint64_t UINT64;
typedef struct { double x, y; } CGPoint;
static bool retina_on;
static CGPoint cgpoint_win_from_mac(CGPoint point)
{
    if (retina_on)
    {
        point.x *= 2;
        point.y *= 2;
    }
    return point;
}

#include "raw_mouse.h"

static int failures, checks;
#define CHECK(cond, what) do { checks++; if (!(cond)) { failures++; printf("FAIL line %d: %s\n", __LINE__, what); } } while (0)

/* ---- SetCursorPos against a main thread that is busy for BUSY_MS ---- */
#define BUSY_MS 200

static pthread_mutex_t main_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t main_cond = PTHREAD_COND_INITIALIZER;
static bool main_queued, main_done;

static UINT64 now_ns(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000000000ull + ts.tv_nsec;
}

static void *main_thread(void *arg)
{
    (void)arg;
    usleep(BUSY_MS * 1000);
    pthread_mutex_lock(&main_lock);
    while (!main_queued) pthread_cond_wait(&main_cond, &main_lock);
    main_done = true;
    pthread_cond_broadcast(&main_cond);
    pthread_mutex_unlock(&main_lock);
    return NULL;
}

static bool without_wait(bool relative_mode, bool ignore_stale)
{
#ifdef STUB_ALWAYS_WAIT
    (void)relative_mode; (void)ignore_stale;
    return false;
#else
    return raw_mouse_recentre_without_wait(relative_mode, ignore_stale);
#endif
}

/* One call, as macdrv_set_cursor_position makes it and macdrv_SetCursorPos times it. */
static double wait_ms(bool relative_mode, bool ignore_stale)
{
    struct raw_mouse_recentres stats = { 0 };
    pthread_t t;
    UINT64 start;

    main_queued = main_done = false;
    pthread_create(&t, NULL, main_thread, NULL);
    start = now_ns();
    pthread_mutex_lock(&main_lock);
    main_queued = true;
    pthread_cond_broadcast(&main_cond);
    if (!without_wait(relative_mode, ignore_stale))
        while (!main_done) pthread_cond_wait(&main_cond, &main_lock);
    pthread_mutex_unlock(&main_lock);
    raw_mouse_note_wait(&stats, now_ns() - start);
    pthread_join(t, NULL);
    CHECK(main_done, "the main thread got the position");
    return stats.max_wait_ns / 1e6;
}

static void test_waits(void)
{
    struct raw_mouse_recentres stats = { 0 }, taken;

    CHECK(raw_mouse_recentre_without_wait(true, false), "relative mode: no wait");
    CHECK(!raw_mouse_recentre_without_wait(true, true), "relative mode, IgnoreStaleCursorWarps: waits for the answer");
    CHECK(!raw_mouse_recentre_without_wait(false, false), "a real warp waits");
    CHECK(!raw_mouse_recentre_without_wait(false, true), "a real warp waits, IgnoreStaleCursorWarps");

    CHECK(wait_ms(true, false) < BUSY_MS / 2, "a re-centre doesn't wait for a busy main thread");
    CHECK(wait_ms(false, false) >= BUSY_MS / 2, "the statistics show the wait of a real warp");

    raw_mouse_note_wait(&stats, 10);
    raw_mouse_note_wait(&stats, 40);
    raw_mouse_note_wait(&stats, 10);
    taken = raw_mouse_take_recentres(&stats);
    CHECK(taken.count == 3 && taken.wait_ns == 60 && taken.max_wait_ns == 40, "count, sum and longest wait");
    CHECK(!stats.count && !stats.wait_ns && !stats.max_wait_ns, "a second starts at 0");
}

/* ---- how often a client that adds up distances from the centre counts the motion ---- */
static double overcount(int deliveries, int recentre_every)
{
    struct raw_mouse_recentres stats = { 0 };
    int i;

    for (i = 0; i < deliveries; i++)
    {
#ifndef STUB_NEVER_CENTRED
        if (!(i % recentre_every)) raw_mouse_note_centre(&stats);
#else
        (void)recentre_every;
#endif
        raw_mouse_note_delivery(&stats, 3, -4);
    }
    return stats.from_centre / stats.motion;
}

static void test_overcount(void)
{
    struct raw_mouse_recentres stats = { 0 }, taken;

    CHECK(overcount(1000, 1) == 1, "re-centred after every delivery: counted once");
    CHECK(overcount(1000, 2) == 1.5, "two deliveries a frame: 1.5 times");
    CHECK(overcount(1000, 4) == 2.5, "n deliveries a frame: (n + 1) / 2 times");

    raw_mouse_note_delivery(&stats, 10, 0);
    taken = raw_mouse_take_recentres(&stats);
    CHECK(taken.motion == 10 && taken.from_centre == 10, "one delivery");
    raw_mouse_note_delivery(&stats, 10, 0);
    taken = raw_mouse_take_recentres(&stats);
    CHECK(taken.motion == 10 && taken.from_centre == 20, "the distance from the centre carries over to the next second");
    raw_mouse_note_delivery(&stats, -20, 0);
    taken = raw_mouse_take_recentres(&stats);
    CHECK(taken.motion == 20 && taken.from_centre == 0, "back at the centre");
}

/* ---- the cursor's position, off the main thread and on it ---- */

/* The main thread's way: Cocoa's location (y up from the bottom of the primary display). */
static CGPoint from_cocoa(CGPoint cocoa, double primary_height, double top_offset)
{
    cocoa.y = primary_height - cocoa.y;
    cocoa.y -= top_offset;
    return cgpoint_win_from_mac(cocoa);
}

static CGPoint from_quartz(CGPoint quartz, double top_offset)
{
#ifdef STUB_NO_TOP_OFFSET
    top_offset = 0;
#endif
    return raw_mouse_win_from_quartz(quartz, top_offset);
}

static void test_position(void)
{
    /* a 1512x982 primary display (33 points of it above the game's Space when notched), a second
       one to its right and one above it */
    static const struct
    {
        const char *what;
        bool retina;
        double top_offset;
        CGPoint quartz, win;
    } cases[] =
    {
        { "primary display",                  false, 0,  { 100, 200 },     { 100, 200 } },
        { "primary display, Retina",          true,  0,  { 100.5, 200 },   { 201, 400 } },
        { "notched display",                  false, 33, { 100, 200 },     { 100, 167 } },
        { "notched display, Retina",          true,  33, { 100, 200.5 },   { 200, 335 } },
        { "notched display, top of the game", true,  33, { 0, 33 },        { 0, 0 } },
        { "display to the right",             false, 0,  { 1612, 1100 },   { 1612, 1100 } },
        { "display to the right of a notched one, Retina", true, 33, { 1612, 1100 }, { 3224, 2134 } },
        { "display above and to the left",    true,  33, { -300, -400 },   { -600, -866 } },
    };
    unsigned int i;

    for (i = 0; i < sizeof(cases) / sizeof(cases[0]); i++)
    {
        CGPoint cocoa = { cases[i].quartz.x, 982 - cases[i].quartz.y }, on, off;

        retina_on = cases[i].retina;
        on = from_cocoa(cocoa, 982, cases[i].top_offset);
        off = from_quartz(cases[i].quartz, cases[i].top_offset);
        CHECK(off.x == cases[i].win.x && off.y == cases[i].win.y, cases[i].what);
        CHECK(on.x == off.x && on.y == off.y, "the same as on the main thread");
    }
}

int main(void)
{
    test_waits();
    test_overcount();
    test_position();
    if (!failures) printf("raw mouse: %d checks passed\n", checks);
    return failures != 0;
}
