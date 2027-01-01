# GMSfxr

Retro sound effects made inside your running GameMaker game: coins, lasers, explosions, power-ups, hits, jumps and blips,
from a few numbers instead of sound files. GMSfxr is the sfxr synthesizer (as in [jsfxr](https://sfxr.me)) with every
parameter, its presets, random and mutate, a cache, and saving and loading in jsfxr's own text formats. Every function
starts with `sfxr_`.

![The demo: preset buttons, a slider for every parameter, the waveform and the sound's text](docs/picture.png)

- **All of sfxr:** square, sawtooth, sine and noise waves; envelope with punch; slide, delta slide, vibrato, arpeggio,
  duty sweep, repeat, flanger, low-pass and high-pass filters; 44100, 22050, 11025 or 5512 Hz; 8 or 16 bits.
- **Presets** for pickup/coin, laser/shoot, explosion, power-up, hit/hurt, jump, blip/select, synth, tone and click, plus
  fully random sounds and **mutate** (a small change of a sound you like). A seed gives the same sound every time.
- **The same bytes as jsfxr.** For the same parameters GMSfxr writes the same samples as jsfxr, on every platform
  (see [How exact](#how-exact)). Sounds made at [sfxr.me](https://sfxr.me) load as they are.
- **Fast:** a small native synth renders a 0.5 s sound in 1 to 10 ms (Windows, macOS, Linux, Android, iOS); on HTML5 the
  same synth in JavaScript does it in 12 to 35 ms. Where neither is there, GML does the same work, 50 to 300 times slower.
- **Never stalls the game:** render in the background, a little each frame, or warm the cache at load.
- **A cache:** play the same params again and the sound is reused, not rendered again.
- **Variety:** each play can get a slightly different pitch and volume, so a coin collected ten times in a row doesn't
  sound mechanical.
- **Save and load** as jsfxr's JSON or its short base58 text (`#1111198KUo83swVJbFQE...`, the part after `#` in
  an sfxr.me link), or as a WAV file.

```gml
// Play a coin sound, a little different each time
sfxr_play(sfxr_preset("coin", 3), { pitch_jitter: 0.05, gain_jitter: 0.1 });

// Your own sound: start from a preset and change it
var shot = sfxr_preset("laser", 12);
sfxr_param_set(shot, "p_base_freq", 0.45);
sfxr_param_set(shot, "p_freq_ramp", -0.3);
sfxr_cache_warm(shot);                 // renders in the background, so the first play is instant
// ... later
sfxr_play(shot, { pitch_jitter: 0.03 });

// A sound designed at sfxr.me: paste the text after "#" in its link
sfxr_play("#1111198KUo83swVJbFQEJEGntdzMNC5qXixEaNe5WsfiWCJMB84Qr6pornrrH4zzda4LLYuKEFmdoxXhtvgx9Pjjeyud5pUMYBXPLppKapPF6mreFYSbUKyH", { pitch_jitter: 0.04 });

// Save a sound the player made, and load it again
sfxr_save(shot, "shot.json");
var again = sfxr_load("shot.json");

// The samples themselves: draw the waveform, or write a WAV file
var w = sfxr_render(shot);
var peaks = sfxr_wave_peaks(w, 200);   // 200 columns of [min, max]
sfxr_wave_save_wav(w, "shot.wav");
sfxr_wave_free(w);
```

All 40 functions: [docs/API.md](docs/API.md).

## When to use it

**A good choice for:**

- Retro games that need coins, lasers, jumps and explosions without any sound files.
- Sounds that differ a little each time, so ten coins in a row don't sound the same.
- Games where players make, save and share their own sounds as a short text.

**Better with something else:**

- A few fixed effects: design them free at sfxr.me, save them as WAV files and play them with audio_play_sound.
- Realistic sounds such as footsteps, voices or rain: recorded sounds are better, as this makes only simple retro tones and noise.
- Many new sounds at once in a web game: a half-second sound took about 32 ms there, so make them while loading.

## Install

Copy into your project, from `source/GMSfxr_gml`:

- the script `GMSfxr_main`;
- for the fast synth, also the extensions `GMSfxr`, `GMSfxr_web` (HTML5) and `ExtensionCore`, and the scripts
  `GMSfxr_API`, `ExtensionCore_api` and `ExtensionCore_exports`. Without them everything works the same in GML, only
  slower.

Or import the `GMSfxr` and `ExtensionCore` folders of the demo project with GameMaker's Local Package import.

## Using it well

- **Playing:** `sfxr_play(params)` renders a sound the first time and keeps it. Its options are those of
  `audio_play_sound` (`priority`, `loop`, `gain`, `pitch`) plus `gain_jitter` and `pitch_jitter`.
- **No hitch on the first play:** call `sfxr_cache_warm(params)` for your game's sounds at the start. It renders them in
  the background, 2 ms of each frame. `sfxr_render_async` does the same for one sound and calls you back.
- **Sounds you make and drop** (a sound editor, mutating): free them with `sfxr_sound_free`. The cache holds what you
  play until `sfxr_cache_clear`.
- **HTML5:** browsers open their audio a moment after the player's first click or tap (a key alone doesn't do it in 2024.14), and a
  sound asked for before that returns -1: play it when `audio_system_is_available()` is true, as the demo does.
- **Your own randomness:** presets, random and mutate take a seed; without one they use GameMaker's `random`. The
  jitter has its own random numbers (`sfxr_jitter_seed`).

## The demo

Open `source/GMSfxr_gml/GMSfxr.yyp` and run it. The top row rolls a sound of each kind; the second row plays it again,
mutates it, turns the jitter on and off, switches to 16 bits, picks the wave, and shows or copies the sound's text (base58
or JSON), or saves it as a WAV file. Every slider is one parameter, with its value in units; drag one and let go to hear
the change. The waveform shows the whole sound.

## How exact

jsfxr uses JavaScript's `Math.random`, `Math.sin`, `Math.pow` and `Math.exp`. Their last bits differ between browsers and
C libraries, so the same parameters can give slightly different samples on different machines. GMSfxr uses its own
versions, made of plain additions, multiplications and divisions, so it writes the same bytes everywhere:

- a seeded random number generator in place of `Math.random` (the noise wave, presets, random and mutate);
- sine and exp as series that are exact to the last bit or so, and whole powers by repeated multiplication.

The self-test's expected samples come from jsfxr itself (`tools/ref/make_expected.js`), running with these functions in
place of Math's. With Math's own functions, jsfxr gives the same bytes in all 56 test cases
([docs/jsfxr_compare.md](docs/jsfxr_compare.md)). So in practice GMSfxr sounds exactly like jsfxr; only its random
numbers differ, so `sfxr_preset("coin", seed)` doesn't roll the same coins as jsfxr's button.

Texts: JSON numbers are written as JavaScript writes them (the shortest text that reads back to the same number) and read
exactly, so a sound saved and loaded is the same sound. The base58 text stores the parameters as 32-bit floats, as jsfxr
does; it has no volume, rate or size, so loading one gives jsfxr's defaults (0.5, 44100 Hz, 8 bits).

## Tested

The self-test checks:

- 56 renders against jsfxr's bytes (every preset with three seeds, all four waves with every effect on, 8 and 16 bits,
  all four rates, mutated sounds and base58 texts). Where the fast synth runs, the short ones are rendered again in GML,
  and both must match;
- presets, random and mutate against jsfxr's parameters, JSON and base58;
- the number writer and reader (300 random numbers and the hard cases), and JSON and base58 round trips;
- sounds, the cache, background renders, playing with jitter, waveform peaks, WAV files, saving and loading, and the demo.

No sound plays out loud: the test runs with the master gain at 0. Eight checksums of the results must be the same on every
platform. All gave `af06501f3a5a4bca`, on the two real phones too.

| Platform | Passed | Failed | Synth |
|---|---|---|---|
| Windows 11 (PC), 1 January 2027 | 850 | 0 | native (DLL) |
| macOS (Mac mini, Apple silicon) | 844 | 0 | native (dylib, arm64 + x86_64) |
| Linux (Ubuntu, virtual machine) | 844 | 0 | native (.so, glibc 2.34 or later) |
| HTML5 (Edge, headless), 1 January 2027 | 847 | 0 | JavaScript (`GMSfxr_web`) |
| Android (emulator, arm64) | 844 | 0 | native (.so) |
| iOS (simulator) | 844 | 0 | native (xcframework) |
| **Pixel 9** (real phone) | 844 | 0 | native (.so, arm64) |
| **iPhone 13** (real phone) | 844 | 0 | native (xcframework) |

Six checks are new since the other runs: sounds made after another one was freed. HTML5 has three checks fewer: the
self-test leaves out two of `audio_sound_length` and one of a saved WAV file there.

All are VM builds of GameMaker 2024.14.4.268.

On both phones the self-test started by itself, silent, with no permission question.

**Never tried:** tablets, other phones, YYC builds, Firefox and Safari, consoles.

### Speed

Milliseconds to render a 0.5 s sound:

| | square | sine with vibrato | noise | saw, filters, flanger | square in GML |
|---|---|---|---|---|---|
| Windows 11 (laptop) | 2.4 | 8.9 | 3.2 | 3.6 | 718 |
| macOS (Mac mini) | 0.8 | 2.5 | 0.9 | 1.2 | 181 |
| Linux (virtual machine) | 3.1 | 7.3 | 6.4 | 3.5 | 990 |
| HTML5 (Edge on the laptop) | 31.5 | 33.6 | 17.8 | 20.5 | 644 |
| Android (emulator) | 2.2 | 3.0 | 2.0 | 1.8 | 195 |
| iOS (simulator) | 47.0* | 9.4 | 3.0 | 2.3 | 375 |
| Pixel 9 | 1.8 | 4.0 | 2.0 | 2.1 | 177 |
| iPhone 13 | 0.8 | 2.2 | 0.9 | 1.2 | 172 |

\* The first render of the run; the others show what a render costs once the app is warm.

These measurements decided the design. At first the synth was GML only: a 0.5 s sound took 0.2 to 1 s on desktops and
the emulator, and up to 1 s on the web, far too slow to make sounds while a game runs. So the work is done by a small C++
synth, and on HTML5 by the same synth in JavaScript; the GML version stays as the fallback and as a check in the
self-test. In the background (`sfxr_render_async`, `sfxr_cache_warm`) even GML never stalls a frame.

## Building the native part

The extension is made with YoYo Games' extgen (the API is in `source/GMSfxr_gml/extensions/GMSfxr/source/spec.gmidl`).
The synth is in `src/core/sfxr_core.cpp`; `src/native/GMSfxr_native.cpp` has the function GML calls. Built with
`-ffp-contract=off`, so no compiler fuses a multiply and an add, which would change the last bits. The scripts in `tools/`
build each platform: `windows/build_dll.ps1`, `linux/build_so.sh`, `windows/android_ndk.sh`, and on a Mac CMake's
`macos-release` preset and `mac/run_ios_sim.sh` (xcframework). The HTML5 synth is plain JavaScript,
`extensions/GMSfxr_web/GMSfxr_web.js`. The compiled libraries are in the repository, so you don't need to build anything
to use it.

## How it compares

Checked on 25 December 2026.

- **GameMaker itself** plays sound files and buffers; it has no sound synthesizer.
- **[GMSFXR](https://github.com/brandonschmeidler/GMSFXR)** (hippyman, 2018, MIT) was an earlier sfxr port for GameMaker.
  It hasn't been updated since 2018. We didn't test it, so we don't compare features or speed.
- **freaq** (itch.io) is a pack of ready-made sound effects for GameMaker, not a synthesizer.
- **[jsfxr](https://github.com/chr15m/jsfxr)** (public domain) and the original **sfxr** by Tomas Pettersson (MIT) are the
  synthesizer GMSfxr follows. Design your sounds at [sfxr.me](https://sfxr.me) and paste their text.

## Support

GMSfxr is free, also in games that you sell (see the licence). If it helps your game, you can support Kaguva
on Ko-fi: https://ko-fi.com/kaguva. Tips pay for new extensions and test devices. They are never required.

## Licence

Free for any purpose, also in games you sell, with one line in the credits: "Uses GMSfxr by Kaguva". See
[LICENSE](LICENSE).

GMSfxr's synthesizer is a port of jsfxr, itself a port of sfxr by Tomas Pettersson (MIT). GMSfxr isn't made or endorsed
by their authors or by YoYo Games. See [LICENSE-THIRD-PARTY.txt](LICENSE-THIRD-PARTY.txt).
