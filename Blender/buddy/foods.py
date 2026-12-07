"""The buddy's meals: every outfit's menu of little dishes, the cups, bowls and plates they come in, and a fork and a
spoon to eat them with.

Food has many colours, so instead of a matcap per colour each dish carries its colours in the vertex paint, over a
plain white matcap ("food" for the soft parts, "foodGloss" for glazes, ceramics and glass). Every dish is made of
simple pieces in model space (x to the character's left, y up, z towards the viewer), built where it is held in
the eating pose and then turned back to where the hand is at rest, so it hangs on the hand like the bell mic.
"""

import math

import bmesh
import bpy
import numpy as np

from . import space

# ---- the eating poses (must match the gestures in BuddyMealGestures.swift) ---------------------------------------

SHOULDER = (0.30, 0.56, 0.03)
# (swing, raise) of the arms: both hands up under the chin, holding a bite or a cup.
NIBBLE_POSE = (1.85, -1.12)
# The left hand holding a bowl or plate in front of the tummy.
BOWL_POSE = (1.45, -0.90)
# The right hand bringing the spoon or fork up to the mouth.
MOUTH_POSE = (1.90, -1.15)
# Where the middle of what is held sits in those poses.
NIBBLE_CENTRE = (0.0, 0.82, 0.72)
CUP_CENTRE = (0.0, 0.83, 0.71)
BOWL_CENTRE = (0.04, 0.50, 0.78)
# Dishes are modelled small and shown big, like in the menu pictures.
NIBBLE_SCALE, CUP_SCALE, BOWL_SCALE = 1.7, 1.6, 1.5
# The spoon or fork: from inside the right hand to its tip, in the mouth pose.
UTENSIL_ROOT = (-0.14, 0.77, 0.43)
UTENSIL_TIP = (0.0, 0.88, 0.78)


def rx(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def ry(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rz(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def arm_turn(side, pose):
    """The arm's turn for a pose, as in the rig: pitch by -swing, then roll by raise (mirrored on the right)."""
    swing, raise_ = pose
    return rx(-swing) @ rz(raise_ * side)


def to_rest(points, side, pose):
    """Points placed with the arm in `pose`, moved to where they are with the arm at rest."""
    shoulder = np.array([SHOULDER[0] * side, SHOULDER[1], SHOULDER[2]])
    return shoulder + (np.asarray(points) - shoulder) @ arm_turn(side, pose)


def lin(hex_colour):
    """An sRGB colour as "#rrggbb", in linear light (the shader works in linear light)."""
    value = hex_colour.lstrip("#")
    rgb = [int(value[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return np.array([c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb])


def mix(a, b, t):
    t = np.clip(np.asarray(t, dtype=np.float64), 0, 1)[..., None]
    return np.asarray(a) * (1 - t) + np.asarray(b) * t


# ---- pieces ------------------------------------------------------------------------------------------------------
# Each returns vertices (N, 3) and faces (lists of indices), in its own frame; `Dish.add` places and colours it.


def lathe(profile, segments=36, shape=None, closed=False):
    """A surface of revolution about y through (radius, height) points. `shape(theta)` scales the radius round the
    turn (a rounded square, a scalloped edge). A radius of 0 makes a pole. `closed` joins the last point to the first
    (a ring)."""
    rings = []
    vertices = []
    for r, y in profile:
        if r < 1e-6:
            rings.append([len(vertices)])
            vertices.append((0.0, y, 0.0))
            continue
        ring = []
        for j in range(segments):
            theta = 2 * math.pi * j / segments
            k = shape(theta) if shape else 1.0
            ring.append(len(vertices))
            vertices.append((r * k * math.cos(theta), y, r * k * math.sin(theta)))
        rings.append(ring)
    faces = []
    pairs = list(zip(rings, rings[1:])) + ([(rings[-1], rings[0])] if closed else [])
    for a, b in pairs:
        if len(a) == 1 and len(b) == 1:
            continue
        if len(a) == 1:
            faces += [(a[0], b[(j + 1) % segments], b[j]) for j in range(segments)]
        elif len(b) == 1:
            faces += [(a[j], a[(j + 1) % segments], b[0]) for j in range(segments)]
        else:
            faces += [(a[j], a[(j + 1) % segments], b[(j + 1) % segments], b[j]) for j in range(segments)]
    return np.array(vertices), faces


def ellipsoid(radii, rings=12, segments=20, shape=None):
    profile = [(math.sin(math.pi * i / rings), -math.cos(math.pi * i / rings)) for i in range(rings + 1)]
    v, f = lathe(profile, segments, shape)
    return v * np.asarray(radii), f


def torus(major, minor, segments=32, sides=10):
    profile = [(major + minor * math.cos(2 * math.pi * i / sides), minor * math.sin(2 * math.pi * i / sides))
               for i in range(sides)]
    return lathe(profile, segments, closed=True)


def disc(radius, height, bevel=None, segments=36, shape=None):
    """A soft-edged cylinder from y = 0 to `height`."""
    b = min(height / 2, radius / 3) if bevel is None else bevel
    profile = [(0, 0)]
    for i in range(4):
        a = math.pi / 2 * i / 3
        profile.append((radius - b + b * math.sin(a), b - b * math.cos(a)))
    for i in range(4):
        a = math.pi / 2 * i / 3
        profile.append((radius - b + b * math.cos(a), height - b + b * math.sin(a)))
    profile.append((0, height))
    return lathe(profile, segments, shape)


def offset_outline(outline, distance):
    """Moves every point of a closed outline (counter-clockwise) inwards by `distance`."""
    pts = np.asarray(outline, dtype=np.float64)
    prev, nxt = np.roll(pts, 1, axis=0), np.roll(pts, -1, axis=0)
    e1, e2 = pts - prev, nxt - pts
    n1 = np.stack([e1[:, 1], -e1[:, 0]], axis=1)
    n2 = np.stack([e2[:, 1], -e2[:, 0]], axis=1)
    n1 /= np.maximum(np.linalg.norm(n1, axis=1, keepdims=True), 1e-9)
    n2 /= np.maximum(np.linalg.norm(n2, axis=1, keepdims=True), 1e-9)
    n = n1 + n2
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    return pts - n * distance


def pillow(outline, thickness, bevel, steps=3, centre=(0.0, 0.0)):
    """A flat shape with soft edges: the outline (counter-clockwise, x-y, seen from the front) extruded along z
    from -thickness/2 to +thickness/2, its rim rounded by `bevel`. The faces are fans from `centre`, so the outline
    must be visible all round from it. Also returns how far each vertex is round the rim (0 on the back face,
    1 on the front), for colouring crusts and edges."""
    half = thickness / 2
    layers = []
    for i in range(steps + 1):
        a = math.pi / 2 * i / steps
        layers.append((bevel * (1 - math.sin(a)), -half + bevel * (1 - math.cos(a))))
    layers += [(inset, -z) for inset, z in reversed(layers)]
    n = len(outline)
    vertices, rim, faces, rings = [], [], [], []
    for index, (inset, z) in enumerate(layers):
        ring = offset_outline(outline, inset)
        rings.append(list(range(len(vertices), len(vertices) + n)))
        for x, y in ring:
            vertices.append((x, y, z))
            rim.append(index / (len(layers) - 1))
    for a, b in zip(rings, rings[1:]):
        faces += [(a[j], b[j], b[(j + 1) % n], a[(j + 1) % n]) for j in range(n)]
    for ring, z, flip in ((rings[0], layers[0][1], True), (rings[-1], layers[-1][1], False)):
        middle = len(vertices)
        vertices.append((centre[0], centre[1], z))
        rim.append(0.0 if flip else 1.0)
        faces += [(middle, ring[(j + 1) % n], ring[j]) if flip else (middle, ring[j], ring[(j + 1) % n]) for j in range(n)]
    return np.array(vertices), faces, np.array(rim)


def tube(points, radius, sides=10, samples=None):
    """A round tube through points (smoothed), with rounded ends. `radius` may be a function of t (0...1)."""
    pts = np.asarray(points, dtype=np.float64)
    if samples and len(pts) > 2:
        pts = smooth(pts, samples)
    count = len(pts)
    tangents = np.gradient(pts, axis=0)
    tangents /= np.maximum(np.linalg.norm(tangents, axis=1, keepdims=True), 1e-9)
    up = np.array([0.0, 1.0, 0.0]) if abs(tangents[0][1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    u = np.cross(tangents[0], up)
    u /= np.linalg.norm(u)
    vertices, faces = [], []
    for k in range(count):
        t = tangents[k]
        u = u - t * np.dot(u, t)
        u /= max(np.linalg.norm(u), 1e-9)
        v = np.cross(t, u)
        r = radius(k / (count - 1)) if callable(radius) else radius
        for j in range(sides):
            a = 2 * math.pi * j / sides
            vertices.append(pts[k] + (u * math.cos(a) + v * math.sin(a)) * r)
    for k in range(count - 1):
        for j in range(sides):
            a, b = k * sides + j, k * sides + (j + 1) % sides
            faces.append((a, b, b + sides, a + sides))
    for end, ring, flip in ((pts[0] - tangents[0] * (radius(0) if callable(radius) else radius) * 0.6, 0, True),
                            (pts[-1] + tangents[-1] * (radius(1) if callable(radius) else radius) * 0.6, count - 1, False)):
        middle = len(vertices)
        vertices.append(end)
        base = ring * sides
        faces += [(middle, base + (j + 1) % sides, base + j) if flip else (middle, base + j, base + (j + 1) % sides)
                  for j in range(sides)]
    return np.array(vertices), faces


def smooth(points, samples):
    """Points along a Catmull-Rom curve through `points`."""
    pts = [np.asarray(p, dtype=np.float64) for p in points]
    padded = [pts[0]] + pts + [pts[-1]]
    out = []
    for index in range(samples + 1):
        u = index / samples * (len(pts) - 1)
        k = min(int(u), len(pts) - 2)
        f = u - k
        p0, p1, p2, p3 = padded[k], padded[k + 1], padded[k + 2], padded[k + 3]
        out.append(0.5 * (2 * p1 + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f
                          + (-p0 + 3 * p1 - 3 * p2 + p3) * f * f * f))
    return np.array(out)


def box(half, bevel):
    """A rounded box centred on the origin."""
    w, h, d = half
    outline = rounded_rect(w, h, bevel)
    v, f, _ = pillow(outline, 2 * d, min(bevel, d * 0.9))
    return v, f


# ---- outlines ----------------------------------------------------------------------------------------------------


def rounded_rect(w, h, r, steps=4):
    pts = []
    for cx, cy, start in ((w - r, -h + r, -90), (w - r, h - r, 0), (-w + r, h - r, 90), (-w + r, -h + r, 180)):
        for i in range(steps + 1):
            a = math.radians(start + 90 * i / steps)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def star(outer, inner, points=5, samples=6, roundness=0.35):
    """A soft star: the tips rounded off."""
    pts = []
    total = points * samples * 2
    for i in range(total):
        a = math.pi / 2 + 2 * math.pi * i / total
        phase = (i % (2 * samples)) / (2 * samples)
        k = abs(math.cos(math.pi * phase))
        k = k ** (1 + roundness)
        r = inner + (outer - inner) * k
        pts.append((r * math.cos(a), r * math.sin(a)))
    return pts


def flower(radius, petals=5, depth=0.25, samples=72):
    pts = []
    for i in range(samples):
        a = math.pi / 2 + 2 * math.pi * i / samples
        r = radius * (1 - depth + depth * abs(math.cos(petals * a / 2)) ** 0.6)
        pts.append((r * math.cos(a), r * math.sin(a)))
    return pts


def circle(radius, samples=40, squash=1.0):
    return [(radius * math.cos(2 * math.pi * i / samples), radius * squash * math.sin(2 * math.pi * i / samples))
            for i in range(samples)]


def smooth_outline(points, samples):
    """A closed smooth outline through control points."""
    pts = [np.asarray(p, dtype=np.float64) for p in points]
    n = len(pts)
    out = []
    for index in range(samples):
        u = index / samples * n
        k = int(u)
        f = u - k
        p0, p1, p2, p3 = pts[(k - 1) % n], pts[k % n], pts[(k + 1) % n], pts[(k + 2) % n]
        out.append(0.5 * (2 * p1 + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f
                          + (-p0 + 3 * p1 - 3 * p2 + p3) * f * f * f))
    return [tuple(p) for p in out]


def leaf_outline(length, width, samples=48):
    """A leaf pointing up the y axis, from -length/2 to length/2."""
    pts = []
    for i in range(samples):
        t = 2 * math.pi * i / samples
        y = -math.cos(t) * length / 2
        s = math.sin(t)
        x = s * width / 2 * (1 - (y / (length / 2)) ** 2) ** 0.6 * (1 + 0.15 * (y / (length / 2)))
        pts.append((-x, y))
    return pts


# ---- building a dish ---------------------------------------------------------------------------------------------


class Dish:
    """The pieces of one dish, in two meshes: soft ("food") and shiny ("foodGloss"). Pieces are placed in the dish's
    own frame (centred on its middle) and coloured as they are added."""

    def __init__(self, name):
        self.name = name
        self.meshes = {"food": ([], [], []), "foodGloss": ([], [], [])}
        self.rng = np.random.default_rng(abs(hash(name)) % (2 ** 32))

    def add(self, piece, colour, at=(0, 0, 0), turn=None, scale=1.0, gloss=False):
        vertices, faces = piece[0], piece[1]
        v = np.asarray(vertices, dtype=np.float64) * np.asarray(scale)
        if turn is not None:
            v = v @ np.asarray(turn).T
        v = v + np.asarray(at)
        if callable(colour):
            c = colour(v, piece[2] if len(piece) > 2 else None)
        else:
            c = np.tile(lin(colour) if isinstance(colour, str) else np.asarray(colour), (len(v), 1))
        vs, fs, cs = self.meshes["foodGloss" if gloss else "food"]
        base = sum(len(x) for x in vs)
        vs.append(v)
        cs.append(np.asarray(c))
        fs.extend(tuple(i + base for i in face) for face in faces)
        return v

    def speckle(self, colour, amount):
        """A colour with a little random variation per vertex, for crumbs, grains and crusts."""
        def paint(v, _):
            base = lin(colour)
            noise = self.rng.normal(0, amount, (len(v), 1))
            return np.clip(base * (1 + noise), 0, 1)
        return paint

    def objects(self, collection, placement):
        """Blender objects for the dish's meshes, each with its paint (rgb colour, a = 1) as `obj["paint"]`.
        `placement(v)` moves the vertices from the dish's frame to rest pose model space."""
        result = {}
        for shading, (vs, fs, cs) in self.meshes.items():
            if not vs:
                continue
            v = placement(np.concatenate(vs))
            mesh = bpy.data.meshes.new(f"{self.name}.{shading}")
            mesh.from_pydata([space.point(p) for p in v], [], fs)
            # Every piece faces out (the order of the vertices is kept, so the paint still matches).
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            bm.to_mesh(mesh)
            bm.free()
            mesh.shade_smooth()
            obj = bpy.data.objects.new(mesh.name, mesh)
            collection.objects.link(obj)
            paint = np.ones((len(v), 4))
            paint[:, :3] = np.concatenate(cs)
            result[shading] = (obj, paint)
        return result


# ---- shared helpers for the dishes -------------------------------------------------------------------------------


def stack_of_pancakes(dish, count, radius, colour_side, colour_top, shape=None, y0=0.0):
    y = y0
    for i in range(count):
        r = radius * (1 - 0.03 * i)
        height = 0.034

        def paint(v, _, y=y, h=height):
            t = np.clip((v[:, 1] - y) / h, 0, 1)
            return mix(lin(colour_side), lin(colour_top), (t > 0.85) * 1.0 + (t <= 0.85) * 0.25 * t)
        dish.add(disc(r, height, bevel=0.014, shape=shape), paint, at=(0, y, 0), turn=ry(0.4 * i))
        y += height * 0.92
    return y


def berries(dish, centres, radius, colour, gloss=True):
    for c in centres:
        dish.add(ellipsoid((radius, radius * 0.92, radius), rings=8, segments=12), colour, at=c, gloss=gloss)


def strawberry(dish, at, size, turn=None):
    profile = [(0, -size)] + [(size * 0.75 * math.sin(math.pi * i / 10) * (0.55 + 0.45 * i / 10), -size + size * 1.7 * i / 10)
                              for i in range(1, 11)] + [(0, size * 0.72)]
    v, f = lathe(profile, 16)

    def paint(v_, _):
        base = np.tile(lin("#e8384a"), (len(v_), 1))
        seeds = dish.rng.random(len(v_)) < 0.12
        base[seeds] = lin("#ffe08a")
        return base
    dish.add((v, f), paint, at=at, turn=turn, gloss=True)
    top = np.asarray(at) + (np.asarray(turn) if turn is not None else np.eye(3)) @ np.array([0, size * 0.7, 0])
    for k in range(4):
        dish.add(ellipsoid((size * 0.32, size * 0.08, size * 0.14), rings=6, segments=10), "#3f9b45", at=top,
                 turn=(np.asarray(turn) if turn is not None else np.eye(3)) @ ry(k * math.pi / 2) @ rz(0.35))


def mint(dish, at, size, turn=None):
    v, f, rim = pillow(leaf_outline(size, size * 0.55), size * 0.06, size * 0.025)
    t = np.asarray(turn) if turn is not None else np.eye(3)
    dish.add((v, f), "#47a84b", at=at, turn=t @ rx(-1.2))
    dish.add((v * 0.85, f), "#5fc35f", at=np.asarray(at) + t @ np.array([size * 0.25, size * 0.1, 0.02]), turn=t @ rx(-1.0) @ rz(0.8))


def herb_flecks(dish, centre, radius, count, colour="#3d8f3a", size=0.012, y=0.0):
    for _ in range(count):
        a = dish.rng.random() * 2 * math.pi
        r = radius * math.sqrt(dish.rng.random())
        dish.add(ellipsoid((size, size * 0.4, size * 0.7), rings=4, segments=6), colour,
                 at=(centre[0] + r * math.cos(a), y, centre[2] + r * math.sin(a)), turn=ry(dish.rng.random() * 3))


def cubes(dish, centre, radius, count, colours, size=0.035, y=0.0):
    for i in range(count):
        a = dish.rng.random() * 2 * math.pi
        r = radius * math.sqrt(dish.rng.random())
        s = size * (0.8 + 0.4 * dish.rng.random())
        dish.add(box((s, s * 0.85, s), s * 0.35), colours[i % len(colours)],
                 at=(centre[0] + r * math.cos(a), y + s * 0.3, centre[2] + r * math.sin(a)),
                 turn=ry(dish.rng.random() * 3) @ rx(dish.rng.random() - 0.5))


def surface(dish, radius, y, colour, shape=None, bumps=0.0):
    """The top of a soup, stew or porridge: a soft dome filling a bowl at height y."""
    profile = [(0, y + 0.012 + bumps)] + [(radius * i / 6, y + 0.012 * (1 - (i / 6) ** 2) + bumps * (1 - (i / 6) ** 2))
                                          for i in range(1, 7)] + [(radius, y - 0.03)]
    return dish.add(lathe(profile, 36, shape), colour)


def swirl(dish, radius, y, colour, turns=1.6, thickness=0.012):
    pts = [(radius * t * math.cos(turns * 2 * math.pi * t), y + 0.004, radius * t * math.sin(turns * 2 * math.pi * t))
           for t in np.linspace(0.05, 1, 30)]
    dish.add(tube(pts, lambda t: thickness * (0.5 + 0.5 * math.sin(math.pi * t)) + 0.003, sides=6), colour)


def noodles(dish, radius, y, colour, count=14, thickness=0.014, height=0.05):
    for k in range(count):
        a0 = dish.rng.random() * 2 * math.pi
        pts = []
        for t in np.linspace(0, 1, 9):
            a = a0 + t * (2.5 + dish.rng.random())
            r = radius * (0.25 + 0.7 * abs(math.sin(t * 3 + k)))
            pts.append((r * math.cos(a), y + height * math.sin(math.pi * t) * dish.rng.random(), r * math.sin(a)))
        dish.add(tube(pts, thickness, sides=6, samples=24), colour)


def rice(dish, centre, radii, colour="#f6f1e4", y=0.0):
    def paint(v, _):
        base = np.tile(lin(colour), (len(v), 1))
        grains = dish.rng.random(len(v))
        base *= (0.88 + 0.12 * grains)[:, None]
        return base
    dish.add(ellipsoid(radii, rings=10, segments=24, shape=lambda th: 1 + 0.04 * math.sin(7 * th)), paint,
             at=(centre[0], y, centre[2]))


# ---- dishes by outfit: cups, bowls and plates --------------------------------------------------------------------


CREAM = "#fbf3e3"
GOLD = "#e6b44c"
MULBERRY = "#8e2c4e"
GLASS = "#cfdcff"
GLASS_RIM = "#b3c4ff"
LAVENDER = "#9a8cf0"
CHECK = "#7a6cf0"
WOOD = "#b87a46"
WOOD_DARK = "#8c5630"
LEAF = "#7fb35a"
LEAF_DARK = "#5b8f3c"


def bowl(dish, radius, height, inside, outside, rim, rim_at=0.93, shape=None, foot=True, gloss=True):
    """A round bowl from y = -height/2 to +height/2; its inside and outside colours, and a band at the rim."""
    h0, h1 = -height / 2, height / 2
    wall = 0.016
    profile = []
    if foot:
        profile += [(0, h0), (radius * 0.45, h0), (radius * 0.5, h0 + 0.012), (radius * 0.55, h0 + 0.02)]
    else:
        profile += [(0, h0), (radius * 0.5, h0)]
    for i in range(1, 9):
        t = i / 8
        profile.append((radius * (0.55 + 0.45 * math.sin(t * math.pi / 2)), h0 + 0.02 + (height - 0.02) * (1 - math.cos(t * math.pi / 2)) ** 0.9))
    profile += [(radius + 0.004, h1 + 0.006), (radius - wall, h1)]
    for i in range(7, 0, -1):
        t = i / 8
        profile.append(((radius - wall) * (0.5 + 0.5 * math.sin(t * math.pi / 2)), h0 + 0.03 + (height - 0.04) * (1 - math.cos(t * math.pi / 2))))
    profile.append((0, h0 + 0.03))
    v, f = lathe(profile, 40, shape)
    colours = np.tile(lin(outside), (len(v), 1))
    colours[v[:, 1] > h1 - (1 - rim_at) * height * 3] = lin(rim)
    # The inside: anything nearer the axis than the outer wall at its height.
    wall_profile = profile[: len(profile) - 9]
    r = np.hypot(v[:, 0], v[:, 2])
    outer = np.interp(v[:, 1], [p[1] for p in wall_profile], [p[0] for p in wall_profile])
    if shape is not None:
        outer = outer * np.array([shape(t) for t in np.arctan2(v[:, 2], v[:, 0])])
    colours[(r < outer - wall * 0.5) & (v[:, 1] > h0 + 0.025)] = lin(inside)
    dish.add((v, f), lambda _v, _r: colours, gloss=gloss)


def plate(dish, radius, colour, rim, shape=None, gloss=True, y=0.0):
    profile = [(0, y - 0.012), (radius * 0.6, y - 0.012), (radius * 0.66, y - 0.006), (radius * 0.9, y + 0.006),
               (radius, y + 0.02), (radius * 0.98, y + 0.026), (radius * 0.9, y + 0.016), (radius * 0.66, y + 0.004),
               (0, y + 0.004)]

    def paint(v, _):
        r = np.hypot(v[:, 0], v[:, 2])
        return mix(lin(colour), lin(rim), (r > radius * 0.9) * 1.0)
    dish.add(lathe(profile, 40, shape), paint, gloss=gloss)


def cup(dish, radius, height, body, inside, rim, handle_side=-1, band=None):
    """A cup with a handle on `handle_side` (-1: the character's right), from y = -height/2 to +height/2."""
    h0, h1 = -height / 2, height / 2
    profile = [(0, h0), (radius * 0.7, h0), (radius * 0.78, h0 + 0.012)]
    for i in range(1, 7):
        t = i / 6
        profile.append((radius * (0.8 + 0.2 * math.sin(t * math.pi / 2)), h0 + 0.012 + (height - 0.012) * t))
    profile += [(radius + 0.004, h1 + 0.004), (radius - 0.014, h1), (radius - 0.016, h0 + 0.04), (0, h0 + 0.04)]
    v, f = lathe(profile, 36)
    r = np.hypot(v[:, 0], v[:, 2])
    colours = np.tile(lin(body), (len(v), 1))
    colours[v[:, 1] > h1 - 0.012] = lin(rim)
    if band:
        colours[(v[:, 1] > h0 + height * 0.15) & (v[:, 1] < h0 + height * 0.27)] = lin(band)
    colours[(r < radius - 0.012) & (v[:, 1] < h1 - 0.004)] = lin(inside)
    dish.add((v, f), lambda _v, _r: colours, gloss=True)
    pts = [(handle_side * radius * 0.95, h1 - 0.025, 0)]
    for t in np.linspace(0.2, 0.8, 4):
        a = math.pi * t
        pts.append((handle_side * (radius + 0.055 * math.sin(a) + 0.01), h1 - 0.025 - (height * 0.55) * (1 - math.cos(a)) / 2, 0))
    pts.append((handle_side * radius * 0.92, h0 + height * 0.3, 0))
    dish.add(tube(pts, 0.013, sides=8, samples=16), rim if band is None else body, gloss=True)


def bell_emblem(dish, at, size, turn=None, colour=GOLD):
    t = np.asarray(turn) if turn is not None else np.eye(3)
    profile = [(0, -size * 0.55), (size * 0.62, -size * 0.55), (size * 0.66, -size * 0.45), (size * 0.48, -size * 0.2),
               (size * 0.42, size * 0.25), (size * 0.3, size * 0.5), (0, size * 0.58)]
    v, f = lathe(profile, 16)
    v = v * np.array([1, 1, 0.35])
    dish.add((v, f), colour, at=at, turn=t, gloss=True)
    dish.add(ellipsoid((size * 0.16,) * 3, rings=6, segments=8), colour, at=np.asarray(at) + t @ np.array([0, -size * 0.6, 0.02]), gloss=True)


def check_emblem(dish, at, size, turn=None, colour=CHECK):
    t = np.asarray(turn) if turn is not None else np.eye(3)
    pts = [(-size * 0.5, 0, 0), (-size * 0.1, -size * 0.4, 0), (size * 0.6, size * 0.45, 0)]
    pts = [np.asarray(at) + t @ np.asarray(p) for p in pts]
    dish.add(tube(pts, size * 0.13, sides=6), colour)


def wood_paint(dish, base=WOOD, dark=WOOD_DARK):
    def paint(v, _):
        grain = 0.5 + 0.5 * np.sin(v[:, 1] * 160 + np.sin(np.arctan2(v[:, 2], v[:, 0]) * 3) * 2)
        return mix(lin(base), lin(dark), grain * 0.35)
    return paint


def wooden_bowl(dish, radius, height, inside="#d9a066"):
    bowl(dish, radius, height, inside, WOOD, WOOD_DARK, gloss=False)
    # A carved band of little leaves round the outside.
    for k in range(8):
        a = 2 * math.pi * k / 8 + 0.2
        if math.sin(a) < -0.3:
            continue
        p = np.array([math.cos(a) * radius * 0.93, -height * 0.05, math.sin(a) * radius * 0.93])
        lv, lf, _ = pillow(leaf_outline(0.05, 0.025), 0.006, 0.003)
        dish.add((lv, lf), WOOD_DARK, at=p, turn=ry(-a + math.pi / 2) @ rz(0.9))


def leaf_plate(dish, length, width, y=0.0):
    v, f, rim = pillow(leaf_outline(length, width, 64), 0.018, 0.008)

    def paint(v_, _):
        vein = np.exp(-(v_[:, 0] / 0.006) ** 2) + 0.6 * np.exp(-(np.abs(np.abs(v_[:, 0]) * 1.6 - (v_[:, 1] + length / 2) * 0.35 % 0.08 - 0.04) / 0.006) ** 2)
        return mix(lin(LEAF), lin("#a9d47c"), np.clip(vein, 0, 1) * 0.7)
    dish.add((v, f), paint, at=(0, y, 0), turn=rx(-math.pi / 2) @ rz(0.3))


# ---- the menus ---------------------------------------------------------------------------------------------------
# Nibbled foods face the viewer, centred on the origin; cups and bowls stand upright, centred on their middle.


def berry_pancakes(d):
    plate(d, 0.2, CREAM, GOLD)
    top = stack_of_pancakes(d, 3, 0.13, "#c9852f", "#f0c070", y0=0.005)
    d.add(box((0.032, 0.022, 0.032), 0.01), "#ffe39a", at=(0, top + 0.02, 0), turn=ry(0.5))
    d.add(lathe([(0, top + 0.004), (0.09, top + 0.002), (0.105, top - 0.01), (0.11, top - 0.04), (0.1, top - 0.042)], 28,
                shape=lambda th: 1 + 0.18 * math.sin(5 * th) ** 2), "#b8641c", gloss=True)
    berries(d, [(0.15, 0.03, 0.06), (0.13, 0.03, 0.11), (0.165, 0.03, -0.01)], 0.022, "#3c3f9e")
    strawberry(d, (0.12, 0.05, -0.11), 0.035, turn=rz(1.2))


def sunny_toast(d):
    outline = smooth_outline([(-0.15, -0.15), (0.15, -0.15), (0.155, 0.06), (0.11, 0.15), (0.0, 0.17), (-0.11, 0.15), (-0.155, 0.06)], 60)
    v, f, rim = pillow(outline, 0.06, 0.02)

    def paint(v_, rim_):
        crust = np.clip(1 - np.abs(rim_ - 0.5) * 2, 0, 1)
        face = mix(lin("#f2c879"), lin("#c77a2c"), np.clip(crust * 2.2, 0, 1))
        return face
    d.add((v, f, rim), paint)
    white = smooth_outline([(-0.1, -0.08), (0.02, -0.11), (0.11, -0.05), (0.12, 0.05), (0.03, 0.11), (-0.09, 0.08), (-0.12, -0.01)], 48)
    wv, wf, _ = pillow(white, 0.022, 0.01)
    d.add((wv, wf), "#fffaf0", at=(0, 0.0, 0.035), gloss=True)
    d.add(ellipsoid((0.048, 0.048, 0.03), rings=8, segments=16), "#ffb21a", at=(0.005, 0.005, 0.05), gloss=True)
    mint(d, (0.09, 0.08, 0.05), 0.05)


def yogurt_cup(d):
    # A footed glass coupe.
    profile = [(0, -0.14), (0.08, -0.14), (0.085, -0.125), (0.03, -0.11), (0.022, -0.06), (0.06, -0.04), (0.15, 0.0),
               (0.165, 0.07), (0.168, 0.09), (0.152, 0.09), (0.14, 0.02), (0.06, -0.02), (0, -0.02)]
    v, f = lathe(profile, 36)
    d.add((v, f), lambda v_, _: mix(lin("#fff8ef"), lin(GOLD), (v_[:, 1] > 0.082) * 1.0), gloss=True)
    surface(d, 0.15, 0.07, "#fffaf4", bumps=0.01)
    for k in range(5):
        a = k * 1.3
        d.add(ellipsoid((0.016, 0.012, 0.016), rings=5, segments=8), d.speckle("#d39a45", 0.15),
              at=(0.06 * math.cos(a), 0.088, 0.06 * math.sin(a)))
    strawberry(d, (0.0, 0.12, -0.02), 0.04, turn=rz(0.3))
    berries(d, [(-0.07, 0.095, 0.04), (0.07, 0.093, 0.05), (0.03, 0.095, 0.09)], 0.02, "#3c3f9e")
    mint(d, (0.06, 0.12, -0.04), 0.05)
    # The berry layer showing through the glass.
    d.add(lathe([(0, 0.0), (0.15, 0.005), (0.158, 0.03), (0, 0.03)], 36), "#c43a5c", gloss=True)


def mini_bento(d):
    square = lambda th: 1 / max(abs(math.cos(th)), abs(math.sin(th))) ** 0.85 * 0.78
    bowl(d, 0.2, 0.11, "#5e1a35", MULBERRY, MULBERRY, shape=square, foot=False)
    rice(d, (-0.07, 0, -0.01), (0.07, 0.06, 0.06), y=0.045)
    d.add(box((0.045, 0.03, 0.005), 0.004), "#1f2b20", at=(-0.07, 0.04, 0.058))
    for k, (x, z) in enumerate([(0.08, -0.05), (0.06, 0.0), (0.1, 0.0)]):
        d.add(ellipsoid((0.03, 0.026, 0.03), rings=7, segments=12, shape=lambda th: 1 + 0.12 * math.sin(6 * th)),
              "#3f8f3a", at=(x, 0.06, z))
    roll = lathe([(0, -0.02), (0.035, -0.02), (0.035, 0.02), (0, 0.02)], 24)
    d.add(roll, lambda v_, _: mix(lin("#ffd34d"), lin("#f6a92a"), (np.sin(np.hypot(v_[:, 0], v_[:, 2]) * 140) > 0.4) * 1.0),
          at=(0.06, 0.05, 0.07), turn=rx(math.pi / 2))
    d.add(ellipsoid((0.028, 0.026, 0.028), rings=8, segments=12), "#e53b2c", at=(0.11, 0.055, 0.075), gloss=True)
    bell_emblem(d, (0, -0.005, 0.165), 0.035)


def bell_tomato_soup(d):
    cup(d, 0.13, 0.16, CREAM, CREAM, GOLD)
    surface(d, 0.115, 0.045, "#e0502b")
    swirl(d, 0.07, 0.06, "#fff4e0")
    mint(d, (0.02, 0.07, 0.0), 0.05)
    bell_emblem(d, (0, -0.01, 0.13), 0.03)


def veggie_wrap(d):
    # A rolled tortilla seen end-on, its colourful filling showing.
    profile = [(0, -0.13), (0.07, -0.13), (0.09, -0.11), (0.095, 0.0), (0.09, 0.11), (0.07, 0.125), (0, 0.125)]
    v, f = lathe(profile, 32)
    d.add((v, f), d.speckle("#f2dcb0", 0.06), turn=rx(math.pi / 2 - 0.2) @ rz(0.25))
    centre = rx(math.pi / 2 - 0.2) @ rz(0.25) @ np.array([0, 0.126, 0])
    face = lathe([(0, 0), (0.08, 0), (0.08, 0.004), (0, 0.006)], 32)

    def paint(v_, _):
        rel = v_ - centre
        a = np.arctan2(rel[:, 1], rel[:, 0])
        palette = np.array([lin(c) for c in ("#5aa83c", "#e9433b", "#8a3b9c", "#f39a2b", "#5aa83c", "#f5d24a")])
        return palette[((a + math.pi) / (2 * math.pi) * 6).astype(int) % 6]
    d.add(face, paint, at=centre, turn=rx(math.pi / 2 - 0.2) @ rz(0.25))


def apple_bunnies(d):
    # An apple wedge with its skin cut into bunny ears.
    outline = smooth_outline([(-0.15, -0.05), (0.15, -0.05), (0.13, 0.04), (0.06, 0.09), (-0.06, 0.09), (-0.13, 0.04)], 48)
    v, f, rim = pillow(outline, 0.09, 0.025)

    def paint(v_, rim_):
        skin = v_[:, 1] > 0.03
        out = np.tile(lin("#fff1d6"), (len(v_), 1))
        out[skin] = lin("#e2333a")
        ears = (v_[:, 1] > 0.0) & (np.abs(np.abs(v_[:, 0]) - 0.045) < 0.025) & (v_[:, 1] < 0.06)
        out[ears] = lin("#fff1d6")
        return out
    d.add((v, f, rim), paint)
    mint(d, (0.11, 0.07, 0.04), 0.04)


def star_crackers(d):
    v, f, rim = pillow(star(0.16, 0.085), 0.045, 0.016)

    def paint(v_, rim_):
        dots = (np.sin(v_[:, 0] * 90) * np.sin(v_[:, 1] * 90) > 0.93) & (v_[:, 2] > 0.015)
        out = mix(lin("#f0c46a"), lin("#c98a33"), np.clip(1 - np.abs(rim_ - 0.5) * 2.5, 0, 1))
        out[dots] = lin("#b8762a")
        return out
    d.add((v, f, rim), paint)


def bell_cookie(d):
    outline = smooth_outline([(-0.15, -0.12), (0.15, -0.12), (0.12, -0.06), (0.09, 0.08), (0.04, 0.14), (-0.04, 0.14),
                              (-0.09, 0.08), (-0.12, -0.06)], 64)
    v, f, rim = pillow(outline, 0.05, 0.018)
    d.add((v, f, rim), lambda v_, r: mix(lin("#e8b062"), lin("#c27f34"), np.clip(1 - np.abs(r - 0.5) * 2.4, 0, 1)))
    icing = offset_outline(outline, 0.022)
    iv, i_f, _ = pillow([tuple(p) for p in icing], 0.014, 0.006)

    def scallop(v_, _):
        out = np.tile(lin("#fff6e8"), (len(v_), 1))
        out[(v_[:, 1] < -0.06) & (np.sin(v_[:, 0] * 80) > 0.2)] = lin("#ffd9a8")
        return out
    d.add((iv, i_f), scallop, at=(0, 0, 0.028), gloss=True)
    d.add(ellipsoid((0.025,) * 3, rings=8, segments=12), GOLD, at=(0, -0.13, 0.02), gloss=True)
    for side in (1, -1):
        d.add(ellipsoid((0.045, 0.025, 0.015), rings=6, segments=12), MULBERRY, at=(side * 0.04, 0.15, 0.02), turn=rz(side * 0.4))
    d.add(ellipsoid((0.018,) * 3, rings=6, segments=10), MULBERRY, at=(0, 0.15, 0.03))


def mushroom_pasta(d):
    bowl(d, 0.19, 0.14, CREAM, CREAM, GOLD)
    surface(d, 0.165, 0.035, "#f3e3b5", bumps=0.02)
    noodles(d, 0.15, 0.06, "#f6dc8f", count=16)
    for k in range(4):
        a = k * 1.6 + 0.3
        cap = lathe([(0, -0.008), (0.03, -0.008), (0.032, 0.0), (0.02, 0.014), (0, 0.016)], 14)
        d.add(cap, "#a0683c", at=(0.08 * math.cos(a), 0.09, 0.08 * math.sin(a)), turn=rz(0.5) @ ry(a))
    herb_flecks(d, (0, 0, 0), 0.13, 10, y=0.1)
    bell_emblem(d, (0, -0.02, 0.183), 0.03)


def salmon_rice(d):
    bowl(d, 0.19, 0.14, CREAM, CREAM, GOLD)
    rice(d, (0, 0, 0), (0.16, 0.06, 0.16), y=0.035)
    fillet = box((0.07, 0.022, 0.04), 0.018)
    d.add(fillet, lambda v_, _: mix(lin("#f7864a"), lin("#ffe3cc"), (np.sin(v_[:, 0] * 120 + v_[:, 2] * 40) > 0.75) * 1.0),
          at=(0.01, 0.105, 0.0), turn=ry(0.3))
    for k in range(4):
        d.add(box((0.004, 0.003, 0.035), 0.002), "#1c2a20", at=(-0.02 + 0.015 * k, 0.13, 0.0), turn=ry(0.6 + 0.2 * k) @ rx(0.4))
    herb_flecks(d, (0, 0, 0), 0.12, 12, colour="#5fb548", y=0.095)
    bell_emblem(d, (0, -0.02, 0.183), 0.03)


def pumpkin_stew(d):
    bowl(d, 0.19, 0.15, "#5e1a35", MULBERRY, GOLD, foot=False)
    for side in (1, -1):
        d.add(torus(0.03, 0.01, 16, 8), MULBERRY, at=(side * 0.2, 0.03, 0), turn=rz(math.pi / 2), gloss=True)
    surface(d, 0.17, 0.045, "#f08a24")
    cubes(d, (0, 0, 0), 0.12, 6, ["#f7a23a", "#ffc75a"], size=0.03, y=0.055)
    swirl(d, 0.08, 0.065, "#fff1dc", turns=1.0)
    herb_flecks(d, (0, 0, 0), 0.1, 6, y=0.075)
    bell_emblem(d, (0, -0.01, 0.19), 0.032)


def checkmark_waffle(d):
    plate(d, 0.2, GLASS, GLASS_RIM)
    v, f, rim = pillow(rounded_rect(0.12, 0.12, 0.025), 0.04, 0.012)

    def paint(v_, rim_):
        grid = (np.abs(np.sin(v_[:, 0] * 60)) < 0.35) | (np.abs(np.sin(v_[:, 1] * 60)) < 0.35)
        return mix(lin("#e3a23f"), lin("#b8742a"), (~grid) * (rim_ > 0.8) * 0.6)
    d.add((v, f, rim), paint, at=(0, 0.03, 0), turn=rx(-math.pi / 2) @ rz(0.2))
    check_emblem(d, (0, 0.058, 0.0), 0.11, turn=rx(-math.pi / 2), colour="#f6a7c8")
    berries(d, [(0.14, 0.025, 0.07), (0.12, 0.025, 0.12), (0.16, 0.025, 0.0)], 0.022, "#3b46a8")
    check_emblem(d, (0, -0.0, 0.2), 0.04, turn=rx(-0.6))


def egg_muffin(d):
    d.add(ellipsoid((0.13, 0.045, 0.13), rings=10, segments=24), d.speckle("#d89a4c", 0.05), at=(0, 0.06, 0))
    d.add(disc(0.135, 0.03, segments=24), d.speckle("#e8b672", 0.05), at=(0, -0.11, 0))
    d.add(disc(0.12, 0.02, segments=24, shape=lambda th: 1 + 0.05 * math.sin(5 * th)), "#f2a6a0", at=(0, -0.075, 0))
    d.add(lathe([(0, 0), (0.15, -0.004), (0.15, -0.012), (0, -0.008)], 4, shape=lambda th: 1.0), "#ffc23d", at=(0, -0.045, 0), turn=ry(0.78), gloss=True)
    d.add(disc(0.135, 0.022, segments=24, shape=lambda th: 1 + 0.06 * math.sin(4 * th)), "#fffaf0", at=(0, -0.035, 0))
    d.add(ellipsoid((0.05, 0.016, 0.05), rings=6, segments=14), "#ffb21a", at=(0, -0.012, 0.04), gloss=True)
    for k in range(10):
        a, r = k * 2.4, 0.04 + 0.06 * (k % 3) / 2
        d.add(ellipsoid((0.006, 0.003, 0.006), rings=3, segments=5), "#fff4e6", at=(r * math.cos(a), 0.103, r * math.sin(a)))


def blueberry_oats(d):
    profile = [(0, -0.12), (0.07, -0.12), (0.075, -0.105), (0.025, -0.09), (0.02, -0.05), (0.06, -0.035), (0.14, 0.0),
               (0.16, 0.07), (0.163, 0.09), (0.148, 0.09), (0.135, 0.02), (0.06, -0.02), (0, -0.02)]
    d.add(lathe(profile, 36), GLASS, gloss=True)
    d.add(lathe([(0, -0.015), (0.13, 0.0), (0.145, 0.03), (0, 0.03)], 36), "#a77fd8", gloss=True)
    surface(d, 0.145, 0.065, d.speckle("#e8d3a8", 0.12), bumps=0.012)
    berries(d, [(0.0, 0.095, 0.0), (-0.06, 0.088, 0.04), (0.06, 0.088, 0.05), (0.03, 0.09, -0.06), (-0.04, 0.09, -0.05)], 0.022, "#3b46a8")
    mint(d, (0.05, 0.11, -0.02), 0.05)


def keyboard_sandwich(d):
    d.add(box((0.12, 0.03, 0.12), 0.02), d.speckle("#f6ead2", 0.04), at=(0, 0.05, 0))
    d.add(box((0.125, 0.012, 0.125), 0.008), "#7cc35a", at=(0, 0.01, 0))
    d.add(box((0.122, 0.01, 0.122), 0.006), "#ffcb4a", at=(0, -0.008, 0), turn=ry(0.1))
    d.add(box((0.12, 0.03, 0.12), 0.02), d.speckle("#f6ead2", 0.04), at=(0, -0.045, 0))
    check_emblem(d, (0, 0.082, 0.0), 0.1, turn=rx(-math.pi / 2), colour=LAVENDER)


def classic_tomato_soup(d):
    cup(d, 0.13, 0.15, GLASS, GLASS, GLASS_RIM)
    surface(d, 0.115, 0.04, "#e0502b")
    swirl(d, 0.07, 0.055, "#fff4e0")
    mint(d, (0.02, 0.065, 0.0), 0.05)
    check_emblem(d, (0, -0.02, 0.13), 0.04, turn=rx(-0.2))


def rainbow_salad(d):
    bowl(d, 0.19, 0.14, GLASS, GLASS, GLASS_RIM)
    surface(d, 0.17, 0.035, "#6cbf4a", bumps=0.03)
    for k in range(9):
        a = k * 0.7
        lv, lf, _ = pillow(leaf_outline(0.12, 0.08), 0.01, 0.004)
        d.add((lv, lf), "#8fd05c" if k % 2 else "#5fae3f", at=(0.12 * math.cos(a), 0.07, 0.12 * math.sin(a)), turn=ry(-a) @ rx(-1.0 - 0.3 * (k % 3)))
    for k in range(5):
        a = k * 1.25 + 0.4
        d.add(box((0.006, 0.006, 0.04), 0.004), "#f39a2b", at=(0.07 * math.cos(a), 0.09, 0.07 * math.sin(a)), turn=ry(a) @ rx(0.3))
    for (x, z) in [(-0.06, 0.06), (0.07, -0.02)]:
        d.add(ellipsoid((0.028,) * 3, rings=8, segments=12), "#e53b2c", at=(x, 0.085, z), gloss=True)
    for k in range(6):
        d.add(ellipsoid((0.01, 0.01, 0.01), rings=4, segments=6), "#ffd23d", at=(0.02 + 0.012 * k, 0.09, 0.05))
    for k in range(4):
        d.add(ellipsoid((0.03, 0.04, 0.008), rings=6, segments=12), "#8a3b9c", at=(-0.09 + 0.02 * k, 0.085, -0.03), turn=rx(-1.2))
    d.add(disc(0.03, 0.01), "#b8e08a", at=(0.02, 0.09, 0.09), turn=rx(-1.0))


def cursor_cookie(d):
    # A mouse pointer: the tip at the top left, the tail down to the right.
    outline = [(-0.08, 0.16), (-0.085, -0.07), (-0.035, -0.025), (0.015, -0.15), (0.065, -0.125), (0.02, -0.005), (0.095, -0.005)]
    outline = smooth_outline(outline, 70)
    v, f, rim = pillow(outline, 0.045, 0.016, centre=(-0.03, 0.03))
    d.add((v, f, rim), lambda v_, r: mix(lin("#e5a95c"), lin("#bf7a31"), np.clip(1 - np.abs(r - 0.5) * 2.3, 0, 1)), turn=rz(0.35))
    icing = offset_outline(outline, 0.024)
    iv, i_f, _ = pillow([tuple(p) for p in icing], 0.012, 0.005, centre=(-0.03, 0.03))
    d.add((iv, i_f), "#f8f2ff", at=(0, 0, 0.026), turn=rz(0.35), gloss=True)


def apple_chips(d):
    v, f, rim = pillow(circle(0.115, 48, 0.95), 0.022, 0.009)

    def paint(v_, r):
        rr = np.hypot(v_[:, 0], v_[:, 1])
        out = mix(lin("#fff0cf"), lin("#f3d48f"), np.clip(rr / 0.115, 0, 1) ** 2)
        out[((r > 0.2) & (r < 0.8)) | (rr > 0.108)] = lin("#d8343b")
        a = np.arctan2(v_[:, 1], v_[:, 0])
        seeds = (rr < 0.05) & (rr > 0.02) & (np.cos(5 * a) > 0.8)
        out[seeds] = lin("#6b3a1e")
        return out
    d.add((v, f, rim), paint)


def yogurt_bites(d):
    profile = [(0, -0.12), (0.07, -0.12), (0.075, -0.105), (0.025, -0.09), (0.02, -0.05), (0.06, -0.035), (0.14, 0.0),
               (0.16, 0.07), (0.163, 0.09), (0.148, 0.09), (0.135, 0.02), (0.06, -0.02), (0, -0.02)]
    d.add(lathe(profile, 36), GLASS, gloss=True)

    def speck(v, _):
        out = np.tile(lin("#fbf8ff"), (len(v), 1))
        out[d.rng.random(len(v)) < 0.18] = lin("#9b6ad6")
        return out
    for (x, y, z) in [(0, 0.07, 0), (-0.07, 0.05, 0.03), (0.07, 0.05, 0.03), (0.0, 0.05, -0.07), (0.03, 0.11, 0.04), (-0.04, 0.1, -0.02)]:
        d.add(ellipsoid((0.045,) * 3, rings=10, segments=16), speck, at=(x, y, z))
    berries(d, [(0.08, 0.1, -0.03), (-0.08, 0.1, 0.06)], 0.022, "#3b46a8")
    mint(d, (0.0, 0.15, -0.02), 0.05)


def bowtie_pasta(d):
    bowl(d, 0.19, 0.14, GLASS, GLASS, GLASS_RIM)
    surface(d, 0.165, 0.035, "#f2c95a", bumps=0.02)
    bow = [(-0.04, -0.025), (0.0, -0.008), (0.04, -0.025), (0.045, 0.025), (0.0, 0.008), (-0.045, 0.025)]
    for k in range(12):
        a = d.rng.random() * 6.28
        r = 0.13 * math.sqrt(d.rng.random())
        v, f, _ = pillow(smooth_outline(bow, 30), 0.012, 0.005)
        d.add((v, f), lambda v_, _r: mix(lin("#f6cf60"), lin("#e8a83a"), (np.sin(v_[:, 0] * 160) > 0.5) * 0.5),
              at=(r * math.cos(a), 0.075 + 0.02 * d.rng.random(), r * math.sin(a)), turn=ry(a * 2) @ rx(-1.2 + d.rng.random()))
    for (x, z) in [(-0.05, 0.08), (0.08, 0.03), (0.0, -0.08)]:
        d.add(ellipsoid((0.025,) * 3, rings=8, segments=12), "#e53b2c", at=(x, 0.095, z), gloss=True)
    herb_flecks(d, (0, 0, 0), 0.12, 8, colour="#fffbe8", size=0.01, y=0.1)


def veggie_rice_bowl(d):
    bowl(d, 0.19, 0.14, "#f7f5ff", "#f7f5ff", LAVENDER)
    rice(d, (0, 0, 0), (0.16, 0.055, 0.16), y=0.035)
    for k, (x, z) in enumerate([(-0.07, -0.04), (-0.04, -0.08), (-0.09, 0.0)]):
        d.add(ellipsoid((0.032, 0.03, 0.032), rings=7, segments=12, shape=lambda th: 1 + 0.12 * math.sin(6 * th)), "#3f8f3a", at=(x, 0.09, z))
    cubes(d, (0.07, 0, -0.03), 0.04, 4, ["#f0962b", "#e0801f"], size=0.028, y=0.085)
    for k in range(5):
        d.add(box((0.03, 0.004, 0.008), 0.003), "#8a3b9c", at=(0.02 + 0.01 * k, 0.095, 0.07), turn=ry(0.4 * k))
    check_emblem(d, (0, -0.02, 0.18), 0.045, turn=rx(-0.3))


def potato_gratin(d):
    ridges = lambda th: 1 + 0.03 * math.cos(18 * th)
    bowl(d, 0.18, 0.12, "#f0ebff", LAVENDER, LAVENDER, shape=ridges, foot=False)

    def bubbly(v, _):
        spots = np.sin(v[:, 0] * 70) * np.sin(v[:, 2] * 70)
        return mix(lin("#f7c95a"), lin("#c9772a"), np.clip(spots * 1.5, 0, 1))
    surface(d, 0.165, 0.045, bubbly, bumps=0.02)
    check_emblem(d, (0, -0.0, 0.18), 0.045, turn=rx(-0.2), colour="#ffffff")


def daisy_pancakes(d):
    leaf_plate(d, 0.42, 0.3, y=-0.005)
    shape = lambda th: 1 + 0.1 * math.cos(5 * th)
    top = stack_of_pancakes(d, 3, 0.12, "#c9852f", "#f0c070", shape=shape, y0=0.005)
    d.add(lathe([(0, top + 0.004), (0.08, top + 0.002), (0.095, top - 0.01), (0.1, top - 0.035), (0.09, top - 0.037)], 28,
                shape=lambda th: 1 + 0.2 * math.sin(4 * th) ** 2), "#e3a13a", gloss=True)
    daisy(d, (0, top + 0.012, 0), 0.05)
    berries(d, [(0.13, 0.02, 0.05)], 0.02, "#3b46a8")


def daisy(d, at, size, turn=None):
    t = np.asarray(turn) if turn is not None else np.eye(3)
    for k in range(8):
        a = 2 * math.pi * k / 8
        d.add(ellipsoid((size * 0.42, size * 0.06, size * 0.15), rings=5, segments=8), "#ffffff",
              at=np.asarray(at) + t @ np.array([math.cos(a) * size * 0.45, 0, math.sin(a) * size * 0.45]), turn=t @ ry(-a))
    d.add(ellipsoid((size * 0.22, size * 0.12, size * 0.22), rings=6, segments=10), "#ffc531", at=np.asarray(at) + t @ np.array([0, size * 0.05, 0]))


def bramble_porridge(d):
    wooden_bowl(d, 0.19, 0.14)
    surface(d, 0.165, 0.04, d.speckle("#efdcb5", 0.1), bumps=0.015)
    for (x, z) in [(-0.04, 0.02), (0.0, 0.06)]:
        for k in range(9):
            a, h = k * 2.1, (k % 3) * 0.012
            d.add(ellipsoid((0.012,) * 3, rings=5, segments=8), "#2b1838", at=(x + 0.012 * math.cos(a), 0.085 + h, z + 0.012 * math.sin(a)), gloss=True)
    for k in range(9):
        a = k * 2.1
        d.add(ellipsoid((0.012,) * 3, rings=5, segments=8), "#e0405e", at=(0.06 + 0.012 * math.cos(a), 0.085 + (k % 3) * 0.012, -0.02 + 0.012 * math.sin(a)), gloss=True)
    mint(d, (0.02, 0.1, -0.05), 0.05)
    herb_flecks(d, (0, 0, 0), 0.13, 10, colour="#d6b27a", size=0.01, y=0.08)


def honey_toast(d):
    v, f, rim = pillow(rounded_rect(0.13, 0.15, 0.04), 0.09, 0.025)
    d.add((v, f, rim), lambda v_, r: mix(lin("#f4cf86"), lin("#c77a2c"), np.clip((1 - np.abs(r - 0.5) * 2) * 2.2, 0, 1)))
    d.add(box((0.04, 0.035, 0.012), 0.008), "#ffe9a3", at=(0, 0.06, 0.05), turn=rz(0.2))
    pts = [(-0.08, 0.1, 0.048), (0.0, 0.04, 0.05), (0.06, -0.02, 0.05), (0.1, -0.12, 0.05), (0.11, -0.17, 0.045)]
    d.add(tube(pts, lambda t: 0.012 + 0.008 * math.sin(math.pi * t), sides=8, samples=20), "#f2a91c", gloss=True)


def garden_pea_soup(d):
    cup(d, 0.13, 0.15, "#fbf4e6", "#fbf4e6", "#9cc96c", band="#7fb35a")
    surface(d, 0.115, 0.04, "#8cc152")
    berries(d, [(0.03, 0.055, 0.02), (-0.02, 0.055, 0.04), (0.0, 0.055, -0.03)], 0.014, "#5aa83c", gloss=False)
    daisy(d, (0.04, 0.06, -0.01), 0.04)


def leaf_ravioli(d):
    leaf_plate(d, 0.42, 0.3, y=-0.005)
    for (x, z, a) in [(-0.05, 0.03, 0.2), (0.06, 0.04, -0.3), (0.0, -0.06, 0.8)]:
        v, f, rim = pillow(rounded_rect(0.05, 0.05, 0.015), 0.035, 0.014)

        def paint(v_, r):
            crimp = (np.abs(v_[:, 0]) > 0.035) | (np.abs(v_[:, 1]) > 0.035)
            return mix(lin("#f6d777"), lin("#e3b14a"), crimp * 0.7)
        d.add((v, f, rim), paint, at=(x, 0.03, z), turn=rx(-math.pi / 2) @ rz(a))
    for k in range(2):
        lv, lf, _ = pillow(leaf_outline(0.08, 0.035), 0.008, 0.004)
        d.add((lv, lf), "#7a9a5a", at=(0.09 - 0.17 * k, 0.05, -0.04 + 0.06 * k), turn=rx(-1.3) @ rz(0.5 + k))


def picnic_tart(d):
    v, f = lathe([(0, -0.05), (0.13, -0.05), (0.15, -0.035), (0.155, 0.01), (0.15, 0.03), (0.125, 0.03), (0.12, 0.0), (0, 0.0)], 40,
                 shape=lambda th: 1 + 0.04 * math.cos(16 * th))
    d.add((v, f), d.speckle("#e2a85a", 0.05), turn=rx(1.0))
    tilt = rx(1.0)
    d.add(lathe([(0, 0), (0.12, 0), (0.12, 0.012), (0, 0.02)], 32), "#fff6e2", turn=tilt)
    strawberry(d, tilt @ np.array([-0.03, 0.035, 0.02]), 0.035, turn=tilt @ rz(0.4))
    strawberry(d, tilt @ np.array([0.05, 0.035, -0.02]), 0.032, turn=tilt @ rz(-0.5))
    berries(d, [tilt @ np.array(p) for p in [(0.06, 0.03, 0.05), (-0.07, 0.03, -0.04), (0.0, 0.03, -0.07)]], 0.02, "#3b46a8")
    daisy(d, tilt @ np.array([-0.05, 0.03, 0.06]), 0.04, turn=tilt)


def acorn_biscuit(d):
    d.add(ellipsoid((0.11, 0.12, 0.08), rings=12, segments=20, shape=lambda th: 1.0), d.speckle("#e2ab5e", 0.05), at=(0, -0.03, 0))
    cap = lathe([(0, 0.0), (0.13, 0.0), (0.135, 0.02), (0.11, 0.06), (0.05, 0.085), (0, 0.09)], 28)

    def nuts(v, _):
        out = np.tile(lin("#6b3a1e"), (len(v), 1))
        out[d.rng.random(len(v)) < 0.25] = lin("#e8b860")
        return out
    d.add(cap, nuts, at=(0, 0.04, 0), turn=rx(0.3), scale=(1, 1, 0.7), gloss=True)
    d.add(tube([(0, 0.12, 0.0), (0.01, 0.15, 0.0), (0.03, 0.165, 0.0)], 0.012, sides=6), "#6b3a1e")


def berry_basket(d):
    def weave(v, _):
        a = np.arctan2(v[:, 2], v[:, 0])
        return mix(lin("#c98c4a"), lin("#9a6430"), ((np.sin(a * 16) > 0) ^ (np.sin(v[:, 1] * 90) > 0)) * 0.6)
    bowl(d, 0.15, 0.12, "#9a6430", "#c98c4a", "#b07840", foot=False, gloss=False)
    d.meshes["food"][2][-1] = weave(d.meshes["food"][0][-1], None)
    handle = [(0.14 * math.cos(a), 0.06 + 0.14 * math.sin(a), 0) for a in np.linspace(0, math.pi, 12)]
    d.add(tube(handle, 0.012, sides=8), "#b07840")
    strawberry(d, (-0.05, 0.08, 0.02), 0.04, turn=rz(0.5))
    strawberry(d, (0.05, 0.08, -0.02), 0.038, turn=rz(-0.3))
    for (x, z) in [(0.0, 0.06), (0.06, 0.05)]:
        for k in range(9):
            a = k * 2.1
            d.add(ellipsoid((0.012,) * 3, rings=5, segments=8), "#2b1838", at=(x + 0.012 * math.cos(a), 0.075 + (k % 3) * 0.012, z + 0.012 * math.sin(a)), gloss=True)
    berries(d, [(-0.02, 0.08, -0.06), (0.08, 0.075, 0.0), (-0.09, 0.07, -0.02)], 0.02, "#3b46a8")


def flower_crackers(d):
    v, f, rim = pillow(flower(0.15, 5, 0.3), 0.045, 0.016)

    def paint(v_, r):
        dots = (np.sin(v_[:, 0] * 80) * np.sin(v_[:, 1] * 80) > 0.93) & (v_[:, 2] > 0.015)
        out = mix(lin("#efc56a"), lin("#c98a33"), np.clip(1 - np.abs(r - 0.5) * 2.5, 0, 1))
        out[dots] = lin("#b8762a")
        out[(np.hypot(v_[:, 0], v_[:, 1]) < 0.03) & (v_[:, 2] > 0.015)] = lin("#d99a40")
        return out
    d.add((v, f, rim), paint)


def mushroom_pot_pie(d):
    bowl(d, 0.17, 0.13, "#fbf4e6", "#fbf4e6", "#9cc96c", foot=False)
    d.add(ellipsoid((0.185, 0.07, 0.185), rings=10, segments=32, shape=lambda th: 1 + 0.03 * math.sin(9 * th)),
          lambda v, _: mix(lin("#f0bd62"), lin("#c27a2c"), np.clip((v[:, 1] - 0.04) / 0.08, 0, 1) * 0.8), at=(0, 0.04, 0))
    for side in (1, -1):
        lv, lf, _ = pillow(leaf_outline(0.07, 0.035), 0.01, 0.004)
        d.add((lv, lf), "#e2a14a", at=(side * 0.03, 0.11, 0.0), turn=rx(-1.3) @ rz(side * 0.6))
    mint(d, (0.0, 0.12, -0.02), 0.04)
    d.add(lathe([(0.15, -0.0), (0.155, 0.0), (0.155, -0.04), (0.15, -0.04)], 40), "#7fb35a", at=(0, -0.0, 0))


def pumpkin_risotto(d):
    wooden_bowl(d, 0.19, 0.14)

    def grains(v, _):
        base = np.tile(lin("#f5bd52"), (len(v), 1))
        return base * (0.85 + 0.15 * d.rng.random(len(v)))[:, None]
    surface(d, 0.165, 0.04, grains, bumps=0.02)
    cubes(d, (0, 0, 0), 0.12, 6, ["#f08a24", "#ff9f3a"], size=0.026, y=0.07)
    mint(d, (0.0, 0.1, 0.0), 0.05)


def root_veg_stew(d):
    wooden_bowl(d, 0.19, 0.15, inside="#a85a2c")
    for side in (1, -1):
        d.add(torus(0.03, 0.011, 16, 8), WOOD, at=(side * 0.2, 0.03, 0), turn=rz(math.pi / 2))
    surface(d, 0.17, 0.045, "#b8461f")
    cubes(d, (0, 0, 0), 0.12, 7, ["#f28a2c", "#f3d27a", "#9b2d4a", "#e66a1c"], size=0.028, y=0.06)
    mint(d, (0.02, 0.09, -0.02), 0.05)


MENU = {
    "bellplume": [("berryPancakes", "fork", berry_pancakes), ("sunnyToast", "nibble", sunny_toast),
                  ("yogurtCup", "spoon", yogurt_cup), ("miniBento", "fork", mini_bento),
                  ("bellTomatoSoup", "sip", bell_tomato_soup), ("veggieWrap", "nibble", veggie_wrap),
                  ("appleBunnies", "nibble", apple_bunnies), ("starCrackers", "nibble", star_crackers),
                  ("bellCookie", "nibble", bell_cookie), ("mushroomPasta", "fork", mushroom_pasta),
                  ("salmonRice", "spoon", salmon_rice), ("pumpkinStew", "spoon", pumpkin_stew)],
    "classic": [("checkmarkWaffle", "fork", checkmark_waffle), ("eggMuffin", "nibble", egg_muffin),
                ("blueberryOats", "spoon", blueberry_oats), ("keyboardSandwich", "nibble", keyboard_sandwich),
                ("classicTomatoSoup", "sip", classic_tomato_soup), ("rainbowSalad", "fork", rainbow_salad),
                ("cursorCookie", "nibble", cursor_cookie), ("appleChips", "nibble", apple_chips),
                ("yogurtBites", "spoon", yogurt_bites), ("bowtiePasta", "fork", bowtie_pasta),
                ("veggieRiceBowl", "spoon", veggie_rice_bowl), ("potatoGratin", "spoon", potato_gratin)],
    "forestFairy": [("daisyPancakes", "fork", daisy_pancakes), ("bramblePorridge", "spoon", bramble_porridge),
                    ("honeyToast", "nibble", honey_toast), ("gardenPeaSoup", "sip", garden_pea_soup),
                    ("leafRavioli", "fork", leaf_ravioli), ("picnicTart", "nibble", picnic_tart),
                    ("acornBiscuit", "nibble", acorn_biscuit), ("berryBasket", "nibble", berry_basket),
                    ("flowerCrackers", "nibble", flower_crackers), ("mushroomPotPie", "spoon", mushroom_pot_pie),
                    ("pumpkinRisotto", "spoon", pumpkin_risotto), ("rootVegStew", "spoon", root_veg_stew)],
}

# What a spoonful or forkful of each looks like.
BITES = {
    "berryPancakes": "#e3a74e", "yogurtCup": "#fff6f0", "miniBento": "#f6f1e4", "mushroomPasta": "#f6dc8f",
    "salmonRice": "#f7a374", "pumpkinStew": "#f08a24", "checkmarkWaffle": "#e3a23f", "blueberryOats": "#e8d3a8",
    "rainbowSalad": "#6cbf4a", "yogurtBites": "#fbf8ff", "bowtiePasta": "#f6cf60", "veggieRiceBowl": "#f6f1e4",
    "potatoGratin": "#f2c460", "daisyPancakes": "#e3a74e", "bramblePorridge": "#efdcb5", "leafRavioli": "#f6d777",
    "mushroomPotPie": "#f0bd62", "pumpkinRisotto": "#f5bd52", "rootVegStew": "#c8562a",
}

# The fork and spoon of each outfit: gold for Bellplume, lavender for the classic buddy, carved wood for the fairy.
UTENSIL_COLOURS = {"bellplume": (GOLD, True), "classic": ("#b9b6ea", True), "forestFairy": (WOOD, False)}


class Meals:
    """Builds every dish, the forks and spoons, and the bites on them, placed in the hand at rest."""

    def __init__(self, collection):
        self.collection = collection
        # id -> {"style", "skin", "hand" (1 left, -1 right), "centre" (rest), "objects" {shading: (obj, paint)}}
        self.dishes = {}
        for skin, items in MENU.items():
            for food_id, style, build in items:
                dish = Dish(food_id)
                build(dish)
                self.dishes[food_id] = self._place(dish, style, skin)
        self.utensils = {}
        for skin, (colour, gloss) in UTENSIL_COLOURS.items():
            for kind in ("fork", "spoon"):
                dish = Dish(f"{kind}.{skin}")
                self._utensil(dish, kind, colour, gloss)
                self.utensils[(kind, skin)] = dish.objects(self.collection, lambda v: to_rest(v, -1, MOUTH_POSE))
        self.bites = {}
        for food_id, colour in BITES.items():
            dish = Dish(f"bite.{food_id}")
            self._bite(dish, food_id, colour)
            self.bites[food_id] = dish.objects(self.collection, lambda v: to_rest(v, -1, MOUTH_POSE))
        self.utensil_root = to_rest(np.array([UTENSIL_ROOT]), -1, MOUTH_POSE)[0]
        self.bite_centre = to_rest(np.array([UTENSIL_TIP]), -1, MOUTH_POSE)[0]

    def _place(self, dish, style, skin):
        if style == "nibble":
            side, pose, centre, turn, scale = -1, NIBBLE_POSE, NIBBLE_CENTRE, rx(-0.25), NIBBLE_SCALE
        elif style == "sip":
            side, pose, centre, turn, scale = -1, NIBBLE_POSE, CUP_CENTRE, rx(0.3), CUP_SCALE
        else:
            side, pose, centre, turn, scale = 1, BOWL_POSE, BOWL_CENTRE, rx(0.42) @ ry(0.15), BOWL_SCALE
        placement = lambda v: to_rest((v * scale) @ turn.T + np.asarray(centre), side, pose)
        return {"style": style, "skin": skin, "hand": side,
                "centre": to_rest(np.array([centre]), side, pose)[0],
                "objects": dish.objects(self.collection, placement)}

    def _utensil(self, dish, kind, colour, gloss):
        root, tip = np.array(UTENSIL_ROOT), np.array(UTENSIL_TIP)
        axis = (tip - root) / np.linalg.norm(tip - root)
        head_start = tip - axis * 0.1
        dish.add(tube([root - axis * 0.03, head_start], lambda t: 0.018 - 0.006 * t, sides=10), colour, gloss=gloss)
        # A frame for the head: along the handle, across it, and its face.
        across = np.cross(axis, [0, 0, 1.0])
        across /= np.linalg.norm(across)
        face = np.cross(across, axis)
        frame = np.stack([across, axis, face], axis=1)
        if kind == "spoon":
            v, f = ellipsoid((0.045, 0.062, 0.016), rings=8, segments=16)
            dish.add((v, f), colour, at=tip - axis * 0.045, turn=frame, gloss=gloss)
        else:
            dish.add(box((0.036, 0.02, 0.008), 0.007), colour, at=head_start + axis * 0.015, turn=frame, gloss=gloss)
            for k in range(4):
                x = (k - 1.5) * 0.021
                start = head_start + axis * 0.028 + across * x
                dish.add(tube([start, start + axis * 0.07], lambda t: 0.0062 * (1 - 0.4 * t), sides=6), colour,
                         gloss=gloss)

    def _bite(self, dish, food_id, colour):
        tip = np.array(UTENSIL_TIP)
        root = np.array(UTENSIL_ROOT)
        axis = (tip - root) / np.linalg.norm(tip - root)
        centre = tip - axis * 0.045 + np.array([0, 0.016, 0.0])
        if food_id in ("mushroomPasta", "bowtiePasta"):
            dish.add(torus(0.034, 0.014, 18, 6), colour, at=centre, turn=rx(math.pi / 2) @ rz(0.4))
            dish.add(torus(0.022, 0.012, 18, 6), colour, at=centre + np.array([0, 0.016, 0.0]), turn=rx(math.pi / 2) @ rz(-0.3))
        elif food_id in ("berryPancakes", "daisyPancakes", "checkmarkWaffle", "leafRavioli"):
            dish.add(box((0.036, 0.022, 0.03), 0.01), colour, at=centre, turn=ry(0.4))
        else:
            dish.add(ellipsoid((0.042, 0.03, 0.042), rings=7, segments=12, shape=lambda th: 1 + 0.1 * math.sin(5 * th)),
                     dish.speckle(colour, 0.08), at=centre)
