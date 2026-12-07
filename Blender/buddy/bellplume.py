"""Bellplume, the magical idol: a body without ear-wings or tuft, two translucent gold chime plumes on top instead,
pink hair fading to peach and gold with soft side-swept bangs, high twin tails falling into full spiral curls, tied
with mulberry bows and little gold bells; a mulberry capelet in two scalloped tiers with gold piping, a gold bell at
the collar between two pearls and a coral ribbon bow whose long tails cascade down one side; a cream dress with a
scalloped mulberry over-layer, a gold flourish and a peach under-layer peeping out under the hem. Also the brass
bell mic it sings into and the music notes that float up around it. Built in model space (x to the character's
left, y up, z towards the face) on the classic skeleton."""

import math

import bpy
import numpy as np

from . import anatomy, materials
from .sdf import Body
from .shapes import OutfitShapes, normal

HEAD_CENTRE = np.array([0.0, 1.25, 0.0])
TORSO_CENTRE = np.array([0.0, 0.47, 0.0])
# Where the left twin tail is tied, high on the side of the head (the right one mirrors it), and the arch the whole
# tail follows: up and out from the bow, over and down past the face.
PIGTAIL_ROOT = (0.50, 1.64, -0.12)
PIGTAIL_ARCH = [PIGTAIL_ROOT, (0.74, 1.80, -0.17), (1.00, 1.74, -0.22), (1.18, 1.50, -0.24), (1.26, 1.12, -0.22)]
# The whole tail is corkscrew ringlets, bunched at the bow and falling all the way to the floor: (how far the lock
# sits from the middle of the arch, where it ends, how far round the coil starts, turns, how wide the coil is, how
# wide the lock is). Each lock is a flat band wound round so its turns touch, like a real ringlet, narrowing to a
# curled point.
RINGLETS = [((0.07, 0.00, -0.09), (1.44, 0.28, -0.20), 0.0, 7.0, 0.12, 0.155),
            ((-0.04, 0.02, -0.21), (1.12, 0.34, -0.42), 2.1, 6.6, 0.115, 0.15),
            ((0.04, -0.02, 0.10), (1.27, 0.42, 0.06), 4.0, 6.2, 0.11, 0.145),
            ((-0.13, -0.03, -0.01), (0.88, 0.52, -0.12), 1.0, 5.6, 0.105, 0.14),
            ((0.10, 0.05, 0.00), (1.36, 0.36, -0.06), 5.2, 6.8, 0.105, 0.14)]
# Bangs: (angle round the head from the front, degrees; how far down from the crown each lock reaches, degrees;
# width; how far its tip turns round the head). Many soft pointed locks, sweeping from a part over the left eye
# across to the right.
BANGS = [(52, 74, 0.30, -18), (34, 80, 0.34, -22), (15, 84, 0.36, -24), (-5, 86, 0.36, -22), (-25, 87, 0.34, -18),
         (-44, 91, 0.30, -12), (-60, 99, 0.28, -6)]
# Long locks either side of the face, ending in a small ringlet at the shoulder.
SIDE_LOCKS = [(64, 124, 0.30, -10), (-66, 124, 0.30, 10)]
TOP_RADII = (0.352, 0.39, 0.315)
SKIRT_WAIST, SKIRT_HEM = 0.465, 0.20
PEPLUM_HEM = 0.40
CAPE_TOP = 0.80
SCALLOPS = 12


def mirror(p):
    return (-p[0], p[1], p[2])


def _smooth(points, samples):
    """Points along a Catmull-Rom curve through `points` (the ends doubled)."""
    points = [np.asarray(p, dtype=np.float64) for p in points]
    if len(points) == 2:
        return np.array([points[0] + (points[1] - points[0]) * k / samples for k in range(samples + 1)])
    padded = [points[0]] + points + [points[-1]]
    curve = []
    for index in range(samples + 1):
        u = index / samples * (len(points) - 1)
        k = min(int(u), len(points) - 2)
        f = u - k
        p0, p1, p2, p3 = padded[k], padded[k + 1], padded[k + 2], padded[k + 3]
        curve.append(0.5 * (2 * p1 + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f
                            + (-p0 + 3 * p1 - 3 * p2 + p3) * f * f * f))
    return np.array(curve)


def scallop(phi, count, depth):
    """How far a scalloped edge drops below its line at an angle round the body: round bumps hanging down."""
    return depth * abs(math.sin(count * phi / 2)) ** 0.55


class BellplumeOutfit(OutfitShapes):
    def __init__(self, character, cell=0.02):
        self.character = character
        self.collection = character.collection
        self.skin = character.build_skin(cell, anatomy.body(ears=False, tuft=None), "BellplumeSkin")
        self._head = Body([shape for shape in anatomy.body(ears=False).shapes if shape.bone in ("head", "torso")], anatomy.BONES)
        self.hair_material = materials.solid("BellHair", materials.BELL_HAIR_PINK, materials.HAIR)
        self.mulberry = materials.soft("BellMulberry", materials.BELL_MULBERRY, roughness=0.45, sheen=0.5)
        self.cream = materials.soft("BellCream", materials.BELL_CREAM, roughness=0.5, sheen=0.4, subsurface=0.2)
        self.coral = materials.soft("BellCoral", materials.BELL_CORAL, roughness=0.4, sheen=0.6)
        self.peach = materials.soft("BellPeach", materials.BELL_PEACH, roughness=0.45, sheen=0.5)
        self.brass = materials.gold("BellGold", materials.BELL_GOLD)
        self.pearl = materials.glossy("BellPearl", materials.BELL_PEARL, coat=1.0)
        self.plume_material = materials.solid("BellPlume", materials.BELL_PLUME, materials.FILM, emission=True)
        self.hair = self._build_hair()
        self.bangs = self._build_bangs()
        self.pigtails = {side: self._build_pigtail(side) for side in (1, -1)}
        self.bows, self.bow_bells, self.bow_pearls = self._build_bows()
        self.plumes = self._build_plumes()
        self.top = self._build_top()
        self.cape, self.cape_piping = self._build_cape()
        self.collar_bell, self.collar_pearls = self._build_collar_bell()
        self.ribbon = self._build_ribbon()
        self.skirt, self.peplum, self.peplum_piping, self.underskirt = self._build_skirt()
        self.flourish = self._build_flourish()
        self.mics = {side: self._build_mic(side) for side in (1, -1)}
        self.prop_note = self._build_note(beamed=False)
        self.prop_notes = self._build_note(beamed=True)
        for obj in [self.hair] + self.bangs + self.bows + self.bow_bells + self.bow_pearls + list(self.pigtails.values()):
            bpy.context.view_layer.update()
            self.character.attach(obj, "head")
        for obj in self.plumes:
            bpy.context.view_layer.update()
            self.character.attach(obj, "tuftLow")
        for obj in ([self.top, self.cape_piping, self.collar_bell, self.ribbon, self.skirt, self.peplum, self.peplum_piping,
                     self.underskirt, self.flourish] + self.cape + self.collar_pearls):
            bpy.context.view_layer.update()
            self.character.attach(obj, "torso")

    def worn(self):
        """Everything on the body that casts the soft shadow in its creases."""
        return ([self.hair, self.skirt, self.peplum, self.underskirt, self.ribbon] + self.bangs
                + list(self.pigtails.values()) + self.bows)

    # ---- head ----------------------------------------------------------------------------

    def _head_surface(self, directions):
        """How far from the middle of the head the head's surface is along each direction (rays from HEAD_CENTRE)."""
        steps = np.linspace(0.0, 1.4, 160)
        points = HEAD_CENTRE[None, None, :] + directions[:, None, :] * steps[None, :, None]
        inside = self._head.distance(points.reshape(-1, 3).astype(np.float32)).reshape(len(directions), len(steps)) < 0
        # The first step outside, for every ray.
        first = np.argmax(~inside, axis=1)
        low, high = steps[np.maximum(first - 1, 0)], steps[first]
        for _ in range(18):
            middle = (low + high) / 2
            outside = self._head.distance((HEAD_CENTRE + directions * middle[:, None]).astype(np.float32)) >= 0
            high = np.where(outside, middle, high)
            low = np.where(outside, low, middle)
        return (low + high) / 2

    def _surface_out(self, x, y, lift):
        """A point on the front of the head and body at x, y, lifted off it along its normal."""
        p = self._head.surface_point(x, y)
        h = 0.01
        offsets = np.array([[h, 0, 0], [-h, 0, 0], [0, h, 0], [0, -h, 0], [0, 0, h], [0, 0, -h]], dtype=np.float32)
        d = self._head.distance(p + offsets)
        n = normal([d[0] - d[1], d[2] - d[3], d[4] - d[5]])
        return np.asarray(p, dtype=np.float64) + n * lift

    @staticmethod
    def hairline(phi):
        """How far down from the crown the hair reaches (degrees from straight up) at an angle round the head
        (degrees from the front, positive to the character's left): high over the forehead, where the bangs lie over
        it, down to the cheeks either side of the face, lower at the back."""
        a = abs(phi)
        reach = 64 + 58 * (1 - math.cos(math.radians(a))) / 2
        reach += 23 * max(0.0, 1 - abs(a - 76) / 15) ** 1.6
        return reach

    def _build_hair(self):
        """A shell of hair over the top and back of the head, sitting a little off the skin."""
        rows, columns = 36, 160
        directions, reach = [], []
        for i in range(rows + 1):
            for j in range(columns + 1):
                phi = -180 + 360 * j / columns
                theta = math.radians(self.hairline(phi) * i / rows)
                directions.append((math.sin(theta) * math.sin(math.radians(phi)), math.cos(theta),
                                   math.sin(theta) * math.cos(math.radians(phi))))
                reach.append(i / rows)
        directions = np.array(directions)
        reach = np.array(reach)
        distance = self._head_surface(directions)
        # Fuller on the crown, hugging the face at the hairline; shallow channels between locks.
        phis = np.tile(np.linspace(-math.pi, math.pi, columns + 1), rows + 1)
        lift = 0.014 + 0.05 * (1 - reach ** 2.5) + 0.006 * np.abs(np.sin(phis * 9)) * reach
        vertices = HEAD_CENTRE + directions * (distance + lift)[:, None]
        _, faces = self._grid(rows, columns, lambda i, j: (0, 0, 0))
        hair = self._mesh("BellHair", vertices, faces, self.hair_material, merge=True)
        solid = hair.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = 0.022
        solid.offset = -1
        return hair

    def _direction(self, theta, phi):
        t, f = math.radians(theta), math.radians(phi)
        return np.array([math.sin(t) * math.sin(f), math.cos(t), math.sin(t) * math.cos(f)])

    def _head_normal(self, point):
        h = 0.01
        offsets = np.array([[h, 0, 0], [-h, 0, 0], [0, h, 0], [0, -h, 0], [0, 0, h], [0, 0, -h]], dtype=np.float32)
        d = self._head.distance((np.asarray(point) + offsets).astype(np.float32))
        return normal([d[0] - d[1], d[2] - d[3], d[4] - d[5]])

    def _lock(self, name, phi, reach, width, turn, start=40.0, root_lift=0.075, tip_lift=0.04):
        """One soft lock of hair lying on the head: from under the crown down to `reach` (degrees from the crown) at
        `phi` round the head, its tip sweeping `turn` degrees round; full, with a rounded tip and a soft groove."""
        steps = 9
        directions = np.array([self._direction(start + (reach - start) * k / (steps - 1), phi + turn * (k / (steps - 1)) ** 1.5)
                               for k in range(steps)])
        distance = self._head_surface(directions)
        points = [HEAD_CENTRE + d * (r + root_lift + (tip_lift - root_lift) * k / (steps - 1))
                  for k, (d, r) in enumerate(zip(directions, distance))]

        def radius(t):
            return width / 2 * (0.88 + 0.12 * math.sin(math.pi * min(1.0, t / 0.45))) * max(0.0, 1 - t ** 1.6) ** 0.6

        return self._sweep(name, points, radius, self.hair_material, depth=0.32, grooves=0.05, lobes=2, samples=36, ring=28,
                           facing=self._head_normal)

    def _build_bangs(self):
        """Soft side-swept locks across the forehead, and a long lock either side framing the face."""
        locks = [self._lock(f"Bang{index}", phi, reach, width, turn) for index, (phi, reach, width, turn) in enumerate(BANGS)]
        locks += [self._lock(f"SideLock{index}", phi, reach, width, turn, start=55.0, root_lift=0.07, tip_lift=0.05)
                  for index, (phi, reach, width, turn) in enumerate(SIDE_LOCKS)]
        # A small ringlet where each side lock ends, hanging to the shoulder.
        for index, (phi, reach, width, turn) in enumerate(SIDE_LOCKS):
            d = self._direction(reach - 6, phi + turn)
            tip = HEAD_CENTRE + d * (self._head_surface(d[None, :])[0] + 0.06)
            side = 1 if phi > 0 else -1
            locks.append(self._side_curl(f"SideCurl{index}", tip, tip + np.array([0.05 * side, -0.3, 0.02]),
                                       0.0 if side > 0 else math.pi, 1.6, 0.05, 0.085))
        return locks

    def _ringlet(self, name, spine, start, turns, coil, thickness):
        """A spiral curl wound round a smooth line through `spine` (a straight drop or a curve): a lock coiled round
        it, tight where it starts and narrowing as it falls."""
        line = _smooth(spine, 400)
        lengths = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
        # A frame carried along the line without twisting, so the coil winds evenly round a bend.
        tangents = np.array([normal(line[min(k + 1, len(line) - 1)] - line[max(k - 1, 0)]) for k in range(len(line))])
        u = normal(np.cross(tangents[0], [0, 0, 1.0]))
        frames = []
        for tangent in tangents:
            u = normal(u - tangent * np.dot(u, tangent))
            frames.append((u, np.cross(tangent, u)))
        count = int(turns * 14) + 2
        points = []
        for k in range(count):
            t = k / (count - 1)
            i = min(int(np.searchsorted(lengths, t * lengths[-1])), len(line) - 1)
            fu, fv = frames[i]
            angle = start + 2 * math.pi * turns * t
            r = coil * (1 - 0.3 * t) * min(1.0, 0.25 + t / 0.12)
            points.append(line[i] + (fu * math.cos(angle) + fv * math.sin(angle)) * r)

        def facing(point):
            # Out from the line the curl winds round.
            offsets = line - np.asarray(point)
            nearest = line[int(np.argmin(np.einsum("ij,ij->i", offsets, offsets)))]
            out = np.asarray(point) - nearest
            length = np.linalg.norm(out)
            return out / length if length > 1e-6 else frames[0][0]

        def radius(t):
            return thickness * min(1.0, 0.55 + t / 0.06) * (1 - 0.45 * t ** 1.2) * min(1.0, (1 - t) / 0.08) ** 0.7

        return self._sweep(name, points, radius, self.hair_material, depth=0.5, grooves=0.08, lobes=4, samples=int(turns * 60),
                           ring=24, facing=facing)

    def _side_curl(self, name, top, bottom, start, turns, coil, thickness):
        return self._ringlet(name, [top, bottom], start, turns, coil, thickness)

    def _build_pigtail(self, side):
        flip = (lambda p: p) if side > 0 else mirror
        name = "Pigtail" + ("Left" if side > 0 else "Right")
        curls = []
        for index, (offset, bottom, start, turns, coil, thickness) in enumerate(RINGLETS):
            # Bunched together at the bow, fanning out over the arch.
            spine = [np.array(point) + np.array(offset) * min(1.0, k / 2) for k, point in enumerate(PIGTAIL_ARCH)]
            spine.append(np.array(bottom))
            curls.append(self._ringlet(name + f"Curl{index}", [flip(p) for p in spine],
                                       start if side > 0 else math.pi - start, turns, coil, thickness))
        return self._join(name, curls)

    def pigtail_root(self, side):
        return np.array(PIGTAIL_ROOT if side > 0 else mirror(PIGTAIL_ROOT))

    def _bell(self, name, centre, axis, size):
        """A little gold bell hanging along `axis` (its mouth that way), a pearl clapper peeping out of the mouth."""
        axis = normal(axis)
        u = normal(np.cross(axis, [0, 0, 1.0]) if abs(axis[2]) < 0.9 else np.cross(axis, [1.0, 0, 0]))
        w = np.cross(u, axis)
        axes = np.stack([u, -axis, w], axis=1)

        def flare(unit):
            # Round at the crown, flaring out to a lip at the mouth.
            y = unit[1]
            k = 1 + 0.32 * max(0.0, -y) ** 1.5
            return np.array([unit[0] * k, max(y, -0.72), unit[2] * k])

        body = self._ellipsoid(name, np.asarray(centre), (size, size * 1.05, size), self.brass, axes=axes, shape=flare,
                               segments=24, rings=14)
        loop = self._ellipsoid(name + "Loop", np.asarray(centre) - axis * size * 1.05, (size * 0.3,) * 3, self.brass,
                               segments=12, rings=8)
        clapper = self._ellipsoid(name + "Pearl", np.asarray(centre) + axis * size * 0.85, (size * 0.32,) * 3, self.pearl,
                                  segments=14, rings=8)
        return self._join(name, [body, loop]), clapper

    def _build_bows(self):
        """A mulberry bow where each twin tail is tied, a gold bell hanging from its knot."""
        bows, bells, pearls = [], [], []
        for side in (1, -1):
            spot = normal(np.array([0.48 * side, 0.52, 0.2]))
            centre = HEAD_CENTRE + spot * (self._head_surface(spot[None, :])[0] + 0.15)
            out = normal(spot + np.array([0, 0.1, 0.8]))
            u = normal(np.cross([0, 1.0, 0], out))
            v = np.cross(out, u)
            pieces = [self._ellipsoid("BowKnot", centre, (0.075, 0.08, 0.065), self.mulberry, axes=np.stack([u, v, out], axis=1),
                                      segments=20, rings=10)]
            for s in (1, -1):
                lean = math.radians(18) * s
                lu = u * math.cos(lean) + v * math.sin(lean)
                lv = np.cross(out, lu)
                loop_centre = centre + lu * s * 0.19 + out * -0.025

                def pinch(unit, s=s):
                    # Narrow at the knot, round and full at the far end.
                    k = 0.55 + 0.45 * (unit[0] * s + 1) / 2
                    return np.array([unit[0], unit[1] * k, unit[2] * (0.6 + 0.4 * k)])

                pieces.append(self._ellipsoid("BowLoop", loop_centre, (0.18, 0.125, 0.06), self.mulberry,
                                              axes=np.stack([lu, lv, out], axis=1), shape=pinch, segments=24, rings=12))
                tail_end = centre + u * s * 0.09 - v * 0.19 + out * 0.0
                pieces.append(self._sweep("BowTail", [centre, (centre + tail_end) / 2 - u * s * 0.01, tail_end],
                                          lambda t: 0.05 * (1 - 0.3 * t) * min(1.0, (1 - t) / 0.08 + 0.4), self.mulberry,
                                          depth=0.35, samples=12, ring=14, facing=lambda p, out=out: out))
            bows.append(self._join("Bow", pieces))
            bell, pearl = self._bell("BowBell", centre - v * 0.11 + out * 0.07, -v + out * 0.15, 0.07)
            bells.append(bell)
            pearls.append(pearl)
        return bows, bells, pearls

    def _build_plumes(self):
        """Two translucent gold fins on top of the head where the tuft was, like sound waves rising: a tall one
        curling over at the tip, a smaller one beside it."""
        plumes = []
        for name, path, width in (("PlumeTall", [(0.0, 1.78, 0.0), (-0.05, 1.96, 0.0), (-0.04, 2.14, 0.0),
                                                 (0.04, 2.30, 0.0), (0.15, 2.36, 0.0), (0.21, 2.31, 0.0)], 0.13),
                                  ("PlumeSmall", [(0.06, 1.78, 0.0), (0.17, 1.92, 0.0), (0.27, 2.02, 0.0),
                                                  (0.35, 2.06, 0.0), (0.39, 2.02, 0.0)], 0.1),
                                  ("PlumeBack", [(-0.04, 1.78, -0.04), (-0.14, 1.90, -0.06), (-0.22, 2.00, -0.07),
                                                 (-0.28, 2.04, -0.07)], 0.07)):
            def radius(t, width=width):
                return width * (0.35 + 0.65 * math.sin(math.pi * min(1.0, 0.15 + t * 0.85) ** 0.75)) * min(1.0, (1 - t) / 0.12) ** 0.6

            plumes.append(self._sweep(name, path, radius, self.plume_material, depth=0.32, samples=40, ring=24))
        return plumes

    # ---- body ----------------------------------------------------------------------------

    def _top_point(self, y, phi, grow=0.0):
        """A point on the dress's bodice at height y, at an angle round the body (radians from the front)."""
        rx, ry, rz = (r + grow for r in TOP_RADII)
        k = max(0.0, 1 - ((y - TORSO_CENTRE[1]) / ry) ** 2) ** 0.5
        return np.array([rx * k * math.sin(phi), y, rz * k * math.cos(phi)])

    def _build_top(self):
        """The cream bodice, from under the chin to under the skirt."""
        rows, columns = 20, 96
        top_y, bottom_y = 0.80, 0.39
        vertices, faces = self._grid(rows, columns, lambda i, j: self._top_point(top_y + (bottom_y - top_y) * i / rows,
                                                                                 2 * math.pi * j / columns))
        top = self._mesh("BellTop", vertices, faces, self.cream, merge=True)
        solid = top.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = 0.015
        solid.offset = -1
        return top

    def _cape_point(self, y, phi, tier_hem, grow=0.0):
        """A point on the capelet: hugging the neck, flaring out over the shoulders towards its hem."""
        t = min(1.0, max(0.0, (CAPE_TOP - y) / (CAPE_TOP - 0.47)))
        rx = 0.26 + 0.29 * t ** 0.75 + grow
        rz = 0.25 + 0.17 * t ** 0.75 + grow
        # Fuller over the shoulders than at the front and back.
        rx *= 1 + 0.04 * math.sin(phi) ** 2
        return np.array([rx * math.sin(phi), y, rz * math.cos(phi)])

    def _cape_tier(self, name, hem, depth, grow):
        rows, columns = 12, 192
        hem_of = lambda phi: hem - scallop(phi, SCALLOPS, depth)

        def point(i, j):
            phi = 2 * math.pi * j / columns
            y = CAPE_TOP + (hem_of(phi) - CAPE_TOP) * i / rows
            return self._cape_point(y, phi, hem, grow)

        vertices, faces = self._grid(rows, columns, point)
        tier = self._mesh(name, vertices, faces, self.mulberry, merge=True)
        solid = tier.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = 0.02
        solid.offset = -1
        edge = [self._cape_point(hem_of(phi), phi, hem, grow + 0.004) for phi in np.linspace(0, 2 * math.pi, 241)[:-1]]
        return tier, edge

    def _build_cape(self):
        """The capelet: a long tier over the shoulders and a short one over it, each with scallops and gold piping."""
        low, low_edge = self._cape_tier("CapeLow", 0.56, 0.07, 0.0)
        high, high_edge = self._cape_tier("CapeHigh", 0.66, 0.05, 0.035)
        piping = self._join("CapePiping", [self._loop("CapePipingLow", low_edge, 0.022, self.brass),
                                          self._loop("CapePipingHigh", high_edge, 0.022, self.brass)])
        return [low, high], piping

    def _build_collar_bell(self):
        """A gold bell at the front of the collar, a pearl either side."""
        neck = self._cape_point(0.74, 0.0, 0.66, 0.06)
        bell, clapper = self._bell("CollarBell", neck + np.array([0, -0.03, 0.03]), [0, -1.0, 0.25], 0.06)
        pearls = [clapper]
        for side in (1, -1):
            spot = self._cape_point(0.745, 0.32 * side, 0.66, 0.06)
            pearls.append(self._ellipsoid("CollarPearl", spot, (0.03, 0.03, 0.03), self.pearl, segments=14, rings=8))
        return bell, pearls

    def _build_ribbon(self):
        """A coral bow on the left of the chest, its two long tails cascading down the side past the hem."""
        centre = self._cape_point(0.70, 0.62, 0.66, 0.08)
        out = normal(centre - TORSO_CENTRE + np.array([0, 0, 0.3]))
        u = normal(np.cross([0, 1.0, 0], out))
        v = np.cross(out, u)
        pieces = [self._ellipsoid("RibbonKnot", centre, (0.06, 0.065, 0.05), self.coral, axes=np.stack([u, v, out], axis=1),
                                  segments=20, rings=10)]
        for s in (1, -1):
            lean = math.radians(14) * s
            lu = u * math.cos(lean) + v * math.sin(lean)
            lv = np.cross(out, lu)
            pieces.append(self._ellipsoid("RibbonLoop", centre + lu * s * 0.14, (0.13, 0.09, 0.045), self.coral,
                                          axes=np.stack([lu, lv, out], axis=1), segments=24, rings=12))
        # The tails: wide flat ribbon falling past the hem, fluttering out to the side.
        for path in ([centre, (0.42, 0.56, 0.30), (0.52, 0.42, 0.30), (0.62, 0.28, 0.24), (0.72, 0.16, 0.14),
                      (0.82, 0.09, 0.02)],
                     [centre, (0.36, 0.55, 0.36), (0.44, 0.40, 0.42), (0.50, 0.27, 0.42), (0.55, 0.16, 0.38)]):
            def facing(p):
                return normal(np.array([p[0], 0.0, p[2]]) + np.array([0, 0, 0.2]))

            pieces.append(self._sweep("RibbonTail", path, lambda t: 0.065 * (1 + 0.15 * t) * min(1.0, (1 - t) / 0.04 + 0.3),
                                      self.coral, depth=0.16, samples=40, ring=18, facing=facing))
        return self._join("Ribbon", pieces)

    def _skirt_point(self, y, phi, grow=0.0, flare=0.0):
        """A point on the dress below the waist: a soft bell flaring towards the hem."""
        t = (SKIRT_WAIST - y) / (SKIRT_WAIST - SKIRT_HEM)
        rx = 0.365 + (0.16 + flare) * max(0.0, t) ** 0.85 + grow
        rz = 0.33 + (0.14 + flare) * max(0.0, t) ** 0.85 + grow
        wave = 1 + 0.02 * max(0.0, t) * math.cos(phi * SCALLOPS)
        return np.array([rx * wave * math.sin(phi), y, rz * wave * math.cos(phi)])

    def _layer(self, name, top, hem, depth, material, grow, flare=0.0):
        rows, columns = 14, 192

        def point(i, j):
            phi = 2 * math.pi * j / columns
            bottom = hem - scallop(phi + math.pi / SCALLOPS, SCALLOPS, depth)
            y = top + (bottom - top) * i / rows
            return self._skirt_point(y, phi, grow, flare)

        vertices, faces = self._grid(rows, columns, point)
        layer = self._mesh(name, vertices, faces, material, merge=True)
        solid = layer.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = 0.016
        solid.offset = -1
        return layer

    def _build_skirt(self):
        """The cream skirt with a scalloped hem, a mulberry over-layer with gold piping on top of it, and a peach
        under-layer showing below the hem."""
        skirt = self._layer("BellSkirt", SKIRT_WAIST, SKIRT_HEM, 0.035, self.cream, 0.0)
        under = self._layer("BellUnderskirt", 0.27, SKIRT_HEM - 0.045, 0.035, self.peach, -0.014)
        peplum = self._layer("BellPeplum", SKIRT_WAIST + 0.02, PEPLUM_HEM, 0.05, self.mulberry, 0.025, flare=0.03)
        edge = []
        for phi in np.linspace(0, 2 * math.pi, 241)[:-1]:
            y = PEPLUM_HEM - scallop(phi + math.pi / SCALLOPS, SCALLOPS, 0.05)
            edge.append(self._skirt_point(y, phi, 0.031, 0.03))
        piping = self._loop("PeplumPiping", edge, 0.02, self.brass)
        return skirt, peplum, piping, under

    def _build_flourish(self):
        """A little gold flourish on the front of the skirt: three petals rising from a dot."""
        pieces = []
        base = self._skirt_point(0.29, 0.0, 0.02)
        out = normal(np.array([0, 0.25, 1.0]))
        for angle, length, size in ((0.0, 0.055, 0.024), (0.75, 0.04, 0.019), (-0.75, 0.04, 0.019)):
            direction = np.array([math.sin(angle), math.cos(angle), 0.0])
            across = np.cross(out, direction)
            centre = base + direction * length
            pieces.append(self._ellipsoid("FlourishPetal", centre, (size * 0.6, length * 0.75, 0.012), self.brass,
                                          axes=np.stack([across, direction, out], axis=1), segments=16, rings=8))
        pieces.append(self._ellipsoid("FlourishDot", base - np.array([0, 0.02, 0]), (0.016, 0.016, 0.012), self.brass,
                                      segments=12, rings=8))
        return self._join("Flourish", pieces)

    # ---- things it holds and the notes ---------------------------------------------------

    def _build_mic(self, side):
        """The bell mic: a mulberry handle with a pearl at its end and a domed brass bell for a head, pointing forward
        out of the fist so it comes up in front of the face when the arm is raised."""
        grip_centre = np.array([anatomy.HAND[0] * side, anatomy.HAND[1], anatomy.HAND[2]])
        axis = normal([0.45 * side, -0.17, 0.88])
        across = normal(np.cross(axis, [0, 0, 1.0]))
        axes = np.stack([across, axis, np.cross(across, axis)], axis=1)
        handle = self._ellipsoid("MicHandle", grip_centre + axis * 0.07, (0.04, 0.19, 0.04), self.mulberry, axes=axes,
                                 segments=18, rings=12)
        pearl = self._ellipsoid("MicPearl", grip_centre - axis * 0.12, (0.045, 0.045, 0.045), self.pearl, segments=14, rings=8)

        def dome(unit):
            # A rounded head, flat underneath where it sits on its collar.
            return np.array([unit[0], max(unit[1], -0.45), unit[2]])

        head = self._ellipsoid("MicHead", grip_centre + axis * 0.38, (0.135, 0.13, 0.135), self.brass, axes=axes, shape=dome,
                               segments=26, rings=14)
        collar = self._ellipsoid("MicCollar", grip_centre + axis * 0.29, (0.08, 0.03, 0.08), self.brass, axes=axes,
                                 segments=20, rings=8)
        return {"handle": handle, "pearl": pearl, "head": self._join("MicHead", [head, collar])}

    def _build_note(self, beamed):
        """A music note lying flat (up is -z once stood up): one with a flag, or two joined by a beam."""
        def head(cx, cz):
            return [(cx + 0.15 * math.cos(a) * math.cos(-0.35) - 0.105 * math.sin(a) * math.sin(-0.35),
                     cz - (0.15 * math.cos(a) * math.sin(-0.35) + 0.105 * math.sin(a) * math.cos(-0.35)))
                    for a in np.linspace(0, 2 * math.pi, 24)[:-1]]

        def stem(x, bottom, top):
            return [(x - 0.024, -bottom), (x + 0.024, -bottom), (x + 0.024, -top), (x - 0.024, -top)]

        if not beamed:
            flag = [(0.155, -0.66), (0.155, -0.53), (0.25, -0.44), (0.33, -0.34), (0.36, -0.22), (0.31, -0.10),
                    (0.30, -0.20), (0.27, -0.33), (0.21, -0.43)]
            outlines = [head(0, 0), stem(0.13, 0.0, 0.66), flag]
            name = "PropNote"
        else:
            beam = [(0.105, -0.70), (0.505, -0.80), (0.505, -0.68), (0.105, -0.58)]
            outlines = [head(0, 0), head(0.40, -0.1), stem(0.13, 0.0, 0.69), stem(0.53, 0.1, 0.79), beam]
            name = "PropNotes"
        note = self._flat(name, outlines, materials.soft(name, (1, 1, 1, 1), roughness=0.5), thickness=0.07, bevel=0.016)
        # Centred on the origin (Blender y is the note's up).
        for vertex in note.data.vertices:
            vertex.co.x -= 0.2 if beamed else 0.12
            vertex.co.y -= 0.35 if beamed else 0.3
        return note
