#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

typedef struct { float x, y, z, w; } D3DXVECTOR4;
typedef struct { unsigned Width, Height, MultiSampleType; } D3DSURFACE_DESC;
typedef struct { D3DSURFACE_DESC desc; int error, refs; } IDirect3DSurface9;
typedef struct { IDirect3DSurface9 bb; int error, queries; } IDirect3DDevice9;
typedef int HRESULT;
#define min(a,b) ((a) < (b) ? (a) : (b))
#define max(a,b) ((a) > (b) ? (a) : (b))
#define FAILED(hr) ((hr) < 0)
#define D3DMULTISAMPLE_NONE 0
#define D3DBACKBUFFER_TYPE_MONO 0

static HRESULT IDirect3DDevice9_GetBackBuffer(IDirect3DDevice9 *device, int chain, int index,
        int type, IDirect3DSurface9 **bb)
{
    assert(!chain && !index && type == D3DBACKBUFFER_TYPE_MONO);
    ++device->queries;
    if (device->error) return device->error;
    *bb = &device->bb;
    ++(*bb)->refs;
    return 0;
}

static HRESULT IDirect3DSurface9_GetDesc(IDirect3DSurface9 *bb, D3DSURFACE_DESC *desc)
{
    assert(bb->refs == 1);
    *desc = bb->desc;
    return bb->error;
}

static void IDirect3DSurface9_Release(IDirect3DSurface9 *bb)
{
    assert(--bb->refs == 0);
}

#include "scene_scale.h"

static void dims(unsigned w, unsigned h, float scale, unsigned x, unsigned y)
{
    unsigned sw, sh;
    assert(compute_scene_scale_dims(w, h, scale, &sw, &sh) == (x != 0));
    if (x) assert(sw == x && sh == y);
}

static unsigned d9mt_even(unsigned n, float scale)
{
    unsigned rounded = 2u * (unsigned)((double)n * scale / 2 + 0.5);
    unsigned min_even = 2u * ((n + 3u) / 4u);
    return max(rounded, min_even);
}

int main(void)
{
    const char *invalid[] = {NULL, "", ".", "0", "0.499", "0.91", "nan", "inf", "0.67x", "0,67", "0.7e", "5e9999"};
    for (unsigned i = 0; i < sizeof(invalid) / sizeof(*invalid); ++i)
        assert(!parse_scene_scale(invalid[i]));
    assert(parse_scene_scale(".5") == .5f && parse_scene_scale("0.90") == .9f);
    assert(parse_scene_scale("0.67") == .67f && parse_scene_scale("+75e-2") == .75f);

    dims(3840, 2160, .5f, 1920, 1080);
    dims(3840, 2160, .67f, 2560, 1440);
    dims(3840, 2160, .75f, 2880, 1620);
    dims(2560, 1440, .67f, 1728, 972);
    dims(2560, 1080, .75f, 1920, 810);
    dims(1920, 1080, .5f, 960, 540);
    dims(3024, 1964, .75f, 2268, 1474);
    dims(3456, 2234, .5f, 1728, 1118);
    dims(1280, 720, .5f, 640, 360);
    dims(1280, 800, .9f, 1152, 720);
    dims(1512, 949, .5f, 756, 476);
    dims(1512, 945, .5f, 768, 480);
    dims(1728, 1117, .5f, 864, 560);
    dims(1800, 1169, .5f, 900, 586);
    dims(1800, 1125, .5f, 912, 570);
    dims(2056, 1329, .5f, 1028, 666);
    dims(2056, 1285, .5f, 1040, 650);
    const float scales[] = {.5f, .51f, .6f, .67f, .75f, .9f};
    for (unsigned i = 0; i < sizeof(scales) / sizeof(*scales); ++i)
        for (unsigned n = 1; n <= 8192; ++n)
            assert(scene_even(n, scales[i]) == d9mt_even(n, scales[i]));
    dims(1279, 720, .75f, 0, 0);
    dims(1280, 719, .75f, 0, 0);
    dims(3840, 2160, NAN, 0, 0);
    dims(3840, 2160, .49f, 0, 0);
    dims(3840, 2160, .91f, 0, 0);

    IDirect3DDevice9 device = {.bb.desc = {3840, 2160, 0}};
    const D3DXVECTOR4 rt = {3840, 2160, .5f / 3840, .5f / 2160};
    const D3DXVECTOR4 screen = {1920, 1080, 1.f / 1920, 1.f / 1080};
    const D3DXVECTOR4 shadow_rt = {1024, 1024, 1.f / 1024, 1.f / 1024};
    const D3DXVECTOR4 bloom_rt = {960, 540, 1.f / 960, 1.f / 540};
    const D3DXVECTOR4 holo_rt = {512, 512, 1.f / 512, 1.f / 512};
    const D3DXVECTOR4 sub_w = {1279, 720, 1.f / 1279, 1.f / 720};
    const D3DXVECTOR4 sub_h = {1280, 719, 1.f / 1280, 1.f / 719};
    const D3DXVECTOR4 nan_rt = {NAN, 2160, 0, 0};
    const char *shadow_name = "shadowDitherCinematicMutiplier";
    const D3DXVECTOR4 shadow = {1, 1.5f, 2, 3};
    D3DXVECTOR4 out;

    const char *non_matching[] = {
        NULL, "", "other", "r", "rOther", "s", "sOther", "scOther", "shOther",
        "shadowDitherCinematicMultiplier"
    };
    for (unsigned i = 0; i < sizeof(non_matching) / sizeof(*non_matching); ++i)
        assert(!adjust_scene_vector(&device, non_matching[i], &rt, .5f, &out));
    assert(!adjust_scene_vector(NULL, "renderTargetSize", &rt, .5f, &out));
    assert(!adjust_scene_vector(&device, "renderTargetSize", NULL, .5f, &out));
    assert(!adjust_scene_vector(&device, "renderTargetSize", &rt, 0, &out));
    assert(!adjust_scene_vector(&device, "renderTargetSize", &rt, NAN, &out));
    assert(!adjust_scene_vector(&device, "renderTargetSize", &shadow_rt, .5f, &out));
    assert(!adjust_scene_vector(&device, "renderTargetSize", &bloom_rt, .5f, &out));
    assert(!adjust_scene_vector(&device, "renderTargetSize", &holo_rt, .5f, &out));
    assert(!adjust_scene_vector(&device, "renderTargetSize", &sub_w, .5f, &out));
    assert(!adjust_scene_vector(&device, "renderTargetSize", &sub_h, .5f, &out));
    assert(!adjust_scene_vector(&device, "renderTargetSize", &nan_rt, .5f, &out));
    assert(!device.queries);

    assert(adjust_scene_vector(&device, "renderTargetSize", &rt, .5f, &out));
    assert(out.x == 1920 && out.y == 1080 && out.z == .5f / 1920 && out.w == .5f / 1080);
    assert(device.queries == 1);

    for (unsigned i = 0; i < 16; ++i)
    {
        assert(adjust_scene_vector(&device, "renderTargetSize", &rt, .5f, &out));
        assert(out.x == 1920 && out.y == 1080 && out.z == .5f / 1920 && out.w == .5f / 1080);
        assert(adjust_scene_vector(&device, "screenSize", &rt, .5f, &out));
        assert(out.x == 1920 && out.y == 1080 && out.z == .5f / 1920 && out.w == .5f / 1080);
        assert(adjust_scene_vector(&device, shadow_name, &shadow, .5f, &out));
        assert(out.x == 0 && out.z == 0 && fabsf(out.y - .85f) < 1e-6f && fabsf(out.w - 1.7f) < 1e-6f);
        assert(!adjust_scene_vector(&device, "renderTargetSize", &shadow_rt, .5f, &out));
        assert(!adjust_scene_vector(&device, "renderTargetSize", &bloom_rt, .5f, &out));
        assert(!adjust_scene_vector(&device, "renderTargetSize", &holo_rt, .5f, &out));
    }
    assert(device.queries == 1);

    assert(!adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    assert(device.queries == 2);
    assert(adjust_scene_vector(&device, "renderTargetSize", &rt, .5f, &out));
    assert(device.queries == 2);

    device.bb.desc = (D3DSURFACE_DESC){1920, 1080, 0};
    assert(adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    assert(out.x == 960 && out.y == 540 && out.z == 1.f / 960 && out.w == 1.f / 540);
    assert(device.queries == 3);
    assert(adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    assert(adjust_scene_vector(&device, shadow_name, &shadow, .5f, &out));
    assert(device.queries == 3);

    device.bb.desc.MultiSampleType = 4;
    invalidate_scene_scale_cache();
    assert(!adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    assert(device.queries == 4);
    assert(!adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    assert(!adjust_scene_vector(&device, shadow_name, &shadow, .5f, &out));
    assert(device.queries == 4);

    device.bb.desc.MultiSampleType = 0;
    invalidate_scene_scale_cache();
    assert(adjust_scene_vector(&device, shadow_name, &shadow, .5f, &out));
    assert(out.x == 0 && out.z == 0 && fabsf(out.y - .85f) < 1e-6f && fabsf(out.w - 1.7f) < 1e-6f);
    assert(device.queries == 5);
    assert(adjust_scene_vector(&device, shadow_name, &shadow, .5f, &out));
    assert(adjust_scene_vector(&device, "renderTargetSize", &screen, .5f, &out));
    assert(device.queries == 5);

    device.bb.desc = (D3DSURFACE_DESC){1024, 768, 0};
    invalidate_scene_scale_cache();
    assert(!adjust_scene_vector(&device, shadow_name, &shadow, .5f, &out));
    assert(device.queries == 6);
    assert(!adjust_scene_vector(&device, shadow_name, &shadow, .5f, &out));
    assert(device.queries == 6);

    device.bb.desc = (D3DSURFACE_DESC){1920, 1080, 0};
    device.bb.error = -1;
    invalidate_scene_scale_cache();
    assert(!adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    assert(device.queries == 7);
    device.error = -1;
    assert(!adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    assert(device.queries == 8);
    device.bb.error = 0;
    device.error = 0;
    assert(adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    assert(device.queries == 9);

    device.error = -1;
    assert(!adjust_scene_vector(&device, "renderTargetSize", &rt, .5f, &out));
    assert(device.queries == 10);
    assert(!adjust_scene_vector(&device, shadow_name, &shadow, .5f, &out));
    assert(device.queries == 11);
    device.error = 0;
    assert(adjust_scene_vector(&device, shadow_name, &shadow, .5f, &out));
    assert(device.queries == 12);
    assert(!adjust_scene_vector(&device, shadow_name, &shadow, 0, &out));
    assert(device.queries == 12);

    IDirect3DDevice9 device2 = {.bb.desc = {2560, 1440, 0}};
    const D3DXVECTOR4 rt2 = {2560, 1440, .5f / 2560, .5f / 1440};
    assert(adjust_scene_vector(&device2, "renderTargetSize", &rt2, .67f, &out));
    assert(out.x == 1728 && out.y == 972 && fabsf(out.z - .5f / 1728) < 1e-6f && fabsf(out.w - .5f / 972) < 1e-6f);
    assert(device2.queries == 1);
    assert(adjust_scene_vector(&device2, "renderTargetSize", &rt2, .67f, &out));
    assert(device2.queries == 1);
    assert(adjust_scene_vector(&device2, "renderTargetSize", &rt2, .75f, &out));
    assert(out.x == 1920 && out.y == 1080);
    assert(device2.queries == 2);
    assert(!device.bb.refs && !device2.bb.refs);
    puts("D3DX9 scene scale passed");
}
