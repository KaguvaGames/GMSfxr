// The self-test of GMSfxr. It runs with GMSFXR_AUTOTEST=1, the argument -autotest, ?autotest=1 in a browser, or the
// word autotest in an included file demo_switches.txt. The log (gmsfxr_log.txt) ends with RESULT=PASS or RESULT=FAIL;
// in a browser it is sent to the test server. "SUM" lines are checksums that must be the same on every platform, and
// the render checks compare every sample with jsfxr's (scr_expected, from tools/ref/make_expected.js).
// No sound is heard: the master gain is 0 the whole time, and the few plays have gain 0 too.

function test_web() {
    return os_browser != browser_not_a_browser;
}

function test_log(line) {
    array_push(global.test.lines, line);
    show_debug_message("[gmsfxr] " + line);
    if (test_web()) return;
    var f = file_text_open_append("gmsfxr_log.txt");  // at once: a crash must not take the log with it
    file_text_write_string(f, line);
    file_text_writeln(f);
    file_text_close(f);
}

function test_ok(good, what) {
    if (good) {
        global.test.pass++;
        return true;
    }
    global.test.fail++;
    if (global.test.fail <= 80) test_log("FAIL " + global.test.title + ": " + what);
    return false;
}

/// v below limit, compared exactly (GameMaker's epsilon makes 2e-15 < 1e-12 false otherwise).
function test_below(v, limit, what) {
    var e = math_get_epsilon();
    math_set_epsilon(__sfxr_no_eps());
    var good = v < limit;
    math_set_epsilon(e);
    return test_ok(good, what + ": " + string_format(v, 1, 20));
}

function test_same(a, b, what) {
    return test_ok(typeof(a) == typeof(b) && a == b, what + ": " + string(a) + " (" + typeof(a) + "), expected " + string(b) + " (" + typeof(b) + ")");
}

/// Two sums over bytes 0-255, as 16 hex digits. Only + * mod on whole numbers below 2^53: the same everywhere.
function test_hash_buffer(b, n) {
    var h1 = 5381, h2 = 7, i, c;
    for (i = 0; i < n; i++) {
        c = buffer_peek(b, i, buffer_u8);
        h1 = (h1 * 33 + c) mod 4294967296;
        h2 = (h2 * 131 + c + 1) mod 2147483647;
    }
    return test_hex(h1, 8) + test_hex(h2, 8);
}

function test_hash(text) {
    var n = string_byte_length(text), b = buffer_create(n + 1, buffer_fixed, 1);
    buffer_write(b, buffer_text, text);
    var h = test_hash_buffer(b, n);
    buffer_delete(b);
    return h;
}

function test_hex(v, digits) {
    var s = "";
    repeat (digits) {
        s = string_char_at("0123456789abcdef", (v mod 16) + 1) + s;
        v = floor(v / 16);
    }
    return s;
}

/// A checksum line: the same text must give the same line on every platform.
function test_sum(name, text) {
    var h = test_hash(text);
    array_push(global.test.sums, name + " " + h);
    test_log("SUM " + name + " " + h + " (" + string(string_length(text)) + " chars)");
}

function test_save_text(file, text) {
    if (test_web()) {
        http_request("/save?name=" + file, "POST", ds_map_create(), text);
        return;
    }
    var b = buffer_create(string_byte_length(text) + 1, buffer_grow, 1);
    buffer_write(b, buffer_text, text);
    buffer_save(b, file);
    buffer_delete(b);
}

/// The 64-bit pattern of a double, as 16 hex digits (to see numbers exactly in a checksum).
function test_bits(v) {
    var b = buffer_create(8, buffer_fixed, 1);
    buffer_poke(b, 0, buffer_f64, v);
    var s = "", i;
    for (i = 7; i >= 0; i--) s += test_hex(buffer_peek(b, i, buffer_u8), 2);
    buffer_delete(b);
    return s;
}

// ---- the queue ------------------------------------------------------------------------------------------------------

function test_begin() {
    global.test = { lines: [], sums: [], pass: 0, fail: 0, jobs: [], done: false, quit_in: 30, title: "", t0: get_timer(), speed: [],
                    wait: 0, renders: "", job_t0: 0, p0: 0, f0: 0, state: {} };
    if (!test_web() && file_exists("gmsfxr_log.txt")) file_delete("gmsfxr_log.txt");
    audio_master_gain(0);
    test_log("GMSfxr " + SFXR_VERSION + ", synth: " + (sfxr_is_native() ? (test_web() ? "JavaScript" : "native") : "GML" + __sfxr_state().native_error) + ", GameMaker " + GM_runtime_version + (test_web() ? ", browser" : ", os " + string(os_type)) + (code_is_compiled() ? ", compiled" : ""));
    test_add("exact sin, exp, random", test_math);
    test_add("epsilon", test_epsilon);
    test_add("numbers as text", test_numbers);
    test_add("presets like jsfxr", test_presets);
    test_add("JSON and base58", test_text);
    var cases = expected_cases(), i;
    for (i = 0; i < array_length(cases); i++) test_add("render: " + cases[i].label, method({ c: cases[i] }, function() { test_render_case(c); }));
    test_add("all renders", test_all_renders);
    test_add("params", test_params);
    test_add("odd sounds", test_odd);
    test_add("sounds", test_sounds);
    test_add("cache", test_cache);
    test_add("sounds after freed ones", test_sound_again);
    test_add("background render", test_async);
    test_add("play and jitter", test_play);
    test_add("wave peaks and WAV", test_wave);
    test_add("save and load", test_files);
    test_add("demo", test_demo);
    test_add("speed", test_speed);
}

function test_add(name, f) {
    array_push(global.test.jobs, { title: name, f: f });
}

/// One job a frame. A job that returns true runs again next frame (it waits for something).
function test_step() {
    var T = global.test;
    if (T.done) {
        T.quit_in--;
        if (T.quit_in == 0 && !test_web()) game_end();
        return;
    }
    if (array_length(T.jobs) == 0) {
        test_finish();
        return;
    }
    var job = T.jobs[0];
    if (T.title != job.title) {
        T.title = job.title;
        T.p0 = T.pass;
        T.f0 = T.fail;
        T.job_t0 = get_timer();
        T.wait = 0;
    }
    var again = job.f();
    if (again == true) {
        T.wait++;
        if (T.wait < 600) return;
        test_ok(false, "still waiting after 600 frames");
    }
    array_delete(T.jobs, 0, 1);
    test_log(job.title + ": " + string(T.pass - T.p0) + " passed, " + string(T.fail - T.f0) + " failed, " + string(round((get_timer() - T.job_t0) / 1000)) + " ms");
}

function test_finish() {
    var T = global.test, alltext = "", i;
    for (i = 0; i < array_length(T.sums); i++) alltext += T.sums[i] + "\n";
    test_log("HASH " + test_hash(alltext) + " of " + string(array_length(T.sums)) + " checksums");
    for (i = 0; i < array_length(T.speed); i++) test_log(T.speed[i]);
    test_log("RESULT=" + (T.fail == 0 ? "PASS" : "FAIL") + " passed " + string(T.pass) + " failed " + string(T.fail) + " in " + string(round((get_timer() - T.t0) / 1000000)) + " s");
    if (test_web()) {
        var text = "";
        for (i = 0; i < array_length(T.lines); i++) text += T.lines[i] + "\n";
        test_save_text("gmsfxr_log.txt", text);
    }
    T.done = true;
}

// ---- tests ----------------------------------------------------------------------------------------------------------

function test_math() {
    var i, xv, s = "", worst = 0, r = { s: 1 };
    for (i = 0; i < 2000; i++) {
        xv = (i - 1000) * 0.0137 + i * i * 0.00001;
        worst = max(worst, abs(__sfxr_sin(xv) - sin(xv)));
        s += test_bits(__sfxr_sin(xv));
    }
    test_below(worst, 1 / 1000000000000, "sin off by");
    test_sum("sin", s);
    test_below(abs(__sfxr_exp(0.25) - exp(0.25)), 1 / 100000000000000, "exp(0.25)");
    test_below(abs(__sfxr_exp(1) - exp(1)), 1 / 100000000000000, "exp(1)");
    test_below(abs(__sfxr_exp(-3) - exp(-3)), 1 / 100000000000000, "exp(-3)");
    s = "";
    for (i = 0; i < 200; i++) s += test_bits(__sfxr_exp(i * 0.01 - 1));
    test_sum("exp", s);
    test_same(__sfxr_rand(r), 1015568748 / 4294967296, "first random number of seed 1");
    s = "";
    for (i = 0; i < 1000; i++) s += string(__sfxr_rnd(r, 999)) + ",";
    test_sum("random", s);
    test_same(__sfxr_pow(-0.5, 5), -0.03125, "pow");
    test_same(__sfxr_seed_of(-7.5), 7, "seed of -7.5");
    test_same(__sfxr_seed_of(4294967297), 1, "seed above 2^32");
}

function test_epsilon() {
    var e = math_get_epsilon();
    // math_set_epsilon(0) is ignored, and even 2^-1074 makes the smallest number equal 0: GMSfxr scales tiny numbers
    math_set_epsilon(__sfxr_no_eps());
    var tiny = __sfxr_pow2(-1074);
    test_ok(tiny * 1048576 > 0, "a tiny number scaled up is above 0");
    math_set_epsilon(e);
    math_set_epsilon(__sfxr_no_eps());
    test_ok(math_get_epsilon() < 1 / 1000000000000, "epsilon at its smallest");
    var a = 1, b = a + 1 / 1000000000;
    test_ok(!(a == b), "at the smallest epsilon, 1 and 1 + 0.000000001 differ");
    test_ok(a < b, "at the smallest epsilon, 1 < 1 + 0.000000001");
    math_set_epsilon(e);
    // the library leaves the game's epsilon as it was
    math_set_epsilon(0.001);
    var w = sfxr_render(sfxr_preset("blip", 1));
    sfxr_wave_free(w);
    var t = sfxr_to_json(sfxr_preset("random", 2));
    test_same(math_get_epsilon(), 0.001, "epsilon after a render");
    math_set_epsilon(e);
}

function test_numbers() {
    var known = [[0.1, "0.1"], [0.30000000000000004, "0.30000000000000004"], [1 / 3, "0.3333333333333333"], [2 / 3, "0.6666666666666666"],
                 [1 / 10000000, "1e-7"], [0.000001, "0.000001"], [15 / 100000000000, "1.5e-10"], [123.456, "123.456"], [-0.25, "-0.25"], [0, "0"],
                 [44100, "44100"], [1000000000 * 1000000000000, "1e+21"], [0.35173364, "0.35173364"],
                 [__sfxr_pow2(-1074), "5e-324"], [(2 - __sfxr_pow2(-52)) * __sfxr_pow2(1023), "1.7976931348623157e+308"], [0.2723171360931539, "0.2723171360931539"],
                 [__sfxr_pow2(-1022), "2.2250738585072014e-308"], [0.5, "0.5"]];
    var i, s, v, back, r = { s: 99 }, every = "", bad = 0;
    var eps = math_get_epsilon();
    for (i = 0; i < array_length(known); i++) {
        test_same(__sfxr_num(known[i][0]), known[i][1], "text of " + known[i][1]);
        v = __sfxr_parse_num(known[i][1]);
        math_set_epsilon(__sfxr_no_eps());
        test_ok(v == known[i][0], "reading " + known[i][1] + " gave " + test_bits(v));
        math_set_epsilon(eps);
    }
    // random doubles of every size: text and back must be the same bits
    for (i = 0; i < 300; i++) {
        v = __sfxr_rand(r) * 2 - 1;
        v = v * __sfxr_pow2(-floor(__sfxr_rand(r) * 60));
        if (i mod 3 == 0) v = v * __sfxr_rand(r);
        s = __sfxr_num(v);
        back = __sfxr_parse_num(s);
        math_set_epsilon(__sfxr_no_eps());
        if (back != v) {
            bad++;
            if (bad < 5) test_ok(false, s + " read back as " + test_bits(back) + ", not " + test_bits(v));
        }
        math_set_epsilon(eps);
        every += s + " ";
    }
    test_ok(bad == 0, string(bad) + " of 300 numbers didn't read back");
    test_sum("numbers", every);
    test_ok(is_nan(__sfxr_parse_num("abc")), "bad text is NaN");
    test_same(__sfxr_parse_num("1E3"), 1000, "1E3");
    test_same(__sfxr_parse_num("-0.5e-1"), -0.05, "-0.5e-1");
    test_same(__sfxr_parse_num("000.2500"), 0.25, "leading and trailing zeros");
}

function test_presets() {
    var cases = expected_cases(), i, c, p;
    for (i = 0; i < array_length(cases); i++) {
        c = cases[i];
        if (c.kind != "preset" && c.kind != "mutate") continue;
        p = sfxr_preset(c.preset, c.preset_seed);
        if (c.kind == "mutate") p = sfxr_mutate(p, c.mutate_seed);
        test_same(sfxr_to_json(p), c.json, c.label + ": JSON");
        test_same(sfxr_to_b58(p), c.b58, c.label + ": base58");
    }
    test_same(sfxr_to_json(sfxr_preset("laser", 7)), sfxr_to_json(sfxr_preset("laserShoot", 7)), "the name laser");
    test_same(sfxr_to_json(sfxr_preset("Power Up", 7)), sfxr_to_json(sfxr_preset("powerUp", 7)), "the name Power Up");
    test_same(sfxr_to_json(sfxr_random(12345)), sfxr_to_json(sfxr_preset("random", 12345)), "sfxr_random");
    test_ok(is_undefined(sfxr_preset("nothing")), "unknown preset");
    test_ok(sfxr_to_json(sfxr_preset("jump")) != sfxr_to_json(sfxr_preset("jump")) || sfxr_to_json(sfxr_preset("jump")) != sfxr_to_json(sfxr_preset("jump")), "no seed: different sounds");
}

function test_text() {
    var cases = expected_cases(), i, c, p, s = "";
    for (i = 0; i < array_length(cases); i++) {
        c = cases[i];
        p = sfxr_from_json(c.json);
        test_ok(!is_undefined(p), c.label + ": JSON read");
        if (is_undefined(p)) continue;
        test_same(sfxr_to_json(p), c.json, c.label + ": JSON round trip");
        test_same(sfxr_to_b58(p), c.b58, c.label + ": base58 from JSON");
        p = sfxr_from_b58(c.b58);
        test_same(sfxr_to_b58(p), c.b58, c.label + ": base58 round trip");
        if (c.kind == "b58") {
            test_same(sfxr_to_json(sfxr_from_b58(c.text)), c.json, c.label + ": jsfxr's params from base58");
            test_same(sfxr_to_json(sfxr_from_text("https://sfxr.me/#" + c.text)), c.json, c.label + ": from a link");
        }
        s += sfxr_to_json(sfxr_from_b58(c.b58));
    }
    test_sum("base58 params", s);
    test_ok(is_undefined(sfxr_from_json("{\"wave_type\":")), "broken JSON");
    test_ok(is_undefined(sfxr_from_json("[1,2]")), "not an object");
    test_ok(is_undefined(sfxr_from_b58("0OIl")), "letters base58 doesn't have");
    p = sfxr_from_json(" { \"wave_type\" : 2 , \"p_base_freq\":0.5, \"other\":\"x\", \"flag\":false }");
    test_same(p.wave_type, 2, "spaces and other fields");
    test_same(p.p_env_decay, 0.4, "missing fields get defaults");
    p = sfxr_from_text("{\"p_duty\":\"0.25\"}");
    test_same(p.p_duty, 0.25, "a number written as text");
}

function test_render_case(c) {
    var p = sfxr_from_json(c.json);
    var w = sfxr_render(p, c.seed);
    var h = test_hash_buffer(w.buffer, w.bytes);
    test_same(w.bytes, c.bytes, "bytes");
    test_same(h, c.hash, "hash of the samples (jsfxr's: " + c.hash + ")");
    test_same(w.clipped, c.clipped, "clipped samples");
    test_same(w.samples, w.bytes / (w.bits / 8), "samples");
    test_ok(!w.truncated, "not truncated");
    global.test.renders += c.label + " " + h + "\n";
    sfxr_wave_free(w);
    // the GML synth must give the same bytes as the native one (short sounds only: GML is slow on the VM)
    if (sfxr_is_native() && c.bytes <= 16000) {
        sfxr_use_gml(true);
        w = sfxr_render(p, c.seed);
        sfxr_use_gml(false);
        test_same(test_hash_buffer(w.buffer, w.bytes), c.hash, "GML synth, same samples");
        test_same(w.clipped, c.clipped, "GML synth, clipped samples");
        sfxr_wave_free(w);
    }
}

function test_all_renders() {
    test_sum("renders", global.test.renders);
}

function test_params() {
    var p = sfxr_params_create(), names = sfxr_param_names(), i, t, s = "";
    test_same(array_length(names), 26, "names");
    test_same(sfxr_param_set(p, "p_duty", 2), 1, "kept at 1");
    test_same(sfxr_param_set(p, "p_freq_ramp", -3), -1, "signed: kept at -1");
    test_same(sfxr_param_set(p, "p_lpf_freq", -0.5), 0, "unsigned: kept at 0");
    test_same(sfxr_param_set(p, "wave_type", 2.6), 3, "wave rounded");
    test_same(sfxr_param_set(p, "sample_rate", 30000), 22050, "sample rate");
    test_same(sfxr_param_set(p, "sample_size", 16), 16, "sample size");
    test_ok(sfxr_param_signed("p_hpf_ramp") && !sfxr_param_signed("p_hpf_freq"), "signed or not");
    p = sfxr_preset("synth", 3);
    for (i = 0; i < array_length(names); i++) {
        t = sfxr_param_text(p, names[i]);
        test_ok(is_string(t) && t != "", "text of " + names[i]);
        s += t + "|";
    }
    var q = sfxr_params_copy({ wave_type: true, p_duty: "0.5", p_base_freq: NaN, junk: 4 });
    test_same(q.wave_type, 1, "true becomes 1");
    test_same(q.p_duty, 0.5, "text becomes a number");
    test_same(q.p_base_freq, 0.3, "NaN is left out");
    test_ok(!variable_struct_exists(q, "junk"), "unknown fields are left out");
    test_same(array_length(sfxr_preset_names()), 11, "presets");
}

function test_odd() {
    var p, w, snd;
    // cut off at once: no samples
    p = sfxr_params_create();
    p.p_base_freq = 0.05;
    p.p_freq_limit = 0.9;
    w = sfxr_render(p);
    test_same(w.samples, 0, "no samples");
    snd = sfxr_sound_create(w);
    test_ok(snd >= 0, "a sound even without samples");
    sfxr_sound_free(snd);
    // too long: cut at the limit
    sfxr_set_max_seconds(0.1);
    w = sfxr_render(sfxr_preset("synth", 7));
    test_same(w.samples, 4410, "cut at 0.1 s");
    test_ok(w.truncated, "truncated");
    sfxr_wave_free(w);
    sfxr_set_max_seconds(10);
    // every part of the envelope 0 long
    p = sfxr_params_create();
    p.p_env_sustain = 0;
    p.p_env_decay = 0;
    w = sfxr_render(p);
    test_same(w.samples, 2, "zero envelope: two samples, as jsfxr");
    sfxr_wave_free(w);
    // a wave number out of range is kept in range
    p = sfxr_preset("blip", 2);
    p.wave_type = 9;
    w = sfxr_render(p);
    var q = sfxr_preset("blip", 2);
    q.wave_type = 3;
    var w2 = sfxr_render(q);
    test_same(test_hash_buffer(w.buffer, w.bytes), test_hash_buffer(w2.buffer, w2.bytes), "wave 9 plays as noise");
    sfxr_wave_free(w);
    sfxr_wave_free(w2);
    // a different seed changes noise, not tones
    p = sfxr_preset("explosion", 1);
    w = sfxr_render(p, 1);
    w2 = sfxr_render(p, 2);
    test_ok(test_hash_buffer(w.buffer, w.bytes) != test_hash_buffer(w2.buffer, w2.bytes), "noise seed matters");
    sfxr_wave_free(w);
    sfxr_wave_free(w2);
    p = sfxr_preset("jump", 1);
    w = sfxr_render(p, 1);
    w2 = sfxr_render(p, 2);
    test_same(test_hash_buffer(w.buffer, w.bytes), test_hash_buffer(w2.buffer, w2.bytes), "tone: seed doesn't matter");
    sfxr_wave_free(w);
    sfxr_wave_free(w2);
    test_ok(is_undefined(sfxr_render("not a sound")), "bad text");
}

function test_sounds() {
    var p = sfxr_preset("pickupCoin", 1), snd = sfxr_sound_create(p, 1001), w;
    test_ok(snd >= 0, "sound made");
    w = sfxr_sound_wave(snd);
    test_ok(is_struct(w), "its wave");
    test_same(w.samples, 9240, "its samples");
    test_same(sfxr_sound_seconds(snd), 9240 / 44100, "its seconds");
    // GameMaker's HTML5 runner throws in audio_sound_length for buffer sounds
    if (os_browser == browser_not_a_browser) test_ok(abs(audio_sound_length(snd) - 9240 / 44100) < 0.01, "length " + string(audio_sound_length(snd)));
    sfxr_sound_free(snd);
    test_ok(is_undefined(sfxr_sound_wave(snd)), "freed");
    p.sample_size = 16;
    snd = sfxr_sound_create(p);
    test_ok(snd >= 0, "16-bit sound made");
    test_same(sfxr_sound_seconds(snd), 9240 / 44100, "16-bit seconds");
    if (os_browser == browser_not_a_browser) test_ok(abs(audio_sound_length(snd) - 9240 / 44100) < 0.01, "16-bit length " + string(audio_sound_length(snd)));
    test_same(sfxr_sound_seconds(-5), 0, "not a GMSfxr sound: 0");
    sfxr_sound_free(snd);
    snd = sfxr_sound_create("#" + sfxr_to_b58(sfxr_preset("hit", 3)));
    test_ok(snd >= 0, "sound from base58 text");
    sfxr_sound_free(snd);
}

function test_cache() {
    var p = sfxr_preset("jump", 5), a, b;
    sfxr_cache_clear();
    test_same(sfxr_cache_count(), 0, "empty");
    a = sfxr_sound_cached(p);
    b = sfxr_sound_cached(sfxr_from_json(sfxr_to_json(p)));
    test_same(b, a, "same params, same sound");
    test_same(sfxr_cache_count(), 1, "one");
    test_ok(sfxr_cache_has(p) && !sfxr_cache_has(p, 3), "has, per seed");
    b = sfxr_sound_cached(p, 3);
    test_ok(b != a, "another seed, another sound");
    test_same(sfxr_cache_count(), 2, "two");
    sfxr_sound_free(b);
    test_same(sfxr_cache_count(), 1, "a freed sound leaves the cache");
    sfxr_cache_clear();
    test_same(sfxr_cache_count(), 0, "cleared");
    test_ok(is_undefined(sfxr_sound_wave(a)), "cleared sounds are freed");
}

/// A sound that is made after another one was freed has its samples: in browsers every second one was silent (see GMSfxr_web.js).
function test_sound_again() {
    var p = sfxr_preset("blip", 4), i, snd;
    for (i = 0; i < 6; i++) {
        snd = sfxr_sound_create(p);
        test_ok(audio_exists(snd), "sound " + string(i + 1) + " is there (" + string(snd) + ")");
        sfxr_sound_free(snd);
    }
}

/// Waits for a background render, then compares it with the same render done at once.
function test_async() {
    var T = global.test, S = T.state, A;
    if (!variable_struct_exists(S, "async")) {
        S.async = { done: false, snd: -1, id: -1, frames: 0, cancelled_called: false, got: -2 };
        A = S.async;
        A.id = sfxr_render_async(sfxr_preset("random", 7), method(A, function(snd, id) { done = true; self.snd = snd; got = id; }), 1032, 1);
        var cid = sfxr_render_async(sfxr_preset("synth", 1), method(A, function(snd, id) { cancelled_called = true; }));
        test_ok(sfxr_render_cancel(cid), "cancel");
        sfxr_cache_warm(sfxr_preset("tone", 1));
        test_same(sfxr_render_pending(), 2, "two waiting");
        return true;
    }
    A = S.async;
    A.frames++;
    if (!A.done || sfxr_render_pending() > 0) return true;
    test_same(A.got, A.id, "job id");
    var w = sfxr_sound_wave(A.snd);
    var cases = expected_cases(), i, c = undefined;
    for (i = 0; i < array_length(cases); i++) if (cases[i].label == "random 7") c = cases[i];
    test_same(test_hash_buffer(w.buffer, w.bytes), c.hash, "background render, same samples as jsfxr");
    // GML works on it a little each frame; the native synth does a whole sound in one go
    if (sfxr_is_native()) test_ok(A.frames >= 1, "done on a later frame (" + string(A.frames) + "), not at once");
    else test_ok(A.frames > 2, "it took several frames (" + string(A.frames) + ") with a 1 ms budget");
    test_ok(!A.cancelled_called, "a cancelled job never calls back");
    test_ok(sfxr_cache_has(sfxr_preset("tone", 1)), "warmed into the cache");
    sfxr_sound_free(A.snd);
    sfxr_cache_clear();
    return false;
}

function test_play() {
    var p = sfxr_preset("blip", 4), v, r, g, pt, i, s = "";
    v = sfxr_play(p, { gain: 0 });
    test_ok(v >= 0, "voice");
    test_ok(sfxr_cache_has(p), "played params are cached");
    audio_stop_sound(v);
    sfxr_jitter_seed(77);
    r = { s: 77 };
    for (i = 0; i < 20; i++) {
        v = sfxr_play(p, { gain: 0, pitch_jitter: 0.1, gain_jitter: 0.5 });
        audio_stop_sound(v);
        pt = 1 * (1 + (__sfxr_rand(r) * 2 - 1) * 0.1);
        g = 0;
        __sfxr_rand(r);
        test_below(abs(sfxr_last_play().pitch - pt), 1 / 1000000000000, "pitch " + string(i));
        test_same(sfxr_last_play().gain, g, "gain stays 0");
        test_ok(sfxr_last_play().pitch >= 0.9 && sfxr_last_play().pitch <= 1.1, "pitch within 10%");
        s += test_bits(sfxr_last_play().pitch);
    }
    test_sum("jitter", s);
    sfxr_cache_clear();
}

function test_wave() {
    var w = sfxr_render(sfxr_preset("laser", 1), 1004), pk = sfxr_wave_peaks(w, 100), i, ok = true, s = "";
    test_same(array_length(pk), 200, "peaks");
    for (i = 0; i < 100; i++) {
        if (pk[i * 2] > pk[i * 2 + 1] || pk[i * 2] < -1 || pk[i * 2 + 1] > 1) ok = false;
        s += string(round(pk[i * 2] * 128)) + "," + string(round(pk[i * 2 + 1] * 128)) + " ";
    }
    test_ok(ok, "low <= high, within -1..1");
    test_sum("peaks", s);
    var b = sfxr_wave_to_wav(w);
    test_same(buffer_get_size(b), 44 + w.bytes, "WAV size");
    test_ok(buffer_peek(b, 0, buffer_u32) == 1179011410, "RIFF");
    test_ok(buffer_peek(b, 24, buffer_u32) == 44100, "rate in the header");
    test_ok(buffer_peek(b, 34, buffer_u16) == 8, "bits in the header");
    test_same(test_hash_buffer(b, buffer_get_size(b)) != "", true, "hash");
    buffer_delete(b);
    sfxr_wave_free(w);
}

function test_files() {
    var p = sfxr_preset("explosion", 12345);
    test_ok(sfxr_save(p, "gmsfxr_test_sound.json"), "saved");
    var q = sfxr_load("gmsfxr_test_sound.json");
    test_ok(!is_undefined(q), "loaded");
    if (!is_undefined(q)) test_same(sfxr_to_json(q), sfxr_to_json(p), "same after save and load");
    test_ok(is_undefined(sfxr_load("gmsfxr_no_such_file.json")), "missing file");
    var f = file_text_open_write("gmsfxr_test_b58.txt");
    file_text_write_string(f, "#" + sfxr_to_b58(p));
    file_text_close(f);
    q = sfxr_load("gmsfxr_test_b58.txt");
    test_same(sfxr_to_b58(q), sfxr_to_b58(p), "base58 file");
    if (!test_web()) {
        var w = sfxr_render(p);
        sfxr_wave_save_wav(w, "gmsfxr_test.wav");
        test_ok(file_exists("gmsfxr_test.wav"), "WAV file");
        sfxr_wave_free(w);
        file_delete("gmsfxr_test.wav");
    }
    file_delete("gmsfxr_test_sound.json");
    file_delete("gmsfxr_test_b58.txt");
}

/// The demo's buttons, pressed one after another, without sound.
function test_demo() {
    demo_begin(true);
    var D = global.demo, i, b;
    for (i = 0; i < array_length(D.buttons); i++) {
        b = D.buttons[i];
        if (b.kind == "copy" || b.kind == "wav") continue;
        demo_press(b);
        test_ok(D.sound >= 0, "after " + b.label);
    }
    test_ok(array_length(D.peaks) == 1256 * 2, "peaks for the view");
    sfxr_sound_free(D.sound);
    global.demo = undefined;
}

/// How long a 0.5 s effect takes to render (22050 samples at 44100 Hz, 176400 steps of the synth).
function test_speed() {
    var kinds = [["square", 0, 0], ["sine with vibrato", 2, 0.5], ["noise", 3, 0], ["saw, filters, flanger", 1, 0]], i, p, t0, w, ms;
    for (i = 0; i < array_length(kinds); i++) {
        p = sfxr_params_create();
        p.wave_type = kinds[i][1];
        p.p_env_sustain = sqrt(11025 / 100000);
        p.p_env_decay = sqrt(11023 / 100000);
        p.p_vib_strength = kinds[i][2];
        p.p_vib_speed = 0.5;
        if (i == 3) {
            p.p_lpf_freq = 0.5;
            p.p_lpf_resonance = 0.5;
            p.p_hpf_freq = 0.1;
            p.p_pha_offset = 0.1;
            p.p_pha_ramp = 0.05;
        }
        t0 = get_timer();
        w = sfxr_render(p);
        ms = (get_timer() - t0) / 1000;
        test_ok(abs(w.samples - 22050) < 10, "0.5 s: " + string(w.samples));
        var line = "SPEED render 0.5 s " + kinds[i][0] + ": " + string_format(ms, 1, 1) + " ms " + (sfxr_is_native() ? (test_web() ? "JavaScript" : "native") : "GML");
        sfxr_wave_free(w);
        if (sfxr_is_native() && i == 0) {
            sfxr_use_gml(true);
            t0 = get_timer();
            w = sfxr_render(p);
            line += ", " + string_format((get_timer() - t0) / 1000, 1, 1) + " ms GML";
            sfxr_use_gml(false);
            sfxr_wave_free(w);
        }
        array_push(global.test.speed, line);
    }
}
