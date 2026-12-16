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
    dims(1279, 720, .75f, 0, 0);
    dims(1280, 719, .75f, 0, 0);
    dims(3840, 2160, NAN, 0, 0);
    dims(3840, 2160, .49f, 0, 0);
    dims(3840, 2160, .91f, 0, 0);

    IDirect3DDevice9 device = {.bb.desc = {3840, 2160, 0}};
    const D3DXVECTOR4 rt = {3840, 2160, .5f / 3840, .5f / 2160};
    const D3DXVECTOR4 screen = {1920, 1080, 1.f / 1920, 1.f / 1080};
    D3DXVECTOR4 out;
    assert(!adjust_scene_vector(&device, "other", &rt, .5f, &out) && !device.queries);
    assert(adjust_scene_vector(&device, "renderTargetSize", &rt, .5f, &out));
    assert(out.x == 1920 && out.y == 1080 && out.z == .5f / 1920 && out.w == .5f / 1080);
    assert(!adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    device.bb.desc = (D3DSURFACE_DESC){1920, 1080, 0};
    assert(adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    assert(out.x == 960 && out.y == 540 && out.z == 1.f / 960 && out.w == 1.f / 540);
    device.bb.desc.MultiSampleType = 1;
    assert(!adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    device.bb.desc.MultiSampleType = 0;
    device.bb.error = -1;
    assert(!adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    device.error = -1;
    assert(!adjust_scene_vector(&device, "screenSize", &screen, .5f, &out));
    assert(device.queries == 6 && !device.bb.refs);
    const char *name = "shadowDitherCinematicMutiplier";
    const D3DXVECTOR4 shadow = {1, 1.5f, 2, 3};
    device = (IDirect3DDevice9){.bb.desc = {3840, 2160, 0}};
    assert(!adjust_scene_vector(&device, "shadowDitherCinematicMultiplier", &shadow, .5f, &out));
    assert(!device.queries);
    assert(adjust_scene_vector(&device, name, &shadow, .5f, &out));
    assert(out.x == 0 && out.z == 0 && fabsf(out.y - .85f) < 1e-6f && fabsf(out.w - 1.7f) < 1e-6f);
    assert(!adjust_scene_vector(&device, name, &shadow, 0, &out));
    device.bb.desc.MultiSampleType = 4;
    assert(!adjust_scene_vector(&device, name, &shadow, .5f, &out));
    device.bb.desc = (D3DSURFACE_DESC){1024, 768, 0};
    assert(!adjust_scene_vector(&device, name, &shadow, .5f, &out));
    assert(!device.bb.refs);
    puts("D3DX9 scene scale passed");
}
