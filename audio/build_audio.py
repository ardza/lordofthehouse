#!/usr/bin/env python3
"""Builds res://audio/** from downloaded CC0 sources plus original synthesis.

    python3 -I audio/build_audio.py <music_dir> <sfx_dir> <repo_audio_dir>

<music_dir> / <sfx_dir> hold the untouched downloads listed in CREDITS.md
(OpenGameArt, all CC0). Needs numpy and ffmpeg (libvorbis). Deterministic:
every random choice uses a fixed seed, so re-running gives identical files.

Output layout (ids match autoload/audio_director.gd):
  music/<id>.ogg      looping themes          (Vorbis q4, stereo)
  ambience/<id>.ogg   looping beds            (Vorbis q3, stereo, seamless)
  ui/<id>.wav         menu sounds             (16-bit mono)
  sfx/<id>_<n>.wav    battle / city one-shots (16-bit mono)

Parts marked "synth" below are original, generated here, CC0.
"""
import os
import subprocess
import sys
import wave

import numpy as np

SR = 44100
RNG = np.random.default_rng(1066)


# ------------------------------------------------------------------ io

def load(path, mono=True):
    """Decode any format through ffmpeg -> float32 [-1, 1] at SR."""
    ch = 1 if mono else 2
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", str(ch), "-ar", str(SR), "-"],
        check=True, capture_output=True).stdout
    a = np.frombuffer(raw, dtype=np.float32).copy()
    return a if mono else a.reshape(-1, 2)


def save_wav(path, a, peak=0.89):
    a = normalize(a, peak)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    pcm = (np.clip(a, -1, 1) * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(1 if pcm.ndim == 1 else 2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print("wrote", path, f"{len(a) / SR:.2f}s")


def save_ogg(path, a, q=3, peak=0.85):
    tmp = path + ".tmp.wav"
    save_wav(tmp, a, peak)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", tmp, "-c:a", "libvorbis", "-q:a", str(q), path], check=True)
    os.remove(tmp)
    print("wrote", path)


def encode_music(src, dst, q=4):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    a = load(src, mono=False)
    a = trim_silence(a)
    save_ogg(dst, a, q=q, peak=0.9)


# ------------------------------------------------------------------ dsp

def normalize(a, peak):
    m = np.max(np.abs(a)) if a.size else 0.0
    return a * (peak / m) if m > 1e-6 else a


def trim_silence(a, thresh=0.003):
    env = np.abs(a) if a.ndim == 1 else np.max(np.abs(a), axis=1)
    idx = np.where(env > thresh)[0]
    if idx.size == 0:
        return a
    return a[max(idx[0] - 64, 0): idx[-1] + 2048]


def fade(a, fin=0.003, fout=0.03):
    a = a.copy()
    n_in, n_out = int(fin * SR), int(fout * SR)
    if n_in:
        a[:n_in] *= np.linspace(0, 1, n_in)[:, None] if a.ndim == 2 else np.linspace(0, 1, n_in)
    if n_out:
        a[-n_out:] *= np.linspace(1, 0, n_out)[:, None] if a.ndim == 2 else np.linspace(1, 0, n_out)
    return a


def onepole_lp(a, cutoff):
    """Simple one-pole low-pass (vectorised via cumulative filtering in blocks)."""
    k = np.exp(-2 * np.pi * cutoff / SR)
    out = np.empty_like(a)
    acc = np.zeros(a.shape[1:]) if a.ndim == 2 else 0.0
    for i in range(len(a)):
        acc = (1 - k) * a[i] + k * acc
        out[i] = acc
    return out


def fft_filter(a, lo=0.0, hi=None):
    """Brick-wall band filter in the frequency domain with soft 1-octave skirts."""
    n = len(a)
    f = np.fft.rfftfreq(n, 1 / SR)
    g = np.ones_like(f)
    if lo > 0:
        g *= np.clip(np.log2(np.maximum(f, 1) / lo) + 1, 0, 1)
    if hi:
        g *= np.clip(1 - np.log2(np.maximum(f, 1) / hi), 0, 1)
    if a.ndim == 1:
        return np.fft.irfft(np.fft.rfft(a) * g, n)
    return np.stack([np.fft.irfft(np.fft.rfft(a[:, c]) * g, n) for c in range(a.shape[1])], axis=1)


def resample(a, rate):
    """Pitch/speed change by linear interpolation (rate > 1 = higher, shorter)."""
    n = int(len(a) / rate)
    x = np.arange(n) * rate
    return np.interp(x, np.arange(len(a)), a) if a.ndim == 1 else \
        np.stack([np.interp(x, np.arange(len(a)), a[:, c]) for c in range(a.shape[1])], axis=1)


def mix_at(dst, src, t, gain=1.0):
    i = int(t * SR)
    if i < 0:
        src, i = src[-i:], 0
    if i >= len(dst):
        return
    n = min(len(src), len(dst) - i)
    dst[i:i + n] += src[:n] * gain


def loopify(a, xfade=2.0):
    """Seamless loop: crossfade the tail into the head (equal power)."""
    n = int(xfade * SR)
    head, body, tail = a[:n], a[n:-n] if len(a) > 2 * n else a[n:], a[-n:]
    t = np.linspace(0, np.pi / 2, n)
    fi, fo = np.sin(t), np.cos(t)
    if a.ndim == 2:
        fi, fo = fi[:, None], fo[:, None]
    joined = tail * fo + head * fi
    return np.concatenate([joined, body])


def stereo_widen(m, delay_ms=11.0):
    d = int(delay_ms * SR / 1000)
    r = np.concatenate([np.zeros(d), m[:-d]]) if d else m
    return np.stack([m, r * 0.96], axis=1)


def env_exp(n, tau):
    return np.exp(-np.arange(n) / (tau * SR))


# ------------------------------------------------------------------ synth (original, CC0)

def synth_thump(freq=90.0, dur=0.35, tau=0.07, noise=0.25, noise_tau=0.012, lp=1800):
    """Wooden knock / stamp: decaying sine with downward pitch glide + noise click."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = freq * (1 + 0.6 * np.exp(-t / 0.02))
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * env_exp(n, tau)
    click = fft_filter(RNG.standard_normal(n), 200, lp) * env_exp(n, noise_tau) * noise
    return fade(body + click, 0.0005, 0.02)


def synth_pluck(freq=98.0, dur=0.5, damp=0.996):
    """Karplus-Strong plucked string (bow release twang)."""
    n = int(dur * SR)
    p = int(SR / freq)
    buf = RNG.uniform(-1, 1, p)
    out = np.empty(n)
    for i in range(n):
        out[i] = buf[i % p]
        buf[i % p] = damp * 0.5 * (buf[i % p] + buf[(i + 1) % p])
    return fade(out * env_exp(n, 0.12), 0.0005, 0.05)


def synth_bell(freq=660.0, dur=1.2):
    """Small hand bell: inharmonic partials with staggered decays."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for ratio, amp, tau in [(1.0, 1.0, 0.45), (2.76, 0.5, 0.25), (5.4, 0.25, 0.12), (8.93, 0.12, 0.07)]:
        out += amp * np.sin(2 * np.pi * freq * ratio * t) * env_exp(n, tau)
    return fade(out, 0.001, 0.1)


def synth_rumble(dur, lo=30, hi=180):
    n = int(dur * SR)
    return fft_filter(RNG.standard_normal(n), lo, hi)


# ------------------------------------------------------------------ build

def main():
    music_dir, sfx_dir, out = sys.argv[1], sys.argv[2], sys.argv[3]
    M = lambda f: os.path.join(music_dir, f)
    S = lambda *p: os.path.join(sfx_dir, *p)
    O = lambda *p: os.path.join(out, *p)

    # ---- music (RandomMind, "Medieval:" series, CC0)
    for dst, src in [("menu", "Loop_The_Bards_Tale.wav"), ("realm", "Exploration.wav"),
                     ("city", "Loop_Market_Day.wav"), ("court", "Loop_Kings_Feast_0.wav"),
                     ("battle", "battle_1.wav"), ("victory", "victory.wav"), ("defeat", "defeat.wav")]:
        encode_music(M(src), O("music", dst + ".ogg"))

    # ---- ambience
    wind = load(S("wind_background_noise_2", "wind_background_noise_2.wav"))
    wind = wind[: int(64 * SR)]
    save_ogg(O("ambience", "wind.ogg"), loopify(stereo_widen(fft_filter(wind, 40, 9000)), 3.0))

    rain = load(S("amb_rain_loop_1", "amb_rain_loop_1.ogg"), mono=False)
    save_ogg(O("ambience", "rain.ogg"), loopify(rain, 1.5))

    pub = load(S("pub", "crowded_pub_2025_1.ogg"), mono=False)
    save_ogg(O("ambience", "tavern.ogg"), loopify(pub, 2.5))

    # Town: distant market murmur (the pub crowd, low-passed and pushed back),
    # a smithy hammering across the square, footsteps in the mud, a dog-less
    # quiet bell now and then. Mixed here (sources CC0; the mix is original).
    dur = 60.0
    n = int(dur * SR)
    town = np.zeros(n)
    murmur = load(S("pub", "crowded_pub_2025_1.ogg"))
    murmur = np.tile(murmur, int(np.ceil(n / len(murmur))) + 1)[:n]
    town += fft_filter(murmur, 120, 2200) * 0.55
    anvil = trim_silence(load(S("forger", "forger.ogg")))
    anvil = fft_filter(anvil, 150, 3000)
    t = 3.0
    while t < dur - 4:
        for k in range(RNG.integers(3, 6)):
            mix_at(town, anvil, t + k * 0.62 + RNG.uniform(-0.03, 0.03), 0.16)
        t += RNG.uniform(7.0, 13.0)
    steps = [trim_silence(load(S("x_tinysized", "sfx-cc0", f"mud-steps-0{i}.wav"))) for i in range(1, 6)]
    t = 1.0
    while t < dur - 3:
        for k in range(RNG.integers(4, 9)):
            mix_at(town, steps[RNG.integers(0, 5)], t + k * 0.55, RNG.uniform(0.05, 0.1))
        t += RNG.uniform(5.0, 11.0)
    for bt in (17.0, 46.0):
        mix_at(town, fft_filter(synth_bell(520, 2.0), 100, 4000), bt, 0.07)
    town += synth_rumble(dur, 40, 300) * 0.05
    save_ogg(O("ambience", "town.ogg"), loopify(stereo_widen(town, 13.0), 2.5))

    # Battle: shouting crowd, steady far-off clangour, low rumble of feet.
    n = int(dur * SR)
    bat = np.zeros(n)
    shout = load(S("crowd_shouting", "crowd_shouting.ogg"))
    shout = np.tile(shout, int(np.ceil(n / len(shout))) + 1)[:n]
    bat += fft_filter(shout, 150, 3500) * 0.7
    clashes = [trim_silence(load(S("x_sword_clash_-_starninjas_0", f"sword_clash.{i}.ogg"))) for i in range(1, 11)]
    t = 0.2
    while t < dur - 1:
        c = fft_filter(clashes[RNG.integers(0, 10)], 200, 3500)
        mix_at(bat, c, t, RNG.uniform(0.06, 0.16))
        t += RNG.exponential(0.35)
    bat += synth_rumble(dur, 25, 160) * 0.35
    save_ogg(O("ambience", "battle.ogg"), loopify(stereo_widen(bat, 9.0), 2.0))

    # ---- UI (Kenney UI SFX Set CC0, Tinysized CC0, synth)
    K = lambda f: trim_silence(load(S("x_UI_SFX_Set", f)))
    save_wav(O("ui", "move.wav"), fade(fft_filter(K("rollover2.wav"), 300, 6000)), 0.5)
    confirm = K("click3.wav")
    knock = synth_thump(180, 0.18, 0.035, 0.35, 0.006, 3000)
    c = np.zeros(max(len(confirm), len(knock)))
    c[: len(knock)] += knock * 0.7
    c[: len(confirm)] += confirm
    save_wav(O("ui", "confirm.wav"), fade(c), 0.75)
    save_wav(O("ui", "back.wav"), fade(resample(K("rollover4.wav"), 0.82)), 0.6)
    save_wav(O("ui", "snap.wav"), fade(K("switch7.wav")), 0.65)
    # Decree: the royal seal pressed into wax - heavy wooden thump, a soft
    # waxy squelch and a small bell. synth (original, CC0).
    d = np.zeros(int(1.4 * SR))
    mix_at(d, synth_thump(70, 0.5, 0.09, 0.5, 0.02, 1200), 0.0, 1.0)
    squelch = fft_filter(RNG.standard_normal(int(0.12 * SR)), 300, 1500) * env_exp(int(0.12 * SR), 0.03)
    mix_at(d, squelch, 0.015, 0.25)
    mix_at(d, synth_bell(880, 1.2), 0.09, 0.22)
    save_wav(O("ui", "decree.wav"), fade(d, 0.0005, 0.15), 0.85)
    # Error: two dull descending knocks. synth (original, CC0).
    e = np.zeros(int(0.42 * SR))
    mix_at(e, synth_thump(150, 0.2, 0.04, 0.2, 0.006, 1500), 0.0)
    mix_at(e, synth_thump(105, 0.22, 0.05, 0.2, 0.006, 1200), 0.16)
    save_wav(O("ui", "error.wav"), fade(e), 0.7)
    for i in (1, 2):
        save_wav(O("ui", f"page_{i}.wav"),
                 fade(trim_silence(load(S("x_tinysized", "sfx-cc0", f"book-page-0{i}.wav")))), 0.6)

    # ---- SFX
    for i, f in enumerate(["theircoming.ogg", "theircoming3.ogg"], 1):
        d_ = os.path.splitext(f)[0]
        save_wav(O("sfx", f"horn_{i}.wav"), fade(trim_silence(load(S(d_, f)))[: int(6.5 * SR)], 0.002, 1.2))
    clash_src = [S("x_sword_clash_-_starninjas_0", f"sword_clash.{i}.ogg") for i in (1, 3, 5, 7)] + \
                [S("x_tinysized", "sfx-cc0", f"sword-clash-0{i}.wav") for i in (1, 3)]
    for i, p in enumerate(clash_src, 1):
        save_wav(O("sfx", f"clash_{i}.wav"), fade(trim_silence(load(p))))
    # Volley: a line of bowstrings loosing (synth plucks) and the arrows'
    # whoosh (Swishes pack), layered with timing jitter. Mix is original.
    swishes = [trim_silence(load(S("x_swishes", "swishes", f"swish-{i}.wav"))) for i in range(1, 14)]
    for v in (1, 2):
        vol = np.zeros(int(1.6 * SR))
        for k in range(14):
            t0 = RNG.uniform(0.0, 0.32)
            mix_at(vol, fft_filter(synth_pluck(RNG.uniform(85, 130), 0.4), 60, 2500), t0, RNG.uniform(0.25, 0.45))
            sw = resample(swishes[RNG.integers(0, 13)], RNG.uniform(0.8, 1.15))
            mix_at(vol, sw, t0 + RNG.uniform(0.03, 0.1), RNG.uniform(0.35, 0.7))
        save_wav(O("sfx", f"volley_{v}.wav"), fade(vol, 0.001, 0.25))
    # Arrow hits: a dull thock into wood/shield with a splintery crack. synth +
    # Tinysized twigs (CC0).
    twigs = [trim_silence(load(S("x_tinysized", "sfx-cc0", f"wood-twigs-break-0{i}.wav"))) for i in (1, 2)]
    for i in (1, 2, 3):
        h = np.zeros(int(0.45 * SR))
        mix_at(h, synth_thump(RNG.uniform(140, 200), 0.3, 0.035, 0.6, 0.004, 4000), 0.0)
        mix_at(h, twigs[i % 2][: int(0.25 * SR)], 0.0, 0.35)
        save_wav(O("sfx", f"arrow_hit_{i}.wav"), fade(h), 0.8)
    # March: a file of soldiers in step - leather and mail footsteps on a
    # 2-per-second grid with human jitter. Footsteps pack (CC0); mix original.
    foot_dir = S("x_footsteps", "footsteps")
    feet = [trim_silence(load(os.path.join(foot_dir, f))) for f in sorted(os.listdir(foot_dir)) if f.endswith(".ogg")]
    for m in (1, 2):
        mr = np.zeros(int(3.2 * SR))
        for soldier in range(12):
            off = RNG.uniform(-0.06, 0.06)
            g = RNG.uniform(0.15, 0.35)
            for beat in range(6):
                mix_at(mr, feet[RNG.integers(0, len(feet))], 0.05 + beat * 0.5 + off + RNG.uniform(-0.02, 0.02), g)
        mr += synth_rumble(3.2, 30, 140) * 0.15
        save_wav(O("sfx", f"march_{m}.wav"), fade(mr, 0.05, 0.3))
    # Deaths: qubodup's vocal pain set (CC0).
    for i, k in enumerate((2, 5, 9, 13), 1):
        save_wav(O("sfx", f"death_{i}.wav"), fade(trim_silence(load(S("x_screams", f"slightscream-{k:02d}.flac")))))
    # Rout: panicked shouting and running feet.
    shout_full = load(S("crowd_shouting", "crowd_shouting.ogg"))
    r = shout_full[int(4 * SR): int(7.5 * SR)].copy()
    for k in range(16):
        mix_at(r, feet[RNG.integers(0, len(feet))], k * 0.2 + RNG.uniform(0, 0.08), 0.3)
    save_wav(O("sfx", "rout_1.wav"), fade(r, 0.2, 0.6))
    # Cheers: the crowd shout lifted a little, and with applause.
    clap = load(S("applause", "applause-clapping-church-crowd-immersive.wav"))
    c1 = fft_filter(shout_full[int(12 * SR): int(15 * SR)], 180, 7000)
    save_wav(O("sfx", "cheer_1.wav"), fade(c1, 0.15, 0.7))
    c2 = shout_full[int(20 * SR): int(23.5 * SR)].copy() * 0.8
    mix_at(c2, clap[int(1.0 * SR): int(4.5 * SR)], 0.0, 0.6)
    save_wav(O("sfx", "cheer_2.wav"), fade(c2, 0.15, 0.7))
    # Build: hammering on timber, sawing, hammer on iron.
    h1 = trim_silence(load(S("x_tinysized", "sfx-cc0", "metal-hammer-hit-01.wav")))
    b1 = np.zeros(int(1.6 * SR))
    for k in range(4):
        mix_at(b1, synth_thump(RNG.uniform(160, 220), 0.25, 0.04, 0.8, 0.008, 2500), k * 0.36, 0.8)
    save_wav(O("sfx", "build_1.wav"), fade(b1, 0.001, 0.2))
    save_wav(O("sfx", "build_2.wav"), fade(trim_silence(load(S("x_tinysized", "sfx-cc0", "handsaw-sawing-wood-01.wav"))), 0.01, 0.2))
    b3 = np.zeros(int(1.4 * SR))
    for k in range(3):
        mix_at(b3, h1, k * 0.42, 1.0)
    save_wav(O("sfx", "build_3.wav"), fade(b3, 0.001, 0.2))


if __name__ == "__main__":
    main()
