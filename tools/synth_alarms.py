#!/usr/bin/env python3
"""Synthesises the cockpit alarm sounds in assets/audio/ from scratch.

Every sound here is generated from sine waves, noise and envelopes: nothing is sampled
or copied from a recording. Looping sounds are built on a circular time base (events are
placed on a periodic grid and convolved around the loop), so they loop without a click.

    python3 tools/synth_alarms.py          # writes assets/audio/*.ogg (needs ffmpeg); add --wav to keep .wav copies

Requires numpy. ffmpeg is optional (without it .wav files are written instead).
"""
import os
import shutil
import subprocess
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
rng = np.random.default_rng(7)


def t_axis(seconds):
    return np.arange(int(round(seconds * SR))) / SR


def circ_place(length, times, kernel, gains=None):
    """Place `kernel` at each time (s) on a loop of `length` samples, wrapping around."""
    buf = np.zeros(length)
    for i, t in enumerate(times):
        g = 1.0 if gains is None else gains[i]
        start = int(round(t * SR)) % length
        k = kernel * g
        n = len(k)
        idx = (start + np.arange(n)) % length
        np.add.at(buf, idx, k)
    return buf


def chime(f0, decay, seconds, partials=((1.0, 1.0), (2.0, 0.35), (3.0, 0.12), (4.2, 0.05))):
    """A struck electronic chime: a few partials with an exponential decay and a 2 ms attack."""
    t = t_axis(seconds)
    s = np.zeros_like(t)
    for ratio, amp in partials:
        s += amp * np.sin(2 * np.pi * f0 * ratio * t) * np.exp(-t / (decay / ratio ** 0.5))
    attack = np.clip(t / 0.002, 0, 1)
    release = np.clip((seconds - t) / 0.04, 0, 1)  # no click where the kernel ends
    return s * attack * release


def bandnoise(n, lo, hi):
    spec = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1 / SR)
    spec[(f < lo) | (f > hi)] = 0
    x = np.fft.irfft(spec, n)
    return x / (np.max(np.abs(x)) + 1e-9)


def normalise(x, peak=0.89):
    return x / (np.max(np.abs(x)) + 1e-9) * peak


def fade(x, fin=0.003, fout=0.02):
    n = len(x)
    a, b = int(fin * SR), int(fout * SR)
    env = np.ones(n)
    if a:
        env[:a] = np.linspace(0, 1, a)
    if b:
        env[n - b:] = np.linspace(1, 0, b)
    return x * env


# --- the sounds ---------------------------------------------------------------------

def master_warning():
    """Continuous repetitive chime (red warning): a bright two-partial chime twice a second."""
    L = SR  # 1 s loop, two chimes
    k = chime(1340, 0.11, 0.45, ((1.0, 1.0), (1.5, 0.45), (2.0, 0.25), (3.0, 0.08)))
    return normalise(circ_place(L, [0.0, 0.5], k)), True


def master_caution():
    """Single chime (amber caution): one softer, lower chime that rings out."""
    k = chime(880, 0.32, 1.4, ((1.0, 1.0), (2.0, 0.3), (2.99, 0.1), (4.1, 0.03)))
    return normalise(fade(k, 0.002, 0.2), 0.8), False


def fire_bell():
    """Electric fire bell: a striker hits a metal gong ~19 times a second."""
    L = SR  # 1 s loop
    t = t_axis(0.25)
    f0 = 1180.0
    gong = np.zeros_like(t)
    for ratio, amp, dec in ((1.0, 1.0, 0.16), (2.32, 0.55, 0.09), (4.25, 0.3, 0.05), (6.63, 0.15, 0.03)):
        gong += amp * np.sin(2 * np.pi * f0 * ratio * t) * np.exp(-t / dec)
    click = bandnoise(len(t), 2000, 7000) * np.exp(-t / 0.002) * 0.25
    k = (gong + click) * np.clip(t / 0.0008, 0, 1)
    n = 19
    times = np.arange(n) / n
    gains = 0.85 + 0.15 * rng.random(n)
    return normalise(circ_place(L, times, k, gains)), True


def overspeed_clacker():
    """Overspeed clacker, as on a Boeing: a hard, dry mechanical clack about 10 times a
    second (an electric clapper hitting the panel), loud and impossible to ignore."""
    L = SR // 2  # 0.5 s loop, 5 clacks
    t = t_axis(0.045)
    snap = bandnoise(len(t), 1800, 7500) * np.exp(-t / 0.0025)
    body = np.sin(2 * np.pi * 520 * t) * np.exp(-t / 0.006)
    panel = np.sin(2 * np.pi * 1730 * t) * np.exp(-t / 0.004) * 0.5
    rattle = bandnoise(len(t), 600, 2500) * np.exp(-t / 0.012) * 0.3
    k = 1.1 * snap + 0.7 * body + panel + rattle
    times = np.arange(5) / 10
    gains = [1.0, 0.94, 0.98, 0.92, 0.97]
    return normalise(np.tanh(1.5 * normalise(circ_place(L, times, k, gains)))), True


def stick_shaker():
    """Stick shaker: an electric motor spinning a weight that rattles the control column."""
    L = SR  # 1 s loop
    rate = 23  # shakes per second
    t = t_axis(0.09)
    thump = np.sin(2 * np.pi * 75 * t) * np.exp(-t / 0.018)
    rattle = bandnoise(len(t), 500, 3500) * np.exp(-t / 0.007) * 0.55
    knock = np.sin(2 * np.pi * 190 * t) * np.exp(-t / 0.01) * 0.6
    k = thump + rattle + knock
    times = np.arange(rate) / rate
    gains = 0.8 + 0.2 * rng.random(rate)
    x = circ_place(L, times, k, gains)
    tl = t_axis(1.0)
    motor = 0.12 * np.sin(2 * np.pi * 138 * tl) + 0.06 * np.sin(2 * np.pi * 276 * tl)  # whole cycles per loop
    return normalise(x + motor), True


def stall_cricket():
    """Stall 'cricket': bursts of short, high electronic chirps."""
    L = int(SR * 1.0)
    t = t_axis(0.035)
    chirp_f = 2900
    k = np.sin(2 * np.pi * chirp_f * t + 2 * np.pi * 400 * t ** 2 / 0.035) * np.sin(np.pi * t / 0.035) ** 2
    times = []
    for group in (0.0, 0.5):
        times += [group + i * 0.065 for i in range(4)]
    return normalise(circ_place(L, times, k), 0.8), True


def gear_horn():
    """Landing gear configuration horn: a steady, harsh buzzer."""
    tl = t_axis(1.0)
    x = np.zeros_like(tl)
    f = 470  # whole cycles in the 1 s loop
    for h in range(1, 14, 2):  # odd harmonics: a square-ish buzz
        x += np.sin(2 * np.pi * f * h * tl) / h
    x += 0.35 * np.sin(2 * np.pi * 588 * tl)  # a second reed slightly above
    x *= 1 + 0.12 * np.sin(2 * np.pi * 30 * tl)  # a little rasp
    return normalise(np.tanh(1.6 * x)), True


def formant_tone(f, formants, seconds, harmonics=24):
    """A buzzy, voice-like tone: harmonics of the gliding pitch `f` (an array, Hz), each
    weighted by how close it sits to the (moving) formant resonances. `formants` is a list
    of (centre Hz array or number, width Hz, gain)."""
    n = len(f)
    phase = 2 * np.pi * np.cumsum(f) / SR
    out = np.zeros(n)
    for k in range(1, harmonics + 1):
        fk = f * k
        w = np.zeros(n)
        for centre, width, gain in formants:
            w += gain * np.exp(-0.5 * ((fk - centre) / width) ** 2)
        w *= fk < 6000  # nothing above the cockpit speaker's range
        out += w * np.sin(k * phase) / k ** 0.3
    return out


def gpws_whoop():
    """GPWS 'whoop whoop' (played before the spoken PULL UP): two fast, buzzy rising
    sweeps that sound half like a siren and half like a voice saying "whoop", as on a
    real airliner's ground proximity warning computer."""
    one_len = 0.36
    t = t_axis(one_len)
    u = t / one_len
    f = 190 * (760 / 190) ** (u ** 1.15)  # an exponential glide up, ending high
    # the 'oo' opening to an 'aw' as the pitch rises
    f1 = 300 + 520 * u
    f2 = 800 + 500 * u
    tone = formant_tone(f, [(f1, 140, 1.0), (f2, 220, 0.55), (2600, 500, 0.12)], one_len)
    # swells in, then the hard stop of the 'p'
    env = np.clip(t / 0.05, 0, 1) ** 1.5 * (0.55 + 0.45 * u) * np.clip((one_len - t) / 0.012, 0, 1)
    w = np.tanh(2.2 * normalise(tone) * env)
    gap = np.zeros(int(0.075 * SR))
    tail = np.zeros(int(0.04 * SR))
    return normalise(np.concatenate([w, gap, w, tail])), False


def windshear_siren():
    """Reactive windshear siren: a two-tone hi-lo siren, about a second, played before the
    spoken WINDSHEAR WINDSHEAR WINDSHEAR."""
    seconds = 0.96
    t = t_axis(seconds)
    step = 0.12  # each tone
    hi = (np.floor(t / step) % 2) == 0
    target = np.where(hi, 1180.0, 840.0)
    # a short glide between the tones, like an electronic siren
    k = np.exp(-1 / (0.006 * SR))
    f = np.empty_like(target)
    f[0] = target[0]
    for i in range(1, len(target)):
        f[i] = f[i - 1] * k + target[i] * (1 - k)
    phase = 2 * np.pi * np.cumsum(f) / SR
    tone = np.sin(phase) + 0.45 * np.sin(2 * phase) + 0.25 * np.sin(3 * phase) + 0.1 * np.sin(5 * phase)
    return normalise(fade(np.tanh(1.8 * tone), 0.004, 0.03), 0.85), False


def autopilot_disconnect():
    """Autopilot disconnect wail: a tone warbling between two pitches, about 1.6 s."""
    seconds = 1.6
    t = t_axis(seconds)
    f = 1000 + 260 * np.sign(np.sin(2 * np.pi * 5.5 * t)) * (1 - np.exp(-np.abs(np.sin(2 * np.pi * 5.5 * t)) * 8))
    phase = 2 * np.pi * np.cumsum(f) / SR
    tone = np.sin(phase) + 0.3 * np.sin(3 * phase)
    return normalise(fade(tone, 0.01, 0.15), 0.8), False


def cabin_chime():
    """Cabin PA 'hi-lo' chime: two soft tones."""
    a = chime(1046, 0.5, 1.0, ((1.0, 1.0), (2.0, 0.15), (3.0, 0.04)))
    b = chime(830, 0.6, 1.6, ((1.0, 1.0), (2.0, 0.15), (3.0, 0.04)))
    out = np.zeros(int(2.2 * SR))
    out[: len(a)] += a
    s = int(0.55 * SR)
    out[s: s + len(b)] += b
    return normalise(fade(out, 0.002, 0.3), 0.7), False


SOUNDS = {
    "master_warning_loop": master_warning,
    "master_caution": master_caution,
    "fire_bell_loop": fire_bell,
    "overspeed_clacker_loop": overspeed_clacker,
    "stick_shaker_loop": stick_shaker,
    "stall_cricket_loop": stall_cricket,
    "gear_horn_loop": gear_horn,
    "gpws_whoop": gpws_whoop,
    "windshear_siren": windshear_siren,
    "autopilot_disconnect": autopilot_disconnect,
    "cabin_chime": cabin_chime,
}


def write_wav(path, x):
    pcm = (np.clip(x, -1, 1) * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def main():
    import sys
    keep_wav = "--wav" in sys.argv
    os.makedirs(OUT, exist_ok=True)
    have_ffmpeg = shutil.which("ffmpeg") is not None
    for name, fn in SOUNDS.items():
        x, looped = fn()
        if looped:
            # The seam (last sample back to the first) must be no bigger a step than
            # the sound already makes between neighbouring samples.
            assert abs(x[0] - x[-1]) <= np.max(np.abs(np.diff(x))) * 1.01, name
        wav = os.path.join(OUT, name + ".wav")
        write_wav(wav, x)
        if have_ffmpeg:
            ogg = os.path.join(OUT, name + ".ogg")
            subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "6", ogg], check=True)
            if not keep_wav:
                os.remove(wav)
        print(f"{name:26s} {len(x) / SR:5.2f} s {'loop' if looped else 'one-shot'}")


if __name__ == "__main__":
    main()
