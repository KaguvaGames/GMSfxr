/* GMSfxr for HTML5: the synth in plain JavaScript, so sounds render as fast on the web as with the native extension
 * elsewhere. The same operations in the same order as __sfxr_job_run in GMSfxr_main.gml and src/core/sfxr_core.cpp, on
 * the same IEEE doubles, so it writes the same bytes (the self-test checks that).
 * gmsfxr_web_render(params) takes base64 of 28 little-endian doubles (the 26 parameters in jsfxr's order, the seed, the
 * most samples) and returns "samples clipped truncated;" followed by base64 of the samples, or "" on bad input.
 * gmsfxr_web_render("?") returns "ok". */
var gmsfxr_web = (function () {
    var PI = 3.141592653589793;
    function dsin(x) {
        var two = PI * 2, half = PI / 2;
        var k = Math.floor(x / two + 0.5);
        var r = x - k * two;
        if (r > half) r = PI - r;
        else if (r < -half) r = -PI - r;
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
    function dexp(x) {
        var k = 0;
        while (x > 0.5 || x < -0.5) { x = x / 2; k++; }
        var term = 1, sum = 1;
        for (var n = 1; n <= 20; n++) { term = term * x / n; sum = sum + term; }
        while (k > 0) { sum = sum * sum; k--; }
        return sum;
    }
    var rs = 0;
    function nextRand() {
        rs = (rs * 1664525 + 1013904223) % 4294967296;
        return rs / 4294967296;
    }
    function initRepeat(p, r) {
        r.period = 100 / (p[5] * p[5] + 0.001);
        r.periodMax = 100 / (p[6] * p[6] + 0.001);
        r.cut = p[6] > 0;
        r.pmult = 1 - p[7] * p[7] * p[7] * 0.01;
        r.pmslide = -(p[8] * p[8] * p[8]) * 0.000001;
        r.duty = 0.5 - p[13] * 0.5;
        r.dslide = -p[14] * 0.00005;
        if (p[11] >= 0) r.arpmul = 1 - p[11] * p[11] * 0.9;
        else r.arpmul = 1 + p[11] * p[11] * 10;
        var q = 1 - p[12];
        r.arptime = Math.floor(q * q * 20000 + 32);
        if (p[12] == 1) r.arptime = 0;
    }
    var fb = new Float64Array(1024);
    function render(p, seed, maxOut, out) {
        // p: wave_type, env_attack, env_sustain, env_punch, env_decay, base_freq, freq_limit, freq_ramp, freq_dramp,
        // vib_strength, vib_speed, arp_mod, arp_speed, duty, duty_ramp, repeat_speed, pha_offset, pha_ramp, lpf_freq,
        // lpf_ramp, lpf_resonance, hpf_freq, hpf_ramp, sound_vol, sample_rate, sample_size
        rs = Math.floor(Math.abs(seed)) % 4294967296;
        var rp = {};
        initRepeat(p, rp);
        var wave = Math.floor(p[0]);
        if (wave < 0) wave = 0;
        if (wave > 3) wave = 3;
        var fltw = p[18] * p[18] * p[18] * 0.1;
        var lpon = p[18] != 1;
        var fltw_d = 1 + p[19] * 0.0001;
        var fltdmp = 5 / (1 + p[20] * p[20] * 20) * (0.01 + fltw);
        if (fltdmp > 0.8) fltdmp = 0.8;
        var flthp = p[21] * p[21] * 0.1;
        var flthp_d = 1 + p[22] * 0.0003;
        var vibspeed = p[10] * p[10] * 0.01;
        var vibamp = p[9] * 0.5;
        var len = [Math.floor(p[1] * p[1] * 100000), Math.floor(p[2] * p[2] * 100000), Math.floor(p[4] * p[4] * 100000)];
        var punch = p[3];
        var foff = p[16] * p[16] * 1020;
        if (p[16] < 0) foff = -foff;
        var fslide = p[17] * p[17] * 1;
        if (p[17] < 0) fslide = -fslide;
        var rq = 1 - p[15];
        var reptime = Math.floor(rq * rq * 20000 + 32);
        if (p[15] == 0) reptime = 0;
        var gain = dexp(p[23]) - 1;
        var bits16 = p[25] == 16;
        var noise = new Float64Array(32), i, k;
        for (i = 0; i < 32; i++) noise[i] = nextRand() * 2 - 1;
        fb.fill(0);
        var fltp = 0, fltdp = 0, fltphp = 0, vphase = 0, elapsed = 0, since = 0, ssum = 0, phase = 0, stage = 0, ipp = 0;
        var summands = Math.floor(44100 / p[24]);
        if (summands < 1) summands = 1;
        var nsum = 0, t = 0, nanp = false, count = 0, clipped = 0, truncated = 0, bps = bits16 ? 2 : 1, outBytes = out.length;
        for (;;) {
            if (reptime != 0) {
                since++;
                if (since >= reptime) { since = 0; initRepeat(p, rp); }
            }
            if (rp.arptime != 0 && t >= rp.arptime) { rp.arptime = 0; rp.period *= rp.arpmul; }
            rp.pmult += rp.pmslide;
            rp.period *= rp.pmult;
            if (rp.period > rp.periodMax) {
                rp.period = rp.periodMax;
                if (rp.cut) break;
            }
            var rfperiod = rp.period;
            if (vibamp > 0) {
                vphase += vibspeed;
                rfperiod = rp.period * (1 + dsin(vphase) * vibamp);
            }
            var iperiod = Math.floor(rfperiod);
            if (iperiod < 8) iperiod = 8;
            if (iperiod > 4.0e18) iperiod = 4.0e18;
            rp.duty += rp.dslide;
            if (rp.duty < 0) rp.duty = 0;
            if (rp.duty > 0.5) rp.duty = 0.5;
            var ln = len[stage];
            elapsed++;
            if (elapsed > ln) {
                elapsed = 0;
                stage++;
                if (stage > 2) break;
                ln = len[stage];
            }
            var env;
            if (ln == 0) { nanp = true; env = 0; }
            else {
                var envf = elapsed / ln;
                if (stage == 0) env = envf;
                else if (stage == 1) env = 1 + (1 - envf) * 2 * punch;
                else env = 1 - envf;
            }
            foff += fslide;
            var fph = Math.abs(Math.floor(foff));
            if (fph > 1023) fph = 1023;
            var iphase = fph;
            if (flthp_d != 0) {
                flthp *= flthp_d;
                if (flthp < 0.00001) flthp = 0.00001;
                if (flthp > 0.1) flthp = 0.1;
            }
            var sample = 0;
            for (var si = 0; si < 8; si++) {
                var sub;
                phase++;
                if (phase >= iperiod) {
                    phase = phase % iperiod;
                    if (wave == 3) for (k = 0; k < 32; k++) noise[k] = nextRand() * 2 - 1;
                }
                var fp = phase / iperiod;
                if (wave == 0) sub = (fp < rp.duty) ? 0.5 : -0.5;
                else if (wave == 1) {
                    if (fp < rp.duty) sub = -1 + 2 * fp / rp.duty;
                    else sub = 1 - 2 * (fp - rp.duty) / (1 - rp.duty);
                } else if (wave == 2) sub = dsin(fp * 2 * PI);
                else sub = noise[Math.floor(phase * 32 / iperiod)];
                var pp = fltp;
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
                var at = count * bps;
                if (at + bps > outBytes) return null;
                var v = 0;
                if (!bits16) {
                    if (!nanp) {
                        v = Math.floor((sample + 1) * 128);
                        if (v > 255) { v = 255; clipped++; }
                        else if (v < 0) { v = 0; clipped++; }
                    }
                    out[at] = v;
                } else {
                    if (!nanp) {
                        v = Math.floor(sample * 32768);
                        if (v >= 32768) { v = 32767; clipped++; }
                        else if (v < -32768) { v = -32768; clipped++; }
                    }
                    out[at] = v & 255;
                    out[at + 1] = (v >> 8) & 255;
                }
                nanp = false;
                count++;
                if (count >= maxOut) { truncated = 1; break; }
            }
            t++;
        }
        return [count, clipped, truncated];
    }
    function fromBase64(s) {
        var bin = atob(s), a = new Uint8Array(bin.length);
        for (var i = 0; i < bin.length; i++) a[i] = bin.charCodeAt(i);
        return a;
    }
    function toBase64(a, n) {
        var parts = [], step = 0x8000;
        for (var i = 0; i < n; i += step) parts.push(String.fromCharCode.apply(null, a.subarray(i, Math.min(n, i + step))));
        return btoa(parts.join(""));
    }
    return {
        render: function (b64) {
            if (b64 === "?") return "ok";
            try {
                var bytes = fromBase64(String(b64));
                if (bytes.length < 28 * 8) return "";
                var dv = new DataView(bytes.buffer), p = new Array(26), i;
                for (i = 0; i < 26; i++) p[i] = dv.getFloat64(i * 8, true);
                var seed = dv.getFloat64(26 * 8, true), maxOut = dv.getFloat64(27 * 8, true);
                if (!(maxOut >= 0)) return "";
                var bps = (p[25] == 16) ? 2 : 1, out = new Uint8Array(Math.max(1, Math.ceil(maxOut) * bps));
                var r = render(p, seed, maxOut, out);
                if (r === null) return "";
                return r[0] + " " + r[1] + " " + r[2] + ";" + toBase64(out, r[0] * bps);
            } catch (e) {
                return "";
            }
        }
    };
})();

function gmsfxr_web_render(b64) { return gmsfxr_web.render(b64); }

// Two faults of GameMaker's HTML5 runner (seen in 2024.14, and in the source of 2026.1) put right, for every sound of audio_create_buffer_sound:
// 1. The sound made after an audio_free_buffer_sound is silent. It gets the number of a playing sound (300000 and more) in place of its own
//    (100000 and more), and its samples are stored under that number, where nobody looks. It can't be freed either: after 128 such there are no
//    more sounds. Here the samples go to the first place without any, and the sound gets that place's number.
// 2. 16-bit samples are read as v / 32768 - 1: the sound is moved down by 1 and its lower half is cut off. Here 1 is added.
// A runner without these faults is left alone.
(function () {
    var mark = '__gm_buffer_sounds_fixed', text = 'audio_create_buffer_sound - ' + 'unhandled _bufferFormat'; // in two parts: this script must not find itself
    if (window[mark]) return; // another extension did it
    window[mark] = true;
    function find(fits) { // the runner's names are different in every game
        var names = Object.getOwnPropertyNames(window);
        for (var i = 0; i < names.length; i++) {
            var p = Object.getOwnPropertyDescriptor(window, names[i]);
            if (p && p.writable && p.value && fits(p.value)) return names[i];
        }
        return null;
    }
    function lost(what) {
        console.warn('Buffer sounds: ' + what + ' was not found in GameMaker\'s script (is it wrapped or changed by another tool?). '
            + 'Sounds made after audio_free_buffer_sound can be silent, and 16-bit ones distorted.');
    }
    var name = find(function (v) { return typeof v === 'function' && v.length === 6 && Function.prototype.toString.call(v).indexOf(text) >= 0; });
    if (name === null) { lost('audio_create_buffer_sound'); return; }
    var create = window[name], sounds = null, moved = 0; // moved: 1 = this runner has fault 2, -1 = it has not, 0 = not known yet
    function up(b) {
        var c, i, d, low = 0, high = -2;
        if (moved === 0) {
            for (c = 0; c < b.numberOfChannels; c++) for (d = b.getChannelData(c), i = 0; i < d.length; i++) { if (d[i] < low) low = d[i]; if (d[i] > high) high = d[i]; }
            if (high >= 0) moved = -1; else if (low < -1) moved = 1; // from -1 to below 0 can be both: more likely silence moved down
        }
        if (moved >= 0) for (c = 0; c < b.numberOfChannels; c++) for (d = b.getChannelData(c), i = 0; i < d.length; i++) d[i] += 1;
    }
    window[name] = function (buffer, format) {
        var Real = window.AudioBuffer, made = null, id;
        window.AudioBuffer = function (options) { return made = new Real(options); };
        window.AudioBuffer.prototype = Real.prototype;
        try { id = create.apply(this, arguments); } finally { window.AudioBuffer = Real; }
        if (made === null) return id;
        if (id >= 300000) {
            var at = id - 100000, i = 0, list = sounds === null ? find(function (v) { return Array.isArray(v) && v[at] && v[at].buffer === made; }) : '';
            if (list === null) { window[name] = create; lost('the list of sounds'); return id; }
            if (list !== '') sounds = window[list];
            while (i < at && sounds[i]) i++;
            if (i < at) { sounds[i] = sounds[at]; delete sounds[at]; }
            id = 100000 + i;
        }
        if (Number(format) === 4) up(made); // buffer_s16
        return id;
    };
})();
