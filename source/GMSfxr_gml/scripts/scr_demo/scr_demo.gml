// The demo of GMSfxr: preset buttons, a slider for every parameter, the waveform, and the sound's text.
// Click a preset to roll a new sound of that kind; drag a slider and let go to hear the change.

/// True when the demo was started with a switch: GMSFXR_<NAME> in the environment, -name or name=1 on the command
/// line or in the page's address, or the word in an included file demo_switches.txt.
function demo_switch(name) {
    var i, t, f;
    if (os_browser == browser_not_a_browser) if (environment_get_variable("GMSFXR_" + string_upper(name)) != "") return true;
    for (i = 0; i <= parameter_count(); i++) {
        t = parameter_string(i);
        if (t == "-" + name || string_pos(name + "=", t) > 0) return true;
    }
    if (os_browser == browser_not_a_browser && file_exists("demo_switches.txt")) {
        f = file_text_open_read("demo_switches.txt");
        t = file_text_read_string(f);
        file_text_close(f);
        return string_pos(name, t) > 0;
    }
    return false;
}

function demo_begin(shots) {
    global.demo = {
        shots: shots, params: sfxr_preset("pickupCoin", 3), sound: -1, wave: undefined, peaks: [], buttons: [], sliders: [],
        drag: -1, preset: "pickupCoin", seed: 3, jitter: false, message: "", render_ms: 0, text_mode: 0, late: -1,
    };
    if (shots) audio_master_gain(0);
    demo_layout();
    demo_make(false);
}

function demo_layout() {
    var D = global.demo, names = sfxr_preset_names(), i, xx = 12, w;
    D.buttons = [];
    draw_set_font(-1);
    var labels = ["Coin", "Laser", "Explosion", "Power-up", "Hit", "Jump", "Blip", "Synth", "Tone", "Click", "Random"];
    for (i = 0; i < array_length(names); i++) {
        w = max(84, string_width(labels[i]) + 24);
        array_push(D.buttons, { label: labels[i], kind: "preset", arg: names[i], bx: xx, by: 12, bw: w, bh: 34 });
        xx += w + 6;
    }
    xx = 12;
    var more = [["Play", "play"], ["Mutate", "mutate"], ["Jitter", "jitter"], ["16-bit", "bits"], ["Square", "w0"], ["Saw", "w1"], ["Sine", "w2"], ["Noise", "w3"],
                ["Text: base58/JSON", "text"], ["Copy text", "copy"], ["Save WAV", "wav"]];
    for (i = 0; i < array_length(more); i++) {
        w = max(84, string_width(more[i][0]) + 24);
        array_push(D.buttons, { label: more[i][0], kind: more[i][1], arg: "", bx: xx, by: 56, bw: w, bh: 30 });
        xx += w + 6;
    }
    // sliders: three columns
    var pn = sfxr_param_names(), col = 0, row = 0;
    D.sliders = [];
    for (i = 1; i < array_length(pn); i++) {
        if (pn[i] == "sample_rate" || pn[i] == "sample_size") continue;
        array_push(D.sliders, { name: pn[i], sx: 12 + col * 422, sy: 300 + row * 40, sw: 400 });
        row++;
        if (row == 8) {
            row = 0;
            col++;
        }
    }
}

/// Renders the current params, keeps the sound, and plays it unless told not to.
function demo_make(play) {
    var D = global.demo, t0 = get_timer();
    if (D.sound >= 0) sfxr_sound_free(D.sound);
    D.sound = sfxr_sound_create(D.params);
    D.render_ms = (get_timer() - t0) / 1000;
    D.wave = sfxr_sound_wave(D.sound);
    D.peaks = is_undefined(D.wave) ? [] : sfxr_wave_peaks(D.wave, 1256);
    if (play) demo_play();
}

function demo_play() {
    var D = global.demo;
    if (D.sound < 0 || D.shots) return;
    var v = sfxr_play(D.sound, D.jitter ? { pitch_jitter: 0.08, gain_jitter: 0.15 } : undefined);
    // a browser opens its audio a moment after the first click: demo_step plays the sound then
    D.late = (v < 0 && !audio_system_is_available()) ? current_time : -1;
}

function demo_press(b) {
    var D = global.demo;
    switch (b.kind) {
        case "preset":
            D.preset = b.arg;
            D.seed = irandom(1000000);
            D.params = sfxr_preset(b.arg, D.seed);
            D.message = b.label + ", seed " + string(D.seed);
            demo_make(true);
            break;
        case "play": demo_play(); break;
        case "mutate":
            D.params = sfxr_mutate(D.params);
            D.message = "mutated";
            demo_make(true);
            break;
        case "jitter": D.jitter = !D.jitter; demo_play(); break;
        case "bits":
            D.params.sample_size = (D.params.sample_size == 16) ? 8 : 16;
            demo_make(true);
            break;
        case "w0": case "w1": case "w2": case "w3":
            D.params.wave_type = real(string_char_at(b.kind, 2));
            demo_make(true);
            break;
        case "text": D.text_mode = 1 - D.text_mode; break;
        case "copy":
            clipboard_set_text(D.text_mode == 0 ? sfxr_to_b58(D.params) : sfxr_to_json(D.params));
            D.message = "copied: paste it into jsfxr or sfxr_from_text";
            break;
        case "wav":
            if (!is_undefined(D.wave)) {
                sfxr_wave_save_wav(D.wave, "gmsfxr_sound.wav");
                D.message = "saved gmsfxr_sound.wav";
            }
            break;
    }
}

function demo_on(b) {
    var D = global.demo;
    switch (b.kind) {
        case "preset": return b.arg == D.preset;
        case "jitter": return D.jitter;
        case "bits": return D.params.sample_size == 16;
        case "w0": case "w1": case "w2": case "w3": return floor(D.params.wave_type) == real(string_char_at(b.kind, 2));
        case "text": return D.text_mode == 1;
    }
    return false;
}

function demo_slider_range(name) {
    return sfxr_param_signed(name) ? [-1, 1] : [0, 1];
}

function demo_step() {
    var D = global.demo, mx = device_mouse_x_to_gui(0), my = device_mouse_y_to_gui(0), i, b, s, r, v;
    if (D.late >= 0 && audio_system_is_available()) {
        v = current_time - D.late < 3000;
        D.late = -1;
        if (v) demo_play();
    }
    if (mouse_check_button_pressed(mb_left)) {
        for (i = 0; i < array_length(D.buttons); i++) {
            b = D.buttons[i];
            if (mx >= b.bx && my >= b.by && mx < b.bx + b.bw && my < b.by + b.bh) {
                demo_press(b);
                return;
            }
        }
        for (i = 0; i < array_length(D.sliders); i++) {
            s = D.sliders[i];
            if (mx >= s.sx && mx < s.sx + s.sw && my >= s.sy + 14 && my < s.sy + 34) D.drag = i;
        }
        if (my >= 100 && my < 280) demo_play();
    }
    if (D.drag >= 0) {
        s = D.sliders[D.drag];
        r = demo_slider_range(s.name);
        v = r[0] + clamp((mx - s.sx) / s.sw, 0, 1) * (r[1] - r[0]);
        sfxr_param_set(D.params, s.name, v);
        if (!mouse_check_button(mb_left)) {
            D.drag = -1;
            demo_make(true);
        }
    }
    if (keyboard_check_pressed(vk_space) || keyboard_check_pressed(vk_enter)) demo_play();
}

function demo_draw() {
    var D = global.demo, i, b, s, r, v, f, xx, c;
    draw_clear(#22262e);
    draw_set_font(-1);
    draw_set_valign(fa_middle);
    draw_set_halign(fa_center);
    for (i = 0; i < array_length(D.buttons); i++) {
        b = D.buttons[i];
        draw_set_colour(demo_on(b) ? #e0a030 : #3a4150);
        draw_roundrect_ext(b.bx, b.by, b.bx + b.bw, b.by + b.bh, 8, 8, false);
        draw_set_colour(demo_on(b) ? #1a1a1a : #e8e8e8);
        draw_text(b.bx + b.bw / 2, b.by + b.bh / 2, b.label);
    }
    // waveform
    draw_set_colour(#171a20);
    draw_rectangle(12, 100, 1268, 280, false);
    draw_set_colour(#3a4150);
    draw_line(12, 190, 1268, 190);
    draw_set_colour(#7fd4a0);
    var n = array_length(D.peaks) div 2;
    for (i = 0; i < n; i++) draw_line(12 + i, 190 - D.peaks[i * 2 + 1] * 88, 12 + i, 190 - D.peaks[i * 2] * 88 + 1);
    draw_set_halign(fa_left);
    draw_set_colour(#a0a8b8);
    if (!is_undefined(D.wave)) {
        draw_text(20, 114, string_format(D.wave.samples / D.wave.sample_rate, 1, 3) + " s, " + string(D.wave.sample_rate) + " Hz, "
                  + string(D.wave.bits) + "-bit, rendered in " + string_format(D.render_ms, 1, 1) + " ms" + (D.wave.clipped > 0 ? ", " + string(D.wave.clipped) + " clipped" : ""));
    }
    draw_set_halign(fa_right);
    draw_text(1260, 114, "click the wave or press space to play again");
    // sliders
    draw_set_halign(fa_left);
    for (i = 0; i < array_length(D.sliders); i++) {
        s = D.sliders[i];
        r = demo_slider_range(s.name);
        v = D.params[$ s.name];
        f = clamp((v - r[0]) / (r[1] - r[0]), 0, 1);
        draw_set_colour(#c8ccd4);
        draw_text(s.sx, s.sy + 6, string_replace(s.name, "p_", ""));
        draw_set_halign(fa_right);
        draw_set_colour(#8890a0);
        draw_text(s.sx + s.sw, s.sy + 6, sfxr_param_text(D.params, s.name) + "   " + string_format(v, 1, 3));
        draw_set_halign(fa_left);
        draw_set_colour(#3a4150);
        draw_rectangle(s.sx, s.sy + 20, s.sx + s.sw, s.sy + 28, false);
        draw_set_colour(D.drag == i ? #ffd070 : #e0a030);
        if (r[0] < 0) {
            xx = s.sx + s.sw / 2;
            draw_rectangle(min(xx, s.sx + f * s.sw), s.sy + 20, max(xx, s.sx + f * s.sw), s.sy + 28, false);
        } else draw_rectangle(s.sx, s.sy + 20, s.sx + f * s.sw, s.sy + 28, false);
        draw_circle(s.sx + f * s.sw, s.sy + 24, 7, false);
    }
    // the text of the sound
    draw_set_colour(#a0a8b8);
    var txt = (D.text_mode == 0) ? "#" + sfxr_to_b58(D.params) : sfxr_to_json(D.params);
    if (string_length(txt) > 190) txt = string_copy(txt, 1, 187) + "...";
    draw_text(12, 640, txt);
    draw_text(12, 668, D.message);
    draw_set_halign(fa_right);
    draw_text(1268, 696, "GMSfxr " + SFXR_VERSION + "  -  sfxr / jsfxr sounds made while the game runs");
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
}
