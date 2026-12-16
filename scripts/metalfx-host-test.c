#include <stdio.h>
#include <stdlib.h>
#include "metalfx_host.h"

#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "line %d: %s\n", __LINE__, #expr); exit(1); } } while (0)

static void geometry(uint32_t w, uint32_t h, uint32_t pw, uint32_t ph,
                     uint32_t x, uint32_t y, uint32_t fw, uint32_t fh, double scale)
{
    struct fx_geometry g = { .left = -1920, .top = -124, .client_x = -3321, .client_y = -61,
        .snapshot = { .client_w = w, .client_h = h, .host_w = pw, .host_h = ph, .backing_scale = scale } };
    struct D9mtMetalFXHostSnapshot *s = &g.snapshot;
    CHECK(fx_fit(s));
    CHECK(s->fit_x == x && s->fit_y == y && s->fit_w == fw && s->fit_h == fh);
    for (int i = 0; i < 5; i++)
    {
        double cx = g.client_x + (double)(i == 4 ? w/2 : i & 1 ? w-1 : 0);
        double cy = g.client_y + (double)(i == 4 ? h/2 : i & 2 ? h-1 : 0);
        double px = cx, py = cy;
        fx_inverse(&g, &px, &py, 0.5);
        CHECK(fx_pointer(&g, &px, &py, true));
        CHECK(px == cx && py == cy);
    }
    double px = g.left + (x + fw - 1) / scale, py = g.top + (y + fh - 1) / scale;
    CHECK(fx_pointer(&g, &px, &py, true));
    CHECK(px == (double)g.client_x + w - 1 && py == (double)g.client_y + h - 1);
    px = g.client_x;
    py = g.client_y;
    fx_inverse(&g, &px, &py, 0);
    CHECK(px == g.left + x/scale && py == g.top + y/scale);
    if (x || y)
    {
        CHECK(fx_pointer(&g, &px, &py, true));
        px = g.left;
        py = g.top;
        CHECK(!fx_pointer(&g, &px, &py, true));
        CHECK(fx_pointer(&g, &px, &py, false));
        CHECK(px == g.client_x && py == g.client_y);
        px = g.left + (x + fw)/scale;
        py = g.top + (y + fh)/scale;
        CHECK(!fx_pointer(&g, &px, &py, true));
        CHECK(fx_pointer(&g, &px, &py, false));
        CHECK(px == (double)g.client_x + w - 1 && py == (double)g.client_y + h - 1);
    }
}

static void lifecycle(void)
{
    struct fx_state state = {0}, other = {0};
    struct fx_facts f = { .borderless=true, .primary=true, .visible=true, .foreground=true, .full_monitor=true };
    struct D9mtMetalFXHostSnapshot s = { .client_w=3840, .client_h=2160, .host_w=3840, .host_h=2160 };
    CHECK(!fx_step(&state, f, &s));
    f.full_monitor = false;
    s.client_w = 1920;
    s.client_h = 1080;
    CHECK(!fx_step(&other, f, &s));
    CHECK(fx_step(&state, f, &s));
    f.visible = false;
    CHECK(!fx_step(&state, f, &s));
    f.visible = true;
    f.foreground = false;
    CHECK(!fx_step(&state, f, &s));
    CHECK(!state.hold_space);
    f.space = true;
    CHECK(!fx_step(&state, f, &s) && state.hold_space);
    f.visible = false;
    CHECK(!fx_step(&state, f, &s) && !state.hold_space);
    f.visible = f.foreground = true;
    CHECK(fx_step(&state, f, &s) && !state.hold_space);
    s.client_w = 3840;
    s.client_h = 2160;
    f.full_monitor = true;
    CHECK(!fx_step(&state, f, &s));
    f.full_monitor = false;
    s.client_w = 1920;
    s.client_h = 1080;
    f.borderless = false;
    CHECK(!fx_step(&state, f, &s));
    f.borderless = f.cold_intent = true;
    CHECK(!fx_step(&state, f, &s));
    state = (struct fx_state){0};
    f.primary = false;
    CHECK(!fx_step(&state, f, &s));
    f.primary = true;
    CHECK(fx_step(&state, f, &s));
    f.user_resize = true;
    CHECK(!fx_step(&state, f, &s));
    f.user_resize = false;
    CHECK(!fx_step(&state, f, &s));
    s.client_w = 639;
    CHECK(!fx_step(&(struct fx_state){0}, f, &s));
    s.client_w = 3841;
    CHECK(!fx_step(&(struct fx_state){0}, f, &s));
}

int main(void)
{
    geometry(2560,1440,3840,2160,0,0,3840,2160,2);
    geometry(1920,1280,3840,2160,300,0,3240,2160,2);
    geometry(1920,1080,3456,2234,0,145,3456,1944,2);
    geometry(1920,1080,3456,2160,0,108,3456,1944,1);
    geometry(1280,720,1923,1081,1,0,1921,1081,2);
    geometry(100000,50000,200000,120000,0,10000,200000,100000,1);
    CHECK(!fx_fit(&(struct D9mtMetalFXHostSnapshot){0}));
    lifecycle();
    puts("MetalFX fit, pointer and host lifecycle passed");
}
