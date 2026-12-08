"""The buddy's own life: a backpack for every outfit (and its lid, which opens), the finds it collects in it, an easel
with a brush and a palette, building blocks and a book.

Like the meals, everything carries its colours in the vertex paint over the white "food" / "foodGloss" matcaps. Each
prop is built in model space (x to the screen's right, y up, z towards the viewer) round its own origin: things that
stand on the ground have their origin on the ground under their middle, things that are held have it at their middle.
The app places them (BuddyProjectProps.swift): sizes and spots there must match the ones here.
"""

import math

import numpy as np

from .foods import (Dish, box, circle, daisy, disc, ellipsoid, flower, lathe, leaf_outline, lin, mix, pillow, rounded_rect,
                    rx, ry, rz, smooth_outline, star, torus, tube)

# ---- palettes --------------------------------------------------------------------------------------------------------

PERI = "#8f93f5"
PERI_LIGHT = "#c3c5ff"
PERI_DARK = "#6468d6"
NAVY_IN = "#2a2950"
CREAM = "#fbf3e3"
PINK = "#ff8fb8"
LEMON = "#ffd45e"
MINT = "#76e0b8"
WOOD = "#b87a46"
WOOD_LIGHT = "#d9a066"
WOOD_DARK = "#7c4a2a"
TWIG = ["#8a5a32", "#a8743f", "#6e4626", "#94663a"]
MOSS = "#6fa246"
LEAF = "#7fb35a"
LEAF_DARK = "#4f8a36"
MUSHROOM_RED = "#e0463a"
MULBERRY = "#8e2c4e"
MULBERRY_LIGHT = "#b8476f"
PEACH = "#ffc2a1"
CORAL = "#ff8a7a"
GOLD = "#e8b54e"
GOLD_DEEP = "#c48a2c"
CRIMSON = "#9e1b2c"
CRIMSON_LIGHT = "#c42c3f"
RUBY = "#d0102e"
OBSIDIAN = "#221c22"
CHEST_WOOD = "#5a3322"
TERRACOTTA = "#d0754a"
SOIL = "#5a3a26"


def squircle(power=4.0):
    """A rounded square, as a scale of the radius round the turn (for `lathe`)."""
    def shape(theta):
        c, s = abs(math.cos(theta)), abs(math.sin(theta))
        return 1.0 / max(1e-6, (c ** power + s ** power)) ** (1.0 / power)
    return shape


def scallop(count, depth):
    def shape(theta):
        return 1.0 - depth + depth * abs(math.cos(count * theta / 2)) ** 0.7
    return shape


def speckled(dish, colour, amount=0.08):
    return dish.speckle(colour, amount)


def mushroom(d, at, size):
    stem = [(0.0, 0.0), (0.05, 0.0), (0.045, 0.06), (0.04, 0.11), (0.0, 0.11)]
    v, f = lathe(stem, 16)
    d.add((v * size, f), CREAM, at=at)
    cap = [(0.0, 0.1), (0.05, 0.096), (0.09, 0.075), (0.115, 0.04), (0.118, 0.02), (0.1, 0.012), (0.05, 0.018), (0.0, 0.02)]
    cv, cf = lathe(cap, 28)

    def spots(v_, _):
        out = np.tile(lin(MUSHROOM_RED), (len(v_), 1))
        a = np.arctan2(v_[:, 2], v_[:, 0])
        h = v_[:, 1] / size
        dots = (np.abs(np.sin(a * 3 + h * 20)) > 0.86) & (np.abs(np.sin(h * 60)) > 0.55) & (h > 0.035)
        out[dots] = lin(CREAM)
        out[h < 0.022] = lin("#f1dcc0")
        return out
    d.add((cv * size, cf), spots, at=np.asarray(at) + np.array([0, 0.08 * size, 0]), gloss=True, local=True)


def bell(d, at, size):
    profile = [(0.0, 0.2), (0.03, 0.2), (0.055, 0.17), (0.062, 0.1), (0.08, 0.035), (0.1, 0.0), (0.085, -0.004), (0.0, 0.01)]
    v, f = lathe(profile, 24)
    d.add((v * size, f), lambda v_, _: mix(lin(GOLD_DEEP), lin("#ffe7a1"), np.clip(v_[:, 1] / (0.2 * size), 0, 1)),
          at=np.asarray(at) - np.array([0, 0.0, 0]), gloss=True)
    d.add(ellipsoid((0.028 * size, 0.028 * size, 0.028 * size), rings=6, segments=10), GOLD_DEEP,
          at=np.asarray(at) + np.array([0, -0.01 * size, 0]), gloss=True)
    d.add(torus(0.025 * size, 0.008 * size, segments=16, sides=6), GOLD, at=np.asarray(at) + np.array([0, 0.215 * size, 0]),
          turn=rx(math.pi / 2), gloss=True)


def ribbon_bow(d, at, size, colour):
    for side in (-1, 1):
        loop = smooth_outline([(0.0, 0.0), (0.12, 0.08), (0.2, 0.04), (0.2, -0.05), (0.12, -0.08)], 40)
        v, f, rim = pillow(loop, 0.05, 0.02, centre=(0.1, 0.0))
        d.add((v * size, f, rim), colour, at=at, scale=(side, 1, 1))
        tail = smooth_outline([(0.0, 0.0), (0.05, -0.02), (0.1, -0.18), (0.06, -0.2), (0.0, -0.06)], 30)
        tv, tf, trim = pillow(tail, 0.03, 0.012, centre=(0.04, -0.08))
        d.add((tv * size, tf, trim), colour, at=at, scale=(side, 1, 1))
    d.add(ellipsoid((0.045 * size, 0.05 * size, 0.04 * size), rings=6, segments=10), colour, at=np.asarray(at) + np.array([0, 0, 0.02]))


def coin(d, at, turn, size=0.1):
    v, f, rim = pillow(circle(size, 40), size * 0.3, size * 0.12, inner=6)

    def bake(v_, r):
        edge = np.clip(1 - np.abs(r - 0.5) * 2.4, 0, 1)
        rr = np.hypot(v_[:, 0], v_[:, 1]) / size
        return mix(lin("#f6cd70"), lin("#c98a2c"), np.maximum(edge, (rr > 0.8) * (rr < 0.9) * 0.7))
    d.add((v, f, rim), bake, at=at, turn=turn, gloss=True, local=True)


def gem(d, at, turn, size):
    profile = [(0.0, 0.0), (0.07, 0.07), (0.09, 0.095), (0.065, 0.13), (0.0, 0.13)]
    v, f = lathe(profile, 8)
    d.add((v * size, f), lambda v_, _: mix(lin("#7a0618"), lin("#ff4a66"), np.clip(v_[:, 1] / (0.13 * size), 0, 1)),
          at=at, turn=turn, gloss=True, local=True)


# ---- backpacks ---------------------------------------------------------------------------------------------------------

# The backpack: its body stands on the ground round the origin; the lid hangs on a hinge along the top of its back
# (BuddyProjectProps.swift turns the lid about BACKPACK_HINGE to open it).
BACKPACK_HINGE = (0.0, 0.56, -0.15)
BACKPACKS = {
    # body, pocket, lid, trim
    "classic": (PERI, PERI_LIGHT, PERI_DARK, CREAM),
    "forestFairy": (LEAF, "#b6dd78", "#8a5a32", "#e9d7a8"),
    "bellplume": ("#ffd9e6", CREAM, MULBERRY_LIGHT, GOLD),
    "dragonPrince": (CRIMSON, "#6e0f1d", OBSIDIAN, GOLD),
}


def backpack(d, skin):
    body, pocket, _, trim = BACKPACKS[skin]
    d.add(box((0.25, 0.28, 0.15), 0.1), lambda v_, _: mix(lin(body), np.minimum(1, lin(body) * 1.25), np.clip(v_[:, 1] / 0.56, 0, 1)),
          at=(0, 0.28, 0), local=False)
    # The dark inside, seen when the lid is open.
    d.add(box((0.19, 0.012, 0.095), 0.01), "#2a2230", at=(0, 0.556, 0))
    # A front pocket with a strap and a buckle, and round pockets on the sides.
    d.add(box((0.17, 0.11, 0.04), 0.035), pocket, at=(0, 0.19, 0.15))
    d.add(box((0.025, 0.08, 0.012), 0.008), trim, at=(0, 0.26, 0.19), gloss=True)
    for side in (-1, 1):
        d.add(ellipsoid((0.05, 0.1, 0.09), rings=8, segments=14), pocket, at=(side * 0.25, 0.2, 0.0))
    # A carrying loop on top at the back.
    d.add(torus(0.05, 0.012, segments=20, sides=6), trim, at=(0, 0.585, -0.13), turn=ry(math.pi / 2) @ rz(0.0), gloss=True)


def backpack_lid(d, skin):
    """Round the hinge: the top flap over the opening and the tab hanging down its front, with the outfit's emblem."""
    _, _, lid, trim = BACKPACKS[skin]
    d.add(box((0.265, 0.026, 0.165), 0.022), speckled(d, lid, 0.04), at=(0, 0.026, 0.15))
    tab = rounded_rect(0.16, 0.11, 0.06)
    v, f, rim = pillow(tab, 0.03, 0.012, inner=3)
    d.add((v, f, rim), speckled(d, lid, 0.04), at=(0, -0.08, 0.325))
    emblem = np.array([0, -0.09, 0.345])
    if skin == "forestFairy":
        daisy(d, emblem, 0.09, turn=rx(1.45))
    elif skin == "bellplume":
        bell(d, emblem + np.array([0, -0.04, 0.0]), 0.45)
    elif skin == "dragonPrince":
        coin(d, emblem, np.eye(3), 0.05)
        d.add(box((0.16, 0.008, 0.008), 0.004), trim, at=(0, 0.0, 0.31), gloss=True)
    else:
        sv, sf, srim = pillow(star(0.05, 0.022), 0.012, 0.005)
        d.add((sv, sf, srim), LEMON, at=emblem, gloss=True)


# ---- finds for the backpack ------------------------------------------------------------------------------------------------


def keycap(d, base, top):
    profile = [(0.0, 0.0), (0.14, 0.0), (0.145, 0.015), (0.115, 0.12), (0.105, 0.132), (0.0, 0.122)]
    v, f = lathe(profile, 48, shape=squircle(5))
    d.add((v, f), lambda v_, _: mix(lin(base), lin(top), np.clip((v_[:, 1] - 0.08) / 0.05, 0, 1)), gloss=True)
    d.add(box((0.04, 0.008, 0.012), 0.006), CREAM, at=(0, 0.13, 0.03))


def marble(d):
    v, f = ellipsoid((0.085, 0.085, 0.085), rings=14, segments=24)

    def swirl(v_, _):
        a = np.arctan2(v_[:, 2], v_[:, 0]) + v_[:, 1] * 18
        band = np.abs(np.sin(a * 1.5)) > 0.8
        return np.where(band[:, None], lin(LEMON), lin("#6fb6ff"))
    d.add((v, f), swirl, at=(0, 0.085, 0), gloss=True, local=True)


def acorn(d):
    d.add(ellipsoid((0.075, 0.1, 0.075), rings=12, segments=20), lambda v_, _: mix(lin("#8c5a2c"), lin("#c88a4a"), np.clip(v_[:, 1] / 0.2, 0, 1)),
          at=(0, 0.1, 0), gloss=True)
    cap = [(0.0, 0.0), (0.085, 0.0), (0.09, 0.02), (0.07, 0.06), (0.0, 0.075)]
    v, f = lathe(cap, 24)
    d.add((v, f), speckled(d, "#6b4a2c", 0.25), at=(0, 0.15, 0))
    d.add(tube([(0, 0.22, 0), (0.02, 0.27, 0)], 0.012, sides=6), "#5a3c22")


def daisy_find(d):
    d.add(tube([(-0.16, 0.015, 0.02), (-0.02, 0.02, 0.0)], 0.01, sides=6), LEAF_DARK)
    daisy(d, (0.02, 0.03, 0.0), 0.2, turn=rx(0.35))


def mushroom_find(d):
    mushroom(d, (0, 0, 0), 1.0)


def gold_leaf(d):
    v, f, rim = pillow(leaf_outline(0.3, 0.17), 0.02, 0.008, inner=3)

    def gild(v_, _):
        vein = np.abs(v_[:, 0]) < 0.01
        out = mix(lin(GOLD_DEEP), lin("#ffe7a1"), np.clip(v_[:, 1] / 0.3 + 0.5, 0, 1))
        out[vein] = lin(GOLD_DEEP)
        return out
    d.add((v, f, rim), gild, at=(0, 0.06, 0), turn=rx(-1.1) @ rz(0.5), gloss=True, local=True)


def bell_find(d):
    bell(d, (0, 0.0, 0), 1.1)


def bow_find(d):
    ribbon_bow(d, (0, 0.1, 0), 0.9, "#e55f95")


def star_charm(d):
    v, f, rim = pillow(star(0.13, 0.06), 0.045, 0.018, inner=3)
    d.add((v, f, rim), lambda v_, r: mix(lin(GOLD_DEEP), lin("#ffe7a1"), np.clip(np.asarray(r) - 0.6, 0, 1)), at=(0, 0.12, 0),
          turn=rx(-0.3), gloss=True)


def pearl(d):
    d.add(ellipsoid((0.07, 0.07, 0.07), rings=12, segments=20), lambda v_, _: mix(lin("#f3dce6"), lin("#fffaf6"), np.clip(v_[:, 1] / 0.14, 0, 1)),
          at=(0, 0.07, 0), gloss=True)


def coin_find(d):
    coin(d, (0, 0.04, 0), rx(-math.pi / 2 + 0.35), 0.125)


def ruby_find(d):
    gem(d, (0, 0.0, 0), np.eye(3), 1.05)


def ring_find(d):
    d.add(torus(0.075, 0.018, segments=36, sides=10), GOLD, at=(0, 0.095, 0), turn=rx(math.pi / 2) @ ry(0.4), gloss=True)
    gem(d, (0, 0.17, 0), np.eye(3), 0.5)


FINDS = {
    "keycapBlue": lambda d: keycap(d, "#4f7fff", "#9db8ff"),
    "keycapPink": lambda d: keycap(d, "#ff6fa6", "#ffb6d2"),
    "keycapGold": lambda d: keycap(d, GOLD_DEEP, "#ffe08a"),
    "marble": marble,
    "acorn": acorn,
    "daisy": daisy_find,
    "mushroom": mushroom_find,
    "goldLeaf": gold_leaf,
    "bell": bell_find,
    "bow": bow_find,
    "starCharm": star_charm,
    "pearl": pearl,
    "coin": coin_find,
    "ruby": ruby_find,
    "ring": ring_find,
}

# ---- emotes ------------------------------------------------------------------------------------------------------------
# What it feels, shown over its head instead of words: "!" (found something), an anger mark (cross), a light bulb (an
# idea). Modelled lying flat, facing up, like the question mark and the sleepy letters: the app stands them up to face
# the camera.

FLAT = rx(-math.pi / 2)


def exclaim(d):
    bar = smooth_outline([(-0.05, 0.12), (-0.075, 0.52), (-0.05, 0.6), (0.05, 0.6), (0.075, 0.52), (0.05, 0.12)], 48)
    v, f, rim = pillow(bar, 0.07, 0.03, centre=(0.0, 0.36))
    d.add((v, f, rim), lambda v_, _: mix(lin("#ff9a2e"), lin("#ffd45e"), np.clip(v_[:, 1] / 0.6, 0, 1)), turn=FLAT, gloss=True,
          local=True)
    d.add(ellipsoid((0.065, 0.065, 0.035), rings=10, segments=16), "#ff9a2e", at=FLAT @ np.array([0, 0.0, 0]), gloss=True)


def anger(d):
    # Four bulging curves facing each other round a centre, the cartoon mark of a throbbing vein.
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        out = np.array([math.cos(a), math.sin(a)])
        side = np.array([-out[1], out[0]])
        points = []
        for t in np.linspace(-1, 1, 9):
            p = out * (0.2 - 0.07 * (1 - t * t)) + side * t * 0.13
            points.append(FLAT @ np.array([p[0], p[1], 0.0]))
        d.add(tube(points, lambda t: 0.034 * (0.55 + 0.45 * math.sin(math.pi * t)), sides=8, samples=16), "#ff3d55", gloss=True)


def idea(d):
    bulb = [(0.0, 0.62), (0.1, 0.6), (0.17, 0.52), (0.2, 0.42), (0.17, 0.3), (0.1, 0.22), (0.085, 0.14), (0.0, 0.14)]
    v, f = lathe(bulb, 28)
    d.add((v, f), lambda v_, _: mix(lin("#ffd45e"), lin("#fff8c8"), np.clip((v_[:, 1] - 0.14) / 0.48, 0, 1)), turn=FLAT,
          gloss=True, local=True)
    for k, y in enumerate((0.11, 0.07, 0.03)):
        d.add(disc(0.09 - 0.008 * k, 0.03, segments=20), "#a8acc4", at=FLAT @ np.array([0, y - 0.015, 0]), turn=FLAT, gloss=True)
    for k in range(5):
        a = math.pi * (0.1 + 0.2 * k)
        inner, outer = 0.3, 0.4
        start = np.array([math.cos(a) * inner, 0.42 + math.sin(a) * inner, 0.0])
        end = np.array([math.cos(a) * outer, 0.42 + math.sin(a) * outer, 0.0])
        d.add(tube([FLAT @ start, FLAT @ end], 0.022, sides=6), "#ffc531", gloss=True)


# ---- projects ----------------------------------------------------------------------------------------------------------

# The easel's canvas board: its middle, half its size and how far it leans back (BuddyProjectProps.swift paints on it).
CANVAS_CENTRE = (0.0, 1.02, 0.04)
CANVAS_HALF = (0.38, 0.3)
CANVAS_LEAN = -0.12


def easel(d):
    """Two front legs and a back leg, a crossbar, a ledge, and the canvas board (blank: the app paints the picture)."""
    # The legs stand behind the canvas board, never through it.
    for side in (-1, 1):
        d.add(tube([(side * 0.34, 0.0, 0.02), (side * 0.09, 1.56, -0.09)], 0.026, sides=8), speckled(d, WOOD, 0.05))
    d.add(tube([(0.0, 1.42, -0.1), (0.0, 0.0, -0.52)], 0.024, sides=8), speckled(d, WOOD_DARK, 0.05))
    d.add(tube([(-0.3, 0.42, 0.07), (0.3, 0.42, 0.07)], 0.018, sides=8), WOOD_DARK)
    d.add(box((0.44, 0.022, 0.06), 0.015), WOOD, at=(0, 0.7, 0.07))
    lean = rx(CANVAS_LEAN)
    d.add(box((CANVAS_HALF[0], CANVAS_HALF[1], 0.02), 0.012), CREAM, at=CANVAS_CENTRE, turn=lean)
    d.add(box((0.1, 0.03, 0.04), 0.012), WOOD_DARK, at=np.asarray(CANVAS_CENTRE) + lean @ np.array([0, CANVAS_HALF[1] + 0.02, 0.01]),
          turn=lean)


def brush(d):
    """Held in the right hand: the grip at the origin, the bristles up along y."""
    d.add(tube([(0, -0.13, 0), (0, 0.16, 0)], lambda t: 0.015 + 0.006 * t, sides=10), "#d8434f", gloss=True)
    d.add(tube([(0, 0.16, 0), (0, 0.21, 0)], 0.02, sides=10), "#c9ccd8", gloss=True)
    d.add(ellipsoid((0.024, 0.05, 0.024), rings=8, segments=12), PERI, at=(0, 0.25, 0))


def palette(d):
    """Held in the left hand, facing the viewer: a wooden palette with blobs of paint."""
    outline = smooth_outline([(-0.2, -0.05), (-0.12, -0.15), (0.08, -0.16), (0.21, -0.06), (0.19, 0.1), (0.04, 0.15),
                              (-0.14, 0.12), (-0.06, 0.02)], 64)
    v, f, rim = pillow(outline, 0.022, 0.009, centre=(0.03, -0.02))
    d.add((v, f, rim), WOOD_LIGHT)
    for (x, y), colour in zip([(-0.1, -0.09), (0.02, -0.11), (0.13, -0.05), (0.13, 0.06), (0.0, 0.09)],
                              [CORAL, LEMON, "#6fb6ff", MINT, PERI]):
        d.add(ellipsoid((0.032, 0.028, 0.012), rings=6, segments=12), colour, at=(x, y, 0.014), gloss=True)


BLOCK_COLOURS = [(CORAL, "#ffc2b8"), ("#6fb6ff", "#bfe0ff"), (LEMON, "#fff1b8"), (MINT, "#c4f5e2")]


def block(d, colour, light):
    """A wooden building block, its middle at the origin, a lighter square on its face."""
    v, f, rim = pillow(rounded_rect(0.15, 0.15, 0.04), 0.3, 0.04, steps=3, inner=4)

    def face(v_, r):
        inset = (np.abs(v_[:, 0]) < 0.09) & (np.abs(v_[:, 1]) < 0.09) & (np.abs(np.asarray(r)) > 1.3)
        return np.where(inset[:, None], lin(light), lin(colour))
    d.add((v, f, rim), face, local=True)


def book(d):
    """An open book held up to read, its middle at the origin: the spine towards the viewer, the covers opening back
    towards the reader, the pages in between."""
    for side in (-1, 1):
        turn = ry(side * 0.55)
        d.add(box((0.17, 0.22, 0.012), 0.01), "#3fa7a0", at=turn @ np.array([side * 0.17, 0, -0.01]), turn=turn)
        d.add(box((0.155, 0.205, 0.03), 0.01), CREAM, at=turn @ np.array([side * 0.16, 0, -0.05]), turn=turn)
    d.add(tube([(0, -0.22, 0.0), (0, 0.22, 0.0)], 0.022, sides=10), "#2f8580")
    # A gold star on the front cover.
    v, f, rim = pillow(star(0.05, 0.022), 0.008, 0.003)
    d.add((v, f, rim), GOLD, at=ry(0.55) @ np.array([0.2, 0.04, 0.006]), turn=ry(0.55), gloss=True)


class Life:
    """Builds the backpacks, the finds and the project props. `props` maps an anchor name ("backpack.classic",
    "trinket.coin", "easel") to the prop's meshes, {shading: (object, paint)}."""

    def __init__(self, collection):
        self.collection = collection
        self.props = {}
        for skin in BACKPACKS:
            self._make("backpack." + skin, lambda d, s=skin: backpack(d, s))
            self._make("backpackLid." + skin, lambda d, s=skin: backpack_lid(d, s))
        for find, build in FINDS.items():
            self._make("trinket." + find, build)
        self._make("easel", easel)
        self._make("brush", brush)
        self._make("palette", palette)
        for index, (colour, light) in enumerate(BLOCK_COLOURS):
            self._make(f"block.{index}", lambda d, c=colour, l=light: block(d, c, l))
        self._make("book", book)
        self._make("emote.exclaim", exclaim)
        self._make("emote.anger", anger)
        self._make("emote.idea", idea)

    def _make(self, name, build):
        dish = Dish(name)
        build(dish)
        self.props[name] = dish.objects(self.collection, lambda v: v)
