// GMSfxr: retro sound effects made while the game runs, all in GML. Every function starts with sfxr_.
//
// The synth is a line-by-line port of jsfxr (https://github.com/chr15m/jsfxr, public domain), which is a port of sfxr
// by Tomas Pettersson (MIT licence): see LICENSE-THIRD-PARTY.txt. With the same seed GMSfxr gives the same bytes on
// every platform, and the same bytes as jsfxr running with GMSfxr's random, sin, pow and exp (docs/jsfxr_compare.md).
//
// The parameters ("params") are a struct with jsfxr's own names (wave_type, p_env_attack ... p_hpf_ramp, sound_vol,
// sample_rate, sample_size), so jsfxr's JSON and base58 texts load as they are.

#macro SFXR_VERSION "1.0.0"
#macro SFXR_SQUARE 0
#macro SFXR_SAWTOOTH 1
#macro SFXR_SINE 2
#macro SFXR_NOISE 3
/// The noise seed of a render when none is given: the same params always make the same sound.
#macro SFXR_DEFAULT_SEED 1

// ---- internal state -------------------------------------------------------------------------------------------------

/// Smallest epsilon GameMaker keeps: math_set_epsilon(0) is ignored, so this is the
/// smallest positive number (2^-1074), under which only equal numbers compare equal.
function __sfxr_no_eps() {
    static e = __sfxr_pow2(-1074);
    return e;
}

function __sfxr_state() {
    static st = undefined;
    if (is_undefined(st)) {
        st = {
            cache: {},          // key -> sound
            cache_keys: [],
            sounds: {},         // string(sound) -> { wave, play_buf, key }
            jobs: [],
            next_job: 1,
            ticker: undefined,
            trash: [],          // buffers to delete a little later: GameMaker still reads them just after a stop
            frame: 0,
            jitter: { s: 2463534242 },
            last_gain: 1,
            last_pitch: 1,
            max_seconds: 10,
            native_mode: -1,    // -1 not asked yet, 0 GML, 1 native
            force_gml: false,
            native_error: "",
        };
    }
    return st;
}

function __sfxr_web() {
    return os_browser != browser_not_a_browser;
}

// ---- random numbers, sin, exp, pow that give the same bits everywhere -------------------------------------------------

function __sfxr_seed_of(seed) {
    if (is_undefined(seed)) return irandom(2147483646) + 1;
    seed = floor(abs(real(seed)));
    return seed mod 4294967296;
}

/// A number from 0 to just below 1 (a 32-bit LCG, whole numbers below 2^53 only).
function __sfxr_rand(r) {
    r.s = (r.s * 1664525 + 1013904223) mod 4294967296;
    return r.s / 4294967296;
}

function __sfxr_frnd(r, range) {
    return __sfxr_rand(r) * range;
}

function __sfxr_rnd(r, maxv) {
    return floor(__sfxr_rand(r) * (maxv + 1));
}

function __sfxr_rndr(r, from, to) {
    return __sfxr_rand(r) * (to - from) + from;
}

/// sin(x) from + - * / only (Taylor series on [-pi/2, pi/2]).
function __sfxr_sin(xv) {
    var two = pi * 2, half = pi / 2;
    var k = floor(xv / two + 0.5);
    var r = xv - k * two;
    if (r > half) r = pi - r;
    else if (r < -half) r = -pi - r;
    var r2 = r * r;
    var s = -1 / 121645100408832000;
    s = 1 / 355687428096000 + r2 * s;
    s = -1 / 1307674368000 + r2 * s;
    s = 1 / 6227020800 + r2 * s;
    s = -1 / 39916800 + r2 * s;
    s = 1 / 362880 + r2 * s;
    s = -1 / 5040 + r2 * s;
    s = 1 / 120 + r2 * s;
    s = -1 / 6 + r2 * s;
    return r + r * r2 * s;
}

function __sfxr_exp(xv) {
    var k = 0, term = 1, sum = 1, n;
    while (xv > 0.5 || xv < -0.5) {
        xv = xv / 2;
        k++;
    }
    for (n = 1; n <= 20; n++) {
        term = term * xv / n;
        sum = sum + term;
    }
    while (k > 0) {
        sum = sum * sum;
        k--;
    }
    return sum;
}

/// x to a whole power n, by multiplying (as jsfxr's Math.pow is replaced in the reference).
function __sfxr_pow(xv, n) {
    var r = 1;
    repeat (abs(n)) r = r * xv;
    return (n < 0) ? 1 / r : r;
}

// ---- params ---------------------------------------------------------------------------------------------------------

/// @func sfxr_params_create()
/// @desc New params with jsfxr's defaults: a square wave, 0.3 s sustain, 0.4 s decay, volume 0.5, 44100 Hz, 8 bits.
/// @returns {struct} params
function sfxr_params_create() {
    return {
        oldParams: true, wave_type: 0,
        p_env_attack: 0, p_env_sustain: 0.3, p_env_punch: 0, p_env_decay: 0.4,
        p_base_freq: 0.3, p_freq_limit: 0, p_freq_ramp: 0, p_freq_dramp: 0,
        p_vib_strength: 0, p_vib_speed: 0, p_arp_mod: 0, p_arp_speed: 0,
        p_duty: 0, p_duty_ramp: 0, p_repeat_speed: 0, p_pha_offset: 0, p_pha_ramp: 0,
        p_lpf_freq: 1, p_lpf_ramp: 0, p_lpf_resonance: 0, p_hpf_freq: 0, p_hpf_ramp: 0,
        sound_vol: 0.5, sample_rate: 44100, sample_size: 8,
    };
}

/// @func sfxr_param_names()
/// @desc The names of the synth's parameters in jsfxr's order (wave_type first), as in its base58 text. Then come
/// sound_vol, sample_rate and sample_size, which aren't in the base58 text.
/// @returns {array} names
function sfxr_param_names() {
    return ["wave_type", "p_env_attack", "p_env_sustain", "p_env_punch", "p_env_decay", "p_base_freq", "p_freq_limit",
            "p_freq_ramp", "p_freq_dramp", "p_vib_strength", "p_vib_speed", "p_arp_mod", "p_arp_speed", "p_duty",
            "p_duty_ramp", "p_repeat_speed", "p_pha_offset", "p_pha_ramp", "p_lpf_freq", "p_lpf_ramp", "p_lpf_resonance",
            "p_hpf_freq", "p_hpf_ramp", "sound_vol", "sample_rate", "sample_size"];
}

/// @func sfxr_param_signed(name)
/// @desc True for the parameters that go from -1 to 1 (slides and sweeps); the others go from 0 to 1.
/// @returns {bool}
function sfxr_param_signed(name) {
    switch (name) {
        case "p_freq_ramp": case "p_freq_dramp": case "p_arp_mod": case "p_duty_ramp":
        case "p_pha_offset": case "p_pha_ramp": case "p_lpf_ramp": case "p_hpf_ramp":
            return true;
    }
    return false;
}

/// @func sfxr_params_copy(params)
/// @desc A clean copy: every parameter a number, missing ones at jsfxr's defaults, nothing else.
/// @returns {struct} params
function sfxr_params_copy(p) {
    var q = sfxr_params_create(), names = sfxr_param_names(), i, n, v;
    if (!is_struct(p)) return q;
    for (i = 0; i < array_length(names); i++) {
        n = names[i];
        v = p[$ n];
        if (is_undefined(v)) continue;
        if (is_bool(v)) v = v ? 1 : 0;
        if (is_string(v)) v = __sfxr_parse_num(v);
        if (!is_numeric(v) || is_nan(v) || is_infinity(v)) continue;
        q[$ n] = real(v);
    }
    return q;
}

/// @func sfxr_param_set(params, name, value)
/// @desc Sets one parameter, kept in its range: wave_type 0-3, signed ones -1 to 1, the others 0 to 1, sound_vol 0-1,
/// sample_rate 44100, 22050, 11025 or 5512, sample_size 8 or 16. Returns the value it set.
/// @returns {real}
function sfxr_param_set(p, name, value) {
    value = real(value);
    switch (name) {
        case "wave_type": value = clamp(round(value), 0, 3); break;
        case "sample_size": value = (value >= 12) ? 16 : 8; break;
        case "sample_rate": value = (value >= 33075) ? 44100 : ((value >= 16537) ? 22050 : ((value >= 8268) ? 11025 : 5512)); break;
        default: value = sfxr_param_signed(name) ? clamp(value, -1, 1) : clamp(value, 0, 1); break;
    }
    p[$ name] = value;
    return value;
}

/// @func sfxr_param_text(params, name)
/// @desc What a parameter means in units, like jsfxr's editor shows it ("0.1234 sec", "440.0 Hz", "OFF"). For labels.
/// @returns {string}
function sfxr_param_text(p, name) {
    var v = p[$ name], w;
    if (is_undefined(v)) return "";
    switch (name) {
        case "wave_type": w = ["square", "sawtooth", "sine", "noise"]; return w[clamp(floor(v), 0, 3)];
        case "p_env_attack": case "p_env_sustain": case "p_env_decay": return string_format(v * v * 100000 / 44100, 1, 3) + " s";
        case "p_env_punch": return "+" + string_format(v * 100, 1, 1) + "%";
        case "p_base_freq": case "p_freq_limit":
            if (name == "p_freq_limit" && v == 0) return "OFF";
            return string_format(8 * 44100 * (v * v + 0.001) / 100, 1, 1) + " Hz";
        case "p_freq_ramp": w = 1 - power(v, 3) * 0.01; return string_format(44100 * ln(w) / ln(0.5), 1, 2) + " oct/s";
        case "p_freq_dramp": return string_format(-power(v, 3) * 0.000001 * 44100 / power(2, -44101 / 44100), 1, 6) + " oct/s2";
        case "p_vib_speed": return (v == 0) ? "OFF" : string_format(441000 / 64 * v * v * 0.01, 1, 2) + " Hz";
        case "p_vib_strength": return (v == 0) ? "OFF" : "+-" + string_format(v * 50, 1, 1) + "%";
        case "p_arp_mod": w = (v >= 0) ? 1 - v * v * 0.9 : 1 + v * v * 10; return (w == 1) ? "OFF" : "x " + string_format(1 / w, 1, 3);
        case "p_arp_speed": return (v == 1) ? "OFF" : string_format(floor(power(1 - v, 2) * 20000 + 32) / 44100, 1, 3) + " s";
        case "p_duty": return string_format(100 * (0.5 - v * 0.5), 1, 1) + "%";
        case "p_duty_ramp": return string_format(-v * 0.00005 * 8 * 44100, 1, 2) + " %/s";
        case "p_repeat_speed": return (v == 0) ? "OFF" : string_format(44100 / (floor(power(1 - v, 2) * 20000) + 32), 1, 2) + " Hz";
        case "p_pha_offset": return (v == 0) ? "OFF" : string_format(1000 * sign(v) * v * v * 1020 / 44100, 1, 2) + " ms";
        case "p_pha_ramp": return (v == 0) ? "OFF" : string_format(1000 * sign(v) * v * v, 1, 2) + " ms/s";
        case "p_lpf_freq": w = power(v, 3) * 0.1; return (v == 1) ? "OFF" : string(round(8 * 44100 * w / (1 - w))) + " Hz";
        case "p_lpf_ramp": case "p_hpf_ramp":
            w = (name == "p_lpf_ramp") ? 1 + v * 0.0001 : 1 + v * 0.0003;
            return (v == 0) ? "OFF" : string_format(power(w, 44100), 1, 3) + " ^s";
        case "p_lpf_resonance": return string_format(100 * (1 - (5 / (1 + v * v * 20)) * 0.11), 1, 1) + "%";
        case "p_hpf_freq": w = v * v * 0.1; return (v == 0) ? "OFF" : string(round(8 * 44100 * w / (1 - w))) + " Hz";
        case "sound_vol": w = __sfxr_exp(v) - 1; return (w <= 0) ? "-inf dB" : string_format(10 * log10(w * w), 1, 1) + " dB";
        case "sample_rate": return string(v) + " Hz";
        case "sample_size": return string(v) + " bit";
    }
    return string_format(v, 1, 4);
}

// ---- presets, random, mutate ----------------------------------------------------------------------------------------

/// @func sfxr_preset_names()
/// @desc The presets, as jsfxr names them. sfxr_preset also takes pickup, coin, laser, shoot, powerup, hit, hurt, blip,
/// select (any case, spaces and _ ignored).
/// @returns {array}
function sfxr_preset_names() {
    return ["pickupCoin", "laserShoot", "explosion", "powerUp", "hitHurt", "jump", "blipSelect", "synth", "tone", "click", "random"];
}

function __sfxr_preset_id(name) {
    var n = string_lower(string_replace_all(string_replace_all(string(name), " ", ""), "_", ""));
    switch (n) {
        case "pickupcoin": case "pickup": case "coin": return "pickupCoin";
        case "lasershoot": case "laser": case "shoot": return "laserShoot";
        case "explosion": case "explode": return "explosion";
        case "powerup": case "power": return "powerUp";
        case "hithurt": case "hit": case "hurt": return "hitHurt";
        case "jump": return "jump";
        case "blipselect": case "blip": case "select": return "blipSelect";
        case "synth": return "synth";
        case "tone": return "tone";
        case "click": return "click";
        case "random": return "random";
    }
    return "";
}

/// @func sfxr_preset(name, [seed])
/// @desc A new sound of one kind, rolled like jsfxr's sfxr.generate(name): volume 0.25, 44100 Hz, 8 bits. The same seed
/// gives the same params everywhere (and the same as jsfxr with GMSfxr's random numbers); no seed: a random one.
/// Returns undefined for an unknown name.
/// @returns {struct} params
function sfxr_preset(name, seed = undefined) {
    var pid = __sfxr_preset_id(name);
    if (pid == "") return undefined;
    var p = sfxr_params_create();
    p.sound_vol = 0.25;
    var r = { s: __sfxr_seed_of(seed) };
    var eps = math_get_epsilon();
    math_set_epsilon(__sfxr_no_eps());
    __sfxr_preset_apply(p, pid, r);
    math_set_epsilon(eps);
    return p;
}

/// @func sfxr_random([seed])
/// @desc Fully random params, like jsfxr's "random" button. Same as sfxr_preset("random", seed).
/// @returns {struct} params
function sfxr_random(seed = undefined) {
    return sfxr_preset("random", seed);
}

function __sfxr_preset_apply(p, id, r) {
    var a, b, k;
    switch (id) {
        case "pickupCoin":
            p.wave_type = SFXR_SAWTOOTH;
            p.p_base_freq = 0.4 + __sfxr_frnd(r, 0.5);
            p.p_env_attack = 0;
            p.p_env_sustain = __sfxr_frnd(r, 0.1);
            p.p_env_decay = 0.1 + __sfxr_frnd(r, 0.4);
            p.p_env_punch = 0.3 + __sfxr_frnd(r, 0.3);
            if (__sfxr_rnd(r, 1) == 1) {
                p.p_arp_speed = 0.5 + __sfxr_frnd(r, 0.2);
                p.p_arp_mod = 0.2 + __sfxr_frnd(r, 0.4);
            }
            break;
        case "laserShoot":
            p.wave_type = __sfxr_rnd(r, 2);
            if (p.wave_type == SFXR_SINE) {
                if (__sfxr_rnd(r, 1) == 1) p.wave_type = __sfxr_rnd(r, 1);
            }
            if (__sfxr_rnd(r, 2) == 0) {
                p.p_base_freq = 0.3 + __sfxr_frnd(r, 0.6);
                p.p_freq_limit = __sfxr_frnd(r, 0.1);
                p.p_freq_ramp = -0.35 - __sfxr_frnd(r, 0.3);
            } else {
                p.p_base_freq = 0.5 + __sfxr_frnd(r, 0.5);
                p.p_freq_limit = p.p_base_freq - 0.2 - __sfxr_frnd(r, 0.6);
                if (p.p_freq_limit < 0.2) p.p_freq_limit = 0.2;
                p.p_freq_ramp = -0.15 - __sfxr_frnd(r, 0.2);
            }
            if (p.wave_type == SFXR_SAWTOOTH) p.p_duty = 1;
            if (__sfxr_rnd(r, 1) == 1) {
                p.p_duty = __sfxr_frnd(r, 0.5);
                p.p_duty_ramp = __sfxr_frnd(r, 0.2);
            } else {
                p.p_duty = 0.4 + __sfxr_frnd(r, 0.5);
                p.p_duty_ramp = -__sfxr_frnd(r, 0.7);
            }
            p.p_env_attack = 0;
            p.p_env_sustain = 0.1 + __sfxr_frnd(r, 0.2);
            p.p_env_decay = __sfxr_frnd(r, 0.4);
            if (__sfxr_rnd(r, 1) == 1) p.p_env_punch = __sfxr_frnd(r, 0.3);
            if (__sfxr_rnd(r, 2) == 0) {
                p.p_pha_offset = __sfxr_frnd(r, 0.2);
                p.p_pha_ramp = -__sfxr_frnd(r, 0.2);
            }
            p.p_hpf_freq = __sfxr_frnd(r, 0.3);
            break;
        case "explosion":
            p.wave_type = SFXR_NOISE;
            if (__sfxr_rnd(r, 1) == 1) {
                a = 0.1 + __sfxr_frnd(r, 0.4);
                p.p_base_freq = a * a;
                p.p_freq_ramp = -0.1 + __sfxr_frnd(r, 0.4);
            } else {
                a = 0.2 + __sfxr_frnd(r, 0.7);
                p.p_base_freq = a * a;
                p.p_freq_ramp = -0.2 - __sfxr_frnd(r, 0.2);
            }
            if (__sfxr_rnd(r, 4) == 0) p.p_freq_ramp = 0;
            if (__sfxr_rnd(r, 2) == 0) p.p_repeat_speed = 0.3 + __sfxr_frnd(r, 0.5);
            p.p_env_attack = 0;
            p.p_env_sustain = 0.1 + __sfxr_frnd(r, 0.3);
            p.p_env_decay = __sfxr_frnd(r, 0.5);
            if (__sfxr_rnd(r, 1) == 1) {
                p.p_pha_offset = -0.3 + __sfxr_frnd(r, 0.9);
                p.p_pha_ramp = -__sfxr_frnd(r, 0.3);
            }
            p.p_env_punch = 0.2 + __sfxr_frnd(r, 0.6);
            if (__sfxr_rnd(r, 1) == 1) {
                p.p_vib_strength = __sfxr_frnd(r, 0.7);
                p.p_vib_speed = __sfxr_frnd(r, 0.6);
            }
            if (__sfxr_rnd(r, 2) == 0) {
                p.p_arp_speed = 0.6 + __sfxr_frnd(r, 0.3);
                p.p_arp_mod = 0.8 - __sfxr_frnd(r, 1.6);
            }
            break;
        case "powerUp":
            if (__sfxr_rnd(r, 1) == 1) {
                p.wave_type = SFXR_SAWTOOTH;
                p.p_duty = 1;
            } else {
                p.p_duty = __sfxr_frnd(r, 0.6);
            }
            p.p_base_freq = 0.2 + __sfxr_frnd(r, 0.3);
            if (__sfxr_rnd(r, 1) == 1) {
                p.p_freq_ramp = 0.1 + __sfxr_frnd(r, 0.4);
                p.p_repeat_speed = 0.4 + __sfxr_frnd(r, 0.4);
            } else {
                p.p_freq_ramp = 0.05 + __sfxr_frnd(r, 0.2);
                if (__sfxr_rnd(r, 1) == 1) {
                    p.p_vib_strength = __sfxr_frnd(r, 0.7);
                    p.p_vib_speed = __sfxr_frnd(r, 0.6);
                }
            }
            p.p_env_attack = 0;
            p.p_env_sustain = __sfxr_frnd(r, 0.4);
            p.p_env_decay = 0.1 + __sfxr_frnd(r, 0.4);
            break;
        case "hitHurt":
            p.wave_type = __sfxr_rnd(r, 2);
            if (p.wave_type == SFXR_SINE) p.wave_type = SFXR_NOISE;
            if (p.wave_type == SFXR_SQUARE) p.p_duty = __sfxr_frnd(r, 0.6);
            if (p.wave_type == SFXR_SAWTOOTH) p.p_duty = 1;
            p.p_base_freq = 0.2 + __sfxr_frnd(r, 0.6);
            p.p_freq_ramp = -0.3 - __sfxr_frnd(r, 0.4);
            p.p_env_attack = 0;
            p.p_env_sustain = __sfxr_frnd(r, 0.1);
            p.p_env_decay = 0.1 + __sfxr_frnd(r, 0.2);
            if (__sfxr_rnd(r, 1) == 1) p.p_hpf_freq = __sfxr_frnd(r, 0.3);
            break;
        case "jump":
            p.wave_type = SFXR_SQUARE;
            p.p_duty = __sfxr_frnd(r, 0.6);
            p.p_base_freq = 0.3 + __sfxr_frnd(r, 0.3);
            p.p_freq_ramp = 0.1 + __sfxr_frnd(r, 0.2);
            p.p_env_attack = 0;
            p.p_env_sustain = 0.1 + __sfxr_frnd(r, 0.3);
            p.p_env_decay = 0.1 + __sfxr_frnd(r, 0.2);
            if (__sfxr_rnd(r, 1) == 1) p.p_hpf_freq = __sfxr_frnd(r, 0.3);
            if (__sfxr_rnd(r, 1) == 1) p.p_lpf_freq = 1 - __sfxr_frnd(r, 0.6);
            break;
        case "blipSelect":
            p.wave_type = __sfxr_rnd(r, 1);
            if (p.wave_type == SFXR_SQUARE) p.p_duty = __sfxr_frnd(r, 0.6);
            else p.p_duty = 1;
            p.p_base_freq = 0.2 + __sfxr_frnd(r, 0.4);
            p.p_env_attack = 0;
            p.p_env_sustain = 0.1 + __sfxr_frnd(r, 0.1);
            p.p_env_decay = __sfxr_frnd(r, 0.2);
            p.p_hpf_freq = 0.1;
            break;
        case "synth":
            p.wave_type = __sfxr_rnd(r, 1);
            k = __sfxr_rnd(r, 2);
            a = [0.2723171360931539, 0.19255692561524382, 0.13615778746815113];
            p.p_base_freq = a[k];
            p.p_env_attack = (__sfxr_rnd(r, 4) > 3) ? __sfxr_frnd(r, 0.5) : 0;
            p.p_env_sustain = __sfxr_frnd(r, 1);
            p.p_env_punch = __sfxr_frnd(r, 1);
            p.p_env_decay = __sfxr_frnd(r, 0.9) + 0.1;
            k = __sfxr_rnd(r, 6);
            a = [0, 0, 0, 0, -0.3162, 0.7454, 0.7454];
            p.p_arp_mod = a[k];
            p.p_arp_speed = __sfxr_frnd(r, 0.5) + 0.4;
            p.p_duty = __sfxr_frnd(r, 1);
            p.p_duty_ramp = (__sfxr_rnd(r, 2) == 2) ? __sfxr_frnd(r, 1) : 0;
            a = __sfxr_frnd(r, 1);
            b = __sfxr_frnd(r, 1);
            a = 0.9 * a * b + 0.1;
            k = __sfxr_rnd(r, 1);
            p.p_lpf_freq = (k == 0) ? 1 : a;
            p.p_lpf_ramp = __sfxr_rndr(r, -1, 1);
            p.p_lpf_resonance = __sfxr_frnd(r, 1);
            p.p_hpf_freq = (__sfxr_rnd(r, 3) == 3) ? __sfxr_frnd(r, 1) : 0;
            p.p_hpf_ramp = (__sfxr_rnd(r, 3) == 3) ? __sfxr_frnd(r, 1) : 0;
            break;
        case "tone":
            p.wave_type = SFXR_SINE;
            p.p_base_freq = 0.35173364;
            p.p_env_attack = 0;
            p.p_env_sustain = 0.6641;
            p.p_env_decay = 0;
            p.p_env_punch = 0;
            break;
        case "click":
            k = __sfxr_rnd(r, 1);
            __sfxr_preset_apply(p, (k == 0) ? "explosion" : "hitHurt", r);
            if (__sfxr_rnd(r, 1) == 1) p.p_freq_ramp = -0.5 + __sfxr_frnd(r, 1.0);
            if (__sfxr_rnd(r, 1) == 1) {
                p.p_env_sustain = (__sfxr_frnd(r, 0.4) + 0.2) * p.p_env_sustain;
                p.p_env_decay = (__sfxr_frnd(r, 0.4) + 0.2) * p.p_env_decay;
            }
            if (__sfxr_rnd(r, 3) == 0) p.p_env_attack = __sfxr_frnd(r, 0.3);
            p.p_base_freq = 1 - __sfxr_frnd(r, 0.25);
            p.p_hpf_freq = 1 - __sfxr_frnd(r, 0.1);
            break;
        case "random":
            p.wave_type = __sfxr_rnd(r, 3);
            if (__sfxr_rnd(r, 1) == 1) {
                a = __sfxr_frnd(r, 2) - 1;
                p.p_base_freq = a * a * a + 0.5;
            } else {
                a = __sfxr_frnd(r, 1);
                p.p_base_freq = a * a;
            }
            p.p_freq_limit = 0;
            p.p_freq_ramp = __sfxr_pow(__sfxr_frnd(r, 2) - 1, 5);
            if (p.p_base_freq > 0.7 && p.p_freq_ramp > 0.2) p.p_freq_ramp = -p.p_freq_ramp;
            if (p.p_base_freq < 0.2 && p.p_freq_ramp < -0.05) p.p_freq_ramp = -p.p_freq_ramp;
            p.p_freq_dramp = __sfxr_pow(__sfxr_frnd(r, 2) - 1, 3);
            p.p_duty = __sfxr_frnd(r, 2) - 1;
            p.p_duty_ramp = __sfxr_pow(__sfxr_frnd(r, 2) - 1, 3);
            p.p_vib_strength = __sfxr_pow(__sfxr_frnd(r, 2) - 1, 3);
            p.p_vib_speed = __sfxr_rndr(r, -1, 1);
            a = __sfxr_rndr(r, -1, 1);
            p.p_env_attack = a * a * a;
            a = __sfxr_rndr(r, -1, 1);
            p.p_env_sustain = a * a;
            p.p_env_decay = __sfxr_rndr(r, -1, 1);
            a = __sfxr_frnd(r, 0.8);
            p.p_env_punch = __sfxr_pow(a, 2);
            if (p.p_env_attack + p.p_env_sustain + p.p_env_decay < 0.2) {
                p.p_env_sustain += 0.2 + __sfxr_frnd(r, 0.3);
                p.p_env_decay += 0.2 + __sfxr_frnd(r, 0.3);
            }
            p.p_lpf_resonance = __sfxr_rndr(r, -1, 1);
            p.p_lpf_freq = 1 - __sfxr_pow(__sfxr_frnd(r, 1), 3);
            p.p_lpf_ramp = __sfxr_pow(__sfxr_frnd(r, 2) - 1, 3);
            if (p.p_lpf_freq < 0.1 && p.p_lpf_ramp < -0.05) p.p_lpf_ramp = -p.p_lpf_ramp;
            p.p_hpf_freq = __sfxr_pow(__sfxr_frnd(r, 1), 5);
            p.p_hpf_ramp = __sfxr_pow(__sfxr_frnd(r, 2) - 1, 5);
            p.p_pha_offset = __sfxr_pow(__sfxr_frnd(r, 2) - 1, 3);
            p.p_pha_ramp = __sfxr_pow(__sfxr_frnd(r, 2) - 1, 3);
            p.p_repeat_speed = __sfxr_frnd(r, 2) - 1;
            p.p_arp_speed = __sfxr_frnd(r, 2) - 1;
            p.p_arp_mod = __sfxr_frnd(r, 2) - 1;
            break;
    }
}

/// @func sfxr_mutate(params, [seed])
/// @desc A copy changed a little, like jsfxr's "mutate" button: about half of the parameters move by up to +-0.05.
/// @returns {struct} params
function sfxr_mutate(p, seed = undefined) {
    var q = sfxr_params_copy(p), r = { s: __sfxr_seed_of(seed) }, i, n;
    // jsfxr's order, p_vib_delay included (the synth has no such parameter, but it takes its two random numbers)
    var names = ["p_base_freq", "p_freq_ramp", "p_freq_dramp", "p_duty", "p_duty_ramp", "p_vib_strength", "p_vib_speed", "",
                 "p_env_attack", "p_env_sustain", "p_env_decay", "p_env_punch", "p_lpf_resonance", "p_lpf_freq", "p_lpf_ramp",
                 "p_hpf_freq", "p_hpf_ramp", "p_pha_offset", "p_pha_ramp", "p_repeat_speed", "p_arp_speed", "p_arp_mod"];
    for (i = 0; i < array_length(names); i++) {
        if (__sfxr_rnd(r, 1) != 1) continue;
        n = __sfxr_frnd(r, 0.1) - 0.05;
        if (names[i] != "") q[$ names[i]] = q[$ names[i]] + n;
    }
    return q;
}

// ---- the synth ------------------------------------------------------------------------------------------------------

/// jsfxr's initForRepeat.
function __sfxr_job_repeat(j) {
    var ps = j.ps;
    j.since = 0;
    j.period = 100 / (ps.p_base_freq * ps.p_base_freq + 0.001);
    j.period_max = 100 / (ps.p_freq_limit * ps.p_freq_limit + 0.001);
    j.cut = ps.p_freq_limit > 0;
    j.pmult = 1 - ps.p_freq_ramp * ps.p_freq_ramp * ps.p_freq_ramp * 0.01;
    j.pmslide = -(ps.p_freq_dramp * ps.p_freq_dramp * ps.p_freq_dramp) * 0.000001;
    j.duty = 0.5 - ps.p_duty * 0.5;
    j.dslide = -ps.p_duty_ramp * 0.00005;
    if (ps.p_arp_mod >= 0) j.arpmul = 1 - ps.p_arp_mod * ps.p_arp_mod * 0.9;
    else j.arpmul = 1 + ps.p_arp_mod * ps.p_arp_mod * 10;
    var q = 1 - ps.p_arp_speed;
    j.arptime = floor(q * q * 20000 + 32);
    if (ps.p_arp_speed == 1) j.arptime = 0;
}

function __sfxr_job_new(params, seed) {
    var eps = math_get_epsilon();
    math_set_epsilon(__sfxr_no_eps());
    var ps = sfxr_params_copy(params), i;
    var j = { ps: ps, seed: is_undefined(seed) ? SFXR_DEFAULT_SEED : seed, done: false, truncated: false };
    j.rng_s = __sfxr_seed_of(j.seed);
    j.rng0 = j.rng_s;
    __sfxr_job_repeat(j);
    j.wave = clamp(floor(ps.wave_type), 0, 3);
    j.fltw = ps.p_lpf_freq * ps.p_lpf_freq * ps.p_lpf_freq * 0.1;
    j.lpon = ps.p_lpf_freq != 1;
    j.fltw_d = 1 + ps.p_lpf_ramp * 0.0001;
    j.fltdmp = 5 / (1 + ps.p_lpf_resonance * ps.p_lpf_resonance * 20) * (0.01 + j.fltw);
    if (j.fltdmp > 0.8) j.fltdmp = 0.8;
    j.flthp = ps.p_hpf_freq * ps.p_hpf_freq * 0.1;
    j.flthp_d = 1 + ps.p_hpf_ramp * 0.0003;
    j.vibspeed = ps.p_vib_speed * ps.p_vib_speed * 0.01;
    j.vibamp = ps.p_vib_strength * 0.5;
    j.len0 = floor(ps.p_env_attack * ps.p_env_attack * 100000);
    j.len1 = floor(ps.p_env_sustain * ps.p_env_sustain * 100000);
    j.len2 = floor(ps.p_env_decay * ps.p_env_decay * 100000);
    j.punch = ps.p_env_punch;
    j.foff = ps.p_pha_offset * ps.p_pha_offset * 1020;
    if (ps.p_pha_offset < 0) j.foff = -j.foff;
    j.fslide = ps.p_pha_ramp * ps.p_pha_ramp * 1;
    if (ps.p_pha_ramp < 0) j.fslide = -j.fslide;
    var q = 1 - ps.p_repeat_speed;
    j.reptime = floor(q * q * 20000 + 32);
    if (ps.p_repeat_speed == 0) j.reptime = 0;
    j.gain = __sfxr_exp(ps.sound_vol) - 1;
    j.rate = ps.sample_rate;
    j.bits = (ps.sample_size == 16) ? 16 : 8;
    // the loop's own state
    j.fltp = 0;
    j.fltdp = 0;
    j.fltphp = 0;
    j.noise = array_create(32, 0);
    for (i = 0; i < 32; i++) {
        j.rng_s = (j.rng_s * 1664525 + 1013904223) mod 4294967296;
        j.noise[i] = j.rng_s / 4294967296 * 2 - 1;
    }
    j.stage = 0;
    j.elapsed = 0;
    j.vphase = 0;
    j.phase = 0;
    j.ipp = 0;
    j.fb = array_create(1024, 0);
    j.clipped = 0;
    j.ssum = 0;
    j.nsum = 0;
    j.summands = max(1, floor(44100 / j.rate));
    j.t = 0;
    j.nanp = false;
    j.out = 0;
    var st = __sfxr_state();
    j.maxout = max(1, floor(st.max_seconds * j.rate));
    // the envelope ends the sound after at most len0 + len1 + len2 + 3 steps: an exact upper bound on the samples.
    // A fixed buffer, as audio_create_buffer_sound wants.
    j.cap = min(j.maxout, floor((j.len0 + j.len1 + j.len2 + 3) / j.summands) + 1);
    j.buf = buffer_create(max(16, j.cap * j.bits / 8), buffer_fixed, 1);
    math_set_epsilon(eps);
    return j;
}

/// Runs the synth for up to `steps` steps of 1/44100 s. True when the sound is finished.
function __sfxr_job_run(j, steps) {
    if (j.done) return true;
    var eps = math_get_epsilon();
    math_set_epsilon(__sfxr_no_eps());
    var ps = j.ps, rs = j.rng_s;
    var period = j.period, period_max = j.period_max, cut = j.cut, pmult = j.pmult, pmslide = j.pmslide;
    var duty = j.duty, dslide = j.dslide, arpmul = j.arpmul, arptime = j.arptime, since = j.since, reptime = j.reptime;
    var wave = j.wave, fltw = j.fltw, lpon = j.lpon, fltw_d = j.fltw_d, fltdmp = j.fltdmp, flthp = j.flthp, flthp_d = j.flthp_d;
    var vibspeed = j.vibspeed, vibamp = j.vibamp, len0 = j.len0, len1 = j.len1, len2 = j.len2, punch = j.punch;
    var foff = j.foff, fslide = j.fslide, gain = j.gain, bits = j.bits;
    var fltp = j.fltp, fltdp = j.fltdp, fltphp = j.fltphp, noise = j.noise, stage = j.stage, elapsed = j.elapsed;
    var vphase = j.vphase, phase = j.phase, ipp = j.ipp, fb = j.fb, clipped = j.clipped;
    var ssum = j.ssum, nsum = j.nsum, summands = j.summands, t = j.t, nanp = j.nanp;
    var buf = j.buf, out = j.out, maxout = j.maxout;
    var finished = false, n = 0, rfperiod, iperiod, len, envf, env, iphase, sample, si, sub, fp, pp, k, v, q;
    var two_pi_fp;
    while (n < steps) {
        n++;
        // repeat
        if (reptime != 0) {
            since++;
            if (since >= reptime) {
                since = 0;
                period = 100 / (ps.p_base_freq * ps.p_base_freq + 0.001);
                period_max = 100 / (ps.p_freq_limit * ps.p_freq_limit + 0.001);
                cut = ps.p_freq_limit > 0;
                pmult = 1 - ps.p_freq_ramp * ps.p_freq_ramp * ps.p_freq_ramp * 0.01;
                pmslide = -(ps.p_freq_dramp * ps.p_freq_dramp * ps.p_freq_dramp) * 0.000001;
                duty = 0.5 - ps.p_duty * 0.5;
                dslide = -ps.p_duty_ramp * 0.00005;
                if (ps.p_arp_mod >= 0) arpmul = 1 - ps.p_arp_mod * ps.p_arp_mod * 0.9;
                else arpmul = 1 + ps.p_arp_mod * ps.p_arp_mod * 10;
                q = 1 - ps.p_arp_speed;
                arptime = floor(q * q * 20000 + 32);
                if (ps.p_arp_speed == 1) arptime = 0;
            }
        }
        // arpeggio (once)
        if (arptime != 0 && t >= arptime) {
            arptime = 0;
            period *= arpmul;
        }
        // frequency slide, and slide of the slide
        pmult += pmslide;
        period *= pmult;
        if (period > period_max) {
            period = period_max;
            if (cut) {
                finished = true;
                break;
            }
        }
        // vibrato
        rfperiod = period;
        if (vibamp > 0) {
            vphase += vibspeed;
            rfperiod = period * (1 + __sfxr_sin(vphase) * vibamp);
        }
        iperiod = floor(rfperiod);
        if (iperiod < 8) iperiod = 8;
        // duty cycle of the square wave
        duty += dslide;
        if (duty < 0) duty = 0;
        if (duty > 0.5) duty = 0.5;
        // volume envelope
        len = (stage == 0) ? len0 : ((stage == 1) ? len1 : len2);
        elapsed++;
        if (elapsed > len) {
            elapsed = 0;
            stage++;
            if (stage > 2) {
                finished = true;
                break;
            }
            len = (stage == 1) ? len1 : len2;
        }
        if (len == 0) {
            // jsfxr divides 0 by 0 here: that one sample is NaN, which a WAV file writes as 0
            nanp = true;
            env = 0;
        } else {
            envf = elapsed / len;
            if (stage == 0) env = envf;
            else if (stage == 1) env = 1 + (1 - envf) * 2 * punch;
            else env = 1 - envf;
        }
        // flanger
        foff += fslide;
        iphase = abs(floor(foff));
        if (iphase > 1023) iphase = 1023;
        if (flthp_d != 0) {
            flthp *= flthp_d;
            if (flthp < 0.00001) flthp = 0.00001;
            if (flthp > 0.1) flthp = 0.1;
        }
        // 8 times oversampled
        sample = 0;
        for (si = 0; si < 8; si++) {
            phase++;
            if (phase >= iperiod) {
                phase = phase mod iperiod;
                if (wave == 3) {
                    for (k = 0; k < 32; k++) {
                        rs = (rs * 1664525 + 1013904223) mod 4294967296;
                        noise[k] = rs / 4294967296 * 2 - 1;
                    }
                }
            }
            fp = phase / iperiod;
            if (wave == 0) {
                sub = (fp < duty) ? 0.5 : -0.5;
            } else if (wave == 1) {
                if (fp < duty) sub = -1 + 2 * fp / duty;
                else sub = 1 - 2 * (fp - duty) / (1 - duty);
            } else if (wave == 2) {
                sub = __sfxr_sin(fp * 2 * pi);
            } else {
                sub = noise[floor(phase * 32 / iperiod)];
            }
            // low-pass filter
            pp = fltp;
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
            // high-pass filter
            fltphp += fltp - pp;
            fltphp -= fltphp * flthp;
            sub = fltphp;
            // flanger
            fb[ipp & 1023] = sub;
            sub += fb[(ipp - iphase + 1024) & 1023];
            ipp = (ipp + 1) & 1023;
            sample += sub * env;
        }
        // down to the sample rate
        ssum += sample;
        nsum++;
        if (nsum >= summands) {
            nsum = 0;
            sample = ssum / summands;
            ssum = 0;
            sample = sample / 8;
            sample *= gain;
            if (bits == 8) {
                if (nanp) v = 0;
                else {
                    v = floor((sample + 1) * 128);
                    if (v > 255) {
                        v = 255;
                        clipped++;
                    } else if (v < 0) {
                        v = 0;
                        clipped++;
                    }
                }
                buffer_write(buf, buffer_u8, v);
            } else {
                if (nanp) v = 0;
                else {
                    v = floor(sample * 32768);
                    if (v >= 32768) {
                        v = 32767;
                        clipped++;
                    } else if (v < -32768) {
                        v = -32768;
                        clipped++;
                    }
                }
                buffer_write(buf, buffer_s16, v);
            }
            nanp = false;
            out++;
            if (out >= maxout) {
                finished = true;
                j.truncated = true;
                t++;
                break;
            }
        }
        t++;
    }
    j.rng_s = rs;
    j.period = period; j.period_max = period_max; j.cut = cut; j.pmult = pmult; j.pmslide = pmslide;
    j.duty = duty; j.dslide = dslide; j.arpmul = arpmul; j.arptime = arptime; j.since = since;
    j.fltw = fltw; j.flthp = flthp; j.foff = foff;
    j.fltp = fltp; j.fltdp = fltdp; j.fltphp = fltphp; j.noise = noise; j.stage = stage; j.elapsed = elapsed;
    j.vphase = vphase; j.phase = phase; j.ipp = ipp; j.fb = fb; j.clipped = clipped;
    j.ssum = ssum; j.nsum = nsum; j.t = t; j.nanp = nanp; j.out = out;
    if (finished) {
        j.done = true;
        j.noise = undefined;
        j.fb = undefined;
    }
    math_set_epsilon(eps);
    return finished;
}

function __sfxr_wave_of(j) {
    return { buffer: j.buf, bits: j.bits, sample_rate: j.rate, samples: j.out, bytes: j.out * j.bits / 8,
             clipped: j.clipped, truncated: j.truncated, seed: j.seed, params: j.ps };
}

// ---- rendering ------------------------------------------------------------------------------------------------------

function __sfxr_params_of(what) {
    if (is_string(what)) return sfxr_from_text(what);
    if (is_struct(what)) return what;
    return undefined;
}

/// @func sfxr_render(params, [seed])
/// @desc Makes the samples now and returns a wave: { buffer, bits, sample_rate, samples, bytes, clipped, truncated, seed,
/// params }. buffer holds unsigned 8-bit or signed 16-bit mono samples (sample_size). The seed drives the noise; leave it
/// out for SFXR_DEFAULT_SEED, so the same params always make the same wave. Free it with sfxr_wave_free. params may also
/// be a jsfxr text (JSON or base58).
/// @returns {struct} wave
function sfxr_render(params, seed = undefined) {
    var p = __sfxr_params_of(params);
    if (is_undefined(p)) return undefined;
    var j = __sfxr_job_new(p, seed);
    if (!__sfxr_native_job(j)) __sfxr_job_run(j, infinity);
    return __sfxr_wave_of(j);
}

/// @func sfxr_is_native()
/// @desc Whether sounds are rendered by the fast synth: the extension GMSfxr's native code (Windows, macOS, Linux,
/// Android, iOS) or the extension GMSfxr_web's JavaScript (HTML5). false: in GML, where neither is there. All give the
/// same bytes.
/// @returns {bool}
function sfxr_is_native() {
    var st = __sfxr_state();
    if (st.native_mode == -1) {
        st.native_mode = 0;
        try {
            if (__sfxr_web()) {
                // the extension GMSfxr_web: the same synth in JavaScript
                if (__sfxr_web_render("?") == "ok") st.native_mode = 2;
            } else if (__sfxr_native_ready()) st.native_mode = 1;
        } catch (e) {
            st.native_mode = 0;
            st.native_error = " (" + e.message + ")";
        }
    }
    return st.native_mode >= 1 && !st.force_gml;
}

/// @func sfxr_use_gml(enable)
/// @desc true renders in GML even where the native code is there (for tests and comparisons); false goes back.
function sfxr_use_gml(enable) {
    __sfxr_state().force_gml = enable;
}

/// Renders a whole job with the native part, if it is there. True when done.
function __sfxr_native_job(j) {
    if (j.done || !sfxr_is_native()) return false;
    var names = sfxr_param_names(), n = array_length(names), pb = buffer_create(32 * 8, buffer_fixed, 1), i;
    for (i = 0; i < n; i++) buffer_write(pb, buffer_f64, j.ps[$ names[i]]);
    buffer_write(pb, buffer_f64, j.rng0);
    buffer_write(pb, buffer_f64, j.cap);
    if (__sfxr_state().native_mode == 2) {
        // HTML5: base64 in, "samples clipped truncated;" and base64 of the samples out
        var res = __sfxr_web_render(buffer_base64_encode(pb, 0, 28 * 8)), sc = string_pos(";", res);
        buffer_delete(pb);
        if (sc == 0) return false;
        var head = string_split(string_copy(res, 1, sc - 1), " ");
        j.out = real(head[0]);
        if (j.out > 0) buffer_base64_decode_ext(j.buf, string_delete(res, 1, sc), 0);
        buffer_set_used_size(j.buf, j.out * j.bits / 8);
        j.clipped = real(head[1]);
        j.truncated = real(head[2]) == 1 && j.cap == j.maxout;
        j.done = true;
        j.noise = undefined;
        j.fb = undefined;
        return true;
    }
    var r = __sfxr_native_render(pb, j.buf, buffer_get_size(j.buf));
    if (!is_numeric(r) || r < 0) {
        buffer_delete(pb);
        return false;
    }
    j.out = r;
    // GameMaker doesn't see bytes written from outside: tell it how many there are
    buffer_set_used_size(j.buf, r * j.bits / 8);
    j.clipped = buffer_peek(pb, 28 * 8, buffer_f64);
    j.truncated = buffer_peek(pb, 29 * 8, buffer_f64) == 1 && j.cap == j.maxout;
    buffer_delete(pb);
    j.done = true;
    j.noise = undefined;
    j.fb = undefined;
    return true;
}

/// @func sfxr_wave_free(wave)
/// @desc Deletes a wave's buffer (not one that belongs to a sound: sfxr_sound_free does that).
function sfxr_wave_free(w) {
    if (!is_struct(w) || w.buffer < 0) return;
    if (buffer_exists(w.buffer)) buffer_delete(w.buffer);
    w.buffer = -1;
}

/// @func sfxr_set_max_seconds(seconds)
/// @desc The longest sound a render makes (10 s at first); longer ones are cut and their wave says truncated.
function sfxr_set_max_seconds(seconds) {
    __sfxr_state().max_seconds = max(0.01, seconds);
}

/// Makes a GameMaker sound from a wave. On HTML5 the sound is always made from 8-bit samples: GameMaker 2024.14's
/// web runner plays 16-bit buffer sounds wrongly (it reads them as v / 32768 - 1).
function __sfxr_sound_of_wave(w) {
    var st = __sfxr_state(), play_buf = w.buffer, fmt = (w.bits == 16) ? buffer_s16 : buffer_u8, bytes = w.bytes, i, v;
    if (w.samples == 0 || (__sfxr_web() && w.bits == 16)) {
        // an empty sound is an error in GameMaker: give it one silent sample
        var n = max(1, w.samples);
        play_buf = buffer_create(n, buffer_fixed, 1);
        if (w.samples == 0) buffer_poke(play_buf, 0, buffer_u8, 128);
        else for (i = 0; i < n; i++) {
            v = buffer_peek(w.buffer, i * 2, buffer_s16);
            buffer_poke(play_buf, i, buffer_u8, floor(v / 256) + 128);
        }
        fmt = buffer_u8;
        bytes = n;
    }
    var snd = audio_create_buffer_sound(play_buf, fmt, w.sample_rate, 0, bytes, audio_mono);
    if (snd < 0) {
        if (play_buf != w.buffer) buffer_delete(play_buf);
        return -1;
    }
    st.sounds[$ string(snd)] = { wave: w, play_buf: play_buf, key: "" };
    __sfxr_ticker();
    return snd;
}

/// @func sfxr_sound_create(params, [seed])
/// @desc Renders params (or a jsfxr text, or a wave from sfxr_render) into a GameMaker sound for audio_play_sound and
/// friends. Free it with sfxr_sound_free. For sounds you play often, sfxr_sound_cached or sfxr_play are simpler.
/// @returns {Asset.GMSound} sound, or -1
function sfxr_sound_create(params, seed = undefined) {
    var w;
    if (is_struct(params) && variable_struct_exists(params, "buffer")) w = params;
    else w = sfxr_render(params, seed);
    if (is_undefined(w)) return -1;
    return __sfxr_sound_of_wave(w);
}

/// @func sfxr_sound_wave(sound)
/// @desc The wave behind a sound made by GMSfxr (to draw it or save it), or undefined.
/// @returns {struct} wave
function sfxr_sound_wave(snd) {
    var e = __sfxr_state().sounds[$ string(snd)];
    return is_undefined(e) ? undefined : e.wave;
}

/// @func sfxr_sound_seconds(sound)
/// @desc How long a sound made by GMSfxr lasts, in seconds (0 for anything else). Use it instead of
/// audio_sound_length, which throws on buffer sounds in GameMaker's HTML5 runner.
/// @returns {real}
function sfxr_sound_seconds(snd) {
    var w = sfxr_sound_wave(snd);
    return is_undefined(w) ? 0 : w.samples / w.sample_rate;
}

/// @func sfxr_sound_free(sound)
/// @desc Stops and frees a sound made by GMSfxr (also a cached one: it leaves the cache). Its buffers are deleted a
/// second later, when GameMaker is surely done with them.
function sfxr_sound_free(snd) {
    var st = __sfxr_state(), k = string(snd), e = st.sounds[$ k];
    if (is_undefined(e)) return;
    audio_stop_sound(snd);
    audio_free_buffer_sound(snd);
    variable_struct_remove(st.sounds, k);
    if (e.key != "") {
        variable_struct_remove(st.cache, e.key);
        var i = array_get_index(st.cache_keys, e.key);
        if (i >= 0) array_delete(st.cache_keys, i, 1);
    }
    array_push(st.trash, { buf: e.wave.buffer, frame: st.frame + 60 });
    if (e.play_buf != e.wave.buffer) array_push(st.trash, { buf: e.play_buf, frame: st.frame + 60 });
    e.wave.buffer = -1;
    __sfxr_ticker();
}

// ---- background rendering ---------------------------------------------------------------------------------------------

function __sfxr_ticker() {
    var st = __sfxr_state();
    if (!is_undefined(st.ticker)) return;
    st.ticker = time_source_create(time_source_global, 1, time_source_units_frames, __sfxr_tick, [], -1);
    time_source_start(st.ticker);
}

function __sfxr_tick() {
    var st = __sfxr_state(), i, t0, job, snd;
    st.frame++;
    for (i = array_length(st.trash) - 1; i >= 0; i--) {
        if (st.trash[i].frame > st.frame) continue;
        if (buffer_exists(st.trash[i].buf)) buffer_delete(st.trash[i].buf);
        array_delete(st.trash, i, 1);
    }
    if (array_length(st.jobs) == 0) return;
    t0 = get_timer();
    while (array_length(st.jobs) > 0) {
        job = st.jobs[0];
        if (__sfxr_native_job(job.j) || __sfxr_job_run(job.j, 2048)) {
            array_delete(st.jobs, 0, 1);
            snd = __sfxr_sound_of_wave(__sfxr_wave_of(job.j));
            if (job.key != "" && snd >= 0) __sfxr_cache_put(job.key, snd);
            if (!is_undefined(job.callback)) job.callback(snd, job.id);
        }
        if ((get_timer() - t0) / 1000 >= job.budget_ms) break;
    }
}

/// @func sfxr_render_async(params, [callback], [seed], [budget_ms])
/// @desc Renders in the background, budget_ms (2 at first) of each frame, so long sounds never stall the game. Then
/// calls callback(sound, job_id) with a sound to play (free it with sfxr_sound_free), or -1. Returns the job id.
/// @returns {real} job id
function sfxr_render_async(params, callback = undefined, seed = undefined, budget_ms = 2) {
    var p = __sfxr_params_of(params);
    if (is_undefined(p)) return -1;
    return __sfxr_async(p, callback, seed, budget_ms, "");
}

function __sfxr_async(p, callback, seed, budget_ms, key) {
    var st = __sfxr_state(), jid = st.next_job;
    st.next_job++;
    array_push(st.jobs, { id: jid, j: __sfxr_job_new(p, seed), callback: callback, budget_ms: budget_ms, key: key });
    __sfxr_ticker();
    return jid;
}

/// @func sfxr_render_cancel(job_id)
/// @desc Stops a background render; its callback never comes.
function sfxr_render_cancel(id) {
    var st = __sfxr_state(), i;
    for (i = 0; i < array_length(st.jobs); i++) {
        if (st.jobs[i].id != id) continue;
        buffer_delete(st.jobs[i].j.buf);
        array_delete(st.jobs, i, 1);
        return true;
    }
    return false;
}

/// @func sfxr_render_pending()
/// @desc How many background renders are waiting or running.
/// @returns {real}
function sfxr_render_pending() {
    return array_length(__sfxr_state().jobs);
}

// ---- cache and playing ----------------------------------------------------------------------------------------------

/// The exact bits of every parameter and the seed (fast, and two params that differ at all get different keys).
function __sfxr_cache_key(p, seed) {
    var q = sfxr_params_copy(p), names = sfxr_param_names(), n = array_length(names), b = buffer_create(8 * (n + 1), buffer_fixed, 1), i;
    for (i = 0; i < n; i++) buffer_write(b, buffer_f64, q[$ names[i]]);
    buffer_write(b, buffer_f64, is_undefined(seed) ? SFXR_DEFAULT_SEED : __sfxr_seed_of(seed));
    var key = buffer_base64_encode(b, 0, 8 * (n + 1));
    buffer_delete(b);
    return key;
}

function __sfxr_cache_put(key, snd) {
    var st = __sfxr_state();
    st.cache[$ key] = snd;
    array_push(st.cache_keys, key);
    var e = st.sounds[$ string(snd)];
    if (!is_undefined(e)) e.key = key;
}

/// @func sfxr_sound_cached(params, [seed])
/// @desc The sound for these params, rendered the first time and kept: later calls with the same params (and seed)
/// return the same sound at once. params may be a jsfxr text.
/// @returns {Asset.GMSound} sound, or -1
function sfxr_sound_cached(params, seed = undefined) {
    var p = __sfxr_params_of(params);
    if (is_undefined(p)) return -1;
    var st = __sfxr_state(), key = __sfxr_cache_key(p, seed), snd = st.cache[$ key];
    if (!is_undefined(snd)) return snd;
    snd = sfxr_sound_create(p, seed);
    if (snd >= 0) __sfxr_cache_put(key, snd);
    return snd;
}

/// @func sfxr_cache_warm(params, [seed], [budget_ms])
/// @desc Puts a sound into the cache in the background (see sfxr_render_async), so its first play costs nothing.
/// Does nothing when it is cached already.
function sfxr_cache_warm(params, seed = undefined, budget_ms = 2) {
    var p = __sfxr_params_of(params);
    if (is_undefined(p)) return;
    var st = __sfxr_state(), key = __sfxr_cache_key(p, seed), i;
    if (!is_undefined(st.cache[$ key])) return;
    for (i = 0; i < array_length(st.jobs); i++) if (st.jobs[i].key == key) return;
    __sfxr_async(p, undefined, seed, budget_ms, key);
}

/// @func sfxr_cache_has(params, [seed])
/// @desc True when the sound for these params is in the cache.
/// @returns {bool}
function sfxr_cache_has(params, seed = undefined) {
    var p = __sfxr_params_of(params);
    if (is_undefined(p)) return false;
    return !is_undefined(__sfxr_state().cache[$ __sfxr_cache_key(p, seed)]);
}

/// @func sfxr_cache_count()
/// @desc How many sounds the cache holds.
/// @returns {real}
function sfxr_cache_count() {
    return array_length(__sfxr_state().cache_keys);
}

/// @func sfxr_cache_clear()
/// @desc Frees every cached sound.
function sfxr_cache_clear() {
    var st = __sfxr_state(), keys = st.cache_keys, i;
    st.cache_keys = [];
    for (i = 0; i < array_length(keys); i++) {
        var snd = st.cache[$ keys[i]];
        variable_struct_remove(st.cache, keys[i]);
        var e = st.sounds[$ string(snd)];
        if (!is_undefined(e)) e.key = "";
        sfxr_sound_free(snd);
    }
}

/// @func sfxr_play(what, [options])
/// @desc Plays a sound and returns the voice of audio_play_sound. what: params or a jsfxr text (cached by
/// sfxr_sound_cached) or a sound. options (all optional): { priority: 0, loop: false, gain: 1, pitch: 1, gain_jitter: 0,
/// pitch_jitter: 0 }. With jitter, each play gets its own gain and pitch, up to that fraction above or below
/// (pitch_jitter 0.05: 5% lower to 5% higher), so the same sound doesn't sound the same every time.
/// @returns {Id.Sound} voice, or -1
function sfxr_play(what, options = undefined) {
    var snd = (is_struct(what) || is_string(what)) ? sfxr_sound_cached(what) : what;
    if (snd < 0) return -1;
    var o = is_struct(options) ? options : {};
    var st = __sfxr_state();
    var gain = o[$ "gain"] ?? 1, pitch = o[$ "pitch"] ?? 1, gj = o[$ "gain_jitter"] ?? 0, pj = o[$ "pitch_jitter"] ?? 0, r;
    if (pj != 0) {
        r = __sfxr_rand(st.jitter);
        pitch = pitch * (1 + (r * 2 - 1) * pj);
    }
    if (gj != 0) {
        r = __sfxr_rand(st.jitter);
        gain = gain * (1 + (r * 2 - 1) * gj);
    }
    gain = max(0, gain);
    pitch = max(0.01, pitch);
    st.last_gain = gain;
    st.last_pitch = pitch;
    return audio_play_sound(snd, o[$ "priority"] ?? 0, o[$ "loop"] ?? false, gain, 0, pitch);
}

/// @func sfxr_jitter_seed(seed)
/// @desc Starts the random numbers of sfxr_play's jitter from a seed (for replays and tests).
function sfxr_jitter_seed(seed) {
    __sfxr_state().jitter.s = __sfxr_seed_of(seed);
}

/// @func sfxr_last_play()
/// @desc The gain and pitch the last sfxr_play used: { gain, pitch }.
/// @returns {struct}
function sfxr_last_play() {
    var st = __sfxr_state();
    return { gain: st.last_gain, pitch: st.last_pitch };
}

// ---- waves: drawing and WAV files -----------------------------------------------------------------------------------

/// @func sfxr_wave_peaks(wave, columns)
/// @desc For drawing: the lowest and highest sample in each of `columns` equal parts, from -1 to 1. Returns an array of
/// columns * 2 numbers: low, high, low, high...
/// @returns {array}
function sfxr_wave_peaks(w, columns) {
    var out = array_create(columns * 2, 0), c, i, i0, i1, v, lo, hi, n = w.samples, b = w.buffer;
    if (n == 0 || b < 0) return out;
    for (c = 0; c < columns; c++) {
        i0 = floor(c * n / columns);
        i1 = max(i0 + 1, floor((c + 1) * n / columns));
        lo = 1;
        hi = -1;
        for (i = i0; i < i1; i++) {
            if (w.bits == 16) v = buffer_peek(b, i * 2, buffer_s16) / 32768;
            else v = (buffer_peek(b, i, buffer_u8) - 128) / 128;
            if (v < lo) lo = v;
            if (v > hi) hi = v;
        }
        out[c * 2] = lo;
        out[c * 2 + 1] = hi;
    }
    return out;
}

/// @func sfxr_wave_to_wav(wave)
/// @desc A new buffer holding the wave as a WAV file (RIFF, PCM, mono). Delete it when done.
/// @returns {Id.Buffer}
function sfxr_wave_to_wav(w) {
    var bps = w.bits / 8, data = w.samples * bps, b = buffer_create(44 + data, buffer_fixed, 1);
    buffer_write(b, buffer_u8, 82); buffer_write(b, buffer_u8, 73); buffer_write(b, buffer_u8, 70); buffer_write(b, buffer_u8, 70);
    buffer_write(b, buffer_u32, 36 + data);
    buffer_write(b, buffer_u8, 87); buffer_write(b, buffer_u8, 65); buffer_write(b, buffer_u8, 86); buffer_write(b, buffer_u8, 69);
    buffer_write(b, buffer_u8, 102); buffer_write(b, buffer_u8, 109); buffer_write(b, buffer_u8, 116); buffer_write(b, buffer_u8, 32);
    buffer_write(b, buffer_u32, 16);
    buffer_write(b, buffer_u16, 1);
    buffer_write(b, buffer_u16, 1);
    buffer_write(b, buffer_u32, w.sample_rate);
    buffer_write(b, buffer_u32, w.sample_rate * bps);
    buffer_write(b, buffer_u16, bps);
    buffer_write(b, buffer_u16, w.bits);
    buffer_write(b, buffer_u8, 100); buffer_write(b, buffer_u8, 97); buffer_write(b, buffer_u8, 116); buffer_write(b, buffer_u8, 97);
    buffer_write(b, buffer_u32, data);
    if (data > 0) buffer_copy(w.buffer, 0, data, b, 44);
    return b;
}

/// @func sfxr_wave_save_wav(wave, filename)
/// @desc Saves the wave as a WAV file.
function sfxr_wave_save_wav(w, filename) {
    var b = sfxr_wave_to_wav(w);
    buffer_save(b, filename);
    buffer_delete(b);
}

// ---- text: jsfxr's JSON and base58 ----------------------------------------------------------------------------------

/// @func sfxr_to_json(params)
/// @desc jsfxr's JSON text of the params (what JSON.stringify gives in jsfxr, number for number), on one line.
/// @returns {string}
function sfxr_to_json(p) {
    var q = sfxr_params_copy(p), names = sfxr_param_names(), s = "{\"oldParams\":true", i;
    for (i = 0; i < array_length(names); i++) s += ",\"" + names[i] + "\":" + __sfxr_num(q[$ names[i]]);
    return s + "}";
}

/// @func sfxr_from_json(text)
/// @desc Params from a JSON text such as jsfxr's (other fields are ignored, missing ones get jsfxr's defaults), or
/// undefined when it isn't such a text. Numbers are read exactly, the same on every platform.
/// @returns {struct} params
function sfxr_from_json(text) {
    var o = __sfxr_parse_flat_json(text);
    if (is_undefined(o)) return undefined;
    return sfxr_params_copy(o);
}

/// @func sfxr_to_b58(params)
/// @desc jsfxr's short base58 text (as in its URLs after #). It holds the 23 synth parameters as 32-bit floats, but not
/// sound_vol, sample_rate and sample_size: loading it gives volume 0.5, 44100 Hz, 8 bits, as in jsfxr.
/// @returns {string}
function sfxr_to_b58(p) {
    var q = sfxr_params_copy(p), names = sfxr_param_names(), bytes = [], i, v;
    var eps = math_get_epsilon();
    math_set_epsilon(__sfxr_no_eps());
    array_push(bytes, floor(q.wave_type) & 255);
    for (i = 1; i < 23; i++) {
        v = __sfxr_f32_bits(q[$ names[i]]);
        array_push(bytes, v & 255);
        array_push(bytes, (v >> 8) & 255);
        array_push(bytes, (v >> 16) & 255);
        array_push(bytes, (v >> 24) & 255);
    }
    math_set_epsilon(eps);
    return __sfxr_b58_encode(bytes);
}

/// @func sfxr_from_b58(text)
/// @desc Params from jsfxr's base58 text (a leading # is fine), or undefined.
/// @returns {struct} params
function sfxr_from_b58(text) {
    text = string_trim(string(text));
    if (string_char_at(text, 1) == "#") text = string_delete(text, 1, 1);
    var bytes = __sfxr_b58_decode(text);
    if (is_undefined(bytes) || array_length(bytes) == 0) return undefined;
    var p = sfxr_params_create(), names = sfxr_param_names(), i, o, v, k;
    p.wave_type = bytes[0];
    for (i = 1; i < 23; i++) {
        o = (i - 1) * 4 + 1;
        v = 0;
        for (k = 3; k >= 0; k--) v = v * 256 + ((o + k < array_length(bytes)) ? bytes[o + k] : 0);
        v = __sfxr_f32_value(v);
        p[$ names[i]] = (is_nan(v) || is_infinity(v)) ? 0 : v;
    }
    return p;
}

/// @func sfxr_from_text(text)
/// @desc Params from either jsfxr text: JSON ({...}) or base58 (also a whole jsfxr link: the part after the last #).
/// @returns {struct} params, or undefined
function sfxr_from_text(text) {
    text = string_trim(string(text));
    if (string_char_at(text, 1) == "{") return sfxr_from_json(text);
    var k = string_last_pos("#", text);
    if (k > 0) text = string_delete(text, 1, k);
    return sfxr_from_b58(text);
}

/// @func sfxr_save(params, filename)
/// @desc Saves the params as jsfxr's JSON text.
function sfxr_save(p, filename) {
    var f = file_text_open_write(filename);
    if (f < 0) return false;
    file_text_write_string(f, sfxr_to_json(p));
    file_text_close(f);
    return true;
}

/// @func sfxr_load(filename)
/// @desc Params from a file of jsfxr's JSON or base58 text, or undefined.
/// @returns {struct} params
function sfxr_load(filename) {
    if (!file_exists(filename)) return undefined;
    var f = file_text_open_read(filename), s = "";
    if (f < 0) return undefined;
    while (!file_text_eof(f)) {
        s += file_text_read_string(f);
        file_text_readln(f);
    }
    file_text_close(f);
    return sfxr_from_text(s);
}

// ---- 32-bit floats as jsfxr writes them ---------------------------------------------------------------------------

/// jsfxr's floatToNumber, done exactly: sign, exponent, and the mantissa cut (not rounded) to 23 bits. jsfxr writes
/// numbers below 2^-126 as infinity; here they are 0.
function __sfxr_f32_bits(f) {
    if (is_nan(f)) return 255 * 8388608 + 4919;
    var s = (f < 0) ? 2147483648 : 0, a = abs(f), e = 0;
    if (a == 0) return s;
    while (a >= 2) {
        a = a / 2;
        e++;
        if (e > 127) return s + 255 * 8388608;
    }
    while (a < 1) {
        a = a * 2;
        e--;
        if (e < -126) return s;
    }
    return s + (e + 127) * 8388608 + (floor(a * 8388608) mod 8388608);
}

/// jsfxr's numberToFloat (its handling of tiny numbers included).
function __sfxr_f32_value(b) {
    var sg = (b >= 2147483648) ? -1 : 1;
    b = b mod 2147483648;
    var e = floor(b / 8388608) - 127, m = b mod 8388608;
    if (e == 128) return (m != 0) ? NaN : sg * infinity;
    if (e == -127) {
        if (m == 0) return 0;
        e = -126;
        m = m / 4194304;
    } else m = (m + 8388608) / 8388608;
    return sg * m * __sfxr_pow2(e);
}

function __sfxr_pow2(e) {
    var r = 1;
    repeat (max(0, e)) r *= 2;
    repeat (max(0, -e)) r /= 2;
    return r;
}

// ---- base58, as jsfxr's -----------------------------------------------------------------------------------------------

function __sfxr_b58_encode(bytes) {
    var A = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz", d = [], s = "", i, j = 0, c, n;
    for (i = 0; i < array_length(bytes); i++) {
        j = 0;
        c = bytes[i];
        if (c == 0 && string_length(s) == i) s += "1";
        while (j < array_length(d) || c != 0) {
            n = (j < array_length(d)) ? d[j] * 256 + c : c;
            c = floor(n / 58);
            if (j < array_length(d)) d[j] = n mod 58;
            else array_push(d, n mod 58);
            j++;
        }
    }
    for (j = array_length(d) - 1; j >= 0; j--) s += string_char_at(A, d[j] + 1);
    return s;
}

function __sfxr_b58_decode(text) {
    var A = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz", d = [], b = [], i, j, c, n;
    var len = string_length(text);
    for (i = 0; i < len; i++) {
        j = 0;
        c = string_pos(string_char_at(text, i + 1), A) - 1;
        if (c < 0) return undefined;
        if (c == 0 && array_length(b) == i) array_push(b, 0);
        while (j < array_length(d) || c != 0) {
            n = (j < array_length(d)) ? d[j] * 58 + c : c;
            c = n >> 8;
            if (j < array_length(d)) d[j] = n mod 256;
            else array_push(d, n mod 256);
            j++;
        }
    }
    for (j = array_length(d) - 1; j >= 0; j--) array_push(b, d[j]);
    return b;
}

// ---- exact numbers in text --------------------------------------------------------------------------------------------
// GameMaker's own string() and real() don't write and read every double the same way on every platform. These do, with
// whole-number arithmetic: a number becomes the shortest text that reads back as exactly that number (what JavaScript
// writes), and a text becomes the closest double.

/// Big whole numbers: arrays of base-10^7 digits, lowest first.
function __sfxr_big(xv) {
    var b = [], q;
    if (xv == 0) return [0];
    while (xv > 0) {
        q = __sfxr_div7(xv);
        array_push(b, xv - q * 10000000);
        xv = q;
    }
    return b;
}

/// floor(v / 10^7) for a whole number 0 <= v < 2^53, exactly: the division alone can round up
/// to the next whole number near 2^53.
function __sfxr_div7(v) {
    var q = floor(v / 10000000), r = v - q * 10000000;
    while (r < 0) {
        q--;
        r += 10000000;
    }
    while (r >= 10000000) {
        q++;
        r -= 10000000;
    }
    return q;
}

function __sfxr_big_mul(b, f) {
    var c = 0, n = array_length(b), i, v;
    for (i = 0; i < n; i++) {
        v = b[i] * f + c;
        c = __sfxr_div7(v);
        b[i] = v - c * 10000000;
    }
    while (c > 0) {
        v = __sfxr_div7(c);
        array_push(b, c - v * 10000000);
        c = v;
    }
    return b;
}

/// b times f^n, f being 2 or 10.
function __sfxr_big_mul_pow(b, f, n) {
    var step = (f == 2) ? 1048576 : 1000000, k = (f == 2) ? 20 : 6;
    while (n >= k) {
        b = __sfxr_big_mul(b, step);
        n -= k;
    }
    repeat (n) b = __sfxr_big_mul(b, f);
    return b;
}

function __sfxr_big_add(b, k) {
    // k is -2 to 2; b stays >= 0
    var i = 0, v;
    b[0] += k;
    while (b[i] < 0 || b[i] >= 10000000) {
        v = (b[i] < 0) ? -1 : 1;
        b[i] -= v * 10000000;
        if (i + 1 >= array_length(b)) array_push(b, 0);
        b[i + 1] += v;
        i++;
    }
    return b;
}

function __sfxr_big_cmp(a, b) {
    var na = array_length(a), nb = array_length(b), i;
    while (na > 1 && a[na - 1] == 0) na--;
    while (nb > 1 && b[nb - 1] == 0) nb--;
    if (na != nb) return (na < nb) ? -1 : 1;
    for (i = na - 1; i >= 0; i--) if (a[i] != b[i]) return (a[i] < b[i]) ? -1 : 1;
    return 0;
}

function __sfxr_big_from_digits(s) {
    var b = [], n = string_length(s), k;
    while (n > 0) {
        k = max(1, n - 6);
        array_push(b, real(string_copy(s, k, n - k + 1)));
        n = k - 1;
    }
    if (array_length(b) == 0) b = [0];
    return b;
}

function __sfxr_big_digits(b) {
    var n = array_length(b), s, i, t;
    while (n > 1 && b[n - 1] == 0) n--;
    s = string(b[n - 1]);
    for (i = n - 2; i >= 0; i--) {
        t = string(b[i]);
        s += string_repeat("0", 7 - string_length(t)) + t;
    }
    return s;
}

/// Compares digits * 10^e10 with X * 2^e2 (X a big number): -1, 0 or 1.
function __sfxr_cmp_dec_bin(digits, e10, X, e2) {
    var a = __sfxr_big_from_digits(digits), b = array_create(array_length(X)), i;
    for (i = 0; i < array_length(X); i++) b[i] = X[i];
    if (e10 >= 0) a = __sfxr_big_mul_pow(a, 10, e10);
    else b = __sfxr_big_mul_pow(b, 10, -e10);
    if (e2 >= 0) b = __sfxr_big_mul_pow(b, 2, e2);
    else a = __sfxr_big_mul_pow(a, 2, -e2);
    return __sfxr_big_cmp(a, b);
}

/// a = m * 2^e with m a whole number in [2^52, 2^53) (or smaller for tiny numbers). a > 0.
function __sfxr_frexp(a) {
    // GameMaker's epsilon is never below 2^-1074, so a tiny number compares equal to 0:
    // scale tiny numbers up first (exact)
    var e = 0, sh = 0;
    if (a < __sfxr_pow2(-900)) {
        a *= __sfxr_pow2(200);
        sh = 200;
    }
    while (a >= 9007199254740992) {
        a = a / 2;
        e++;
    }
    while (a != floor(a)) {
        a = a * 2;
        e--;
    }
    while (a < 4503599627370496 && e - sh > -1074) {
        a = a * 2;
        e--;
    }
    return [a, e - sh];
}

/// The halfway points to the neighbours of m * 2^e, as [low X, low e2, high X, high e2, ties belong to m].
function __sfxr_bounds(m, e) {
    var lo, le;
    if (m == 4503599627370496 && e > -1074) {
        lo = __sfxr_big_add(__sfxr_big_mul(__sfxr_big(m), 4), -1);
        le = e - 2;
    } else {
        lo = __sfxr_big_add(__sfxr_big_mul(__sfxr_big(m), 2), -1);
        le = e - 1;
    }
    var hi = __sfxr_big_add(__sfxr_big_mul(__sfxr_big(m), 2), 1);
    return [lo, le, hi, e - 1, (m mod 2) == 0];
}

/// True when digits * 10^e10 reads back as m * 2^e.
function __sfxr_reads_as(digits, e10, bd) {
    var c1 = __sfxr_cmp_dec_bin(digits, e10, bd[0], bd[1]);
    if (c1 < 0 || (c1 == 0 && !bd[4])) return false;
    var c2 = __sfxr_cmp_dec_bin(digits, e10, bd[2], bd[3]);
    return c2 < 0 || (c2 == 0 && bd[4]);
}

/// Adds 1 to the last digit of a digit string.
function __sfxr_digits_inc(s) {
    var i = string_length(s), c;
    while (i >= 1) {
        c = ord(string_char_at(s, i)) - 48;
        if (c < 9) return string_copy(s, 1, i - 1) + chr(48 + c + 1) + string_repeat("0", string_length(s) - i);
        i--;
    }
    return "1" + string_repeat("0", string_length(s));
}

/// About digits * 10^e10, as a double (a few ulps off at most).
/// 10^22, the largest power of ten a double holds exactly (a literal that big may not compile as one).
function __sfxr_p22() {
    static v = 100000000000 * 100000000000;
    return v;
}

function __sfxr_approx(digits, e10) {
    var g = 0, j, n = string_length(digits), p10 = 1;
    for (j = 1; j <= n; j++) g = g * 10 + ord(string_char_at(digits, j)) - 48;
    while (e10 > 22) {
        g *= __sfxr_p22();
        e10 -= 22;
    }
    while (e10 < -22) {
        g /= __sfxr_p22();
        e10 += 22;
    }
    repeat (abs(e10)) p10 *= 10;
    return (e10 >= 0) ? g * p10 : g / p10;
}

/// The shortest text that reads back as exactly v, written as JavaScript writes numbers.
function __sfxr_num(v) {
    var eps = math_get_epsilon();
    math_set_epsilon(__sfxr_no_eps());
    var r = __sfxr_num_exact(v);
    math_set_epsilon(eps);
    return r;
}

function __sfxr_num_exact(v) {
    if (is_nan(v) || is_infinity(v) || v * 1048576 == 0) return "0";
    var neg = v * 1048576 < 0, a = abs(v), digits, e10;
    if (a >= 1 && a == floor(a) && a < 9007199254740992) {
        digits = __sfxr_big_digits(__sfxr_big(a));
        e10 = 0;
    } else {
        var fe = __sfxr_frexp(a), m = fe[0], e = fe[1], bd = __sfxr_bounds(m, e);
        // the exact digits of a: m * 5^-e / 10^-e (e < 0 here, or a is a whole number above 2^53)
        var exact, ee;
        if (e >= 0) {
            exact = __sfxr_big_digits(__sfxr_big_mul_pow(__sfxr_big(m), 2, e));
            ee = 0;
        } else {
            var b5 = __sfxr_big(m);
            repeat (-e) b5 = __sfxr_big_mul(b5, 5);
            exact = __sfxr_big_digits(b5);
            ee = e;
        }
        var L = string_length(exact), p, dn, up, rest, half, best = "", bexp = 0, okd, oku, cmp;
        for (p = 1; p <= 17 && p <= L; p++) {
            dn = string_copy(exact, 1, p);
            // a quick look with doubles first: only a candidate within about 500 ulps of a can read back as a
            if (a > __sfxr_pow2(-900) && abs(__sfxr_approx(dn, ee + L - p) - a) > a * 0.0000000000001 && abs(__sfxr_approx(__sfxr_digits_inc(dn), ee + L - p) - a) > a * 0.0000000000001) continue;
            rest = string_delete(exact, 1, p);
            up = __sfxr_digits_inc(dn);
            okd = __sfxr_reads_as(dn, ee + L - p, bd);
            oku = __sfxr_reads_as(up, ee + L - p, bd);
            if (!okd && !oku) continue;
            if (okd && oku) {
                // the closer one; on a tie the even one
                half = "5" + string_repeat("0", string_length(rest) - 1);
                cmp = (rest < half) ? -1 : ((rest > half) ? 1 : 0);
                if (cmp < 0) okd = true;
                else if (cmp > 0) okd = false;
                else okd = ((ord(string_char_at(dn, p)) - 48) mod 2) == 0;
            }
            best = okd ? dn : up;
            bexp = ee + L - p;
            break;
        }
        if (best == "") {
            best = exact;
            bexp = ee;
        }
        digits = best;
        e10 = bexp;
    }
    // no trailing zeros in the digits
    while (string_length(digits) > 1 && string_char_at(digits, string_length(digits)) == "0") {
        digits = string_copy(digits, 1, string_length(digits) - 1);
        e10++;
    }
    var k = string_length(digits), n = k + e10, s;
    if (k <= n && n <= 21) s = digits + string_repeat("0", n - k);
    else if (0 < n && n <= 21) s = string_copy(digits, 1, n) + "." + string_delete(digits, 1, n);
    else if (-6 < n && n <= 0) s = "0." + string_repeat("0", -n) + digits;
    else {
        var xp = n - 1;
        s = string_char_at(digits, 1) + ((k > 1) ? "." + string_delete(digits, 1, 1) : "") + "e" + ((xp >= 0) ? "+" : "-") + string(abs(xp));
    }
    return neg ? "-" + s : s;
}

/// The double closest to a decimal text (JSON number syntax), the same on every platform. Bad text: NaN.
function __sfxr_parse_num(text) {
    var eps = math_get_epsilon();
    math_set_epsilon(__sfxr_no_eps());
    var r = __sfxr_parse_num_exact(string_trim(text));
    math_set_epsilon(eps);
    return r;
}

function __sfxr_parse_num_exact(t) {
    var i = 1, n = string_length(t), neg = false, digits = "", e10 = 0, c, ex = 0, exneg = false, seen = false;
    if (i <= n && (string_char_at(t, i) == "-" || string_char_at(t, i) == "+")) {
        neg = string_char_at(t, i) == "-";
        i++;
    }
    while (i <= n) {
        c = string_char_at(t, i);
        if (c >= "0" && c <= "9") {
            digits += c;
            seen = true;
        } else break;
        i++;
    }
    if (i <= n && string_char_at(t, i) == ".") {
        i++;
        while (i <= n) {
            c = string_char_at(t, i);
            if (c >= "0" && c <= "9") {
                digits += c;
                e10--;
                seen = true;
            } else break;
            i++;
        }
    }
    if (!seen) return NaN;
    if (i <= n && (string_char_at(t, i) == "e" || string_char_at(t, i) == "E")) {
        i++;
        if (i <= n && (string_char_at(t, i) == "-" || string_char_at(t, i) == "+")) {
            exneg = string_char_at(t, i) == "-";
            i++;
        }
        seen = false;
        while (i <= n) {
            c = string_char_at(t, i);
            if (c >= "0" && c <= "9") {
                ex = ex * 10 + ord(c) - 48;
                seen = true;
            } else break;
            i++;
        }
        if (!seen) return NaN;
        e10 += exneg ? -ex : ex;
    }
    if (i <= n) return NaN;
    while (string_length(digits) > 1 && string_char_at(digits, 1) == "0") digits = string_delete(digits, 1, 1);
    while (string_length(digits) > 1 && string_char_at(digits, string_length(digits)) == "0") {
        digits = string_copy(digits, 1, string_length(digits) - 1);
        e10++;
    }
    if (digits == "0" || digits == "") return neg ? -0 : 0;
    if (string_length(digits) + e10 > 309) return neg ? -infinity : infinity;
    if (string_length(digits) + e10 < -330) return 0;
    // a first guess from at most 17 digits and one division by an exact power of ten (a few ulps off),
    // then the exact check moves it to the right double
    var k = min(17, string_length(digits)), g = 0, j;
    for (j = 1; j <= k; j++) g = g * 10 + ord(string_char_at(digits, j)) - 48;
    var sc = e10 + string_length(digits) - k, p10 = 1;
    while (sc > 22) {
        g *= __sfxr_p22();
        sc -= 22;
    }
    while (sc < -22) {
        g /= __sfxr_p22();
        sc += 22;
    }
    repeat (abs(sc)) p10 *= 10;
    if (sc > 0) g *= p10;
    else if (sc < 0) g /= p10;
    if (g * 1048576 == 0) g = __sfxr_pow2(-1074);
    var tries, fe, m, e, bd, c1, c2;
    for (tries = 0; tries < 200; tries++) {
        fe = __sfxr_frexp(g);
        m = fe[0];
        e = fe[1];
        bd = __sfxr_bounds(m, e);
        c1 = __sfxr_cmp_dec_bin(digits, e10, bd[0], bd[1]);
        if (c1 < 0 || (c1 == 0 && !bd[4])) {
            // below: the next double down
            if (m == 4503599627370496 && e > -1074) g = (9007199254740991) * __sfxr_pow2(e - 1);
            else g = (m - 1) * __sfxr_pow2(e);
            continue;
        }
        c2 = __sfxr_cmp_dec_bin(digits, e10, bd[2], bd[3]);
        if (c2 > 0 || (c2 == 0 && !bd[4])) {
            if (m == 9007199254740991) g = 4503599627370496 * __sfxr_pow2(e + 1);
            else g = (m + 1) * __sfxr_pow2(e);
            continue;
        }
        break;
    }
    return neg ? -g : g;
}

/// A flat JSON object of numbers, true/false/null and strings: a struct, or undefined.
function __sfxr_parse_flat_json(text) {
    var t = string(text), n = string_byte_length(t), i = 1, o = {}, key, c, s, start;
    var skip = function(t, i, n) {
        while (i <= n) {
            var c = string_byte_at(t, i);
            if (c != 32 && c != 9 && c != 10 && c != 13) break;
            i++;
        }
        return i;
    };
    i = skip(t, i, n);
    if (i > n || string_byte_at(t, i) != 123) return undefined;  // {
    i = skip(t, i + 1, n);
    if (i <= n && string_byte_at(t, i) == 125) return o;  // }
    while (i <= n) {
        if (string_byte_at(t, i) != 34) return undefined;  // "
        start = i + 1;
        i = start;
        while (i <= n && string_byte_at(t, i) != 34) i += (string_byte_at(t, i) == 92) ? 2 : 1;
        if (i > n) return undefined;
        key = string_copy(t, start, i - start);
        i = skip(t, i + 1, n);
        if (i > n || string_byte_at(t, i) != 58) return undefined;  // :
        i = skip(t, i + 1, n);
        if (i > n) return undefined;
        c = string_byte_at(t, i);
        if (c == 34) {
            start = i + 1;
            i = start;
            while (i <= n && string_byte_at(t, i) != 34) i += (string_byte_at(t, i) == 92) ? 2 : 1;
            if (i > n) return undefined;
            o[$ key] = string_copy(t, start, i - start);
            i++;
        } else if (c == 123 || c == 91) {
            return undefined;
        } else {
            start = i;
            while (i <= n) {
                c = string_byte_at(t, i);
                if (c == 44 || c == 125 || c == 32 || c == 9 || c == 10 || c == 13) break;
                i++;
            }
            s = string_copy(t, start, i - start);
            if (s == "true") o[$ key] = true;
            else if (s == "false") o[$ key] = false;
            else if (s == "null") o[$ key] = undefined;
            else {
                var v = __sfxr_parse_num(s);
                if (is_nan(v)) return undefined;
                o[$ key] = v;
            }
        }
        i = skip(t, i, n);
        if (i > n) return undefined;
        c = string_byte_at(t, i);
        if (c == 125) return o;
        if (c != 44) return undefined;
        i = skip(t, i + 1, n);
    }
    return undefined;
}
