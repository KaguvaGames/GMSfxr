#pragma once
#include <cstddef>

namespace sfxr {

// jsfxr's parameters, in its order (wave_type first), then the volume, rate and size.
struct Params {
    double wave_type, env_attack, env_sustain, env_punch, env_decay, base_freq, freq_limit, freq_ramp, freq_dramp,
        vib_strength, vib_speed, arp_mod, arp_speed, duty, duty_ramp, repeat_speed, pha_offset, pha_ramp, lpf_freq,
        lpf_ramp, lpf_resonance, hpf_freq, hpf_ramp, sound_vol, sample_rate, sample_size;
};

struct Result {
    double samples;
    double clipped;
    int truncated;
    int error;  // 1: the output buffer was too small
};

// Writes unsigned 8-bit or signed 16-bit little-endian mono samples into out, at most maxOut of them.
Result render(const Params& ps, double seed, double maxOut, unsigned char* out, std::size_t outBytes);

double dsin(double x);
double dexp(double x);

} // namespace sfxr
