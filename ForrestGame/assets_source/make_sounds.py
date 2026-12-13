"""Procedural sound effects for Forrest (no recorded audio, nothing downloaded).

Run:  python3 make_sounds.py ../assets/sounds
Writes 16-bit mono WAVs at 22050 Hz. Every sound is synthesised from noise, sines and envelopes with a fixed seed,
so re-running gives the same files. Loops (engine_loop, pour_loop) are built to repeat seamlessly.
"""
import os
import sys
import wave

import numpy as np

SR = 22050
rng = np.random.default_rng(126)


# ------------------------------------------------------------------ helpers
def t_of(dur):
    return np.arange(int(SR * dur)) / SR


def noise(dur):
    return rng.uniform(-1.0, 1.0, int(SR * dur))


def lowpass(x, cutoff, wrap=False):
    """Butterworth-like (4th order magnitude) low-pass done in the frequency domain. wrap=True filters circularly,
    which keeps a loop seamless; otherwise the signal is zero-padded so the tail does not bleed into the head."""
    n = len(x)
    xx = x if wrap else np.concatenate([x, np.zeros(n)])
    f = np.fft.rfftfreq(len(xx), 1.0 / SR)
    h = 1.0 / np.sqrt(1.0 + (f / cutoff) ** 8)
    return np.fft.irfft(np.fft.rfft(xx) * h, len(xx))[:n]


def highpass(x, cutoff):
    return x - lowpass(x, cutoff)


def bandpass(x, lo, hi):
    return lowpass(highpass(x, lo), hi)


def env_exp(n, decay, attack=0.002):
    t = np.arange(n) / SR
    e = np.exp(-t / decay)
    na = max(int(SR * attack), 1)
    e[:na] *= np.linspace(0.0, 1.0, na)
    return e


def env_adsr(n, a, d, s, r):
    t = np.arange(n) / SR
    dur = n / SR
    e = np.ones(n) * s
    e[t < a] = t[t < a] / max(a, 1e-4)
    m = (t >= a) & (t < a + d)
    e[m] = 1.0 - (1.0 - s) * (t[m] - a) / max(d, 1e-4)
    m = t > dur - r
    e[m] *= (dur - t[m]) / max(r, 1e-4)
    return e


def pad(x, dur):
    n = int(SR * dur)
    if len(x) >= n:
        return x[:n]
    return np.concatenate([x, np.zeros(n - len(x))])


def mix(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[: len(p)] += p
    return out


def at(x, offset, total):
    out = np.zeros(int(SR * total))
    i = int(SR * offset)
    seg = x[: max(len(out) - i, 0)]
    out[i : i + len(seg)] += seg
    return out


def norm(x, peak=0.9):
    m = np.max(np.abs(x))
    return x * (peak / m) if m > 0 else x


def fade(x, fin=0.003, fout=0.01):
    x = x.copy()
    a = min(int(SR * fin), len(x))
    b = min(int(SR * fout), len(x))
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if b:
        x[-b:] *= np.linspace(1, 0, b)
    return x


def save(folder, name, x, peak=0.9, do_fade=True):
    x = norm(x, peak)
    if do_fade:
        x = fade(x)
    pcm = np.clip(x * 32767.0, -32768, 32767).astype("<i2")
    with wave.open(os.path.join(folder, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# ------------------------------------------------------------------ sounds
def footstep(surface):
    n = int(SR * 0.22)
    x = noise(0.22)
    if surface == "grass":
        body = bandpass(x, 300, 2500) * env_exp(n, 0.045, 0.006)
        crunch = bandpass(noise(0.22), 2000, 6000) * env_exp(n, 0.03, 0.01) * 0.5
        thump = np.sin(2 * np.pi * 70 * t_of(0.22)) * env_exp(n, 0.03) * 0.6
        return mix(body, crunch, thump)
    # wooden / hard floor: knock with a short resonance
    t = t_of(0.22)
    f = rng.uniform(150, 190)
    knock = (np.sin(2 * np.pi * f * t) + 0.5 * np.sin(2 * np.pi * f * 2.7 * t)) * env_exp(n, 0.04)
    click = bandpass(x, 800, 5000) * env_exp(n, 0.012)
    return mix(knock * 0.8, click * 0.7)


def land():
    n = int(SR * 0.35)
    t = t_of(0.35)
    thump = np.sin(2 * np.pi * (60 + 40 * np.exp(-t / 0.05)) * t) * env_exp(n, 0.09)
    scuff = bandpass(noise(0.35), 200, 2000) * env_exp(n, 0.06) * 0.6
    return mix(thump, scuff)


def gunshot(kind):
    if kind == "pistol":
        dur, crack_d, boom_f, boom_d, tail_d = 0.6, 0.02, 120, 0.08, 0.18
    elif kind == "revolver":
        dur, crack_d, boom_f, boom_d, tail_d = 0.9, 0.025, 90, 0.12, 0.3
    elif kind == "shotgun":
        dur, crack_d, boom_f, boom_d, tail_d = 1.2, 0.03, 70, 0.18, 0.45
    else:  # smg
        dur, crack_d, boom_f, boom_d, tail_d = 0.35, 0.012, 140, 0.05, 0.1
    n = int(SR * dur)
    t = t_of(dur)
    crack = highpass(noise(dur), 1500) * env_exp(n, crack_d, 0.0005)
    boom = np.sin(2 * np.pi * boom_f * (1 + 1.5 * np.exp(-t / 0.02)) * t) * env_exp(n, boom_d, 0.001)
    body = lowpass(noise(dur), 1200) * env_exp(n, boom_d * 1.2, 0.001)
    tail = lowpass(noise(dur), 600) * env_exp(n, tail_d, 0.02) * 0.35
    out = mix(crack * 0.9, boom * 1.0, body * 0.8, tail)
    out = np.tanh(out * 2.5)
    return out


def shotgun_pump():
    dur = 0.6
    a = clack(0.06, 1800)
    b = clack(0.06, 1400)
    return mix(at(a, 0.0, dur), at(b, 0.28, dur) * 1.1)


def clack(dur, f):
    n = int(SR * dur)
    t = t_of(dur)
    tone = np.sin(2 * np.pi * f * t) * env_exp(n, 0.008)
    hit = bandpass(noise(dur), 1500, 8000) * env_exp(n, 0.006, 0.0005)
    return mix(tone * 0.5, hit)


def dry_click():
    return pad(clack(0.05, 2600), 0.15)


def reload():
    dur = 0.9
    return mix(at(clack(0.06, 1200), 0.0, dur) * 0.7, at(clack(0.06, 900), 0.35, dur), at(clack(0.06, 2100), 0.62, dur) * 0.8)


def rocket_launch():
    dur = 1.4
    n = int(SR * dur)
    t = t_of(dur)
    pop = np.sin(2 * np.pi * 80 * t) * env_exp(n, 0.06, 0.001)
    hiss = bandpass(noise(dur), 600, 5000) * env_adsr(n, 0.02, 0.2, 0.5, 0.9)
    roar = lowpass(noise(dur), 400) * env_adsr(n, 0.05, 0.3, 0.6, 0.8)
    return np.tanh(mix(pop * 1.2, hiss * 0.8, roar * 0.9) * 1.8)


def explosion():
    dur = 2.4
    n = int(SR * dur)
    t = t_of(dur)
    boom = np.sin(2 * np.pi * (35 + 60 * np.exp(-t / 0.08)) * t) * env_exp(n, 0.35, 0.002)
    rumble = lowpass(noise(dur), 250) * env_exp(n, 0.7, 0.005)
    debris = bandpass(noise(dur), 1000, 6000) * env_exp(n, 0.15, 0.001) * 0.5
    crackle = np.where(rng.uniform(0, 1, n) > 0.997, 1.0, 0.0) * env_exp(n, 0.5) * 0.6
    return np.tanh(mix(boom * 1.4, rumble * 1.2, debris, crackle) * 2.0)


def whoosh(heavy):
    dur = 0.45 if heavy else 0.3
    n = int(SR * dur)
    t = t_of(dur)
    e = np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 2
    lo, hi = (200, 1500) if heavy else (500, 3000)
    return bandpass(noise(dur), lo, hi) * e


def hit_flesh():
    dur = 0.35
    n = int(SR * dur)
    t = t_of(dur)
    thud = np.sin(2 * np.pi * (70 + 50 * np.exp(-t / 0.03)) * t) * env_exp(n, 0.07)
    squelch = bandpass(noise(dur), 300, 1800) * env_exp(n, 0.05, 0.002) * 0.8
    return mix(thud, squelch)


def hit_metal():
    dur = 0.9
    n = int(SR * dur)
    t = t_of(dur)
    out = np.zeros(n)
    for f, a, d in [(520, 1.0, 0.25), (1310, 0.6, 0.18), (2270, 0.4, 0.12), (3480, 0.25, 0.08)]:
        out += a * np.sin(2 * np.pi * f * t) * env_exp(n, d, 0.0005)
    hit = bandpass(noise(dur), 1000, 7000) * env_exp(n, 0.01, 0.0005)
    return mix(out * 0.6, hit)


def hit_wood():
    dur = 0.4
    n = int(SR * dur)
    t = t_of(dur)
    knock = (np.sin(2 * np.pi * 220 * t) + 0.6 * np.sin(2 * np.pi * 530 * t)) * env_exp(n, 0.05)
    click = bandpass(noise(dur), 600, 4000) * env_exp(n, 0.015)
    return mix(knock, click * 0.8)


def thud(size):
    dur = 0.4
    n = int(SR * dur)
    t = t_of(dur)
    f = {"small": 160, "medium": 95, "heavy": 60}[size]
    body = np.sin(2 * np.pi * f * (1 + 0.5 * np.exp(-t / 0.02)) * t) * env_exp(n, 0.06 if size != "heavy" else 0.1)
    rattle = bandpass(noise(dur), 400, 3000) * env_exp(n, 0.03) * 0.5
    return mix(body, rattle)


def glass_break():
    dur = 1.2
    n = int(SR * dur)
    t = t_of(dur)
    out = highpass(noise(dur), 2500) * env_exp(n, 0.08, 0.0005)
    for _ in range(25):
        f = rng.uniform(2500, 7000)
        o = rng.uniform(0.0, 0.6)
        tinkle = np.sin(2 * np.pi * f * t) * env_exp(n, rng.uniform(0.02, 0.08))
        out += at(tinkle, o, dur) * rng.uniform(0.1, 0.35)
    return out


def zombie_groan(i):
    dur = [1.4, 1.8, 1.2][i]
    n = int(SR * dur)
    t = t_of(dur)
    f0 = [95, 80, 110][i]
    wob = 1 + 0.08 * np.sin(2 * np.pi * 3.5 * t + i) + 0.04 * np.sin(2 * np.pi * 7.1 * t)
    glide = 1 + 0.25 * np.sin(np.pi * t / dur) * (1 if i != 1 else -0.6)
    ph = np.cumsum(2 * np.pi * f0 * wob * glide / SR)
    # buzzy source (sum of harmonics) shaped by two vowel-like resonances
    src = sum(np.sin(k * ph) / k for k in range(1, 18))
    src += lowpass(noise(dur), 900) * 0.6  # breath / rasp
    voice = bandpass(src, 300, 900) * 1.0 + bandpass(src, 1000, 2200) * 0.5
    return voice * env_adsr(n, 0.15, 0.2, 0.8, 0.4)


def zombie_attack():
    dur = 0.7
    n = int(SR * dur)
    t = t_of(dur)
    ph = np.cumsum(2 * np.pi * (150 - 60 * t / dur) / SR)
    src = sum(np.sin(k * ph) / k for k in range(1, 20)) + noise(dur) * 0.8
    snarl = bandpass(src, 400, 2600) * env_adsr(n, 0.02, 0.1, 0.7, 0.3)
    return np.tanh(snarl * 2.0)


def zombie_die():
    dur = 1.6
    n = int(SR * dur)
    t = t_of(dur)
    ph = np.cumsum(2 * np.pi * (120 * np.exp(-t / 0.9) + 45) / SR)
    src = sum(np.sin(k * ph) / k for k in range(1, 16)) + lowpass(noise(dur), 700) * 0.7
    v = bandpass(src, 250, 1200) * env_adsr(n, 0.05, 0.3, 0.6, 0.9)
    fall = at(thud("heavy"), 1.15, dur) * 0.8
    return mix(v, fall)


def player_hurt():
    dur = 0.4
    n = int(SR * dur)
    t = t_of(dur)
    ph = np.cumsum(2 * np.pi * (190 - 50 * t / dur) / SR)
    src = sum(np.sin(k * ph) / k for k in range(1, 14)) + noise(dur) * 0.3
    return bandpass(src, 350, 1800) * env_adsr(n, 0.01, 0.08, 0.5, 0.2)


def door_creak():
    dur = 0.8
    n = int(SR * dur)
    t = t_of(dur)
    f = 420 + 160 * np.sin(np.pi * t / dur)
    ph = np.cumsum(2 * np.pi * f / SR)
    # stick-slip: a train of tiny clicks at the creak pitch
    pulses = (np.sin(ph) > 0.97).astype(float)
    creak = bandpass(pulses + 0.15 * noise(dur), 300, 3000)
    return creak * env_adsr(n, 0.05, 0.1, 0.7, 0.25)


def door_shut(car):
    dur = 0.5
    n = int(SR * dur)
    t = t_of(dur)
    f = 85 if car else 110
    body = np.sin(2 * np.pi * f * (1 + 0.6 * np.exp(-t / 0.015)) * t) * env_exp(n, 0.08)
    latch = at(clack(0.05, 2200 if car else 1500), 0.012, dur) * (0.7 if car else 0.5)
    rattle = bandpass(noise(dur), 500, 3000) * env_exp(n, 0.04) * (0.5 if car else 0.3)
    return mix(body, latch, rattle)


def pickup():
    dur = 0.18
    n = int(SR * dur)
    return bandpass(noise(dur), 600, 4000) * env_adsr(n, 0.01, 0.05, 0.4, 0.08)


def ratchet():
    """Spanner on a bolt: a quick run of ratchet clicks, then a firm clunk (fitting a part)."""
    dur = 0.75
    out = np.zeros(int(SR * dur))
    for k in range(6):
        out += at(clack(0.03, 3000 + 150 * k), 0.04 + k * 0.065, dur) * 0.6
    out += at(thud("medium"), 0.45, dur)
    return out


def unbolt():
    dur = 0.6
    out = np.zeros(int(SR * dur))
    for k in range(5):
        out += at(clack(0.03, 3200 - 120 * k), 0.03 + k * 0.07, dur) * 0.6
    out += at(thud("small"), 0.38, dur) * 0.7
    return out


def ui_click():
    return pad(clack(0.03, 3200) * 0.6, 0.08)


def pour_loop():
    """Liquid pouring/tap running, 2.0 s, seamless."""
    dur = 2.0
    n = int(SR * dur)
    x = noise(dur + 0.2)
    base = bandpass(x, 400, 3500)
    gurgle = np.zeros(len(x))
    for _ in range(40):
        f = rng.uniform(300, 900)
        o = rng.uniform(0, dur)
        gurgle += at(np.sin(2 * np.pi * f * (1 + 0.6 * t_of(0.06) / 0.06) * t_of(0.06)) * env_exp(int(SR * 0.06), 0.02), o, dur + 0.2) * 0.3
    y = base + gurgle
    # crossfade the tail into the head so the loop has no seam
    xf = int(SR * 0.2)
    out = y[:n].copy()
    w = np.linspace(0, 1, xf)
    out[:xf] = out[:xf] * w + y[n : n + xf] * (1 - w)
    return out


def engine_loop():
    """Fiat 126p air-cooled twin at 1500 rpm. The twin fires once per crank turn, so 25 pulses a second; the loop is
    exactly 1 s (25 pulses) so it repeats seamlessly. The game sets pitch_scale = rpm / 1500."""
    dur = 1.0
    n = int(SR * dur)
    period = n // 25
    out = np.zeros(n + period)
    t = np.arange(period) / SR
    for k in range(25):
        amp = 1.0 + 0.12 * np.sin(2 * np.pi * k / 25 * 3) + rng.uniform(-0.06, 0.06)
        f = 50.0 * (1 + rng.uniform(-0.02, 0.02))
        pulse = (np.sin(2 * np.pi * f * t) + 0.5 * np.sin(2 * np.pi * f * 2 * t) + 0.25 * np.sin(2 * np.pi * f * 3.02 * t)) * np.exp(-t / 0.012)
        out[k * period : k * period + period] += pulse * amp
    out = out[:n]
    # exhaust hiss and fan whine, made periodic by wrapping the filtered noise
    hiss = bandpass(noise(dur * 2), 500, 3500)[:n] * 0.12
    hiss = hiss * (1 + 0.6 * np.cos(2 * np.pi * 25 * np.arange(n) / SR))
    tick = bandpass(noise(dur * 2), 3000, 8000)[:n] * 0.04
    y = out + hiss + tick
    # wrap: make the end match the start
    xf = int(SR * 0.02)
    y[-xf:] = y[-xf:] * np.linspace(1, 0, xf) + y[:xf] * np.linspace(0, 1, xf)
    return np.tanh(y * 1.3)


def engine_crank(catches):
    """Starter motor whirr; if `catches`, the engine fires up into idle at the end."""
    dur = 1.6 if catches else 1.3
    n = int(SR * dur)
    t = t_of(dur)
    crank_dur = 0.9
    f = 9.0  # compression pulses per second while cranking
    whirr = bandpass(noise(dur), 800, 3500) * 0.3 + np.sin(2 * np.pi * 220 * t) * 0.15
    chug = 0.55 + 0.45 * np.sin(2 * np.pi * f * t) ** 8
    crank = whirr * chug * (t < crank_dur) * env_adsr(n, 0.03, 0.1, 1.0, 0.05)
    out = crank
    if catches:
        idle = engine_loop()
        idle = np.tile(idle, 2)
        idle = np.interp(np.arange(0, len(idle), 800.0 / 1500.0), np.arange(len(idle)), idle)
        body = at(idle, crank_dur - 0.05, dur) * np.clip((t - (crank_dur - 0.05)) / 0.08, 0, 1)
        out = mix(out, body * 0.9)
    else:
        out = out * (t < crank_dur + 0.1)
    return out


def engine_stop():
    dur = 0.9
    n = int(SR * dur)
    out = np.zeros(n)
    tpos = 0.0
    k = 0
    while tpos < 0.75:
        p = np.sin(2 * np.pi * 50 * t_of(0.04)) * env_exp(int(SR * 0.04), 0.012)
        out += at(p, tpos, dur) * (1.0 - tpos / 0.8)
        k += 1
        tpos += 0.04 + 0.012 * k
    return out


def battery_click():
    return pad(mix(clack(0.05, 900), at(clack(0.05, 700), 0.09, 0.2)), 0.3)


def flashlight():
    return ui_click()


# ------------------------------------------------------------------ main
def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else "../assets/sounds"
    os.makedirs(folder, exist_ok=True)
    for i in range(4):
        save(folder, "step_grass_%d" % (i + 1), footstep("grass"), 0.5)
        save(folder, "step_wood_%d" % (i + 1), footstep("wood"), 0.5)
    save(folder, "land", land(), 0.6)
    save(folder, "shot_pistol", gunshot("pistol"), 0.95)
    save(folder, "shot_revolver", gunshot("revolver"), 0.95)
    save(folder, "shot_shotgun", gunshot("shotgun"), 0.98)
    save(folder, "shot_smg", gunshot("smg"), 0.9)
    save(folder, "shotgun_pump", shotgun_pump(), 0.6)
    save(folder, "dry_click", dry_click(), 0.5)
    save(folder, "reload", reload(), 0.6)
    save(folder, "rocket_launch", rocket_launch(), 0.95)
    save(folder, "explosion", explosion(), 0.98)
    save(folder, "whoosh", whoosh(False), 0.5)
    save(folder, "whoosh_heavy", whoosh(True), 0.6)
    save(folder, "hit_flesh", hit_flesh(), 0.8)
    save(folder, "hit_metal", hit_metal(), 0.7)
    save(folder, "hit_wood", hit_wood(), 0.7)
    for s in ("small", "medium", "heavy"):
        save(folder, "thud_" + s, thud(s), 0.7)
    save(folder, "glass_break", glass_break(), 0.8)
    for i in range(3):
        save(folder, "zombie_groan_%d" % (i + 1), zombie_groan(i), 0.8)
    save(folder, "zombie_attack", zombie_attack(), 0.85)
    save(folder, "zombie_die", zombie_die(), 0.85)
    save(folder, "player_hurt", player_hurt(), 0.7)
    save(folder, "door_creak", door_creak(), 0.5)
    save(folder, "door_shut", door_shut(False), 0.7)
    save(folder, "car_door_shut", door_shut(True), 0.8)
    save(folder, "pickup", pickup(), 0.4)
    save(folder, "ratchet", ratchet(), 0.6)
    save(folder, "unbolt", unbolt(), 0.6)
    save(folder, "click", ui_click(), 0.4)
    save(folder, "pour_loop", pour_loop(), 0.45, do_fade=False)
    save(folder, "engine_loop", engine_loop(), 0.8, do_fade=False)
    save(folder, "engine_start", engine_crank(True), 0.8)
    save(folder, "engine_crank_fail", engine_crank(False), 0.7)
    save(folder, "engine_stop", engine_stop(), 0.7)
    save(folder, "battery_click", battery_click(), 0.6)


if __name__ == "__main__":
    main()
