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
from mathutils import Vector, geometry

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


def pillow(outline, thickness, bevel, steps=3, centre=(0.0, 0.0), inner=0, concave=False, depth=None):
    """A flat shape with soft edges: the outline (counter-clockwise, x-y, seen from the front) extruded along z
    from -thickness/2 to +thickness/2, its rim rounded by `bevel`. The flat faces are fans from `centre`, so the
    outline must be visible all round from it; with `inner` they get rings scaled in towards it first, for painting.
    A `concave` outline (a bell, a pointer) instead gets `inner` rings stepping in from its edge by up to `depth`,
    and the rest of the face filled properly. Also returns how far each vertex is round the rim (0 on the back
    face, 1 on the front), and beyond for the inner rings: 1 + how far in (front), -how far in (back)."""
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
    # The flat faces, in rings towards the middle (so they can be painted with patterns), then a fan.
    depth = thickness * 0.8 if depth is None else depth
    for ring, z, flip in ((rings[0], layers[0][1], True), (rings[-1], layers[-1][1], False)):
        outer = np.asarray(offset_outline(outline, bevel))
        for i in range(1, inner + 1):
            k = 1 - i / (inner + 1)
            nxt = list(range(len(vertices), len(vertices) + n))
            step = offset_outline(outline, bevel + depth * i / inner) if concave else None
            for j, (x, y) in enumerate(outer):
                if concave:
                    vertices.append((step[j][0], step[j][1], z))
                else:
                    vertices.append((centre[0] + (x - centre[0]) * k, centre[1] + (y - centre[1]) * k, z))
                inward = i / inner if concave else i / (inner + 1)
                rim.append(-inward if flip else 1.0 + inward)
            faces += [(ring[j], nxt[j], nxt[(j + 1) % n], ring[(j + 1) % n]) if flip else
                      (ring[j], ring[(j + 1) % n], nxt[(j + 1) % n], nxt[j]) for j in range(n)]
            ring = nxt
        if concave:
            triangles = geometry.tessellate_polygon([[Vector((vertices[k][0], vertices[k][1], 0.0)) for k in ring]])
            faces += [(ring[a], ring[c], ring[b]) if flip else (ring[a], ring[b], ring[c]) for a, b, c in triangles]
            continue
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

    def add(self, piece, colour, at=(0, 0, 0), turn=None, scale=1.0, gloss=False, local=False):
        """Adds a piece, turned and moved to `at`. A `colour` function gets the placed vertices, or with `local` the
        piece's own (for patterns measured from its middle)."""
        vertices, faces = piece[0], piece[1]
        own = np.asarray(vertices, dtype=np.float64) * np.asarray(scale)
        v = own @ np.asarray(turn).T if turn is not None else own
        v = v + np.asarray(at)
        if callable(colour):
            c = colour(own if local else v, piece[2] if len(piece) > 2 else None)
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


def bowl(dish, radius, height, inside, outside, rim, rim_at=0.93, shape=None, foot=True, gloss=True, contents=()):
    """A round bowl from y = -height/2 to +height/2; its inside and outside colours, and a band at the rim.
    `contents` [(height, colour)]: what shows through a glass bowl, up to each height."""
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
    see_through(colours, v, contents, outside)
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


def see_through(colours, v, contents, glass):
    """Paints what is inside a glass bowl or cup onto its outside, lowest last."""
    for level, colour in sorted(contents, key=lambda c: -c[0]):
        colours[v[:, 1] < level] = mix(lin(glass), lin(colour), 0.62)


def cup(dish, radius, height, body, inside, rim, handle_side=-1, band=None, handle=True, contents=(), flare=0.2):
    """A cup with a handle on `handle_side` (-1: the character's right), from y = -height/2 to +height/2."""
    h0, h1 = -height / 2, height / 2
    profile = [(0, h0), (radius * 0.7, h0), (radius * 0.78, h0 + 0.012)]
    for i in range(1, 7):
        t = i / 6
        profile.append((radius * (1 - flare + flare * math.sin(t * math.pi / 2)), h0 + 0.012 + (height - 0.012) * t))
    profile += [(radius + 0.004, h1 + 0.004), (radius - 0.014, h1), (radius - 0.016, h0 + 0.04), (0, h0 + 0.04)]
    v, f = lathe(profile, 36)
    r = np.hypot(v[:, 0], v[:, 2])
    colours = np.tile(lin(body), (len(v), 1))
    see_through(colours, v, contents, body)
    colours[v[:, 1] > h1 - 0.012] = lin(rim)
    if band:
        colours[(v[:, 1] > h0 + height * 0.15) & (v[:, 1] < h0 + height * 0.27)] = lin(band)
    colours[(r < radius - 0.012) & (v[:, 1] < h1 - 0.004)] = lin(inside)
    dish.add((v, f), lambda _v, _r: colours, gloss=True)
    if not handle:
        return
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
    # A carved band of little leaves round the outside, lying on the wall (as bowl() shapes it).
    h0 = -height / 2
    ts = np.linspace(0, 1, 40)
    ys = h0 + 0.02 + (height - 0.02) * (1 - np.cos(ts * math.pi / 2)) ** 0.9
    rs = radius * (0.55 + 0.45 * np.sin(ts * math.pi / 2))
    y = height * 0.08
    r = float(np.interp(y, ys, rs))
    slope = math.atan(float(np.interp(y, ys, np.gradient(rs, ys))))
    for k in range(9):
        a = 2 * math.pi * k / 9 + 0.2
        if math.sin(a) < -0.3:
            continue
        p = np.array([math.cos(a) * (r + 0.002), y, math.sin(a) * (r + 0.002)])
        lv, lf, _ = pillow(leaf_outline(0.075, 0.036), 0.006, 0.003)
        dish.add((lv, lf), "#7a4626", at=p, turn=ry(-a + math.pi / 2) @ rx(slope) @ rz(math.pi / 2))


def leaf_plate(dish, length, width, y=0.0):
    v, f, rim = pillow(leaf_outline(length, width, 64), 0.018, 0.008)

    def paint(v_, _):
        vein = np.exp(-(v_[:, 0] / 0.006) ** 2) + 0.6 * np.exp(-(np.abs(np.abs(v_[:, 0]) * 1.6 - (v_[:, 1] + length / 2) * 0.35 % 0.08 - 0.04) / 0.006) ** 2)
        return mix(lin(LEAF), lin("#a9d47c"), np.clip(vein, 0, 1) * 0.7)
    dish.add((v, f), paint, at=(0, y, 0), turn=rx(-math.pi / 2) @ rz(0.3))


# ---- more pieces for the dishes ----------------------------------------------------------------------------------


def oval(a, b):
    """A lathe `shape` for an oval: a times as wide (x) and b times as deep (z)."""
    return lambda th: 1 / math.sqrt((math.cos(th) / a) ** 2 + (math.sin(th) / b) ** 2)


def scallops(count, depth):
    """A lathe `shape` with `count` rounded scallops round the edge."""
    return lambda th: 1 - depth + depth * abs(math.cos(count * th / 2)) ** 0.5


def flutes(count, depth):
    """A lathe `shape` with fluted (ridged) sides, like a ramekin or a tart tin."""
    return lambda th: 1 + depth * math.cos(count * th)


def front(a):
    """Round a bowl, angles in front (towards the viewer) first: what is put there is seen."""
    return math.sin(a) > -0.2


def pancake(dish, radius, height, y, shape=None, turn=0.0, top="#d4842f", side="#f8dba4", shift=(0.0, 0.0)):
    """One fluffy pancake from y up: browned top and bottom, pale and soft round the middle of its side."""
    def paint(v, _):
        t = np.clip((v[:, 1] - y) / height, 0, 1)
        band = np.exp(-((t - 0.5) / 0.26) ** 2)
        return mix(lin(top), lin(side), band)
    dish.add(disc(radius, height, bevel=height * 0.48, shape=shape, segments=44), paint,
             at=(shift[0], y, shift[1]), turn=ry(turn))
    return y + height * 0.93


def pancake_stack(dish, count, radius, height, y0=0.0, shape=None, seams=None, **paint):
    y = y0
    for i in range(count):
        if seams is not None and i:
            seams.append(y + height * 0.05)
        wobble = (0.006 * math.cos(i * 2.1), 0.006 * math.sin(i * 2.1))
        y = pancake(dish, radius * (1 - 0.02 * i), height, y, shape, turn=0.45 * i, shift=wobble, **paint)
    return y


def syrup(dish, top, radius, colour, drips=7, shape=None, lengths=(0.03, 0.11), side=None, thickness=0.0075, seams=None):
    """Syrup or honey pooled on top of a stack, running down its sides in drips (most in front)."""
    cap = lathe([(0, top + 0.009), (radius * 0.55, top + 0.008), (radius * 0.85, top + 0.005), (radius, top - 0.002),
                 (radius * 0.97, top - 0.009)], 40, shape=lambda th: (shape(th) if shape else 1) * (1 + 0.08 * math.sin(5 * th + 1)))
    dish.add(cap, colour, gloss=True)
    side = side or radius * 1.02
    for k in range(drips):
        a = math.pi * (0.08 + 0.84 * k / max(1, drips - 1)) + 0.15 * (dish.rng.random() - 0.5)
        length = lengths[0] + (lengths[1] - lengths[0]) * dish.rng.random()
        r = side * (shape(a) if shape else 1)
        pts = []
        for t in np.linspace(0, 1, 9):
            y = top - length * t
            # Tucked in where two pancakes meet, round over their soft edges.
            dip = 0.0
            if seams:
                dip = max(0.0, 1 - min(abs(y - s_) for s_ in seams) / 0.012) * 0.012
            pts.append(((r - dip) * math.cos(a), y, (r - dip) * math.sin(a)))
        pts[0] = (r * 0.9 * math.cos(a), top + 0.004, r * 0.9 * math.sin(a))
        dish.add(tube(pts, lambda t: thickness * (0.8 + 0.25 * math.sin(t * 7) ** 2 + 0.7 * t ** 6), sides=8, samples=16), colour, gloss=True)


def drupe(dish, at, size, colour, long=1.0, turn=None):
    """A blackberry or raspberry: a cluster of little glossy beads."""
    t = np.asarray(turn) if turn is not None else np.eye(3)
    count = 26
    for i in range(count):
        y = 1 - 2 * (i + 0.5) / count
        r = math.sqrt(1 - y * y)
        a = i * 2.39996
        p = np.array([r * math.cos(a) * size, y * size * long, r * math.sin(a) * size])
        dish.add(ellipsoid((size * 0.36,) * 3, rings=5, segments=8), colour, at=np.asarray(at) + t @ p, gloss=True)


def broccoli(dish, at, size, turn=None):
    t = np.asarray(turn) if turn is not None else np.eye(3)
    at = np.asarray(at)
    dish.add(tube([at - t @ np.array([0, size * 0.3, 0]), at + t @ np.array([0, size * 0.6, 0])], size * 0.26, sides=8), "#9fd36a")
    for k in range(7):
        a = k * 2.4
        r = size * 0.48 if k else 0.0
        p = at + t @ np.array([r * math.cos(a), size * (0.95 + (0.15 if k == 0 else 0.0)), r * math.sin(a)])
        dish.add(ellipsoid((size * 0.42, size * 0.36, size * 0.42), rings=6, segments=10, shape=lambda th: 1 + 0.16 * math.sin(7 * th)),
                 dish.speckle("#3d8c35", 0.18), at=p)


def granola(dish, centre, radius, count, y, colour="#d49a48", size=0.014):
    for _ in range(count):
        a = dish.rng.random() * 2 * math.pi
        r = radius * math.sqrt(dish.rng.random())
        s = size * (0.8 + 0.6 * dish.rng.random())
        dish.add(ellipsoid((s * 1.3, s * 0.8, s), rings=5, segments=8, shape=lambda th: 1 + 0.22 * math.sin(3 * th)),
                 dish.speckle(colour, 0.2), at=(centre[0] + r * math.cos(a), y + s * 0.4, centre[2] + r * math.sin(a)),
                 turn=ry(dish.rng.random() * 3) @ rx(dish.rng.random() - 0.5))


def shreds(dish, centre, radius, count, colour, y, length=0.05, thickness=0.006, rise=0.02):
    """Thin curly strips scattered over the top: cabbage, carrot, cheese, nori."""
    for _ in range(count):
        a = dish.rng.random() * 2 * math.pi
        r = radius * math.sqrt(dish.rng.random())
        h = dish.rng.random() * 2 * math.pi
        p0 = np.array([centre[0] + r * math.cos(a), y, centre[2] + r * math.sin(a)])
        d = np.array([math.cos(h), 0, math.sin(h)]) * length
        bend = np.array([-math.sin(h), 0, math.cos(h)]) * length * 0.3 * (dish.rng.random() - 0.5)
        mid = p0 + d * 0.5 + bend + np.array([0, rise * dish.rng.random(), 0])
        dish.add(tube([p0, mid, p0 + d], thickness, sides=5, samples=6), colour)


def grains(dish, centre, radii, y, count, colour="#fbf7ec", size=0.011):
    """Grains of rice over the top of a mound."""
    for _ in range(count):
        a = dish.rng.random() * 2 * math.pi
        u = math.sqrt(dish.rng.random()) * 0.92
        p = np.array([centre[0] + radii[0] * u * math.cos(a), y + radii[1] * math.sqrt(max(0, 1 - u * u)),
                      centre[2] + radii[2] * u * math.sin(a)])
        dish.add(ellipsoid((size * 0.5, size * 0.42, size), rings=3, segments=6), colour, at=p,
                 turn=ry(dish.rng.random() * 3) @ rx(dish.rng.random() - 0.5))


def flecks(dish, centre, radius, count, colour, y, size=0.007):
    """Tiny round bits: sesame, pepper, chopped herbs, nuts."""
    for _ in range(count):
        a = dish.rng.random() * 2 * math.pi
        r = radius * math.sqrt(dish.rng.random())
        dish.add(ellipsoid((size, size * 0.6, size * 0.8), rings=3, segments=5), colour,
                 at=(centre[0] + r * math.cos(a), y, centre[2] + r * math.sin(a)), turn=ry(dish.rng.random() * 3))


def leaf_band(dish, radius, y, colour, count=8, size=0.05, gloss=False):
    """Little leaves round the outside of a bowl or cup (carved, or painted on)."""
    for k in range(count):
        a = 2 * math.pi * k / count + 0.2
        if math.sin(a) < -0.3:
            continue
        p = np.array([math.cos(a) * radius, y, math.sin(a) * radius])
        lv, lf, _ = pillow(leaf_outline(size, size * 0.5), 0.006, 0.003)
        dish.add((lv, lf), colour, at=p, turn=ry(-a + math.pi / 2) @ rz(0.9), gloss=gloss)


def ramekin(dish, radius, height, outside, rim, count=20, depth=0.03):
    h0, h1 = -height / 2, height / 2
    profile = [(0, h0), (radius * 0.9, h0), (radius * 0.97, h0 + 0.008), (radius, h0 + 0.025), (radius, h1 - 0.012),
               (radius - 0.002, h1), (radius - 0.016, h1), (radius - 0.018, h0 + 0.03), (0, h0 + 0.03)]
    v, f = lathe(profile, 60, flutes(count, depth))
    colours = np.tile(lin(outside), (len(v), 1))
    colours[v[:, 1] > h1 - 0.006] = lin(rim)
    dish.add((v, f), lambda _v, _r: colours, gloss=True)


def parfait_glass(dish, radius, top, bottom=-0.03, foot=-0.15, glass=GLASS, rim=GLASS_RIM, contents=()):
    """A footed glass: foot, stem and a tulip bowl from `bottom` up to `top`; `contents` show through it."""
    outer = [(0, foot), (radius * 0.55, foot), (radius * 0.58, foot + 0.012), (radius * 0.22, foot + 0.026),
             (radius * 0.13, (foot + bottom) / 2), (radius * 0.16, bottom - 0.02)]
    for i in range(9):
        t = i / 8
        outer.append((radius * (0.3 + 0.7 * math.sin(t * math.pi / 2) ** 0.7), bottom + (top - bottom) * t))
    profile = outer + [(radius + 0.003, top + 0.004), (radius - 0.012, top)]
    for i in range(7, -1, -1):
        t = i / 8
        profile.append(((radius - 0.012) * (0.25 + 0.75 * math.sin(t * math.pi / 2) ** 0.7), bottom + 0.012 + (top - bottom - 0.012) * t))
    profile.append((0, bottom + 0.012))
    v, f = lathe(profile, 40)
    colours = np.tile(lin(glass), (len(v), 1))
    inside = v[:, 1] > bottom - 0.005
    for level, colour in sorted(contents, key=lambda c: -c[0]):
        colours[inside & (v[:, 1] < level)] = mix(lin(glass), lin(colour), 0.66)
    colours[v[:, 1] > top - 0.01] = lin(rim)
    dish.add((v, f), lambda _v, _r: colours, gloss=True)


def bread(dish, outline, thickness, face="#f2bd62", toast="#d38a35", crust="#a9622a", at=(0, 0, 0), turn=None, centre=(0, 0)):
    """A slice of toast seen from the front: golden face browning to the edges, a darker crust all round."""
    v, f, rim = pillow(outline, thickness, thickness * 0.3, centre=centre, inner=8)

    def paint(v_, rim_):
        edge = np.clip(1 - np.abs(rim_ - 0.5) * 2, 0, 1)
        inward = np.where(rim_ > 1, rim_ - 1, np.where(rim_ < 0, -rim_, 0))
        out = mix(lin(toast), lin(face), np.clip(inward * 3.5, 0, 1))
        out = mix(out, lin(crust), np.clip(edge * 2.5, 0, 1))
        return out * (0.92 + 0.16 * dish.rng.random(len(v_)))[:, None]
    dish.add((v, f, rim), paint, at=at, turn=turn)


def daisy(dish, at, size, turn=None):
    t = np.asarray(turn) if turn is not None else np.eye(3)
    for k in range(9):
        a = 2 * math.pi * k / 9
        dish.add(ellipsoid((size * 0.44, size * 0.07, size * 0.16), rings=5, segments=8), "#ffffff",
                 at=np.asarray(at) + t @ np.array([math.cos(a) * size * 0.46, 0, math.sin(a) * size * 0.46]), turn=t @ ry(-a))
    dish.add(ellipsoid((size * 0.24, size * 0.14, size * 0.24), rings=6, segments=10), "#ffc531",
             at=np.asarray(at) + t @ np.array([0, size * 0.06, 0]))


def blueberries(dish, centres, size=0.022):
    for c in centres:
        dish.add(ellipsoid((size, size * 0.9, size), rings=8, segments=12), "#3a3f96", at=c, gloss=True)
        dish.add(ellipsoid((size * 0.3, size * 0.12, size * 0.3), rings=4, segments=6), "#262a66",
                 at=np.asarray(c) + np.array([0, size * 0.86, 0]))


def tomato_half(dish, at, size, turn=None):
    """A cherry tomato cut in half, the cut face up: red skin, paler flesh and seeds."""
    v, f = lathe([(0, -size)] + [(size * math.sin(a), -size * math.cos(a)) for a in np.linspace(0.3, math.pi / 2, 6)] + [(0, 0)], 18)

    def paint(v_, _):
        out = np.tile(lin("#e2352b"), (len(v_), 1))
        r = np.hypot(v_[:, 0], v_[:, 2])
        cut = v_[:, 1] > -0.002
        out[cut] = lin("#f2604a")
        out[cut & (r < size * 0.55) & (r > size * 0.2)] = lin("#ffb39a")
        return out
    dish.add((v, f), paint, at=at, turn=turn, gloss=True)


def basil(dish, at, size, turn=None, colour="#3f9a3c"):
    t = np.asarray(turn) if turn is not None else np.eye(3)
    for k, a in enumerate((0.0, 2.2, 4.2)):
        lv, lf, _ = pillow(leaf_outline(size, size * 0.6), size * 0.08, size * 0.03)
        dish.add((lv, lf), colour if k else "#56b24f", at=np.asarray(at) + t @ np.array([0.0, size * 0.05 * k, 0.0]),
                 turn=t @ ry(a) @ rx(-1.25))


def sprig(dish, at, size, turn=None, colour="#4f9a45"):
    """A herb sprig (thyme, rosemary): a stalk with little leaves."""
    t = np.asarray(turn) if turn is not None else np.eye(3)
    at = np.asarray(at)
    stalk = [at + t @ np.array([0, 0, -size * 0.5]), at + t @ np.array([0, size * 0.1, 0]), at + t @ np.array([0, size * 0.15, size * 0.5])]
    dish.add(tube(stalk, size * 0.035, sides=5, samples=8), "#5a7a34")
    for k in range(10):
        u = k / 9
        p = at + t @ np.array([0, size * 0.1 + 0.05 * size * math.sin(u * 3), -size * 0.45 + size * 0.95 * u])
        side = 1 if k % 2 else -1
        lv, lf, _ = pillow(leaf_outline(size * 0.28, size * 0.11), size * 0.03, size * 0.012)
        dish.add((lv, lf), colour, at=p + t @ np.array([side * size * 0.07, 0, 0]), turn=t @ rx(-1.3) @ rz(side * 0.9))


def crimped_square(half, amp, waves=4, samples=96):
    pts = []
    for i in range(samples):
        a = 2 * math.pi * i / samples
        c, s = math.cos(a), math.sin(a)
        r = half / (abs(c) ** 4 + abs(s) ** 4) ** 0.25
        r *= 1 + amp * math.cos(a * waves * 4)
        pts.append((r * c, r * s))
    return pts


def glyph(dish, at, size, strokes, colour, turn=None, thickness=None):
    """Little letters and marks drawn in tubes: strokes are lists of (x, y) in -1...1."""
    t = np.asarray(turn) if turn is not None else np.eye(3)
    for stroke in strokes:
        pts = [np.asarray(at) + t @ np.array([x * size * 0.5, y * size * 0.5, 0]) for x, y in stroke]
        dish.add(tube(pts, thickness or size * 0.09, sides=6), colour)


CHECK_MARK = [[(-0.7, 0.0), (-0.2, -0.55), (0.75, 0.6)]]
LETTER_E = [[(0.55, 0.65), (-0.45, 0.65), (-0.45, -0.65), (0.55, -0.65)], [(-0.45, 0.0), (0.4, 0.0)]]
LETTER_X = [[(-0.55, 0.6), (0.55, -0.6)], [(-0.55, -0.6), (0.55, 0.6)]]
LETTER_V = [[(-0.6, 0.6), (0.0, -0.6), (0.6, 0.6)]]
EQUALS = [[(-0.6, 0.35), (0.6, 0.35)], [(-0.6, -0.35), (0.6, -0.35)]]
SIGMA = [[(0.55, 0.65), (-0.5, 0.65), (0.15, 0.0), (-0.5, -0.65), (0.55, -0.65)]]


def rounded_polygon(points, radius, steps=5):
    """A closed outline through the corners of a polygon, each corner rounded off (crisp edges, soft corners)."""
    pts = [np.asarray(p, dtype=np.float64) for p in points]
    out = []
    n = len(pts)
    for i, p in enumerate(pts):
        a, b = pts[i - 1], pts[(i + 1) % n]
        da, db = a - p, b - p
        r = min(radius, np.linalg.norm(da) * 0.45, np.linalg.norm(db) * 0.45)
        pa = p + da / np.linalg.norm(da) * r
        pb = p + db / np.linalg.norm(db) * r
        for k in range(steps + 1):
            t = k / steps
            out.append(tuple((1 - t) ** 2 * pa + 2 * (1 - t) * t * p + t * t * pb))
    return out


# ---- the menus ---------------------------------------------------------------------------------------------------
# Nibbled foods face the viewer, centred on the origin; cups and bowls stand upright, centred on their middle.


def berry_pancakes(d):
    plate(d, 0.2, CREAM, GOLD, shape=scallops(14, 0.05))
    seams = []
    top = pancake_stack(d, 4, 0.12, 0.044, y0=0.0, seams=seams)
    syrup(d, top, 0.105, "#b5601c", drips=6, side=0.118, lengths=(0.03, 0.13), seams=seams)
    d.add(box((0.034, 0.016, 0.034), 0.01), "#ffe08a", at=(0.005, top + 0.024, 0.0), turn=ry(0.5), gloss=True)
    blueberries(d, [(-0.14, 0.03, 0.09), (-0.1, 0.03, 0.13), (0.15, 0.03, 0.08)])
    d.add(ellipsoid((0.028, 0.022, 0.028), rings=6, segments=10), "#d83a4a", at=(-0.12, 0.03, 0.12), gloss=True)
    strawberry(d, (0.13, 0.045, 0.11), 0.034, turn=rz(1.3) @ ry(0.4))


def sunny_toast(d):
    outline = smooth_outline([(-0.14, -0.15), (0.14, -0.15), (0.15, 0.04), (0.16, 0.11), (0.11, 0.165), (0.0, 0.16),
                              (-0.11, 0.165), (-0.16, 0.11), (-0.15, 0.04)], 72)
    bread(d, outline, 0.075, face="#f4c46e", toast="#d9913c", crust="#a75d24")
    white = smooth_outline([(-0.1, -0.09), (0.0, -0.115), (0.11, -0.07), (0.125, 0.03), (0.07, 0.11), (-0.03, 0.115),
                            (-0.115, 0.06), (-0.125, -0.02)], 56)
    wv, wf, _ = pillow(white, 0.024, 0.011)
    d.add((wv, wf), "#fffaf0", at=(0, 0.0, 0.043), gloss=True)
    d.add(ellipsoid((0.05, 0.05, 0.032), rings=10, segments=18), "#ffa810", at=(0.0, 0.008, 0.058), gloss=True)
    d.add(ellipsoid((0.016, 0.012, 0.006), rings=4, segments=8), "#fff2c0", at=(-0.016, 0.03, 0.087), gloss=True)
    for k in range(9):
        a = k * 2.4
        d.add(ellipsoid((0.006, 0.006, 0.003), rings=3, segments=5), "#3d8f3a" if k % 3 else "#3a2a20",
              at=(0.09 * math.cos(a), 0.09 * math.sin(a) * 0.9, 0.058))
    basil(d, (0.1, -0.11, 0.05), 0.05, turn=rx(1.3))


def yogurt_cup(d):
    parfait_glass(d, 0.15, 0.08, bottom=-0.04, foot=-0.15, glass="#fff7f2", rim=GOLD,
                  contents=[(0.0, "#c72f52"), (0.03, "#fff4ee"), (0.05, "#d94a6a"), (0.075, "#fffaf6")])
    bell_emblem(d, (0, 0.01, 0.142), 0.03, turn=rx(-0.35))
    surface(d, 0.138, 0.07, "#fffaf5", bumps=0.012)
    granola(d, (0, 0, 0.01), 0.07, 9, 0.088, size=0.016)
    strawberry(d, (0.035, 0.125, -0.03), 0.045, turn=rz(-0.3))
    blueberries(d, [(-0.06, 0.1, 0.03), (-0.025, 0.105, 0.075), (0.065, 0.1, 0.055), (-0.075, 0.1, -0.03)])
    mint(d, (-0.035, 0.13, -0.05), 0.055)


def mini_bento(d):
    bowl(d, 0.2, 0.11, "#6b1f3c", MULBERRY, GOLD, shape=oval(1.0, 0.68), foot=False, rim_at=0.96)
    lift = 0.03
    tri = smooth_outline([(-0.058, -0.042), (0.058, -0.042), (0.0, 0.064)], 48)
    v, f, _ = pillow(tri, 0.075, 0.032, centre=(0, -0.005))
    d.add((v, f), d.speckle("#fbf8f0", 0.05), at=(-0.085, 0.07 + lift, 0.015), turn=rx(-0.3))
    d.add(box((0.028, 0.024, 0.004), 0.003), "#1d2a22", at=(-0.085, 0.047 + lift, 0.056), turn=rx(-0.3))
    for side in (1, -1):
        d.add(ellipsoid((0.005,) * 3, rings=3, segments=5), "#3a2a20", at=(-0.085 + side * 0.017, 0.084 + lift, 0.045))
    broccoli(d, (-0.01, 0.055 + lift, -0.045), 0.04)
    broccoli(d, (0.035, 0.05 + lift, -0.055), 0.034, turn=rz(-0.3))
    for k, x in enumerate((0.08, 0.125)):
        roll = lathe([(0, -0.022), (0.035, -0.022), (0.037, 0.0), (0.035, 0.022), (0, 0.022)], 28)
        d.add(roll, lambda v_, _: mix(lin("#ffd84d"), lin("#f0a12a"),
                                       (np.sin(np.hypot(v_[:, 0], v_[:, 2]) * 170 + np.arctan2(v_[:, 2], v_[:, 0])) > 0.5) * 1.0),
              at=(x, 0.06 + lift + 0.012 * k, -0.03), turn=rx(math.pi / 2 - 0.6) @ rz(0.2))
    d.add(ellipsoid((0.032, 0.03, 0.032), rings=8, segments=12), "#e4352b", at=(0.07, 0.05 + lift, 0.045), gloss=True)
    d.add(ellipsoid((0.013, 0.004, 0.013), rings=3, segments=6, shape=lambda th: 1 + 0.4 * math.cos(5 * th)), "#3f9b45",
          at=(0.07, 0.08 + lift, 0.045))
    v, f, _ = pillow(flower(0.024, 5, 0.3), 0.012, 0.005)
    d.add((v, f), "#f58a2a", at=(0.0, 0.06 + lift, 0.06), turn=rx(-1.0))
    for k in range(3):
        lv, lf, _ = pillow([(x * (1 + 0.15 * math.sin(y * 150)), y) for x, y in leaf_outline(0.08, 0.05)], 0.006, 0.003)
        d.add((lv, lf), "#5fbf4a", at=(-0.03 + 0.06 * k, 0.065 + lift, -0.075), turn=rx(-0.3) @ rz(0.3 * (k - 1)))
    bell_emblem(d, (0, -0.005, 0.138), 0.034)


def bell_tomato_soup(d):
    cup(d, 0.14, 0.13, CREAM, CREAM, GOLD, flare=0.28)
    surface(d, 0.125, 0.04, "#e0522c", bumps=0.006)
    swirl(d, 0.075, 0.055, "#fff4e0", thickness=0.01)
    basil(d, (0.0, 0.062, 0.005), 0.05)
    flecks(d, (0, 0, 0), 0.1, 10, "#3a2a20", 0.056, size=0.004)
    bell_emblem(d, (0, -0.012, 0.135), 0.032)


def wrap_half(d, at, turn):
    """Half a veggie wrap, cut across: a rolled tortilla, its open end stuffed with leaves and colourful filling."""
    length, r = 0.2, 0.064
    profile = [(0, -length / 2), (r * 0.5, -length / 2 + 0.006), (r * 0.85, -length / 2 + 0.03), (r, -length / 2 + 0.08),
               (r, length / 2 - 0.004), (r - 0.005, length / 2), (r - 0.009, length / 2 - 0.01), (0, length / 2 - 0.01)]
    v, f = lathe(profile, 36)

    def paint(v_, _):
        out = np.tile(lin("#f1d9a6"), (len(v_), 1))
        a = np.arctan2(v_[:, 2], v_[:, 0])
        spots = (np.sin(v_[:, 1] * 70 + a * 3) * np.sin(a * 6 + v_[:, 1] * 20) > 0.7)
        out[spots] = lin("#d4a060")
        seam = np.abs(((a + v_[:, 1] * 12) % (2 * math.pi)) - 1.0) < 0.05
        out[seam] = lin("#e2bd84")
        return out
    t = np.asarray(turn)
    d.add((v, f), paint, at=at, turn=t)
    end = np.asarray(at) + t @ np.array([0, length / 2 - 0.006, 0])
    # A frill of lettuce round the edge, then the filling heaped in the middle.
    for k in range(9):
        a = 2 * math.pi * k / 9
        lv, lf, _ = pillow([(x * (1 + 0.15 * math.sin(y * 150)), y) for x, y in leaf_outline(0.05, 0.04)], 0.006, 0.003)
        d.add((lv, lf), "#6fc44a" if k % 2 else "#4fa83a", at=end + t @ np.array([0.042 * math.cos(a), 0.01, 0.042 * math.sin(a)]),
              turn=t @ ry(-a + math.pi / 2) @ rx(-0.6))
    colours = ["#8a3b9c", "#f39a2b", "#e5392f", "#f6cd3a", "#8a3b9c", "#f39a2b", "#5cb53c", "#e5392f"]
    for k, colour in enumerate(colours * 2):
        a = k * 2.4
        rr = 0.036 * math.sqrt((k + 0.5) / 16)
        p = end + t @ np.array([rr * math.cos(a), 0.012 + 0.012 * d.rng.random(), rr * math.sin(a)])
        if colour in ("#8a3b9c", "#f39a2b"):
            h = d.rng.random() * 6.28
            q = t @ np.array([math.cos(h) * 0.018, 0.004, math.sin(h) * 0.018])
            d.add(tube([p - q, p + q], 0.005, sides=5), colour)
        else:
            d.add(ellipsoid((0.011, 0.009, 0.011), rings=5, segments=8), colour, at=p, gloss=colour == "#e5392f")


def veggie_wrap(d):
    wrap_half(d, (-0.06, -0.02, -0.02), rx(math.pi / 2 - 0.45) @ rz(0.5))
    wrap_half(d, (0.07, 0.0, 0.0), rx(math.pi / 2 - 0.3) @ rz(-0.35))


def apple_wedge(d, at, size, turn):
    """An apple wedge on its side: a tall half moon, red skin over the top cut into two bunny ears, cream flesh."""
    arc = [(size * math.cos(a), size * 0.78 * math.sin(a)) for a in np.linspace(0, math.pi, 32)]
    chord = [(size * x, -size * 0.08 * (1 - x * x)) for x in np.linspace(-0.92, 0.92, 12)]
    v, f, rim = pillow(arc + chord, size * 0.6, size * 0.12, centre=(0, size * 0.3), inner=8)

    def paint(v_, rim_):
        e = np.hypot(v_[:, 0] / size, v_[:, 1] / (size * 0.78))
        out = mix(lin("#fff6dc"), lin("#ffe9b8"), np.clip(e, 0, 1) ** 2)
        out[(e > 0.88) & (v_[:, 1] > size * 0.04)] = lin("#dc3036")
        core = np.hypot(v_[:, 0] / size, (v_[:, 1] - size * 0.08) / (size * 0.3)) < 0.32
        out[core & (np.abs(rim_ - 0.5) > 0.45)] = lin("#f4dca6")
        return out
    t = np.asarray(turn)
    d.add((v, f, rim), paint, at=at, turn=t, local=True)
    for side in (1, -1):
        ev, ef, _ = pillow(leaf_outline(size * 1.05, size * 0.42), size * 0.08, size * 0.03, inner=4)

        def ear(v_, _):
            out = np.tile(lin("#df3338"), (len(v_), 1))
            out[np.hypot(v_[:, 0] / (size * 0.13), (v_[:, 1] + size * 0.05) / (size * 0.36)) < 1] = lin("#fff1d6")
            return out
        p = np.asarray(at) + t @ np.array([side * size * 0.2, size * 1.15, -size * 0.05])
        d.add((ev, ef), ear, at=p, turn=t @ rz(-side * 0.22) @ rx(-0.2), local=True)


def apple_bunnies(d):
    apple_wedge(d, (-0.065, -0.09, -0.02), 0.095, ry(0.35))
    apple_wedge(d, (0.07, -0.1, 0.03), 0.095, ry(-0.4))
    mint(d, (0.13, -0.13, 0.07), 0.045, turn=rx(1.2))


def cracker_paint(d, light="#f0c06a", dark="#c4822f", dot="#a96a24", dots=True, spacing=0.034):
    def paint(v_, rim_):
        edge = np.clip(1 - np.abs(rim_ - 0.5) * 2.4, 0, 1)
        out = mix(lin(light), lin(dark), edge) * (0.94 + 0.12 * d.rng.random(len(v_)))[:, None]
        if dots:
            gx = (v_[:, 0] / spacing) % 1 - 0.5
            gy = (v_[:, 1] / spacing + 0.5 * (np.floor(v_[:, 0] / spacing) % 2)) % 1 - 0.5
            holes = (np.hypot(gx, gy) < 0.15) & ((rim_ > 0.97) | (rim_ < 0.03))
            out[holes] = lin(dot)
        return out
    return paint


def star_crackers(d):
    for (x, y, z, a) in [(-0.06, -0.05, -0.02, 0.2), (0.07, -0.04, 0.0, -0.3), (0.0, 0.06, 0.02, 0.05)]:
        v, f, rim = pillow(star(0.1, 0.052, samples=10, roundness=0.5), 0.042, 0.015, inner=8)
        d.add((v, f, rim), cracker_paint(d), at=(x, y, z), turn=rz(a) @ rx(-0.1))


def bell_cookie(d):
    side = [(0.045, 0.132), (0.08, 0.108), (0.097, 0.065), (0.103, 0.01), (0.113, -0.045), (0.13, -0.083), (0.145, -0.103),
            (0.146, -0.121), (0.13, -0.131), (0.08, -0.134)]
    pts = [(0.0, -0.13)] + list(reversed(side)) + [(0.0, 0.137)] + [(-x, y) for x, y in side]
    outline = smooth_outline(pts, 96)
    v, f, rim = pillow(outline, 0.05, 0.018, inner=3, concave=True, depth=0.02)
    d.add((v, f, rim), cracker_paint(d, "#eab062", "#c27c32", dots=False))
    # The icing: the bell's top half, inset from the edge, its hem scalloped.
    inset = [p for p in offset_outline(outline, 0.022) if p[1] > -0.055]
    start = int(np.argmin([math.hypot(x - 0.2, y + 0.06) for x, y in inset]))
    inset = inset[start:] + inset[:start]
    left, right = inset[-1][0], inset[0][0]
    hem = [(x, -0.06 - 0.016 * abs(math.sin(5 * math.pi * (x - left) / (right - left)))) for x in np.linspace(left, right, 60)][1:-1]
    icing = [tuple(p) for p in inset] + hem
    iv, i_f, _ = pillow(icing, 0.014, 0.006, inner=2, concave=True, depth=0.01)
    d.add((iv, i_f), "#fdf0e6", at=(0, 0, 0.028), gloss=True)
    d.add(tube([(x, y + 0.01, 0.037) for x, y in hem[::3]], 0.005, sides=5), "#f4b9a2", gloss=True)
    d.add(ellipsoid((0.026,) * 3, rings=8, segments=12), GOLD, at=(0, -0.135, 0.02), gloss=True)
    for s_ in (1, -1):
        d.add(torus(0.03, 0.013, 16, 8), MULBERRY, at=(s_ * 0.04, 0.155, 0.02), turn=rx(math.pi / 2) @ np.diag([1.3, 0.7, 1.0]), gloss=True)
        d.add(tube([(s_ * 0.01, 0.145, 0.03), (s_ * 0.04, 0.12, 0.032), (s_ * 0.055, 0.1, 0.03)], 0.011, sides=6), MULBERRY, gloss=True)
    d.add(ellipsoid((0.02,) * 3, rings=6, segments=10), MULBERRY, at=(0, 0.155, 0.035), gloss=True)
    d.add(ellipsoid((0.016,) * 3, rings=6, segments=10), GOLD, at=(0, 0.19, 0.02), gloss=True)


def mushroom_slice(d, at, size, turn):
    """A slice of mushroom: cap and stalk in silhouette, a brown rim round a pale inside."""
    outline = smooth_outline([(-size, 0.0), (-size * 0.85, size * 0.5), (0, size * 0.75), (size * 0.85, size * 0.5), (size, 0.0),
                              (size * 0.35, -size * 0.05), (size * 0.32, -size * 0.7), (-size * 0.32, -size * 0.7), (-size * 0.35, -size * 0.05)], 40)
    v, f, rim = pillow(outline, size * 0.25, size * 0.08, centre=(0, size * 0.1), inner=5)

    def paint(v_, r):
        cap = np.hypot(v_[:, 0] / size, v_[:, 1] / (size * 0.75)) > 0.78
        out = np.tile(lin("#eedcbc"), (len(v_), 1))
        out[cap & (v_[:, 1] > 0)] = lin("#8a5530")
        out[(r > 0.1) & (r < 0.9)] = lin("#a8754a")
        return out
    d.add((v, f, rim), paint, at=at, turn=turn, local=True)


def mushroom_pasta(d):
    bowl(d, 0.19, 0.14, CREAM, CREAM, GOLD)
    surface(d, 0.165, 0.04, "#f3cf6e", bumps=0.035)
    noodles(d, 0.15, 0.075, "#f4c55a", count=24, thickness=0.013, height=0.06)
    for k in range(5):
        a = k * 1.3 + 0.2
        mushroom_slice(d, (0.1 * math.cos(a), 0.13, 0.1 * math.sin(a)), 0.046, ry(-a + 1.57) @ rx(-0.8))
    shreds(d, (0, 0, 0), 0.07, 14, "#fff6dc", 0.145, length=0.035, thickness=0.004)
    flecks(d, (0, 0, 0), 0.12, 12, "#3d8f3a", 0.13, size=0.006)
    bell_emblem(d, (0, -0.02, 0.183), 0.03)


def salmon_rice(d):
    bowl(d, 0.19, 0.14, CREAM, CREAM, GOLD)
    rice(d, (0, 0, 0), (0.16, 0.06, 0.16), y=0.035)
    grains(d, (0, 0, 0), (0.15, 0.055, 0.15), 0.035, 120)
    fillet = box((0.09, 0.03, 0.055), 0.022)

    def stripes(v_, _):
        out = mix(lin("#f47a3e"), lin("#ffd6bd"), (np.sin(v_[:, 0] * 80 + v_[:, 2] * 30) > 0.8) * 1.0)
        top = v_[:, 1] > 0.02
        out[top] = mix(out[top], lin("#c4532a"), 0.3)
        return out
    d.add(fillet, stripes, at=(0.01, 0.11, 0.025), turn=ry(0.25) @ rx(-0.2), gloss=True)
    for k in range(6):
        a = 0.4 + 0.45 * k
        d.add(box((0.05, 0.003, 0.007), 0.002), "#1b2620", at=(0.0 + 0.004 * k, 0.15 + 0.004 * k, 0.0),
              turn=ry(a) @ rz(0.35 * (k % 2 - 0.5)) @ rx(0.3))
    flecks(d, (0, 0, 0), 0.13, 16, "#62b84a", 0.1, size=0.007)
    flecks(d, (0, 0, 0), 0.13, 16, "#fff2d6", 0.1, size=0.005)
    bell_emblem(d, (0, -0.02, 0.183), 0.03)


def pumpkin_stew(d):
    bowl(d, 0.19, 0.15, "#6b1f3c", MULBERRY, GOLD, foot=False)
    for side in (1, -1):
        d.add(torus(0.032, 0.011, 16, 8), MULBERRY, at=(side * 0.205, 0.035, 0), turn=rz(math.pi / 2), gloss=True)
    surface(d, 0.17, 0.045, "#f08a24", bumps=0.01)
    cubes(d, (0, 0, 0.01), 0.12, 12, ["#f7a23a", "#ffc75a", "#f28b25"], size=0.032, y=0.06)
    swirl(d, 0.08, 0.085, "#fff1dc", turns=1.3, thickness=0.011)
    sprig(d, (0.02, 0.1, 0.0), 0.06)
    bell_emblem(d, (0, -0.01, 0.19), 0.032)


def checkmark_waffle(d):
    plate(d, 0.2, GLASS, GLASS_RIM)
    v, f, rim = pillow(rounded_rect(0.12, 0.12, 0.03), 0.04, 0.014)
    tilt = rx(-math.pi / 2) @ rz(0.2)
    d.add((v, f, rim), lambda v_, r: mix(lin("#c8812f"), lin("#e9a845"), np.clip(r, 0, 1)), at=(0, 0.025, 0), turn=tilt)
    # The raised grid of a waffle, deep pockets between.
    for k in range(5):
        x = -0.096 + 0.048 * k
        d.add(box((0.008, 0.112, 0.01), 0.006), d.speckle("#efb252", 0.05), at=tilt @ np.array([x, 0, 0.022]) + np.array([0, 0.025, 0]), turn=tilt)
        d.add(box((0.112, 0.008, 0.01), 0.006), d.speckle("#efb252", 0.05), at=tilt @ np.array([0, x, 0.022]) + np.array([0, 0.025, 0]), turn=tilt)
    glyph(d, np.array([0.0, 0.065, 0.0]), 0.15, CHECK_MARK, "#f6b9cf", turn=tilt, thickness=0.016)
    blueberries(d, [(0.14, 0.022, 0.08), (0.11, 0.022, 0.13), (0.16, 0.022, 0.02)], size=0.024)
    check_emblem(d, (0, 0.0, 0.2), 0.04, turn=rx(-0.6))


def egg_muffin(d):
    def bun(top):
        def paint(v_, _):
            y = v_[:, 1]
            if top:
                out = mix(lin("#f6dca6"), lin("#c47a34"), np.clip((y - 0.0) / 0.07, 0, 1))
            else:
                out = mix(lin("#c47a34"), lin("#f6dca6"), np.clip((y + 0.1) / 0.035, 0, 1))
            return out * (0.92 + 0.14 * d.rng.random(len(v_)))[:, None]
        return paint
    y0 = -0.1
    d.add(disc(0.135, 0.04, segments=32), bun(False), at=(0, y0, 0))
    d.add(disc(0.142, 0.022, segments=32, shape=lambda th: 1 + 0.05 * math.sin(5 * th)), "#f09a9c", at=(0, y0 + 0.036, 0))
    d.add(disc(0.148, 0.026, segments=32, shape=lambda th: 1 + 0.07 * math.sin(4 * th + 1)), "#fffaf0", at=(0, y0 + 0.055, 0), gloss=True)
    d.add(ellipsoid((0.06, 0.02, 0.06), rings=6, segments=14), "#ffb21a", at=(0.03, y0 + 0.078, 0.07), gloss=True)
    cheese = lathe([(0, 0), (0.16, -0.004), (0.165, -0.016), (0.155, -0.024)], 4, shape=lambda th: 1.0)
    d.add(cheese, "#ffc43a", at=(0, y0 + 0.088, 0), turn=ry(0.78), gloss=True)
    for a in (0.5, 1.6, 2.5):
        d.add(tube([(0.14 * math.cos(a), y0 + 0.08, 0.14 * math.sin(a)), (0.152 * math.cos(a), y0 + 0.05, 0.152 * math.sin(a))],
                   lambda t: 0.012 + 0.007 * t, sides=6), "#ffc43a", gloss=True)
    top = lathe([(0, y0 + 0.088), (0.138, y0 + 0.088), (0.142, y0 + 0.1)]
                + [(0.142 * math.cos(a), y0 + 0.1 + 0.065 * math.sin(a)) for a in np.linspace(0.2, math.pi / 2, 8)], 36)
    d.add(top, bun(True))
    flecks(d, (0, 0, 0), 0.1, 26, "#fff2dc", y0 + 0.17, size=0.006)


def blueberry_oats(d):
    parfait_glass(d, 0.15, 0.08, bottom=-0.04, foot=-0.13, contents=[(0.02, "#9d7ad8"), (0.075, "#efdfc0")])
    surface(d, 0.138, 0.07, d.speckle("#ecd7ad", 0.12), bumps=0.014)
    granola(d, (0, 0, 0), 0.11, 16, 0.085, colour="#e3c08a", size=0.012)
    blueberries(d, [(0.0, 0.105, 0.0), (-0.045, 0.1, 0.04), (0.045, 0.1, 0.045), (0.03, 0.105, -0.045), (-0.04, 0.105, -0.04),
                    (0.0, 0.1, 0.07)], size=0.025)
    mint(d, (0.02, 0.135, -0.04), 0.055)
    check_emblem(d, (0, 0.0, 0.14), 0.04, turn=rx(-0.35))


def keyboard_sandwich(d):
    # Six little sandwich squares in a keyboard grid, tops to the front (tipped back so the fillings show), marked like keys.
    marks = [CHECK_MARK, LETTER_E, LETTER_V, EQUALS, SIGMA, LETTER_X]
    tilt = rx(-0.5)
    for k, mark in enumerate(marks):
        at = np.array([-0.1 + 0.1 * (k % 3), 0.05 - 0.1 * (k // 3), 0.0])
        layers = [(0.03, (0.044, 0.044, 0.013), 0.011, d.speckle("#f8ead0", 0.05)), (0.014, (0.047, 0.047, 0.006), 0.005, "#ffc83f"),
                  (0.004, (0.049, 0.049, 0.005), 0.004, "#f3a2a0"), (-0.006, (0.05, 0.05, 0.006), 0.005, "#76c255"),
                  (-0.022, (0.044, 0.044, 0.013), 0.011, d.speckle("#f8ead0", 0.05))]
        for z, half, bevel, colour in layers:
            d.add(box(half, bevel), colour, at=tilt @ (at + np.array([0, 0, z])), turn=tilt)
        glyph(d, tilt @ (at + np.array([0, 0, 0.045])), 0.045, mark, LAVENDER, turn=tilt)


def classic_tomato_soup(d):
    cup(d, 0.145, 0.13, GLASS, GLASS, GLASS_RIM, handle=False, flare=0.3, contents=[(0.04, "#e5532e")])
    surface(d, 0.13, 0.04, "#e5532e", bumps=0.006)
    swirl(d, 0.08, 0.055, "#fff4e0", thickness=0.01)
    basil(d, (0.0, 0.062, 0.0), 0.05)
    check_emblem(d, (0, -0.03, 0.135), 0.045, turn=rx(-0.2), colour="#ffffff")


def rainbow_salad(d):
    bowl(d, 0.19, 0.14, GLASS, GLASS, GLASS_RIM, contents=[(0.06, "#6cbf4a")])
    surface(d, 0.17, 0.035, "#5aa83c", bumps=0.03)
    for k in range(9):
        a = math.pi + math.pi * k / 8
        lv, lf, _ = pillow([(x * (1 + 0.14 * math.sin(y * 120)), y) for x, y in leaf_outline(0.11, 0.09, 64)], 0.01, 0.004)
        d.add((lv, lf), "#8fd05c" if k % 2 else "#6cbf45", at=(0.14 * math.cos(a), 0.09, 0.14 * math.sin(a)),
              turn=ry(-a + math.pi / 2) @ rx(-0.35))
    shreds(d, (-0.07, 0, -0.01), 0.06, 40, "#8a3b9c", 0.085, length=0.055, thickness=0.0065, rise=0.03)
    shreds(d, (0.0, 0, -0.04), 0.045, 30, "#f39a2b", 0.09, length=0.05, thickness=0.0055, rise=0.03)
    for k in range(18):
        a, r = k * 2.4, 0.011 * math.sqrt(k + 1)
        d.add(ellipsoid((0.01, 0.011, 0.009), rings=4, segments=6), "#ffd23d", at=(0.08 + r * math.cos(a), 0.1, -0.02 + r * math.sin(a)))
    tomato_half(d, (-0.06, 0.11, 0.07), 0.034, turn=rx(-0.5))
    tomato_half(d, (0.0, 0.11, 0.09), 0.032, turn=rx(-0.6) @ rz(0.3))
    for k, (x, z) in enumerate([(0.08, 0.06), (0.11, 0.02)]):
        d.add(disc(0.032, 0.012), lambda v_, _: mix(lin("#e8f5c8"), lin("#3f8f3a"), (np.hypot(v_[:, 0], v_[:, 2]) > 0.027) * 1.0),
              at=(x, 0.11, z), turn=rx(-0.9))


def cursor_cookie(d):
    # A mouse pointer: tip at the top left, a straight left edge, the tail down to the right.
    arrow = [(0.0, 0.0), (0.0, -1.0), (0.24, -0.79), (0.37, -1.12), (0.63, -1.02), (0.5, -0.7), (0.78, -0.68)]
    turn = rz(0.2)
    shape = [((x - 0.32) * 0.3, (y + 0.58) * 0.3) for x, y in arrow]
    outline = rounded_polygon(shape, 0.04, steps=8)
    v, f, rim = pillow(outline, 0.05, 0.014, inner=2, concave=True, depth=0.01)
    d.add((v, f, rim), cracker_paint(d, "#ecb66a", "#c07c33", dots=False), turn=turn)
    icing = rounded_polygon(offset_outline(shape, 0.02), 0.03, steps=8)
    iv, i_f, _ = pillow([tuple(p) for p in icing], 0.012, 0.004, inner=1, concave=True, depth=0.004)
    d.add((iv, i_f), "#fbf8ff", at=turn @ np.array([0, 0, 0.028]), turn=turn, gloss=True)
    line = rounded_polygon(offset_outline(shape, 0.024), 0.026, steps=8)
    pts = [turn @ np.array([x, y, 0.035]) for x, y in line]
    pts.append(pts[0])
    d.add(tube(pts, 0.0055, sides=5), "#a28ef0")


def apple_chip(d, at, size, turn):
    wavy = [(x * (1 + 0.04 * math.sin(9 * a)), y * (1 + 0.04 * math.sin(9 * a)))
            for (x, y), a in zip(circle(size, 60, 0.96), np.linspace(0, 2 * math.pi, 60, endpoint=False))]
    v, f, rim = pillow(wavy, 0.016, 0.007, inner=12)

    def paint(v_, r):
        rr = np.hypot(v_[:, 0], v_[:, 1]) / size
        out = mix(lin("#fff4d6"), lin("#f3d590"), np.clip(rr, 0, 1) ** 1.5)
        out[np.abs(rr - 0.6) < 0.04] = lin("#ecc27a")
        out[((r > 0.1) & (r < 0.9)) | (rr > 0.9)] = lin("#d8343b")
        a = np.arctan2(v_[:, 1], v_[:, 0])
        out[(rr < 0.34) & (np.abs(np.cos(2.5 * a)) * 0.34 > rr)] = lin("#e8cf96")
        out[(rr < 0.24) & (rr > 0.12) & (np.cos(5 * a) > 0.8)] = lin("#6b3a1e")
        return out
    d.add((v, f, rim), paint, at=at, turn=turn, local=True)


def apple_chips(d):
    for (x, y, z, a) in [(-0.07, 0.05, -0.02, 0.2), (0.07, 0.04, -0.01, -0.2), (-0.04, -0.06, 0.01, 0.1), (0.06, -0.07, 0.02, -0.1)]:
        apple_chip(d, (x, y, z), 0.085, rz(a) @ rx(0.15 * (1 if x > 0 else -1)))
    basil(d, (0.02, 0.1, 0.04), 0.05, turn=rx(1.2))


def yogurt_bites(d):
    parfait_glass(d, 0.15, 0.08, bottom=-0.04, foot=-0.13, contents=[(0.075, "#f1ecff")])

    def bite(v, _):
        out = np.tile(lin("#fdfbff"), (len(v), 1))
        out[d.rng.random(len(v)) < 0.08] = lin("#b48ae6")
        return out
    for (x, y, z) in [(-0.055, 0.1, 0.035), (0.055, 0.1, 0.04), (0.0, 0.1, -0.05), (0.0, 0.15, 0.01)]:
        d.add(ellipsoid((0.05,) * 3, rings=10, segments=16), bite, at=(x, y, z))
        for k in range(4):
            a = k * 1.7 + x * 30
            d.add(ellipsoid((0.011, 0.008, 0.01), rings=4, segments=6, shape=lambda th: 1 + 0.3 * math.sin(3 * th)), "#9256cc",
                  at=(x + 0.022 * math.cos(a), y + 0.045, z + 0.022 * math.sin(a)))
    blueberries(d, [(0.08, 0.13, -0.02), (-0.075, 0.135, -0.03)], size=0.024)
    mint(d, (-0.03, 0.19, -0.03), 0.05)
    check_emblem(d, (0, 0.0, 0.14), 0.04, turn=rx(-0.35))


def bowtie(d, at, size, turn):
    bow = [(-1, -0.7), (-0.5, -0.5), (0, -0.18), (0.5, -0.5), (1, -0.7), (1.05, 0), (1, 0.7), (0.5, 0.5), (0, 0.18), (-0.5, 0.5),
           (-1, 0.7), (-1.05, 0)]
    v, f, _ = pillow(smooth_outline([(x * size, y * size) for x, y in bow], 48), size * 0.22, size * 0.09, inner=4)
    v[:, 2] += np.cos(v[:, 0] / size * 1.6) * size * 0.18
    d.add((v, f), lambda v_, _r: mix(lin("#f9d468"), lin("#e3a03a"), (np.abs(np.sin(v_[:, 0] / size * 10)) > 0.8) * 0.5
                                        + (np.abs(v_[:, 0]) < size * 0.16) * 0.45),
          at=at, turn=turn, local=True)


def bowtie_pasta(d):
    bowl(d, 0.19, 0.14, GLASS, GLASS, GLASS_RIM, contents=[(0.06, "#f2c058")])
    surface(d, 0.165, 0.04, "#f4c45a", bumps=0.03)
    for k in range(20):
        a = k * 2.4
        r = 0.14 * math.sqrt((k + 0.5) / 20)
        bowtie(d, (r * math.cos(a), 0.09 + 0.035 * (1 - r / 0.14), r * math.sin(a)), 0.05, ry(a * 1.7) @ rx(-1.45 + 0.35 * math.sin(k)))
    for (x, z) in [(-0.06, 0.07), (0.08, 0.04), (0.0, -0.07), (-0.08, -0.03)]:
        tomato_half(d, (x, 0.125, z), 0.03, turn=rx(-0.5) @ ry(x * 10))
    shreds(d, (0, 0, 0), 0.08, 16, "#fffbe8", 0.14, length=0.03, thickness=0.004)
    basil(d, (0.02, 0.135, 0.0), 0.04)
    check_emblem(d, (0, -0.02, 0.19), 0.045, turn=rx(-0.3), colour="#ffffff")


def veggie_rice_bowl(d):
    bowl(d, 0.19, 0.14, "#fbfaff", "#fbfaff", LAVENDER)
    rice(d, (0, 0, 0), (0.16, 0.075, 0.16), y=0.035)
    grains(d, (-0.02, 0, 0.05), (0.1, 0.07, 0.09), 0.035, 80)
    broccoli(d, (-0.07, 0.085, -0.04), 0.05)
    broccoli(d, (-0.025, 0.09, -0.085), 0.045)
    broccoli(d, (-0.11, 0.075, 0.01), 0.04)

    def roasted(v, _):
        return mix(lin("#f39a32"), lin("#8a4a1a"), (d.rng.random(len(v)) < 0.18) * 0.9)
    for k in range(7):
        a, r = k * 2.4, 0.032 * math.sqrt(k + 0.5)
        d.add(box((0.03, 0.026, 0.03), 0.011), roasted, at=(0.06 + r * math.cos(a), 0.115, -0.04 + r * math.sin(a)),
              turn=ry(k) @ rx(0.4 * math.sin(k)))
    shreds(d, (0.07, 0, 0.06), 0.05, 34, "#8a3b9c", 0.11, length=0.05, thickness=0.0065, rise=0.025)
    flecks(d, (0, 0, 0), 0.12, 14, "#fff4d8", 0.12, size=0.005)
    check_emblem(d, (0, -0.02, 0.185), 0.05, turn=rx(-0.3))


def potato_gratin(d):
    ramekin(d, 0.18, 0.13, LAVENDER, "#b7acf6", count=22)

    def bubbly(v, _):
        spots = np.sin(v[:, 0] * 75) * np.sin(v[:, 2] * 75) + 0.3 * np.sin(v[:, 0] * 31 + v[:, 2] * 17)
        return mix(lin("#f8d066"), lin("#b8611f"), np.clip(spots * 1.4 - 0.2, 0, 1))
    surface(d, 0.17, 0.05, bubbly, bumps=0.025)
    flecks(d, (0, 0, 0), 0.12, 14, "#4f9a45", 0.09, size=0.006)
    check_emblem(d, (0, -0.0, 0.185), 0.05, turn=rx(-0.15), colour="#ffffff")


def daisy_pancakes(d):
    leaf_plate(d, 0.42, 0.32, y=-0.005)
    shape = scallops(5, 0.16)
    seams = []
    top = pancake_stack(d, 4, 0.115, 0.042, y0=0.008, shape=shape, seams=seams)
    syrup(d, top, 0.095, "#e7a22e", drips=5, shape=shape, side=0.108, lengths=(0.03, 0.13), seams=seams)
    daisy(d, (0, top + 0.016, 0), 0.06)
    daisy(d, (-0.13, 0.02, 0.09), 0.04, turn=rx(-0.2))
    blueberries(d, [(-0.09, 0.025, 0.13)])


def bramble_porridge(d):
    wooden_bowl(d, 0.19, 0.14)
    surface(d, 0.165, 0.045, d.speckle("#e6c3a8", 0.08), bumps=0.018)
    granola(d, (0, 0, 0), 0.12, 16, 0.088, colour="#e8c48a", size=0.012)
    drupe(d, (-0.04, 0.115, -0.01), 0.034, "#2a1733")
    drupe(d, (0.045, 0.11, 0.03), 0.032, "#e23f5f", long=1.15)
    mint(d, (0.0, 0.15, -0.06), 0.075)


def honey_toast(d):
    # A slice of toast held up: golden face, crust round the edges, a pat of butter melting into a pool of honey
    # that runs down the face and drips off the bottom.
    outline = rounded_rect(0.13, 0.14, 0.035, steps=6)
    bread(d, outline, 0.06, face="#f8d99a", toast="#e0a050", crust="#ad6026")
    front = 0.03
    pool = smooth_outline([(-0.085, 0.02), (-0.02, -0.01), (0.06, 0.005), (0.095, 0.06), (0.06, 0.11), (-0.03, 0.115),
                           (-0.095, 0.08)], 60)
    pv, pf, _ = pillow(pool, 0.012, 0.005, centre=(0.0, 0.06))
    d.add((pv, pf), "#f29a12", at=(0, 0, front + 0.003), gloss=True)
    for x, top, length in [(-0.07, 0.03, 0.07), (-0.02, 0.0, 0.17), (0.04, 0.01, 0.1), (0.08, 0.04, 0.15)]:
        pts = [(x, top, front + 0.006), (x + 0.004, top - length * 0.5, front + 0.006), (x, top - length, front + 0.006)]
        if top - length < -0.13:
            pts += [(x, -0.145, front - 0.01), (x, -0.155, front - 0.03)]
        d.add(tube(pts, lambda t: 0.011 + 0.012 * t ** 5, sides=8, samples=14), "#f29a12", gloss=True)
    d.add(box((0.04, 0.034, 0.022), 0.01), "#fff0b0", at=(-0.005, 0.06, front + 0.025), turn=rz(0.25) @ rx(-0.2), gloss=True)
    d.add(box((0.03, 0.026, 0.006), 0.005), "#ffe48a", at=(0.0, 0.05, front + 0.007), turn=rz(0.25), gloss=True)
    daisy(d, (0.085, 0.11, front + 0.012), 0.045, turn=rx(math.pi / 2))


def garden_pea_soup(d):
    cup(d, 0.145, 0.13, "#fbf4e6", "#fbf4e6", "#a9cf7a", handle=False, flare=0.3)
    leaf_band(d, 0.137, -0.015, "#9cc96c", count=9, size=0.05, gloss=True)
    surface(d, 0.13, 0.04, "#8cc63f", bumps=0.006)
    swirl(d, 0.07, 0.055, "#f4f8e0", turns=1.0, thickness=0.008)
    for k in range(7):
        a, r = k * 2.4, 0.06 * math.sqrt((k + 0.5) / 7)
        d.add(ellipsoid((0.014,) * 3, rings=6, segments=8), "#5cb53c", at=(r * math.cos(a) - 0.02, 0.06, r * math.sin(a) + 0.01), gloss=True)
    daisy(d, (0.035, 0.065, -0.01), 0.045)


def leaf_ravioli(d):
    leaf_plate(d, 0.42, 0.32, y=-0.005)
    for (x, z, a) in [(-0.065, 0.035, 0.2), (0.065, 0.055, -0.3), (0.0, -0.065, 0.8)]:
        v, f, rim = pillow(crimped_square(0.065, 0.05), 0.04, 0.016, inner=6)

        def paint(v_, r):
            edge = np.hypot(v_[:, 0], v_[:, 1]) > 0.052
            return mix(lin("#f8db7c"), lin("#e2ac45"), edge * 0.8 + (r < 0.9) * 0.2)
        d.add((v, f, rim), paint, at=(x, 0.03, z), turn=rx(-math.pi / 2) @ rz(a), local=True)
        d.add(ellipsoid((0.042, 0.02, 0.042), rings=8, segments=14), "#f8d978", at=(x, 0.05, z))
        flecks(d, (x, 0, z), 0.04, 14, "#3d8f3a", 0.068, size=0.004)
    for k in range(3):
        lv, lf, _ = pillow(leaf_outline(0.1, 0.04), 0.008, 0.004)
        d.add((lv, lf), "#6f9653", at=(0.11 - 0.11 * k, 0.05, -0.04 + 0.06 * k), turn=rx(-1.3) @ rz(0.5 + k))


def picnic_tart(d):
    tilt = rx(0.65)
    v, f = lathe([(0, -0.05), (0.125, -0.05), (0.145, -0.04), (0.155, 0.0), (0.155, 0.025), (0.14, 0.03), (0.13, 0.0), (0, 0.0)], 60,
                 shape=flutes(22, 0.04))
    d.add((v, f), lambda v_, _: mix(lin("#c98534"), lin("#f0bd6a"), np.clip((v_[:, 1] + 0.05) / 0.08, 0, 1)) *
          (0.92 + 0.14 * d.rng.random(len(v_)))[:, None], turn=tilt)
    d.add(lathe([(0, 0.0), (0.13, 0.0), (0.13, 0.014), (0, 0.022)], 36), "#fff6e2", turn=tilt)
    strawberry(d, tilt @ np.array([0.0, 0.05, -0.02]), 0.045, turn=tilt @ rz(0.2))
    strawberry(d, tilt @ np.array([0.07, 0.04, 0.0]), 0.036, turn=tilt @ rz(-0.6))
    drupe(d, tilt @ np.array([-0.07, 0.04, 0.0]), 0.026, "#e23f5f", long=1.1)
    drupe(d, tilt @ np.array([-0.03, 0.04, 0.07]), 0.024, "#2a1733")
    blueberries(d, [tilt @ np.array(p) for p in [(0.05, 0.035, 0.07), (-0.08, 0.035, -0.06), (0.0, 0.035, -0.08), (0.09, 0.035, -0.06)]])
    daisy(d, tilt @ np.array([0.03, 0.06, 0.05]), 0.04, turn=tilt)
    for side in (1, -1):
        lv, lf, _ = pillow(leaf_outline(0.06, 0.03), 0.006, 0.003)
        d.add((lv, lf), "#4fa046", at=tilt @ np.array([side * 0.03, 0.06, -0.07]), turn=tilt @ rx(-0.6) @ rz(side * 0.6))


def acorn_biscuit(d):
    body = lathe([(0, -0.16)] + [(0.11 * math.sin(a) * (0.85 + 0.15 * math.sin(a)), -0.16 + 0.17 * (1 - math.cos(a))) for a in np.linspace(0.25, math.pi / 2, 8)]
                 + [(0.11, 0.03), (0, 0.03)], 36)

    def scored(v_, _):
        a = np.arctan2(v_[:, 2], v_[:, 0])
        out = mix(lin("#eeb05e"), lin("#c9803a"), np.clip((-v_[:, 1] - 0.06) / 0.1, 0, 1) * 0.6)
        out[np.abs(np.sin(a * 4)) < 0.1] = lin("#c47b36")
        return out * (0.93 + 0.12 * d.rng.random(len(v_)))[:, None]
    d.add(body, scored, turn=rx(0.25))
    cap = lathe([(0, 0.0), (0.13, 0.0), (0.138, 0.018), (0.12, 0.055), (0.06, 0.082), (0, 0.088)], 36)
    d.add(cap, "#5a2c16", at=(0, 0.01, 0), turn=rx(0.25), gloss=True)
    for k in range(18):
        a = k * 2.4
        r = 0.105 * math.sqrt((k + 0.5) / 18)
        p = rx(0.25) @ np.array([r * math.cos(a), 0.01 + 0.088 * (1 - (r / 0.13) ** 2) + 0.004, r * math.sin(a)])
        d.add(box((0.011, 0.008, 0.01), 0.003), "#f0c070", at=p, turn=ry(a))
    d.add(tube([rx(0.25) @ np.array(p) for p in [(0, 0.09, 0.0), (0.01, 0.12, 0.0), (0.03, 0.135, 0.0)]], 0.013, sides=6), "#6b3a1e")


def berry_basket(d):
    def weave(v, _):
        a = np.arctan2(v[:, 2], v[:, 0])
        cross = (np.sin(a * 14) > 0) ^ (np.sin(v[:, 1] * 80) > 0)
        return mix(lin("#d79a52"), lin("#a86c34"), cross * 0.7)
    bowl(d, 0.14, 0.13, "#9a6430", "#c98c4a", "#b07840", foot=False, gloss=False)
    d.meshes["food"][2][-1] = weave(d.meshes["food"][0][-1], None)
    d.add(torus(0.142, 0.013, 40, 8), "#b07840", at=(0, 0.065, 0))
    handle = [(0.13 * math.cos(a), 0.06 + 0.16 * math.sin(a), 0) for a in np.linspace(0, math.pi, 14)]
    d.add(tube(handle, 0.013, sides=8, samples=30), "#c08848")
    d.add(tube([(p[0], p[1], 0.012 * math.sin(i)) for i, p in enumerate(handle)], 0.007, sides=6, samples=30), "#9a6430")
    d.add(ellipsoid((0.12, 0.035, 0.12), rings=6, segments=20), "#7a3d4a", at=(0, 0.07, 0))
    strawberry(d, (-0.05, 0.13, 0.03), 0.055, turn=rz(0.5))
    drupe(d, (0.05, 0.12, 0.01), 0.034, "#2a1733")
    drupe(d, (0.0, 0.105, -0.05), 0.03, "#e23f5f", long=1.1)
    blueberries(d, [(-0.005, 0.105, 0.08), (0.045, 0.1, 0.075), (-0.085, 0.1, -0.02), (0.09, 0.095, -0.03)], size=0.025)
    daisy(d, (0.01, 0.125, 0.06), 0.042, turn=rx(-0.5))
    for side in (1, -1):
        lv, lf, _ = pillow(leaf_outline(0.065, 0.032), 0.006, 0.003)
        d.add((lv, lf), "#4fa046", at=(side * 0.075, 0.12, -0.05), turn=rx(-0.4) @ rz(side * 0.7))


def flower_crackers(d):
    for (x, y, z, a) in [(-0.06, -0.05, -0.02, 0.2), (0.07, -0.04, 0.0, -0.3), (0.0, 0.06, 0.02, 0.05)]:
        v, f, rim = pillow(flower(0.095, 5, 0.32), 0.036, 0.013, inner=8)
        paint = cracker_paint(d, "#f0c46e", "#c88934", spacing=0.03)

        def centred(v_, r, paint=paint):
            out = paint(v_, r)
            out[(np.hypot(v_[:, 0], v_[:, 1]) < 0.02) & (r > 0.97)] = lin("#b8792c")
            return out
        d.add((v, f, rim), centred, at=(x, y, z), turn=rz(a) @ rx(-0.1))


def mushroom_pot_pie(d):
    ramekin(d, 0.165, 0.13, "#fbf4e6", "#fbf4e6", count=18, depth=0.025)
    leaf_band(d, 0.168, -0.02, "#9cc96c", count=9, size=0.05, gloss=True)
    d.add(ellipsoid((0.185, 0.085, 0.185), rings=14, segments=48, shape=lambda th: 1 + 0.035 * math.sin(14 * th)),
          lambda v, _: mix(lin("#f6c76c"), lin("#c06d24"), np.clip((v[:, 1] - 0.07) / 0.06, 0, 1) * 0.6
                           + (np.sin(v[:, 0] * 60) * np.sin(v[:, 2] * 60) > 0.6) * 0.3
                           + (np.hypot(v[:, 0], v[:, 2]) > 0.165) * 0.35) * (0.93 + 0.12 * d.rng.random(len(v)))[:, None],
          at=(0, 0.045, 0))
    for side in (1, -1):
        lv, lf, _ = pillow(leaf_outline(0.08, 0.04), 0.012, 0.005)
        d.add((lv, lf), "#e09a42", at=(side * 0.035, 0.128, 0.0), turn=rx(-1.3) @ rz(side * 0.6))
    sprig(d, (0.0, 0.14, 0.0), 0.08, turn=ry(0.4))


def pumpkin_risotto(d):
    wooden_bowl(d, 0.19, 0.14)
    surface(d, 0.165, 0.045, "#f6c75a", bumps=0.025)
    grains(d, (0, 0, 0), (0.15, 0.05, 0.15), 0.04, 130, colour="#fbe08a", size=0.012)
    cubes(d, (0, 0, 0), 0.11, 8, ["#f08a24", "#ff9f3a"], size=0.026, y=0.085)
    for k in range(8):
        a, r = k * 2.4 + 1, 0.12 * math.sqrt((k + 0.5) / 8)
        d.add(ellipsoid((0.012,) * 3, rings=5, segments=8), "#64b844", at=(r * math.cos(a), 0.093, r * math.sin(a)), gloss=True)
    sprig(d, (0.0, 0.11, 0.0), 0.07, turn=ry(0.8))


def root_veg_stew(d):
    wooden_bowl(d, 0.19, 0.15, inside="#a85a2c")
    for side in (1, -1):
        d.add(torus(0.032, 0.012, 16, 8), WOOD, at=(side * 0.205, 0.035, 0), turn=rz(math.pi / 2))
    surface(d, 0.17, 0.045, "#b8461f", bumps=0.008)
    cubes(d, (0, 0, 0.01), 0.12, 10, ["#f28a2c", "#f3d27a", "#9b2d4a", "#e66a1c"], size=0.03, y=0.06)
    for k in range(6):
        a, r = k * 2.4 + 0.5, 0.11 * math.sqrt((k + 0.5) / 6)
        d.add(ellipsoid((0.011,) * 3, rings=5, segments=8), "#5cad3c", at=(r * math.cos(a), 0.085, r * math.sin(a)), gloss=True)
    sprig(d, (0.0, 0.1, 0.0), 0.075, turn=ry(-0.6))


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
