// GMSfxr extension: the GML functions (declarations generated from spec.gmidl in code_gen/native). The synth is in
// src/core/sfxr_core.cpp.
#include "GMSfxr_native.h"

#include "sfxr_core.h"

#include <cstring>

#define GMSFXR_VERSION "1.0.0"

using gm::wire::GMBuffer;

std::string __sfxr_native_version() { return "GMSfxr " GMSFXR_VERSION; }
bool __sfxr_native_ready() { return true; }

double __sfxr_native_render(GMBuffer params, GMBuffer out, double out_size)
{
    unsigned char* p = static_cast<unsigned char*>(params.data());
    unsigned char* o = static_cast<unsigned char*>(out.data());
    if (p == nullptr || o == nullptr || params.length() < 30 * sizeof(double) || out_size < 0 || out_size > (double)out.length()) return -1;
    double v[28];
    std::memcpy(v, p, sizeof(v));
    sfxr::Params ps;
    std::memcpy(&ps, v, sizeof(ps));
    sfxr::Result r = sfxr::render(ps, v[26], v[27], o, (std::size_t)out_size);
    if (r.error) return -1;
    double back[2] = {r.clipped, (double)r.truncated};
    std::memcpy(p + 28 * sizeof(double), back, sizeof(back));
    return r.samples;
}
