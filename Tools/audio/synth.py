#!/usr/bin/env python3
"""Fruit Stack - offline, deterministic audio synthesizer.

Renders every sound effect and the looping background music for the game from
scratch (no samples). Only depends on numpy. All randomness comes from fixed
seeds, so running the script twice produces identical files.

    Tools/audio/.venv/bin/python Tools/audio/synth.py            # everything
    Tools/audio/.venv/bin/python Tools/audio/synth.py --sfx      # sfx only
    Tools/audio/.venv/bin/python Tools/audio/synth.py --music    # music only

Outputs:
    FruitStack/Resources/Audio/sfx_*.wav       44.1 kHz / 16-bit / mono
    FruitStack/Resources/Audio/music_market.m4a  AAC 160 kbps stereo, seamless loop
    Tools/audio/build/music_market.wav         lossless master (not shipped)

Sound palette: Karplus-Strong plucked strings (ukulele, upright bass), modal
mallet synthesis (marimba / kalimba / wood block / soft bell), STFT-shaped
noise (juice, shaker, whoosh, reverb tails), and an additive clarinet.
"""

import argparse
import math
import shutil
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np

SR = 44100
TWO_PI = 2.0 * math.pi
LN1000 = math.log(1000.0)  # for T60 -> exponential decay

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
OUT_DIR = REPO / "FruitStack" / "Resources" / "Audio"
BUILD_DIR = HERE / "build"


# =============================================================================
# Basic helpers
# =============================================================================

def midi_hz(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def lerp(a, b, u):
    return a + (b - a) * u


def db(x):
    return 20.0 * math.log10(max(x, 1e-12))


def undb(d):
    return 10.0 ** (d / 20.0)


def nsamp(seconds):
    return int(round(seconds * SR))


def tvec(n):
    return np.arange(n) / SR


def decay(t, t60):
    """Exponential amplitude decay reaching -60 dB at t60 seconds."""
    return np.exp(-LN1000 * t / t60)


def add_at(buf, sig, start):
    """Mix `sig` into `buf` starting at sample `start` (clipped to buf)."""
    start = int(start)
    if start >= len(buf) or len(sig) == 0:
        return
    if start < 0:
        sig = sig[-start:]
        start = 0
    end = min(len(buf), start + len(sig))
    buf[start:end] += sig[: end - start]


def fit(x, n):
    if len(x) >= n:
        return x[:n].copy()
    return np.concatenate([x, np.zeros(n - len(x))])


# ---- frequency-domain (zero-phase) filtering --------------------------------

def _lp(f, fc, order=2):
    return 1.0 / np.sqrt(1.0 + (f / fc) ** (2 * order))


def _hp(f, fc, order=2):
    with np.errstate(divide="ignore"):
        r = np.where(f > 0, fc / np.maximum(f, 1e-9), 1e9)
    return 1.0 / np.sqrt(1.0 + r ** (2 * order))


def _bump(f, fc, gain_db, bw_oct=1.0):
    with np.errstate(divide="ignore"):
        lf = np.log2(np.maximum(f, 1.0) / fc)
    return 10.0 ** (gain_db / 20.0 * np.exp(-0.5 * (lf / (bw_oct / 2.0)) ** 2))


def spectral(x, resp, circular=False, pad=8192):
    """Apply a real, zero-phase magnitude response resp(freqs) to x."""
    x = np.asarray(x, dtype=np.float64)
    if circular:
        X = np.fft.rfft(x)
        f = np.fft.rfftfreq(len(x), 1.0 / SR)
        return np.fft.irfft(X * resp(f), len(x))
    n = len(x) + 2 * pad
    xp = np.zeros(n)
    xp[pad: pad + len(x)] = x
    X = np.fft.rfft(xp)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    return np.fft.irfft(X * resp(f), n)[pad: pad + len(x)]


def lowpass(x, fc, order=2, **kw):
    return spectral(x, lambda f: _lp(f, fc, order), **kw)


def highpass(x, fc, order=2, **kw):
    return spectral(x, lambda f: _hp(f, fc, order), **kw)


def bandpass(x, lo, hi, order=2, **kw):
    return spectral(x, lambda f: _hp(f, lo, order) * _lp(f, hi, order), **kw)


# ---- STFT shaped noise ------------------------------------------------------

def shaped_noise(dur, mag_fn, seed, nfft=1024, hop=256):
    """Noise whose spectrum follows mag_fn(t, f) over time (t, f broadcast).

    With mag_fn == 1 the result is roughly unit-variance white noise.
    """
    n = nsamp(dur)
    rng = np.random.default_rng(seed)
    nfr = n // hop + nfft // hop + 2
    win = 0.5 - 0.5 * np.cos(TWO_PI * np.arange(nfft) / nfft)
    freqs = np.fft.rfftfreq(nfft, 1.0 / SR)
    tc = np.arange(nfr) * hop / SR  # frame k is centred on output sample k*hop
    mags = np.broadcast_to(mag_fn(tc[:, None], freqs[None, :]), (nfr, len(freqs)))
    ph = rng.uniform(0, TWO_PI, (nfr, len(freqs)))
    frames = np.fft.irfft(mags * np.exp(1j * ph), nfft, axis=1) * win[None, :]
    frames *= math.sqrt(nfft) / math.sqrt(1.5)
    out = np.zeros(nfr * hop + nfft)
    for k in range(nfr):
        out[k * hop: k * hop + nfft] += frames[k]
    # frame k is centred on sample k*hop - nfft/2 + nfft/2 = k*hop
    return out[nfft // 2: nfft // 2 + n]


# =============================================================================
# Instruments / generators
# =============================================================================

def ks_pluck(freq, dur, t60=1.4, damp=0.18, pos=0.2, bright=0.5, seed=0,
             attack=0.0012, smooth_exc=None):
    """Karplus-Strong plucked string, block-vectorised.

    Loop filter = 3-tap linear-phase lowpass (damp, 1-2*damp, damp) convolved
    with a 2-tap fractional delay, so the loop delay is exactly SR/freq.
    `bright` (0..1) sets the excitation lowpass; `pos` the pluck position comb.
    """
    D = SR / freq
    N = int(math.floor(D - 1.0))
    frac = (D - 1.0) - N
    taps = np.convolve([damp, 1.0 - 2.0 * damp, damp], [1.0 - frac, frac])
    g = 10.0 ** (-3.0 * (D / SR) / t60)
    total = nsamp(dur)
    L = N + 3
    rng = np.random.default_rng(seed)
    exc = rng.uniform(-1.0, 1.0, L)
    fc = freq * lerp(2.5, 24.0, bright) if smooth_exc is None else smooth_exc
    exc = lowpass(exc, fc, order=1, circular=True)
    p = max(1, int(pos * N))
    exc = exc - np.roll(exc, p)
    exc -= exc.mean()
    exc /= (np.max(np.abs(exc)) + 1e-12)
    y = np.zeros(total + L)
    y[:L] = exc
    t0, t1, t2, t3 = (float(v) for v in taps)
    for s in range(L, total + L, N):
        e = min(s + N, total + L)
        y[s:e] = g * (t0 * y[s - N:e - N] + t1 * y[s - N - 1:e - N - 1]
                      + t2 * y[s - N - 2:e - N - 2] + t3 * y[s - N - 3:e - N - 3])
    out = y[:total]
    na = max(2, nsamp(attack))
    out[:na] *= 0.5 - 0.5 * np.cos(np.linspace(0, math.pi, na))
    return out


def modal(dur, modes, attack=0.0008, glide=None):
    """Sum of exponentially decaying sinusoids.

    modes: iterable of (freq, amp, t60). glide: optional (ratio, time) - each
    mode starts at freq*ratio and slides exponentially to freq.
    """
    n = nsamp(dur)
    t = tvec(n)
    out = np.zeros(n)
    for f, a, t60 in modes:
        if f >= SR * 0.45:
            continue
        if glide is None:
            ph = TWO_PI * f * t
        else:
            ratio, gt = glide
            inst = f * (1.0 + (ratio - 1.0) * np.exp(-t / gt))
            ph = TWO_PI * np.cumsum(inst) / SR
        out += a * decay(t, t60) * np.sin(ph)
    out *= 1.0 - np.exp(-t / max(attack, 1e-5))
    return out


def droplet(f0, f1, sweep, t60, dur, attack=0.0015):
    """Bubble/droplet 'plip': sine whose pitch rises from f0 to f1."""
    n = nsamp(dur)
    t = tvec(n)
    k = np.minimum(t / sweep, 1.0)
    inst = f0 * (f1 / f0) ** (1.0 - (1.0 - k) ** 2)
    ph = TWO_PI * np.cumsum(inst) / SR
    env = decay(t, t60) * (1.0 - np.exp(-t / attack))
    return env * np.sin(ph)


def noise_burst(dur, lo, hi, tau, seed, attack=0.0008, order=2):
    n = nsamp(dur)
    t = tvec(n)
    rng = np.random.default_rng(seed)
    x = bandpass(rng.standard_normal(n), lo, hi, order=order)
    x /= (np.max(np.abs(x)) + 1e-12)
    return x * np.exp(-t / tau) * (1.0 - np.exp(-t / attack))


MARIMBA = ((1.0, 1.0, 1.0), (3.93, 0.22, 0.32), (9.2, 0.07, 0.12))
KALIMBA = ((1.0, 1.0, 1.0), (2.0, 0.05, 0.45), (6.27, 0.16, 0.12), (17.5, 0.03, 0.04))
SOFTBELL = ((1.0, 1.0, 1.0), (2.0, 0.18, 0.6), (2.76, 0.22, 0.42), (5.4, 0.06, 0.18))


def mallet(freq, dur, t60=0.8, kind=MARIMBA, hardness=0.6, seed=0):
    modes = []
    for r, a, tr in kind:
        amp = a if r == 1.0 else a * lerp(0.35, 1.6, hardness)
        modes.append((freq * r, amp, t60 * tr))
    out = modal(dur, modes, attack=lerp(0.0025, 0.0006, hardness))
    # felt/wood contact noise
    click = noise_burst(0.02, 300, lerp(1500, 6000, hardness), 0.0025, seed)
    add_at(out, click * 0.12 * hardness, 0)
    return out


def wood_tick(f, dur, t60=0.03, seed=0, bright=1.0):
    modes = [(f, 1.0, t60), (f * 2.41, 0.35 * bright, t60 * 0.55),
             (f * 4.13, 0.12 * bright, t60 * 0.35)]
    out = modal(dur, modes, attack=0.0005)
    add_at(out, noise_burst(0.01, 800, 6000, 0.0012, seed) * 0.15 * bright, 0)
    return out


# ---- reverb -----------------------------------------------------------------

def make_ir(dur, t60_lo, t60_hi, seed, predelay=0.015, early=6, hf_cut=9000.0):
    """Synthetic room impulse response with frequency-dependent decay."""
    def t60_of(f):
        u = np.clip(np.log2(np.maximum(f, 150.0) / 150.0) / np.log2(9000 / 150.0), 0, 1)
        return t60_lo * (t60_hi / t60_lo) ** u

    def mag(t, f):
        env = np.exp(-LN1000 * t / t60_of(f))
        onset = 1.0 - np.exp(-t / 0.012)
        return env * onset * _lp(f, hf_cut, 2) * _hp(f, 90.0, 1)

    tail = shaped_noise(dur, mag, seed)
    rng = np.random.default_rng(seed + 991)
    ir = np.zeros(nsamp(dur + predelay) + 1)
    add_at(ir, tail * 0.6, nsamp(predelay))
    for k in range(early):
        tt = predelay * 0.4 + rng.uniform(0.003, 0.035) * (k + 1) / early * 2.0
        add_at(ir, np.array([rng.choice([-1, 1]) * 0.6 * 0.8 ** k]), nsamp(tt))
    ir = lowpass(ir, 7000, order=1)
    ir /= math.sqrt(np.sum(ir ** 2))
    return ir


def convolve(x, ir):
    n = len(x) + len(ir) - 1
    nf = 1 << (n - 1).bit_length()
    return np.fft.irfft(np.fft.rfft(x, nf) * np.fft.rfft(ir, nf), nf)[:n]


def convolve_circular(x, ir):
    L = len(x)
    return np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(fit(ir, L)), L)


_SFX_ROOM = None


def sfx_room():
    global _SFX_ROOM
    if _SFX_ROOM is None:
        _SFX_ROOM = make_ir(0.7, 0.55, 0.25, seed=4242, predelay=0.008, hf_cut=7000)
    return _SFX_ROOM


def add_room(x, wet, room=None):
    room = sfx_room() if room is None else room
    w = convolve(x, room)[: len(x)]
    # level-match wet to dry RMS before applying the wet ratio
    w *= math.sqrt(np.mean(x ** 2) / (np.mean(w ** 2) + 1e-20))
    return x + wet * w


# =============================================================================
# File I/O and finishing
# =============================================================================

def write_wav(path, data, channels=1):
    data = np.asarray(data, dtype=np.float64)
    if not np.all(np.isfinite(data)):
        raise ValueError(f"non-finite samples in {path}")
    pcm = np.clip(np.round(data * 32767.0), -32768, 32767).astype("<i2")
    if channels == 2:
        pcm = pcm.reshape(-1, 2)
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(channels)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def read_wav(path):
    with wave.open(str(path), "rb") as w:
        ch = w.getnchannels()
        sr = w.getframerate()
        raw = w.readframes(w.getnframes())
    x = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    return x.reshape(-1, ch), sr


def finish_sfx(name, x, dur, peak_db=-3.0, trim=True, min_frac=0.75,
               fade_out=0.03, fade_in=0.0008):
    """Fit, trim trailing silence, fade edges, remove DC, peak-normalise, write."""
    x = fit(np.asarray(x, dtype=np.float64), nsamp(dur))
    x = highpass(x, 25.0, order=2)
    x -= x.mean()
    peak = np.max(np.abs(x)) + 1e-12
    if trim:
        thr = peak * undb(-60.0)
        idx = np.nonzero(np.abs(x) > thr)[0]
        last = idx[-1] + nsamp(0.012) if len(idx) else len(x)
        last = max(last, nsamp(dur * min_frac))
        x = x[: min(len(x), last)]
    n = len(x)
    fi = max(2, nsamp(fade_in))
    x[:fi] *= np.sin(np.linspace(0, math.pi / 2, fi)) ** 2
    fo = min(n // 2, max(2, nsamp(fade_out)))
    x[n - fo:] *= np.cos(np.linspace(0, math.pi / 2, fo)) ** 2
    # remove residual DC with a Hann-shaped correction so the endpoints stay at zero
    w = np.hanning(n)
    x -= w * (x.sum() / w.sum())
    x[0] = 0.0
    x[-1] = 0.0
    x *= undb(peak_db) / (np.max(np.abs(x)) + 1e-12)
    write_wav(OUT_DIR / f"{name}.wav", x)
    return x


def tail_fade(x, start_frac=0.55):
    """Gentle cosine fade over the end portion of a signal (for long rings)."""
    n = len(x)
    s = int(n * start_frac)
    x = x.copy()
    x[s:] *= np.cos(np.linspace(0, math.pi / 2, n - s)) ** 1.5
    return x


# =============================================================================
# Sound effects
# =============================================================================

# F major pentatonic, two octaves + 1: tier pitches C4 .. C6
MERGE_NOTES = [60, 62, 65, 67, 69, 72, 74, 77, 79, 81, 84]
# F major scale F5 .. F6 for chain chimes
CHAIN_NOTES = [77, 79, 81, 82, 84, 86, 88, 89]


def sfx_merge(tier):
    u = (tier - 1) / 10.0
    f = midi_hz(MERGE_NOTES[tier - 1])
    dur = lerp(0.26, 0.58, u)
    n = nsamp(dur)
    out = np.zeros(n)
    s = 1000 + tier * 17

    # 1. juicy pop transient (droplet) - small fruit high & quick, big fruit low & round
    fp = lerp(1500.0, 330.0, u ** 0.8)
    pop = droplet(fp, fp * lerp(1.9, 1.5, u), lerp(0.016, 0.05, u),
                  lerp(0.05, 0.16, u), dur)
    add_at(out, pop * lerp(0.75, 0.6, u), 0)

    # 2. juice squelch: filtered noise with a falling cutoff
    cut0, cut1 = lerp(8000, 3500, u), lerp(2600, 700, u)
    tau = lerp(0.018, 0.05, u)

    def juice_mag(t, fr):
        fc = cut1 + (cut0 - cut1) * np.exp(-t / 0.03)
        return np.exp(-t / tau) * _lp(fr, fc, 2) * _hp(fr, lerp(900, 250, u), 1)

    juice = shaped_noise(dur, juice_mag, seed=s)
    juice /= np.max(np.abs(juice)) + 1e-12
    add_at(out, juice * lerp(0.22, 0.3, u), 0)

    # 3. pitched mallet tone (kalimba-ish for small, marimba-ish for big)
    t60 = lerp(0.28, 0.85, u)
    kind = KALIMBA if tier <= 4 else MARIMBA
    tone = mallet(f, dur, t60=t60, kind=kind, hardness=lerp(0.85, 0.35, u), seed=s + 1)
    add_at(out, tone * 0.7, nsamp(0.006))

    # 4. soft pluck doubling the tone (adds the juicy 'string' quality)
    pl = ks_pluck(f, dur, t60=lerp(0.35, 0.9, u), damp=lerp(0.12, 0.22, u),
                  bright=lerp(0.75, 0.35, u), pos=0.18, seed=s + 2)
    add_at(out, pl * lerp(0.35, 0.3, u), nsamp(0.004))

    # 5. body: sub-octave round partial + low thump that grow with tier
    if u > 0:
        body = modal(dur, [(f * 0.5, 1.0, lerp(0.15, 0.5, u)),
                           (f * 0.25, 0.6 * u, lerp(0.1, 0.35, u))],
                     attack=0.003, glide=(1.25, 0.025))
        add_at(out, body * lerp(0.1, 0.55, u), nsamp(0.003))
        thump = modal(dur, [(lerp(200, 85, u), 1.0, lerp(0.08, 0.25, u))],
                      attack=0.002, glide=(1.6, 0.02))
        add_at(out, thump * lerp(0.15, 0.6, u), 0)

    out = add_room(out, lerp(0.10, 0.2, u))
    return finish_sfx(f"sfx_merge_{tier:02d}", out, dur, fade_out=lerp(0.06, 0.15, u))


def sfx_chain(deg):
    f = midi_hz(CHAIN_NOTES[deg - 1])
    dur = 0.42
    out = mallet(f, dur, t60=0.75, kind=KALIMBA, hardness=0.55, seed=2000 + deg)
    bell = modal(dur, [(f * r, a, 0.9 * tr) for r, a, tr in SOFTBELL], attack=0.0015)
    out = out * 0.75 + bell * 0.35
    out = add_room(out, 0.25)
    return finish_sfx(f"sfx_chain_{deg:02d}", out, dur, trim=False, fade_out=0.12)


def sfx_drop():
    dur = 0.16

    def mag(t, f):
        env = (1 - np.exp(-t / 0.012)) * np.exp(-t / 0.045)
        fc = 2200 - 900 * np.minimum(t / 0.12, 1.0)
        bw = 0.9
        return env * np.exp(-0.5 * (np.log2(np.maximum(f, 20) / fc) / bw) ** 2)

    w = shaped_noise(dur, mag, seed=31)
    w /= np.max(np.abs(w)) + 1e-12
    out = w * 0.55
    add_at(out, wood_tick(2300, dur, t60=0.025, seed=32, bright=0.6) * 0.5, 0)
    add_at(out, droplet(900, 1300, 0.02, 0.05, dur) * 0.18, nsamp(0.004))
    out = add_room(out, 0.08)
    return finish_sfx("sfx_drop", out, dur, fade_out=0.04)


def sfx_land():
    dur = 0.21
    # Low thud plus a mid-range box "knock": laptop speakers can't reproduce
    # much below ~250 Hz, so the knock carries the landing on small speakers.
    modes = [(98, 0.35, 0.15), (163, 0.32, 0.11), (247, 0.5, 0.085),
             (372, 0.7, 0.06), (605, 0.55, 0.045), (1040, 0.25, 0.028)]
    out = modal(dur, modes, attack=0.0015, glide=(1.25, 0.018))
    add_at(out, noise_burst(dur, 250, 2200, 0.008, seed=41, attack=0.0006) * 0.5, 0)
    add_at(out, wood_tick(720, dur, t60=0.05, seed=42, bright=0.5) * 0.55, 0)
    add_at(out, wood_tick(1180, dur, t60=0.03, seed=43, bright=0.4) * 0.25, nsamp(0.002))
    out = add_room(out, 0.1)
    return finish_sfx("sfx_land", out, dur, fade_out=0.05)


def sfx_watermelon():
    dur = 1.55
    out = np.zeros(nsamp(dur))
    # cheerful plucked arpeggio (ukulele-ish) F4 A4 C5 F5 A5
    for i, m in enumerate([65, 69, 72, 77, 81]):
        p = ks_pluck(midi_hz(m), 1.4, t60=1.1, damp=0.16, bright=0.6, pos=0.2, seed=60 + i)
        add_at(out, p * lerp(0.55, 0.7, i / 4), nsamp(0.075 * i))
    # mallet flourish C6 A5 C6 then landing chord
    for i, (m, tt) in enumerate([(84, 0.40), (81, 0.47), (84, 0.54)]):
        add_at(out, mallet(midi_hz(m), 0.6, t60=0.5, kind=MARIMBA, hardness=0.6,
                           seed=70 + i) * 0.4, nsamp(tt))
    tt = 0.63
    for i, m in enumerate([77, 81, 84, 89]):
        add_at(out, mallet(midi_hz(m), dur - tt, t60=1.3, kind=KALIMBA, hardness=0.5,
                           seed=80 + i) * 0.32, nsamp(tt + 0.012 * i))
    # down-strum of an F chord + low F
    for i, m in enumerate([69, 60, 65, 69]):
        add_at(out, ks_pluck(midi_hz(m), dur - tt, t60=1.3, damp=0.17, bright=0.55,
                             seed=90 + i) * 0.35, nsamp(tt + 0.009 * i))
    add_at(out, ks_pluck(midi_hz(41), dur - tt, t60=1.6, damp=0.24, bright=0.1,
                         seed=95) * 0.5, nsamp(tt))
    # light shaker swish under it
    sh = shaped_noise(0.5, lambda t, f: (1 - np.exp(-t / 0.08)) * np.exp(-t / 0.12)
                      * _hp(f, 4000, 2) * _lp(f, 11000, 2), seed=97)
    add_at(out, sh / (np.max(np.abs(sh)) + 1e-12) * 0.08, nsamp(0.35))
    out = add_room(out, 0.28)
    out = tail_fade(out, 0.6)
    return finish_sfx("sfx_watermelon", out, dur, trim=False, fade_out=0.05)


def sfx_watermelon_pair():
    dur = 1.0
    n = nsamp(dur)
    out = np.zeros(n)
    rng = np.random.default_rng(1234)
    # deep round boom
    boom = modal(dur, [(58, 1.0, 0.4), (116, 0.3, 0.2)], attack=0.003, glide=(2.0, 0.03))
    # Kept moderate: a dominant sub boom would set the peak and push the audible
    # splash down on laptop speakers.
    add_at(out, boom * 0.4, 0)

    # big juicy splash, cutoff falling over time
    def splash_mag(t, f):
        fc = 600 + 6500 * np.exp(-t / 0.22)
        env = (1 - np.exp(-t / 0.004)) * (0.7 * np.exp(-t / 0.09) + 0.3 * np.exp(-t / 0.35))
        return env * _lp(f, fc, 2) * _hp(f, 150, 1)

    sp = shaped_noise(dur, splash_mag, seed=1235)
    add_at(out, sp / (np.max(np.abs(sp)) + 1e-12) * 0.75, 0)
    # gurgle: cluster of droplets
    for k in range(14):
        tt = rng.uniform(0.0, 0.28) ** 1.3
        f0 = rng.uniform(280, 950)
        d = droplet(f0, f0 * rng.uniform(1.4, 1.9), rng.uniform(0.015, 0.04),
                    rng.uniform(0.05, 0.12), 0.2)
        add_at(out, d * rng.uniform(0.16, 0.34), nsamp(tt))
    # scattering seed ticks, thinning out
    for k in range(30):
        tt = 0.06 + rng.exponential(0.22)
        if tt > dur - 0.08:
            continue
        f0 = rng.uniform(1900, 4300)
        tick = modal(0.05, [(f0, 1.0, rng.uniform(0.01, 0.022)),
                            (f0 * rng.uniform(1.5, 1.8), 0.4, 0.008)], attack=0.0004)
        add_at(out, tick * rng.uniform(0.1, 0.26) * math.exp(-tt / 0.6), nsamp(tt))
    # a little pitched sparkle so it still feels musical
    for i, m in enumerate([72, 77, 84]):
        add_at(out, mallet(midi_hz(m), 0.8, t60=0.8, kind=KALIMBA, hardness=0.45,
                           seed=1300 + i) * 0.14, nsamp(0.05 + 0.04 * i))
    out = add_room(out, 0.3)
    out = tail_fade(out, 0.6)
    return finish_sfx("sfx_watermelon_pair", out, dur, trim=False, fade_out=0.05)


def sfx_warning():
    dur = 0.5
    out = np.zeros(nsamp(dur))

    def knock(f, seed):
        k = modal(0.3, [(f, 1.0, 0.075), (f * 2.37, 0.32, 0.04), (f * 3.96, 0.1, 0.025)],
                  attack=0.0012)
        add_at(k, noise_burst(0.02, 200, 2500, 0.003, seed) * 0.25, 0)
        return k

    add_at(out, knock(392.0, 51), 0)               # G4-ish
    add_at(out, knock(370.0, 52) * 0.72, nsamp(0.135))  # a semitone lower - slight tension
    out = add_room(out, 0.12)
    return finish_sfx("sfx_warning", out, dur, trim=False, fade_out=0.1)


def sfx_gameover():
    dur = 1.25
    out = np.zeros(nsamp(dur))
    # A4 G4 F4 D4 with a gentle ritardando, settling on a soft Bbmaj7 colour
    notes = [(69, 0.0), (67, 0.19), (65, 0.40), (62, 0.65)]
    for i, (m, tt) in enumerate(notes):
        last = i == len(notes) - 1
        p = ks_pluck(midi_hz(m), dur - tt, t60=1.5 if last else 0.9, damp=0.19,
                     bright=0.4, pos=0.22, seed=500 + i)
        mk = mallet(midi_hz(m), dur - tt, t60=1.2 if last else 0.7, kind=MARIMBA,
                    hardness=0.35, seed=510 + i)
        add_at(out, (p * 0.5 + mk * 0.45) * (1.0 - 0.08 * i), nsamp(tt))
    for i, m in enumerate([46, 58, 65]):  # Bb2, Bb3, F4 underneath the last note
        p = ks_pluck(midi_hz(m), dur - 0.65, t60=1.6, damp=0.22, bright=0.25, seed=520 + i)
        add_at(out, p * (0.28 if i else 0.35), nsamp(0.66 + 0.015 * i))
    out = add_room(out, 0.3)
    out = tail_fade(out, 0.62)
    return finish_sfx("sfx_gameover", out, dur, trim=False, fade_out=0.05)


def sfx_menu_move():
    dur = 0.06
    out = wood_tick(1750, dur, t60=0.028, seed=71, bright=0.7)
    out = add_room(out, 0.05)
    return finish_sfx("sfx_menu_move", out, dur, trim=False, fade_out=0.02)


def sfx_menu_confirm():
    dur = 0.16
    out = np.zeros(nsamp(dur))
    add_at(out, ks_pluck(midi_hz(72), dur, t60=0.35, damp=0.18, bright=0.35, seed=81) * 0.7, 0)
    add_at(out, ks_pluck(midi_hz(77), dur, t60=0.4, damp=0.18, bright=0.4, seed=82) * 0.8,
           nsamp(0.045))
    add_at(out, wood_tick(1600, dur, t60=0.02, seed=83, bright=0.4) * 0.22, 0)
    out = add_room(out, 0.1)
    return finish_sfx("sfx_menu_confirm", out, dur, trim=False, fade_out=0.05)


def sfx_menu_back():
    dur = 0.12
    out = np.zeros(nsamp(dur))
    add_at(out, wood_tick(640, dur, t60=0.05, seed=91, bright=0.5) * 0.7, 0)
    add_at(out, ks_pluck(midi_hz(60), dur, t60=0.25, damp=0.2, bright=0.35, seed=92) * 0.55,
           nsamp(0.003))
    out = add_room(out, 0.08)
    return finish_sfx("sfx_menu_back", out, dur, trim=False, fade_out=0.04)


def sfx_pop():
    dur = 0.08
    out = droplet(620, 1050, 0.022, 0.055, dur, attack=0.0025)
    add_at(out, noise_burst(dur, 1000, 5000, 0.004, seed=101) * 0.06, 0)
    return finish_sfx("sfx_pop", out, dur, trim=False, fade_out=0.02)


def render_sfx():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    sfx_drop()
    sfx_land()
    for t in range(1, 12):
        sfx_merge(t)
    for d in range(1, 9):
        sfx_chain(d)
    sfx_watermelon()
    sfx_watermelon_pair()
    sfx_warning()
    sfx_gameover()
    sfx_menu_move()
    sfx_menu_confirm()
    sfx_menu_back()
    sfx_pop()


# =============================================================================
# Music: "Market Morning" - F major, 96 BPM, light swing
# =============================================================================

BPM = 96.0
BEAT = 60.0 / BPM
SWING = 0.60           # off-beat eighth lands at 60% of the beat
UKE_OPEN = [67, 60, 64, 69]  # re-entrant G4 C4 E4 A4

# name: (uke frets G C E A, root pitch class, chord-tone intervals)
CHORDS = {
    "F":      ([2, 0, 1, 0], 5, [0, 4, 7]),
    "Am7":    ([0, 0, 0, 0], 9, [0, 3, 7, 10]),
    "Bbmaj7": ([3, 2, 1, 0], 10, [0, 4, 7, 11]),
    "Bbm":    ([3, 1, 1, 1], 10, [0, 3, 7]),
    "C7":     ([0, 0, 0, 1], 0, [0, 4, 7, 10]),
    "Dm7":    ([2, 2, 1, 3], 2, [0, 3, 7, 10]),
    "Gm7":    ([0, 2, 1, 1], 7, [0, 3, 7, 10]),
    "D7":     ([2, 2, 2, 3], 2, [0, 4, 7, 10]),
    "A7":     ([0, 1, 0, 0], 9, [0, 4, 7, 10]),
    "G7":     ([0, 2, 1, 2], 7, [0, 4, 7, 10]),
}

R = None  # rest
# Clarinet melodies: one list per bar of (midi | None, beats)
MEL_A = [
    [(R, 1), (72, .5), (69, .5), (72, 1.5), (74, .5)],
    [(76, 1), (74, .5), (72, .5), (69, 2)],
    [(R, .5), (70, .5), (74, .5), (77, .5), (76, 1), (74, 1)],
    [(72, 3), (R, 1)],
    [(R, 1), (69, .5), (72, .5), (77, 1.5), (76, .5)],
    [(74, 1), (72, .5), (69, .5), (74, 1), (72, 1)],
    [(70, 1.5), (69, .5), (67, 1), (70, 1)],
    [(69, .5), (67, .5), (64, 1), (67, 1), (R, 1)],
]
MEL_A2 = [
    [(R, 1), (72, .5), (69, .5), (72, 1.5), (74, .5)],
    [(76, 1), (77, .5), (76, .5), (74, .5), (72, 1.5)],
    [(R, .5), (74, .5), (77, .5), (81, .5), (79, 1), (77, 1)],
    [(77, 2), (73, 1), (72, 1)],
    [(69, 1), (72, 1), (76, 1), (72, 1)],
    [(78, 1), (74, .5), (72, .5), (69, 1), (66, 1)],
    [(67, 1), (70, 1), (76, 1), (70, 1)],
    [(69, 3), (R, 1)],
]
MEL_B = [
    [(R, 2), (65, .5), (67, .5), (69, 1)],
    [(72, 2.5), (69, .5), (67, 1)],
    [(65, 1), (67, 1), (70, 1), (74, 1)],
    [(72, 3), (R, 1)],
    [(R, 2), (77, .5), (76, .5), (74, 1)],
    [(73, 2), (76, 1), (73, 1)],
    [(74, 1), (77, 1), (71, 1), (74, 1)],
    [(70, 1), (69, 1), (67, 1), (64, 1)],
]
MEL_A3 = [
    [(R, .5), (72, .5), (74, .5), (72, .5), (69, .5), (72, 1), (74, .5)],
    [(76, 1.5), (77, .5), (76, .5), (74, .5), (72, 1)],
    [(R, .5), (74, .5), (77, .5), (81, .5), (79, 1), (77, 1)],
    [(77, 2), (73, 1), (72, 1)],
    [(69, .5), (70, .5), (72, 1), (77, 1), (76, .5), (72, .5)],
    [(78, 1), (74, .5), (72, .5), (69, 1), (66, 1)],
    [(67, 1), (70, 1), (76, 1), (70, 1)],
    [(69, .5), (72, .5), (77, 2), (R, 1)],
]
MEL_OUT = [
    [(74, 2), (72, 1), (69, 1)],
    [(73, 2), (70, 2)],
    [(69, 3), (R, 1)],
    [(R, 4)],
]

PROG_A = [[("F", 4)], [("Am7", 4)], [("Bbmaj7", 4)], [("C7", 4)],
          [("F", 4)], [("Dm7", 4)], [("Gm7", 4)], [("C7", 4)]]
PROG_A2 = [[("F", 4)], [("Am7", 4)], [("Bbmaj7", 4)], [("Bbm", 4)],
           [("F", 2), ("Am7", 2)], [("D7", 4)], [("Gm7", 2), ("C7", 2)], [("F", 4)]]
PROG_B = [[("Bbmaj7", 4)], [("Am7", 4)], [("Gm7", 4)], [("F", 4)],
          [("Bbmaj7", 4)], [("A7", 4)], [("Dm7", 2), ("G7", 2)], [("Gm7", 2), ("C7", 2)]]
PROG_TURN = [[("F", 4)], [("C7", 4)]]
PROG_OUT = [[("Bbmaj7", 4)], [("Bbm", 4)], [("F", 4)], [("C7", 4)]]

# (name, progression, melody, clarinet vel, uke style, uke vel, bass style, perc style)
SONG = [
    ("intro", PROG_TURN, None, 0.0, "pick", 1.25, "intro", "intro"),
    ("A", PROG_A, MEL_A, 0.82, "strum", 0.78, "two", "light"),
    ("A2", PROG_A2, MEL_A2, 0.9, "strum", 0.88, "two", "full"),
    ("B", PROG_B, MEL_B, 0.85, "strumB", 0.78, "walk", "half"),
    ("inter", PROG_TURN, None, 0.0, "pick", 1.2, "two", "shaker"),
    ("A3", PROG_A2, MEL_A3, 0.95, "strum", 0.92, "walk", "full"),
    ("outro", PROG_OUT, MEL_OUT, 0.8, "strum", 0.82, "two", "outro"),
]

STRUM_PATTERNS = {
    "strum": "D.DU.UDU",
    "strumB": "D..UD.DU",
}
PICK_STRINGS = [1, 2, 3, 2, 0, 2, 3, 2]
PICK_VEL = [0.9, 0.55, 0.75, 0.5, 0.8, 0.5, 0.7, 0.5]
SLOT_ACCENT = [1.0, 0.6, 0.82, 0.62, 0.88, 0.6, 0.8, 0.64]


def swing_time(beat):
    """Absolute beat position -> seconds, with swung eighths."""
    b = math.floor(beat)
    x = beat - b
    if x < 0.5:
        y = x * 2.0 * SWING
    else:
        y = SWING + (x - 0.5) * 2.0 * (1.0 - SWING)
    return (b + y) * BEAT


def bass_root(pc):
    return 34 + ((pc - 10) % 12)  # Bb1 .. A2


def layout():
    """Expand SONG into bars with absolute start beats."""
    bars = []
    beat = 0.0
    for sec in SONG:
        name, prog, mel, cvel, ustyle, uvel, bstyle, pstyle = sec
        for i, chords in enumerate(prog):
            assert abs(sum(c[1] for c in chords) - 4) < 1e-9
            if mel is not None:
                assert abs(sum(m[1] for m in mel[i]) - 4) < 1e-9, (name, i)
            bars.append(dict(sec=name, idx=i, nbars=len(prog), start=beat, chords=chords,
                             mel=None if mel is None else mel[i], cvel=cvel,
                             ustyle=ustyle, uvel=uvel, bstyle=bstyle, pstyle=pstyle))
            beat += 4.0
    return bars, beat


def chord_at(bar, slot_beat):
    acc = 0.0
    for name, nb in bar["chords"]:
        if slot_beat < acc + nb - 1e-9:
            return name
        acc += nb
    return bar["chords"][-1][0]


class Loop:
    """Buffer for a seamlessly looping render (events wrap modulo the loop)."""

    def __init__(self, loop_len, tail=8.0):
        self.L = loop_len
        self.buf = np.zeros(loop_len + nsamp(tail))

    def add(self, sig, t):
        s = int(round(t * SR)) % self.L
        add_at(self.buf, sig, s)

    def folded(self):
        out = self.buf[: self.L].copy()
        tail = self.buf[self.L:]
        k = 0
        while k < len(tail):
            m = min(self.L, len(tail) - k)
            out[:m] += tail[k:k + m]
            k += m
        return out


# ---- ukulele ------------------------------------------------------------------

def render_uke(bars, L):
    rng = np.random.default_rng(7001)
    events = []  # (time, string, midi, vel, bright)
    for bar in bars:
        style = bar["ustyle"]
        for slot in range(8):
            sb = slot * 0.5
            chord = chord_at(bar, sb)
            frets = CHORDS[chord][0]
            t = swing_time(bar["start"] + sb) + rng.normal(0, 0.004)
            if style == "pick":
                s = PICK_STRINGS[slot]
                v = PICK_VEL[slot] * bar["uvel"] * rng.uniform(0.92, 1.05)
                events.append((t, s, UKE_OPEN[s] + frets[s], v, 0.45 + 0.2 * v))
                continue
            kind = STRUM_PATTERNS[style][slot]
            if kind == ".":
                continue
            base = SLOT_ACCENT[slot] * bar["uvel"] * rng.uniform(0.9, 1.06)
            if kind == "D":
                order = [0, 1, 2, 3]
                spread = lerp(0.03, 0.018, base)
                bright = 0.4 + 0.25 * base
            else:
                order = [3, 2, 1] if rng.uniform() < 0.7 else [3, 2, 1, 0]
                spread = 0.012
                base *= 0.72
                bright = 0.62
            for j, s in enumerate(order):
                tj = t + spread * j / max(1, len(order) - 1) + rng.normal(0, 0.0012)
                vj = base * (1.0 - 0.07 * j) * rng.uniform(0.9, 1.08)
                events.append((tj, s, UKE_OPEN[s] + frets[s], vj, bright))
    loop = Loop(L)
    for s in range(4):
        evs = sorted([e for e in events if e[1] == s])
        for k, (t, _, m, v, br) in enumerate(evs):
            nxt = evs[(k + 1) % len(evs)][0]
            if k == len(evs) - 1:
                nxt += L / SR
            length = min(nxt - t + 0.03, 2.6)
            note = ks_pluck(midi_hz(m), length, t60=lerp(1.6, 1.1, (m - 60) / 12.0),
                            damp=lerp(0.22, 0.14, br), bright=br * 0.85, pos=0.18 + 0.05 * s,
                            seed=70000 + 4 * k + s, attack=0.0035)
            fo = nsamp(0.03)
            if len(note) > fo:
                note[-fo:] *= np.linspace(1, 0, fo) ** 2  # finger mute / re-pluck damping
            loop.add(note * v, t)
    x = loop.folded()
    # small-bodied instrument resonance
    x = spectral(x, lambda f: _hp(f, 110, 2) * _bump(f, 270, 3.0, 0.8) * _bump(f, 540, 1.5, 0.8)
                 * _bump(f, 2500, -2.0, 1.5) * _lp(f, 7000, 2), circular=True)
    return x


# ---- upright bass -------------------------------------------------------------

def render_bass(bars, L):
    rng = np.random.default_rng(7002)
    notes = []  # (beat, midi, beats_len, vel)
    flat = []
    for bar in bars:
        acc = 0.0
        for name, nb in bar["chords"]:
            flat.append((bar["start"] + acc, name, nb, bar))
            acc += nb
    for i, (b0, name, nb, bar) in enumerate(flat):
        nxt_name = flat[(i + 1) % len(flat)][1]
        root = bass_root(CHORDS[name][1])
        nroot = bass_root(CHORDS[nxt_name][1])
        ivs = CHORDS[name][2]
        style = bar["bstyle"]
        vel = 0.85 if bar["sec"] != "inter" else 0.7
        if style == "intro":
            if bar["idx"] == 1 and b0 == bar["start"]:
                notes.append((b0 + 2, 36, 0.9, 0.7))   # C2
                notes.append((b0 + 3, 40, 0.9, 0.75))  # E2 -> F2
            continue
        if style == "two" or (style == "walk" and nb < 2):
            fifth = root + 7 if root + 7 <= 47 else root - 5
            if nb >= 4:
                notes.append((b0, root, 1.85, vel))
                notes.append((b0 + 2, fifth, 1.85, vel * 0.88))
            else:
                notes.append((b0, root, nb - 0.15, vel))
            continue
        # walking quarters
        third = root + ivs[1]
        fifth = root + ivs[2]
        line = [root]
        for k in range(1, nb - 1):
            line.append([third, fifth, root + 12 if root < 40 else fifth][k - 1]
                        if k < 4 else fifth)
        if nb >= 2:
            appr = nroot - 1 if rng.uniform() < 0.55 else nroot + 1
            if abs(appr - line[-1]) > 7:
                appr = nroot + 2 if nroot + 2 - line[-1] < 0 else nroot - 2
            line.append(appr)
        for k, m in enumerate(line):
            notes.append((b0 + k, m, 0.9, vel * (1.0 if k == 0 else 0.82)))
    loop = Loop(L)
    for k, (b, m, nbeats, v) in enumerate(notes):
        t = swing_time(b) + 0.006 + rng.normal(0, 0.003)
        length = nbeats * BEAT + 0.05
        f = midi_hz(m)
        x = ks_pluck(f, length, t60=2.2, damp=0.24, pos=0.14, bright=0.12, seed=3000 + k,
                     attack=0.007)
        thump = modal(length, [(f, 0.5, 0.5), (f * 2, 0.15, 0.25)], attack=0.004)
        x = x + thump
        x += noise_burst(length, 120, 900, 0.01, seed=3500 + k) * 0.08
        fo = nsamp(0.05)
        x[-fo:] *= np.linspace(1, 0, fo) ** 2
        loop.add(x * v, t)
    x = loop.folded()
    x = spectral(x, lambda f: _hp(f, 34, 2) * _lp(f, 1400, 2) * _bump(f, 90, 2.0, 1.0),
                 circular=True)
    return x


# ---- clarinet -----------------------------------------------------------------

CLAR_HARM = {1: 1.0, 2: 0.05, 3: 0.55, 4: 0.04, 5: 0.3, 6: 0.03, 7: 0.16, 8: 0.02,
             9: 0.09, 10: 0.015, 11: 0.05, 12: 0.01, 13: 0.03, 15: 0.015}


def clarinet_note(m, dur, vel, attack, seed, scoop=True):
    f0 = midi_hz(m)
    rel = 0.13
    n = nsamp(dur + rel)
    t = tvec(n)
    rng = np.random.default_rng(seed)
    # envelope: soft attack, slight swell then gentle sag, smooth release
    na = max(2, nsamp(attack))
    env = np.ones(n)
    env[:na] = 0.5 - 0.5 * np.cos(np.linspace(0, math.pi, na))
    env *= 1.0 + 0.06 * np.sin(np.clip(t / max(dur, 0.2), 0, 1) * math.pi) - 0.08 * np.clip(t / 3.0, 0, 1)
    nd = nsamp(dur)
    if nd < n:
        env[nd:] *= np.cos(np.linspace(0, math.pi / 2, n - nd)) ** 2
    # pitch: delayed vibrato, slow drift, small attack scoop
    vd = 0.0032 * np.clip((t - 0.22) / 0.45, 0, 1)
    vib = vd * np.sin(TWO_PI * 5.0 * t + rng.uniform(0, TWO_PI))
    pts = rng.normal(0, 0.0007, int(dur / 0.25) + 3)
    drift = np.interp(t, np.arange(len(pts)) * 0.25, pts)
    sc = (-0.006 * np.exp(-t / 0.035)) if scoop else 0.0
    inst = f0 * (1.0 + vib + drift + sc)
    ph = TWO_PI * np.cumsum(inst) / SR
    out = np.zeros(n)
    for h, a in CLAR_HARM.items():
        if h * f0 > 11000:
            continue
        roll = 1.0 / (1.0 + (h * f0 / 2600.0) ** 2)
        e = env ** (1.0 + 0.14 * (h - 1)) * (0.75 + 0.25 * vel) ** (h - 1)
        out += a * roll * e * np.sin(h * ph + rng.uniform(0, TWO_PI))
    # breath noise: band-limited, a bit stronger at the attack
    br = bandpass(rng.standard_normal(n), 900, 4500, order=2)
    br /= (np.std(br) + 1e-12)
    benv = env * 0.018 + 0.03 * np.exp(-t / 0.05) * (1 - np.exp(-t / 0.01))
    out += br * benv
    return out * vel


def render_clarinet(bars, L):
    rng = np.random.default_rng(7003)
    loop = Loop(L)
    seq = []
    for bar in bars:
        if bar["mel"] is None:
            continue
        b = bar["start"]
        for m, nb in bar["mel"]:
            if m is not None:
                seq.append((b, nb, m, bar["cvel"]))
            b += nb
    for k, (b, nb, m, cv) in enumerate(seq):
        prev_end = seq[k - 1][0] + seq[k - 1][1] if k else -10
        legato = abs(prev_end - b) < 1e-6
        t0 = swing_time(b) + 0.012 + rng.normal(0, 0.004)
        t1 = swing_time(b + nb) + 0.012
        nxt_start = seq[k + 1][0] if k + 1 < len(seq) else None
        gap_after = nxt_start is None or abs(nxt_start - (b + nb)) > 1e-6
        dur = (t1 - t0) - (0.06 if gap_after else -0.02)
        # phrase dynamics: long and high notes a touch stronger
        vel = cv * (0.88 + 0.06 * min(nb, 2.0) + 0.006 * (m - 70)) * rng.uniform(0.96, 1.03)
        note = clarinet_note(m, dur, vel, attack=0.03 if legato else 0.075,
                             seed=5000 + k, scoop=not legato)
        loop.add(note, t0)
    x = loop.folded()
    x = spectral(x, lambda f: _hp(f, 140, 2) * _lp(f, 9000, 2) * _bump(f, 1500, 1.0, 1.5),
                 circular=True)
    return x


# ---- percussion ---------------------------------------------------------------

def perc_kits():
    kit = {}
    kit["shaker"] = []
    for v in range(8):
        def mag(t, f, v=v):
            a = 0.006 + 0.002 * v
            env = (1 - np.exp(-t / a)) * np.exp(-t / (0.022 + 0.003 * v))
            return env * _hp(f, 3200, 2) * _lp(f, 10500, 2)
        x = shaped_noise(0.14, mag, seed=8000 + v)
        kit["shaker"].append(x / (np.max(np.abs(x)) + 1e-12))
    kit["kick"] = []
    for v in range(4):
        x = modal(0.35, [(72 + 3 * v, 1.0, 0.22), (128, 0.25, 0.1)], attack=0.002,
                  glide=(1.55, 0.016))
        add_at(x, noise_burst(0.05, 60, 900, 0.006, seed=8100 + v) * 0.35, 0)
        kit["kick"].append(x / np.max(np.abs(x)))
    kit["slap"] = []
    for v in range(4):
        x = modal(0.3, [(205 + 6 * v, 0.6, 0.11), (330, 0.35, 0.07), (520, 0.2, 0.05)],
                  attack=0.001)
        add_at(x, noise_burst(0.3, 900, 6000, 0.045, seed=8200 + v, order=1) * 0.55, 0)
        kit["slap"].append(x / np.max(np.abs(x)))
    kit["block"] = []
    for v in range(3):
        x = wood_tick(880 + 25 * v, 0.2, t60=0.07, seed=8300 + v, bright=0.7)
        kit["block"].append(x / np.max(np.abs(x)))
    return kit


def render_perc(bars, L):
    rng = np.random.default_rng(7004)
    kit = perc_kits()
    sh_loop, cj_loop, bl_loop = Loop(L, 2.0), Loop(L, 2.0), Loop(L, 2.0)

    def hit(loop, name, beat, vel, jitter=0.003):
        t = swing_time(beat) + rng.normal(0, jitter)
        x = kit[name][int(rng.integers(len(kit[name])))]
        loop.add(x * vel * rng.uniform(0.9, 1.06), t)

    SH_ACC = [0.5, 0.85, 0.45, 0.8, 0.5, 0.85, 0.45, 0.9]
    for bar in bars:
        st, b0, i, nbar = bar["pstyle"], bar["start"], bar["idx"], bar["nbars"]
        last = i == nbar - 1
        if st == "intro":
            if i == 1:
                for s in range(8):
                    hit(sh_loop, "shaker", b0 + s * 0.5, SH_ACC[s] * lerp(0.3, 0.8, s / 7))
            continue
        if st in ("light", "full", "shaker", "outro"):
            for s in range(8):
                hit(sh_loop, "shaker", b0 + s * 0.5, SH_ACC[s] * (0.8 if st == "shaker" else 1.0))
        if st == "half":
            for s in range(8):
                hit(sh_loop, "shaker", b0 + s * 0.5, SH_ACC[s] * (0.75 if s % 2 else 0.55))
        if st == "light":
            hit(cj_loop, "kick", b0, 0.75)
            hit(cj_loop, "kick", b0 + 2, 0.6)
            hit(cj_loop, "slap", b0 + 3, 0.4)
        elif st in ("full",) or (st == "outro" and not last):
            hit(cj_loop, "kick", b0, 0.85)
            hit(cj_loop, "kick", b0 + 1.5, 0.35)
            hit(cj_loop, "slap", b0 + 1, 0.55)
            hit(cj_loop, "kick", b0 + 2, 0.7)
            hit(cj_loop, "slap", b0 + 3, 0.6)
            if last:
                hit(cj_loop, "slap", b0 + 3.5, 0.35)
                hit(bl_loop, "block", b0 + 3.5, 0.5)
            elif i % 4 == 3:
                hit(cj_loop, "slap", b0 + 3.5, 0.25)
        elif st == "half":
            hit(cj_loop, "kick", b0, 0.8)
            hit(cj_loop, "slap", b0 + 2, 0.55)
            if i % 2 == 1:
                hit(bl_loop, "block", b0 + 1.5, 0.45)
                hit(bl_loop, "block", b0 + 3.5, 0.35)
        elif st == "outro" and last:
            hit(cj_loop, "kick", b0, 0.7)
            hit(cj_loop, "slap", b0 + 2, 0.35)
        elif st == "shaker" and last:
            hit(cj_loop, "slap", b0 + 3, 0.3)
            hit(cj_loop, "slap", b0 + 3.5, 0.4)
    shaker = sh_loop.folded()
    cajon = spectral(cj_loop.folded(), lambda f: _hp(f, 40, 2) * _lp(f, 7000, 1), circular=True)
    block = bl_loop.folded()
    return shaker, cajon, block


# ---- mixing / mastering ---------------------------------------------------------

def active_rms(x):
    blk = nsamp(0.4)
    nb = len(x) // blk
    p = np.mean(x[: nb * blk].reshape(nb, blk) ** 2, axis=1)
    thr = np.max(p) * undb(-40) ** 2
    return math.sqrt(np.mean(p[p > thr]))


def pan(x, p):
    """Constant-power pan, p in [-1, 1]."""
    a = (p + 1.0) * math.pi / 4.0
    return np.stack([x * math.cos(a), x * math.sin(a)], axis=1) * math.sqrt(2.0)


def _biquad_resp(b, a, f):
    z = np.exp(-1j * TWO_PI * f / SR)
    return np.abs((b[0] + b[1] * z + b[2] * z * z) / (a[0] + a[1] * z + a[2] * z * z))


def k_weight_resp(f):
    # RBJ high-shelf (+4 dB @ 1681 Hz) and 2nd-order highpass @ 38 Hz (BS.1770 approx)
    A = 10 ** (4.0 / 40.0)
    w0 = TWO_PI * 1681.97 / SR
    al = math.sin(w0) / 2.0 * math.sqrt(2.0)
    c = math.cos(w0)
    b = [A * ((A + 1) + (A - 1) * c + 2 * math.sqrt(A) * al),
         -2 * A * ((A - 1) + (A + 1) * c),
         A * ((A + 1) + (A - 1) * c - 2 * math.sqrt(A) * al)]
    a = [(A + 1) - (A - 1) * c + 2 * math.sqrt(A) * al,
         2 * ((A - 1) - (A + 1) * c),
         (A + 1) - (A - 1) * c - 2 * math.sqrt(A) * al]
    h1 = _biquad_resp(b, a, f)
    w0 = TWO_PI * 38.0 / SR
    al = math.sin(w0) / (2 * 0.5003)
    c = math.cos(w0)
    b = [(1 + c) / 2, -(1 + c), (1 + c) / 2]
    a = [1 + al, -2 * c, 1 - al]
    return h1 * _biquad_resp(b, a, f)


def lufs(stereo):
    kw = np.stack([spectral(stereo[:, c], k_weight_resp, circular=True)
                   for c in range(stereo.shape[1])], axis=1)
    blk, hop = nsamp(0.4), nsamp(0.1)
    zs = []
    for s in range(0, len(kw) - blk, hop):
        zs.append(np.sum(np.mean(kw[s:s + blk] ** 2, axis=0)))
    zs = np.array(zs)
    ls = -0.691 + 10 * np.log10(zs + 1e-20)
    g1 = zs[ls > -70]
    rel = -0.691 + 10 * np.log10(np.mean(g1)) - 10
    g2 = zs[ls > rel]
    return -0.691 + 10 * np.log10(np.mean(g2))


def limiter(x, thr, win_pow=9):
    """Circular look-ahead peak limiter (gain never exceeds thr/|x|)."""
    m = np.max(np.abs(x), axis=1)
    for k in range(win_pow):
        s = 1 << k
        m = np.maximum(m, np.maximum(np.roll(m, s), np.roll(m, -s)))
    g = np.minimum(1.0, thr / np.maximum(m, 1e-12))
    w = (1 << win_pow) - 1
    c = np.cumsum(np.concatenate([g[-w:], g, g[:w]]))
    half = w // 2
    sm = (c[w + half + 1: w + half + 1 + len(g)] - c[half + 1: half + 1 + len(g)]) / w
    sm = np.minimum(sm, 1.0)
    return x * sm[:, None]


def render_music(encode=True):
    bars, total_beats = layout()
    L = nsamp(total_beats * BEAT)
    print(f"music: {len(bars)} bars, {total_beats:.0f} beats, {L / SR:.2f} s @ {BPM:.0f} BPM")
    uke = render_uke(bars, L)
    print("  uke done")
    bass = render_bass(bars, L)
    print("  bass done")
    clar = render_clarinet(bars, L)
    print("  clarinet done")
    shaker, cajon, block = render_perc(bars, L)
    print("  percussion done")

    def norm(x, target_db):
        return x * undb(target_db) / active_rms(x)

    uke = norm(uke, -21.0)
    bass = norm(bass, -21.5)
    clar = norm(clar, -20.0)
    shaker = norm(shaker, -32.0)
    cajon = norm(cajon, -28.5)
    block = norm(block, -33.0)

    dry = (pan(uke, -0.3) + pan(clar, 0.28) + pan(bass, 0.0) + pan(shaker, 0.38)
           + pan(cajon, 0.05) + pan(block, -0.25))
    send = (pan(uke, -0.3) * 0.32 + pan(clar, 0.28) * 0.42 + pan(bass, 0.0) * 0.06
            + pan(shaker, 0.38) * 0.25 + pan(cajon, 0.05) * 0.2 + pan(block, -0.25) * 0.35)
    irL = make_ir(2.2, 1.5, 0.6, seed=9001, predelay=0.02)
    irR = make_ir(2.2, 1.5, 0.6, seed=9002, predelay=0.023)
    wet = np.stack([convolve_circular(send[:, 0], irL), convolve_circular(send[:, 1], irR)],
                   axis=1)
    mix = dry + wet * 0.55
    mix = np.stack([spectral(mix[:, c], lambda f: _hp(f, 28, 2) * _lp(f, 15000, 1),
                             circular=True) for c in range(2)], axis=1)
    mix -= mix.mean(axis=0)

    target_peak = undb(-1.5)
    best = None
    for red in [0.0, 1.0, 2.0, 3.0, 4.0, 5.0]:
        y = mix / np.max(np.abs(mix))
        if red > 0:
            y = limiter(y, undb(-red))
        y = y * target_peak / np.max(np.abs(y))
        ld = lufs(y)
        best = (red, y, ld)
        if ld >= -16.5:
            break
    red, master, ld = best
    print(f"  limiter reduction {red:.0f} dB, integrated loudness ~{ld:.1f} LUFS, "
          f"peak {db(np.max(np.abs(master))):.2f} dBFS")

    # loop-point check: wrap discontinuity vs typical sample-to-sample motion
    jump = np.max(np.abs(master[0] - master[-1]))
    typ = np.median(np.abs(np.diff(master[:, 0])))
    p99 = np.percentile(np.abs(np.diff(master[:, 0])), 99.9)
    e_end = np.sqrt(np.mean(master[-512:] ** 2))
    e_start = np.sqrt(np.mean(master[:512] ** 2))
    print(f"  loop seam: |x[0]-x[N-1]| = {jump:.5f} (median step {typ:.5f}, 99.9% step {p99:.5f}); "
          f"RMS last/first 512 = {db(e_end):.1f}/{db(e_start):.1f} dBFS")
    assert jump < p99, "loop seam discontinuity"

    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    wav_path = BUILD_DIR / "music_market.wav"
    write_wav(wav_path, master.reshape(-1), channels=2)
    if encode:
        m4a = OUT_DIR / "music_market.m4a"
        OUT_DIR.mkdir(parents=True, exist_ok=True)
        if m4a.exists():
            m4a.unlink()
        if shutil.which("afconvert"):
            cmd = ["afconvert", "-f", "m4af", "-d", "aac", "-b", "160000", "-s", "1",
                   "-q", "127", str(wav_path), str(m4a)]
        else:
            cmd = ["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav_path), "-c:a", "aac",
                   "-b:a", "160k", "-ar", "44100", str(m4a)]
        subprocess.run(cmd, check=True)
        print(f"  encoded {m4a.relative_to(REPO)}")
    return master


# =============================================================================
# Report
# =============================================================================

def report():
    print("\n%-28s %8s %9s %9s %9s %8s" % ("file", "dur(s)", "peak dB", "rms dB", "dc", "bytes"))
    for p in sorted(OUT_DIR.glob("*.wav")):
        x, sr = read_wav(p)
        x = x[:, 0]
        assert sr == SR and np.all(np.isfinite(x))
        print("%-28s %8.3f %9.2f %9.2f %9.1e %8d" % (
            p.name, len(x) / sr, db(np.max(np.abs(x))), db(math.sqrt(np.mean(x ** 2))),
            np.mean(x), p.stat().st_size))
    for p in sorted(OUT_DIR.glob("*.m4a")):
        print("%-28s %8s %9s %9s %9s %8d" % (p.name, "-", "-", "-", "-", p.stat().st_size))
    total = sum(p.stat().st_size for p in OUT_DIR.iterdir() if p.is_file())
    print(f"total audio in repo: {total / 1e6:.2f} MB")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--sfx", action="store_true", help="render sound effects only")
    ap.add_argument("--music", action="store_true", help="render music only")
    ap.add_argument("--no-encode", action="store_true", help="skip AAC encoding")
    a = ap.parse_args(argv)
    both = not (a.sfx or a.music)
    if a.sfx or both:
        render_sfx()
        print("sfx done")
    if a.music or both:
        render_music(encode=not a.no_encode)
    report()


if __name__ == "__main__":
    sys.exit(main())
