// GMSfxr's synth in C++: the same operations in the same order as __sfxr_job_run in GMSfxr_main.gml (and jsfxr's
// getRawBuffer), so it writes the same bytes. Built with -ffp-contract=off (no fused multiply-add) and plain IEEE doubles.
#include "sfxr_core.h"

#include <cmath>
#include <cstring>

namespace sfxr {

static const double PI = 3.141592653589793;

double dsin(double x)
{
    const double two = PI * 2, half = PI / 2;
    const double k = std::floor(x / two + 0.5);
    double r = x - k * two;
    if (r > half) r = PI - r;
    else if (r < -half) r = -PI - r;
    const double r2 = r * r;
    double s = -1 / 121645100408832000.0;
    s = 1 / 355687428096000.0 + r2 * s;
    s = -1 / 1307674368000.0 + r2 * s;
    s = 1 / 6227020800.0 + r2 * s;
    s = -1 / 39916800.0 + r2 * s;
    s = 1 / 362880.0 + r2 * s;
    s = -1 / 5040.0 + r2 * s;
    s = 1 / 120.0 + r2 * s;
    s = -1 / 6.0 + r2 * s;
    return r + r * r2 * s;
}

double dexp(double x)
{
    int k = 0;
    while (x > 0.5 || x < -0.5) {
        x = x / 2;
        k++;
    }
    double term = 1, sum = 1;
    for (int n = 1; n <= 20; n++) {
        term = term * x / n;
        sum = sum + term;
    }
    while (k > 0) {
        sum = sum * sum;
        k--;
    }
    return sum;
}

static double seedOf(double seed)
{
    seed = std::floor(std::fabs(seed));
    return std::fmod(seed, 4294967296.0);
}

static inline double nextRand(double& s)
{
    s = std::fmod(s * 1664525.0 + 1013904223.0, 4294967296.0);
    return s / 4294967296.0;
}

static double clampWave(double w)
{
    double f = std::floor(w);
    if (f < 0) return 0;
    if (f > 3) return 3;
    return f;
}

struct Repeat {
    double period, periodMax, pmult, pmslide, duty, dslide, arpmul, arptime;
    bool cut;
};

static void initRepeat(const Params& ps, Repeat& r)
{
    r.period = 100 / (ps.base_freq * ps.base_freq + 0.001);
    r.periodMax = 100 / (ps.freq_limit * ps.freq_limit + 0.001);
    r.cut = ps.freq_limit > 0;
    r.pmult = 1 - ps.freq_ramp * ps.freq_ramp * ps.freq_ramp * 0.01;
    r.pmslide = -(ps.freq_dramp * ps.freq_dramp * ps.freq_dramp) * 0.000001;
    r.duty = 0.5 - ps.duty * 0.5;
    r.dslide = -ps.duty_ramp * 0.00005;
    if (ps.arp_mod >= 0) r.arpmul = 1 - ps.arp_mod * ps.arp_mod * 0.9;
    else r.arpmul = 1 + ps.arp_mod * ps.arp_mod * 10;
    const double q = 1 - ps.arp_speed;
    r.arptime = std::floor(q * q * 20000 + 32);
    if (ps.arp_speed == 1) r.arptime = 0;
}

Result render(const Params& ps, double seed, double maxOut, unsigned char* out, std::size_t outBytes)
{
    Result res{};
    double rs = seedOf(seed);
    Repeat rp;
    initRepeat(ps, rp);
    const int wave = (int)clampWave(ps.wave_type);
    double fltw = ps.lpf_freq * ps.lpf_freq * ps.lpf_freq * 0.1;
    const bool lpon = ps.lpf_freq != 1;
    const double fltw_d = 1 + ps.lpf_ramp * 0.0001;
    double fltdmp = 5 / (1 + ps.lpf_resonance * ps.lpf_resonance * 20) * (0.01 + fltw);
    if (fltdmp > 0.8) fltdmp = 0.8;
    double flthp = ps.hpf_freq * ps.hpf_freq * 0.1;
    const double flthp_d = 1 + ps.hpf_ramp * 0.0003;
    const double vibspeed = ps.vib_speed * ps.vib_speed * 0.01;
    const double vibamp = ps.vib_strength * 0.5;
    const double len[3] = {std::floor(ps.env_attack * ps.env_attack * 100000), std::floor(ps.env_sustain * ps.env_sustain * 100000),
                           std::floor(ps.env_decay * ps.env_decay * 100000)};
    const double punch = ps.env_punch;
    double foff = ps.pha_offset * ps.pha_offset * 1020;
    if (ps.pha_offset < 0) foff = -foff;
    double fslide = ps.pha_ramp * ps.pha_ramp * 1;
    if (ps.pha_ramp < 0) fslide = -fslide;
    const double rq = 1 - ps.repeat_speed;
    double reptime = std::floor(rq * rq * 20000 + 32);
    if (ps.repeat_speed == 0) reptime = 0;
    const double gain = dexp(ps.sound_vol) - 1;
    const bool bits16 = ps.sample_size == 16;
    const double rate = ps.sample_rate;

    double noise[32];
    for (int i = 0; i < 32; i++) noise[i] = nextRand(rs) * 2 - 1;
    static thread_local double fb[1024];
    std::memset(fb, 0, sizeof(fb));

    double fltp = 0, fltdp = 0, fltphp = 0, vphase = 0, elapsed = 0, since = 0, ssum = 0;
    long long phase = 0;
    int stage = 0, ipp = 0;
    double summands = std::floor(44100 / rate);
    if (summands < 1) summands = 1;
    double nsum = 0, t = 0;
    bool nanp = false;
    double count = 0;
    double clipped = 0;
    const std::size_t bps = bits16 ? 2 : 1;

    for (;;) {
        if (reptime != 0) {
            since++;
            if (since >= reptime) {
                since = 0;
                initRepeat(ps, rp);
            }
        }
        if (rp.arptime != 0 && t >= rp.arptime) {
            rp.arptime = 0;
            rp.period *= rp.arpmul;
        }
        rp.pmult += rp.pmslide;
        rp.period *= rp.pmult;
        if (rp.period > rp.periodMax) {
            rp.period = rp.periodMax;
            if (rp.cut) break;
        }
        double rfperiod = rp.period;
        if (vibamp > 0) {
            vphase += vibspeed;
            rfperiod = rp.period * (1 + dsin(vphase) * vibamp);
        }
        double fip = std::floor(rfperiod);
        if (fip < 8) fip = 8;
        // iperiod is a whole number; above 2^62 it can't be a long long, but such periods never end a wave cycle anyway
        const long long iperiod = fip > 4.0e18 ? 4000000000000000000LL : (long long)fip;
        rp.duty += rp.dslide;
        if (rp.duty < 0) rp.duty = 0;
        if (rp.duty > 0.5) rp.duty = 0.5;
        double ln = len[stage];
        elapsed++;
        if (elapsed > ln) {
            elapsed = 0;
            stage++;
            if (stage > 2) break;
            ln = len[stage];
        }
        double env;
        if (ln == 0) {
            nanp = true;
            env = 0;
        } else {
            const double envf = elapsed / ln;
            if (stage == 0) env = envf;
            else if (stage == 1) env = 1 + (1 - envf) * 2 * punch;
            else env = 1 - envf;
        }
        foff += fslide;
        double fph = std::fabs(std::floor(foff));
        if (fph > 1023) fph = 1023;
        const int iphase = (int)fph;
        if (flthp_d != 0) {
            flthp *= flthp_d;
            if (flthp < 0.00001) flthp = 0.00001;
            if (flthp > 0.1) flthp = 0.1;
        }
        double sample = 0;
        for (int si = 0; si < 8; si++) {
            double sub;
            phase++;
            if (phase >= iperiod) {
                phase = phase % iperiod;
                if (wave == 3)
                    for (int k = 0; k < 32; k++) noise[k] = nextRand(rs) * 2 - 1;
            }
            const double fp = (double)phase / (double)iperiod;
            if (wave == 0) {
                sub = (fp < rp.duty) ? 0.5 : -0.5;
            } else if (wave == 1) {
                if (fp < rp.duty) sub = -1 + 2 * fp / rp.duty;
                else sub = 1 - 2 * (fp - rp.duty) / (1 - rp.duty);
            } else if (wave == 2) {
                sub = dsin(fp * 2 * PI);
            } else {
                sub = noise[(int)std::floor((double)phase * 32 / (double)iperiod)];
            }
            const double pp = fltp;
            fltw *= fltw_d;
            if (fltw < 0) fltw = 0;
            if (fltw > 0.1) fltw = 0.1;
            if (lpon) {
                fltdp += (sub - fltp) * fltw;
                fltdp -= fltdp * fltdmp;
            } else {
                fltp = sub;
                fltdp = 0;
            }
            fltp += fltdp;
            fltphp += fltp - pp;
            fltphp -= fltphp * flthp;
            sub = fltphp;
            fb[ipp & 1023] = sub;
            sub += fb[(ipp - iphase + 1024) & 1023];
            ipp = (ipp + 1) & 1023;
            sample += sub * env;
        }
        ssum += sample;
        nsum++;
        if (nsum >= summands) {
            nsum = 0;
            sample = ssum / summands;
            ssum = 0;
            sample = sample / 8;
            sample *= gain;
            const std::size_t at = (std::size_t)count * bps;
            if (at + bps > outBytes) {
                res.error = 1;
                break;
            }
            if (!bits16) {
                double v = 0;
                if (!nanp) {
                    v = std::floor((sample + 1) * 128);
                    if (v > 255) {
                        v = 255;
                        clipped++;
                    } else if (v < 0) {
                        v = 0;
                        clipped++;
                    }
                }
                out[at] = (unsigned char)(int)v;
            } else {
                double v = 0;
                if (!nanp) {
                    v = std::floor(sample * 32768);
                    if (v >= 32768) {
                        v = 32767;
                        clipped++;
                    } else if (v < -32768) {
                        v = -32768;
                        clipped++;
                    }
                }
                const int iv = (int)v;
                out[at] = (unsigned char)(iv & 255);
                out[at + 1] = (unsigned char)((iv >> 8) & 255);
            }
            nanp = false;
            count++;
            if (count >= maxOut) {
                res.truncated = 1;
                break;
            }
        }
        t++;
    }
    res.samples = count;
    res.clipped = clipped;
    return res;
}

} // namespace sfxr
