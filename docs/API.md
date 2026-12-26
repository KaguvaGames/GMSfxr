# GMSfxr API

Written by `tools/make_api_docs.py` from the comments in the scripts; edit those, not this file.

Parameters in [brackets] can be left out. `params` is a struct of the 26 sfxr parameters (from `sfxr_preset`, `sfxr_params_create`, `sfxr_from_text` ...); `wave` is a rendered wave from `sfxr_render`; `sound` is a GameMaker sound made by `sfxr_sound_create` or `sfxr_sound_cached`.

Wave shapes: `SFXR_SQUARE` (0), `SFXR_SAWTOOTH` (1), `SFXR_SINE` (2), `SFXR_NOISE` (3).

## Params

### sfxr_params_create

`sfxr_params_create()`

New params with jsfxr's defaults: a square wave, 0.3 s sustain, 0.4 s decay, volume 0.5, 44100 Hz, 8 bits.

Returns `struct` params

### sfxr_param_names

`sfxr_param_names()`

The names of the synth's parameters in jsfxr's order (wave_type first), as in its base58 text. Then come sound_vol, sample_rate and sample_size, which aren't in the base58 text.

Returns `array` names

### sfxr_param_signed

`sfxr_param_signed(name)`

True for the parameters that go from -1 to 1 (slides and sweeps); the others go from 0 to 1.

Returns `bool`

### sfxr_params_copy

`sfxr_params_copy(params)`

A clean copy: every parameter a number, missing ones at jsfxr's defaults, nothing else.

Returns `struct` params

### sfxr_param_set

`sfxr_param_set(params, name, value)`

Sets one parameter, kept in its range: wave_type 0-3, signed ones -1 to 1, the others 0 to 1, sound_vol 0-1, sample_rate 44100, 22050, 11025 or 5512, sample_size 8 or 16. Returns the value it set.

Returns `real`

### sfxr_param_text

`sfxr_param_text(params, name)`

What a parameter means in units, like jsfxr's editor shows it ("0.1234 sec", "440.0 Hz", "OFF"). For labels.

Returns `string`

## Presets, random, mutate

### sfxr_preset_names

`sfxr_preset_names()`

The presets, as jsfxr names them. sfxr_preset also takes pickup, coin, laser, shoot, powerup, hit, hurt, blip, select (any case, spaces and _ ignored).

Returns `array`

### sfxr_preset

`sfxr_preset(name, [seed])`

A new sound of one kind, rolled like jsfxr's sfxr.generate(name): volume 0.25, 44100 Hz, 8 bits. The same seed gives the same params everywhere (and the same as jsfxr with GMSfxr's random numbers); no seed: a random one. Returns undefined for an unknown name.

Returns `struct` params

### sfxr_random

`sfxr_random([seed])`

Fully random params, like jsfxr's "random" button. Same as sfxr_preset("random", seed).

Returns `struct` params

### sfxr_mutate

`sfxr_mutate(params, [seed])`

A copy changed a little, like jsfxr's "mutate" button: about half of the parameters move by up to +-0.05.

Returns `struct` params

## Rendering

### sfxr_render

`sfxr_render(params, [seed])`

Makes the samples now and returns a wave: { buffer, bits, sample_rate, samples, bytes, clipped, truncated, seed, params }. buffer holds unsigned 8-bit or signed 16-bit mono samples (sample_size). The seed drives the noise; leave it out for SFXR_DEFAULT_SEED, so the same params always make the same wave. Free it with sfxr_wave_free. params may also be a jsfxr text (JSON or base58).

Returns `struct` wave

### sfxr_is_native

`sfxr_is_native()`

Whether sounds are rendered by the fast synth: the extension GMSfxr's native code (Windows, macOS, Linux, Android, iOS) or the extension GMSfxr_web's JavaScript (HTML5). false: in GML, where neither is there. All give the same bytes.

Returns `bool`

### sfxr_use_gml

`sfxr_use_gml(enable)`

true renders in GML even where the native code is there (for tests and comparisons); false goes back.

### sfxr_wave_free

`sfxr_wave_free(wave)`

Deletes a wave's buffer (not one that belongs to a sound: sfxr_sound_free does that).

### sfxr_set_max_seconds

`sfxr_set_max_seconds(seconds)`

The longest sound a render makes (10 s at first); longer ones are cut and their wave says truncated.

### sfxr_sound_create

`sfxr_sound_create(params, [seed])`

Renders params (or a jsfxr text, or a wave from sfxr_render) into a GameMaker sound for audio_play_sound and friends. Free it with sfxr_sound_free. For sounds you play often, sfxr_sound_cached or sfxr_play are simpler.

Returns `Asset.GMSound` sound, or -1

### sfxr_sound_wave

`sfxr_sound_wave(sound)`

The wave behind a sound made by GMSfxr (to draw it or save it), or undefined.

Returns `struct` wave

### sfxr_sound_seconds

`sfxr_sound_seconds(sound)`

How long a sound made by GMSfxr lasts, in seconds (0 for anything else). Use it instead of audio_sound_length, which throws on buffer sounds in GameMaker's HTML5 runner.

Returns `real`

### sfxr_sound_free

`sfxr_sound_free(sound)`

Stops and frees a sound made by GMSfxr (also a cached one: it leaves the cache). Its buffers are deleted a second later, when GameMaker is surely done with them.

## Background rendering

### sfxr_render_async

`sfxr_render_async(params, [callback], [seed], [budget_ms])`

Renders in the background, budget_ms (2 at first) of each frame, so long sounds never stall the game. Then calls callback(sound, job_id) with a sound to play (free it with sfxr_sound_free), or -1. Returns the job id.

Returns `real` job id

### sfxr_render_cancel

`sfxr_render_cancel(job_id)`

Stops a background render; its callback never comes.

### sfxr_render_pending

`sfxr_render_pending()`

How many background renders are waiting or running.

Returns `real`

## Cache and playing

### sfxr_sound_cached

`sfxr_sound_cached(params, [seed])`

The sound for these params, rendered the first time and kept: later calls with the same params (and seed) return the same sound at once. params may be a jsfxr text.

Returns `Asset.GMSound` sound, or -1

### sfxr_cache_warm

`sfxr_cache_warm(params, [seed], [budget_ms])`

Puts a sound into the cache in the background (see sfxr_render_async), so its first play costs nothing. Does nothing when it is cached already.

### sfxr_cache_has

`sfxr_cache_has(params, [seed])`

True when the sound for these params is in the cache.

Returns `bool`

### sfxr_cache_count

`sfxr_cache_count()`

How many sounds the cache holds.

Returns `real`

### sfxr_cache_clear

`sfxr_cache_clear()`

Frees every cached sound.

### sfxr_play

`sfxr_play(what, [options])`

Plays a sound and returns the voice of audio_play_sound. what: params or a jsfxr text (cached by sfxr_sound_cached) or a sound. options (all optional): { priority: 0, loop: false, gain: 1, pitch: 1, gain_jitter: 0, pitch_jitter: 0 }. With jitter, each play gets its own gain and pitch, up to that fraction above or below (pitch_jitter 0.05: 5% lower to 5% higher), so the same sound doesn't sound the same every time.

Returns `Id.Sound` voice, or -1

### sfxr_jitter_seed

`sfxr_jitter_seed(seed)`

Starts the random numbers of sfxr_play's jitter from a seed (for replays and tests).

### sfxr_last_play

`sfxr_last_play()`

The gain and pitch the last sfxr_play used: { gain, pitch }.

Returns `struct`

## Waves: drawing and WAV files

### sfxr_wave_peaks

`sfxr_wave_peaks(wave, columns)`

For drawing: the lowest and highest sample in each of `columns` equal parts, from -1 to 1. Returns an array of columns * 2 numbers: low, high, low, high...

Returns `array`

### sfxr_wave_to_wav

`sfxr_wave_to_wav(wave)`

A new buffer holding the wave as a WAV file (RIFF, PCM, mono). Delete it when done.

Returns `Id.Buffer`

### sfxr_wave_save_wav

`sfxr_wave_save_wav(wave, filename)`

Saves the wave as a WAV file.

## Text: jsfxr's JSON and base58

### sfxr_to_json

`sfxr_to_json(params)`

jsfxr's JSON text of the params (what JSON.stringify gives in jsfxr, number for number), on one line.

Returns `string`

### sfxr_from_json

`sfxr_from_json(text)`

Params from a JSON text such as jsfxr's (other fields are ignored, missing ones get jsfxr's defaults), or undefined when it isn't such a text. Numbers are read exactly, the same on every platform.

Returns `struct` params

### sfxr_to_b58

`sfxr_to_b58(params)`

jsfxr's short base58 text (as in its URLs after #). It holds the 23 synth parameters as 32-bit floats, but not sound_vol, sample_rate and sample_size: loading it gives volume 0.5, 44100 Hz, 8 bits, as in jsfxr.

Returns `string`

### sfxr_from_b58

`sfxr_from_b58(text)`

Params from jsfxr's base58 text (a leading # is fine), or undefined.

Returns `struct` params

### sfxr_from_text

`sfxr_from_text(text)`

Params from either jsfxr text: JSON ({...}) or base58 (also a whole jsfxr link: the part after the last #).

Returns `struct` params, or undefined

### sfxr_save

`sfxr_save(params, filename)`

Saves the params as jsfxr's JSON text.

### sfxr_load

`sfxr_load(filename)`

Params from a file of jsfxr's JSON or base58 text, or undefined.

Returns `struct` params

## Exact numbers in text
