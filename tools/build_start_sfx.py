"""Reproducible original short effects; requires only the Python standard library."""
import array
import math as m
import random
import wave
from pathlib import Path

RATE = 22050
TAU = m.tau
TARGET = Path(__file__).resolve().parents[1] / 'game/assets/audio'
RNG = random.Random(20261203)


def resonant(t, hz, decay, partials):
    return sum(g * m.sin(TAU * hz * ratio * t) * m.exp(-decay * t * (1 + .17 * i))
               for i, (ratio, g) in enumerate(partials))


def render(cue, duration, sample):
    noise = previous = 0
    output = array.array('h')
    for i in range(round(RATE * duration)):
        t = i / RATE
        previous = noise
        noise = .85 * noise + .15 * RNG.uniform(-1, 1)
        taper = min(1., t * 360, (duration - t) * 60)
        v = sample(t, noise, (noise - previous) * 4.)
        output.append(round(32767 * max(-.96, min(.96, v * taper))))
    with wave.open(str(TARGET / (cue + '.wav')), 'wb') as f:
        f.setparams((1, 2, RATE, 0, 'NONE', 'not compressed'))
        f.writeframes(output.tobytes())


wood = [(1, 1), (1.39, .33), (2.73, .14)]
bronze = [(1, 1), (1.53, .22), (2.18, .2), (2.71, .12), (3.44, .06)]
render('click', .09, lambda t,n,h: .48 * resonant(t, 430, 62, wood) + .29*h*m.exp(-88*t))
render('seal', .85, lambda t,n,h: .48 * resonant(t, 327, 5, bronze) + .20 * n * m.exp(-30*t))
render('slash', .29, lambda t,n,h: (.85*h + .8*n*m.sin(TAU*(1030*t - 1100*t*t))) * m.sin(m.pi*t/.29)**4)
render('hit', .19, lambda t,n,h: .32*m.sin(TAU*(160*t - 240*t*t))*m.exp(-28*t) + .85*n*m.exp(-24*t))
render('lightning', .55, lambda t,n,h: (.22*m.sin(TAU*(83*t-48*t*t)) + .78*n + .38*h)*m.exp(-7*t) + .19*h*m.exp(-90*abs(t-.14)))
render('shield', .43, lambda t,n,h: .32*resonant(t, 503, 9, bronze) + .27*resonant(t, 670, 13, bronze))
