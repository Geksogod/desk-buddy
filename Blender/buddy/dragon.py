"""The Vicious Dragon Prince: a body without ear-wings or tuft under a mop of spiky silver-white hair, two curved
obsidian horns ringed with gold, a spiked gold crown set with a big ruby, bat wings (ruby membrane on black bones, edged in gold) and
a ruby scaled tail with a gold spade; a layered mantle of black scales edged in gold over a crimson collar with a
ruby clasp, a long crimson cape trimmed with gold, and a brown leather seal pouch with a gold dragon on a crossbody
strap. Also what it holds: a parchment checklist scroll with a wax seal, a gold coin from its hoard and a dragon mug,
and the gold dragon on its laptop. Built in model space (x to the character's left, y up, z towards the face) on the classic
skeleton; the wings hang on the forest fairy's wing frames so they beat the same way."""

import math

import bmesh
import bpy
from mathutils.bvhtree import BVHTree
import numpy as np

from . import anatomy, materials, space
from .bellplume import BellplumeOutfit, _smooth
from .fairy import wing_matrix
from .sdf import Body
from .shapes import OutfitShapes, normal

HEAD_CENTRE = np.array([0.0, 1.25, 0.0])
SHOULDERS = {1: np.array([0.30, 0.56, 0.03]), -1: np.array([-0.30, 0.56, 0.03])}

# Bangs: (angle round the head from the front, degrees; how far down from the crown, degrees; width; how far the tip
# turns round the head). Chunky, messy and pointed: an under layer down to the brows over the eyes, longer between
# and beside them, and a puffier over layer swept the other way on top of it.
BANGS = [(74, 110, 0.42, 16), (54, 94, 0.46, -12), (33, 85, 0.46, 10), (13, 98, 0.48, -15), (-8, 87, 0.46, 12),
         (-29, 83, 0.46, -10), (-50, 92, 0.46, 12), (-70, 108, 0.42, -16)]
OVER_BANGS = [(44, 74, 0.42, 20), (2, 78, 0.46, -18), (-40, 73, 0.42, 20), (64, 88, 0.36, 18), (-62, 86, 0.36, -18)]
SIDE_LOCKS = [(84, 126, 0.34, 10), (-84, 126, 0.34, -10)]
# Locks radiating down the back from the crown, in two layers, pointed tips flicking out.
BACK_LOCKS = ([(phi, 116 + 9 * (k % 2), 0.52, (-1) ** k * 10) for k, phi in enumerate(range(96, 265, 19))]
              + [(phi, 94 + 8 * (k % 2), 0.46, (-1) ** k * 8) for k, phi in enumerate(range(104, 257, 22))])
# Fluffy clumps flaring out at the sides of the head, temple to nape, wider than the head like in the concept:
# (angle round, angle down from the crown, length, width, droop: how far the tip points down).
SIDE_SPIKES = [(80, 100, 0.34, 0.32, 0.5), (92, 88, 0.36, 0.32, 0.28), (100, 112, 0.38, 0.32, 0.8),
               (114, 96, 0.36, 0.30, 0.42), (128, 116, 0.32, 0.28, 0.9), (140, 86, 0.30, 0.28, 0.3),
               (154, 104, 0.28, 0.26, 0.6)]
# Locks standing up off the top of the head, behind the crown: bed head.
TOP_SPIKES = [(150, 0.0, 50, 0.26), (205, 4.0, 54, 0.26), (120, 6.0, 46, 0.22), (240, 6.0, 48, 0.22), (178, 2.0, 58, 0.26),
              (95, 10.0, 44, 0.2), (265, 10.0, 44, 0.2)]
# The horns, ram-like after the concept: out of the hair at the side of the head, sweeping out and back, curling up
# and round so the tip points in and forward.
HORN = [(0.36, 1.58, -0.02), (0.6, 1.68, -0.1), (0.8, 1.82, -0.15), (0.9, 2.0, -0.14), (0.86, 2.16, -0.08),
        (0.74, 2.25, 0.0), (0.64, 2.27, 0.06)]
# Where the gold bands sit along each horn (0 root, 1 tip): each a pair of thin rings.
HORN_BANDS = (0.24, 0.42, 0.6)
# The crown, after the concept, drawn flat: u across (-1...1, outer spike to outer spike), y up (0 at the point under the
# ruby, 1 at the tip of the middle spike). Its right half, from the top of the middle spike round to the point under it:
# down the ruby's frame, a side spike, the outer spike curling out, and the bottom edge sweeping up from the point.
CROWN_HALF = [(0.0, 1.0), (0.2, 0.54), (0.3, 0.56), (0.38, 0.62), (0.45, 0.78), (0.47, 0.62), (0.52, 0.5),
              (0.62, 0.55), (0.72, 0.63), (0.9, 0.82), (0.88, 0.66), (0.93, 0.5), (0.97, 0.36), (0.94, 0.22),
              (0.88, 0.11), (0.7, 0.15), (0.5, 0.14), (0.3, 0.09), (0.15, 0.045), (0.0, 0.0)]
CROWN_BOTTOM = [(0.0, 0.0), (0.15, 0.045), (0.3, 0.09), (0.5, 0.14), (0.7, 0.15), (1.2, 0.15)]
# The ruby's gold frame (a tall diamond from the middle spike's tip to the point), the gold band along the bottom, and
# the gold spikes; between them the obsidian shows through, a gold bead in each panel.
CROWN_FRAME = [(0.0, 1.0), (-0.25, 0.42), (0.0, 0.0), (0.25, 0.42)]
CROWN_BAND = [(0.12, 0.036), (0.3, 0.09), (0.5, 0.14), (0.7, 0.15), (0.88, 0.11), (0.95, 0.22), (0.7, 0.26),
              (0.5, 0.25), (0.3, 0.2), (0.18, 0.2)]
CROWN_SIDE_SPIKE = [(0.19, 0.56), (0.3, 0.56), (0.38, 0.62), (0.45, 0.78), (0.47, 0.62), (0.52, 0.5), (0.45, 0.44),
                    (0.28, 0.45)]
CROWN_OUTER_SPIKE = [(0.52, 0.5), (0.62, 0.55), (0.72, 0.63), (0.9, 0.82), (0.88, 0.66), (0.93, 0.5), (0.97, 0.36),
                     (0.94, 0.24), (0.86, 0.28), (0.78, 0.4), (0.62, 0.44)]
CROWN_BEADS = [(0.38, 0.32), (0.72, 0.33)]
CROWN_RUBY = (0.43, 0.13, 0.27)  # centre y, half width (u), half height (y), as fractions of the crown
CROWN_PHI = 72.0  # how far round the head the outer spikes reach, degrees
CROWN_HEIGHT = 0.48
CROWN_POINT_THETA = 46.0  # where the point under the ruby rests on the hair, degrees down from the top
CROWN_LEAN = 0.12  # how far it leans back, standing up off the hair
# The tail: from the small of the back, out behind to the character's right, curling up to the spade.
TAIL = [(0.0, 0.30, -0.20), (-0.15, 0.15, -0.42), (-0.48, 0.08, -0.5), (-0.82, 0.14, -0.42), (-1.02, 0.3, -0.3),
        (-1.08, 0.48, -0.2), (-1.04, 0.6, -0.14)]
# The scales on the tail: rows along it and columns round it, staggered, each a rounded scale pointing to the tip.
TAIL_SCALE_ROWS = 24
TAIL_SCALE_COLUMNS = 8
# The spade at the tip: an arrowhead with a ridge, its barbs sweeping back (right half, tip first; x across, y along).
TAIL_SPADE = [(0.0, 0.36), (0.035, 0.29), (0.075, 0.21), (0.12, 0.13), (0.165, 0.05), (0.205, -0.05), (0.15, -0.015),
              (0.1, 0.03), (0.055, 0.025), (0.034, -0.04)]
# The bat wing in its frame (x out along the span, y up): the wrist, the finger tips (top, middle, low) and the root.
WING_WRIST = (0.44, 0.34)
WING_TIPS = [(0.98, 0.66), (1.02, 0.14), (0.74, -0.24)]
WING_ROOT = (0.03, -0.07)
# How much bigger than that the wings are built, about their root (so they still meet the back at the same place).
WING_SCALE = 1.4
CAPE_TOP, CAPE_PHI = 0.58, (88.0, 272.0)
COLLAR = (0.745, 0.605)
POUCH_CENTRE = np.array([-0.16, 0.25, 0.30])
# A dragon's head in profile, facing left: snout, horn swept back, jaw. Unit size.
DRAGON_GLYPH = [(-1.0, 0.08), (-0.55, 0.28), (-0.18, 0.38), (0.05, 0.62), (0.38, 1.0), (0.28, 0.55), (0.58, 0.68),
                (0.9, 0.86), (0.64, 0.36), (0.78, 0.0), (0.52, -0.36), (0.58, -0.82), (0.14, -0.46), (-0.24, -0.22),
                (-0.58, -0.14), (-0.96, -0.12)]


def rx(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def ry(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rz(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def arm_turn(side, raise_, swing):
    """How the rig turns the arm on `side` for a pose's raise and swing (BuddyFigureRig.apply)."""
    return rx(-swing) @ rz(raise_ * side)


def hand_posed(side, raise_, swing):
    """Where the hand on `side` is in a pose."""
    hand = np.array([anatomy.HAND[0] * side, anatomy.HAND[1], anatomy.HAND[2]])
    return SHOULDERS[side] + arm_turn(side, raise_, swing) @ (hand - SHOULDERS[side])


# The poses the dragon's gestures hold its props in: (side, raise, swing). BuddyDragonGestures.swift uses the same.
SCROLL_HOLD = (1, 0.55, 0.75)
COIN_HOLD = (-1, -0.3, 2.0)
MUG_HOLD = (-1, -0.35, 1.25)


class DragonOutfit(OutfitShapes):
    _head_surface = BellplumeOutfit._head_surface
    _direction = BellplumeOutfit._direction
    _head_normal = BellplumeOutfit._head_normal
    _surface_out = BellplumeOutfit._surface_out
    hairline = staticmethod(BellplumeOutfit.hairline)

    def __init__(self, character, cell=0.02):
        self.character = character
        self.collection = character.collection
        self.skin = character.build_skin(cell, anatomy.body(ears=False, tuft=None), "DragonSkin")
        self._head = Body([shape for shape in anatomy.body(ears=False).shapes if shape.bone in ("head", "torso")], anatomy.BONES)
        self.hair_material = materials.solid("DragonHair", materials.DRAGON_SILVER, materials.HAIR)
        self.crimson = materials.soft("DragonCrimson", materials.DRAGON_CRIMSON, roughness=0.45, sheen=0.6)
        self.membrane = materials.soft("DragonWingRuby", materials.DRAGON_WING_RUBY, roughness=0.36)
        self.obsidian = materials.glossy("DragonObsidian", materials.DRAGON_OBSIDIAN, coat=0.8)
        self.gold = materials.gold("DragonGold", materials.DRAGON_GOLD)
        self.ruby = materials.glossy("DragonRuby", materials.DRAGON_RUBY, coat=1.0)
        self.leather = materials.soft("DragonLeather", materials.DRAGON_LEATHER, roughness=0.55)
        self.parchment = materials.soft("DragonParchment", materials.DRAGON_PARCHMENT, roughness=0.6, subsurface=0.2)
        self.ink = materials.soft("DragonInk", materials.INK, roughness=0.45)

        self.hair = [self._build_hair()] + self._build_locks()
        self.horns, self.horn_bands = self._build_horns()
        self.crown, self.crown_inlay, self.crown_gems = self._build_crown()
        self.lids = self._build_lids()
        self.fangs = self._build_fangs()
        self.wings = {side: self._build_wing(side) for side in (1, -1)}
        self.tail, self.tail_spade = self._build_tail()
        self.mantle, self.mantle_rims = self._build_mantle()
        self.collar, self.collar_trim = self._build_collar()
        self.clasp, self.clasp_gem = self._build_clasp()
        self.cape, self.cape_trim = self._build_cape()
        self.strap, self.pouch, self.pouch_gold = self._build_pouch()
        self.scroll = self._build_scroll()
        self.coin = self._build_coin()
        self.mug = self._build_mug()
        self.laptop_mark = self._build_laptop_mark()

        for obj in self.hair + self.horns + self.horn_bands + [self.crown, self.crown_inlay] + self.crown_gems:
            bpy.context.view_layer.update()
            self.character.attach(obj, "head")
        for obj in ([self.tail, self.tail_spade, self.collar, self.collar_trim, self.clasp, self.clasp_gem, self.cape,
                     self.cape_trim, self.strap, self.pouch, self.pouch_gold] + self.mantle + self.mantle_rims
                    + [o for wing in self.wings.values() for o in wing.values()]):
            bpy.context.view_layer.update()
            self.character.attach(obj, "torso")

    def worn(self):
        """Everything on the body that casts the soft shadow in its creases."""
        return self.hair + self.mantle + [self.collar, self.cape, self.strap, self.pouch]

    # ---- helpers -------------------------------------------------------------------------

    def _join(self, name, objects):
        """Joins pieces into one mesh, turning curves into meshes and applying each piece's own modifiers first."""
        flat = []
        for obj in objects:
            if obj.type != "MESH" or len(obj.modifiers):
                bpy.ops.object.select_all(action="DESELECT")
                obj.select_set(True)
                bpy.context.view_layer.objects.active = obj
                bpy.ops.object.convert(target="MESH")
                obj = bpy.context.active_object
            flat.append(obj)
        return OutfitShapes._join(self, name, flat)

    def _plate(self, name, outline, origin, u, v, n, thickness, material, bevel=0.006):
        """A flat piece from an outline of (u, v) points, `thickness` deep along `n`, its back on `origin`."""
        origin, u, v, n = (np.asarray(a, dtype=np.float64) for a in (origin, u, v, n))
        bm = bmesh.new()
        ring = [bm.verts.new(space.point(origin + u * a + v * b)) for a, b in outline]
        face = bm.faces.new(ring)
        extruded = bmesh.ops.extrude_face_region(bm, geom=[face])
        bmesh.ops.translate(bm, verts=[e for e in extruded["geom"] if isinstance(e, bmesh.types.BMVert)],
                            vec=space.point(n * thickness))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        obj = bpy.data.objects.new(name, mesh)
        self.collection.objects.link(obj)
        obj.data.materials.append(material)
        if bevel > 0:
            round_ = obj.modifiers.new("round", "BEVEL")
            round_.width = bevel
            round_.segments = 3
            round_.limit_method = "ANGLE"
        mesh.shade_smooth()
        return obj

    def _gem(self, name, centre, u, v, n, size, material):
        """A cut gem: a diamond shape seen from the front with a raised point, its facets flat."""
        centre, u, v, n = (np.asarray(a, dtype=np.float64) for a in (centre, u, v, n))
        w, h, d = size
        rim = [centre + u * w, centre + v * h, centre - u * w, centre - v * h]
        top = centre + n * d
        back = centre - n * d * 0.3
        vertices, faces = [], []
        for k in range(4):
            a, b = rim[k], rim[(k + 1) % 4]
            for tip in (top, back):
                base = len(vertices)
                vertices += [a, b, tip]
                faces.append((base, base + 1, base + 2))
        return self._mesh(name, vertices, faces, material, smooth=False)

    def _ring(self, name, centre, axis, radius, thickness, material, steps=40):
        axis = normal(axis)
        u = normal(np.cross(axis, [0, 1.0, 0]) if abs(axis[1]) < 0.9 else np.cross(axis, [1.0, 0, 0]))
        v = np.cross(axis, u)
        points = [centre + (u * math.cos(a) + v * math.sin(a)) * radius for a in np.linspace(0, 2 * math.pi, steps + 1)[:-1]]
        return self._loop(name, points, thickness, material)

    def _wrap(self, y, phi, lift=0.0):
        """The point on the body at height y, straight out from the middle at an angle round it, lifted off it."""
        direction = np.array([math.sin(phi), 0.0, math.cos(phi)])
        steps = np.linspace(0.0, 1.2, 240)
        points = (np.array([0.0, y, 0.0]) + direction[None, :] * steps[:, None]).astype(np.float32)
        outside = self._head.distance(points) >= 0
        k = int(np.argmax(outside))
        return np.array([0.0, y, 0.0]) + direction * (steps[k] + lift)

    def _unpose(self, objects, hold, grow=1.0):
        """Moves pieces built where the hand holds them in a pose (`hold`) back to where they are at rest, so they ride
        on the hand and come to that place when the arm takes that pose. `grow` scales them about the hand first."""
        side, raise_, swing = hold
        turn = arm_turn(side, raise_, swing)
        pivot = SHOULDERS[side]
        hand = hand_posed(side, raise_, swing)
        for obj in objects:
            for vertex in obj.data.vertices:
                b = vertex.co
                m = hand + (np.array([b.x, b.z, -b.y]) - hand) * grow
                rest = pivot + turn.T @ (m - pivot)
                vertex.co = space.point(rest)
            obj.data.update()

    # ---- head ----------------------------------------------------------------------------

    def _build_hair(self):
        """A shell of hair over the top and back of the head."""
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
        phis = np.tile(np.linspace(-math.pi, math.pi, columns + 1), rows + 1)
        lift = 0.03 + 0.05 * (1 - reach ** 2.5) + 0.012 * np.abs(np.sin(phis * 11)) * reach
        vertices = HEAD_CENTRE + directions * (distance + lift)[:, None]
        _, faces = self._grid(rows, columns, lambda i, j: (0, 0, 0))
        hair = self._mesh("DragonHair", vertices, faces, self.hair_material, merge=True)
        solid = hair.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = 0.022
        solid.offset = -1
        return hair

    def _spike_lock(self, name, phi, reach, width, turn, start=38.0, root_lift=0.085, tip_lift=0.06, flick=0.07, depth=0.5):
        """A pointed lock lying on the head, from under the crown down to `reach`, its tip flicking off the head."""
        steps = 9
        directions = np.array([self._direction(start + (reach - start) * k / (steps - 1), phi + turn * (k / (steps - 1)) ** 1.5)
                               for k in range(steps)])
        distance = self._head_surface(directions)
        points = [HEAD_CENTRE + d * (r + root_lift + (tip_lift - root_lift) * k / (steps - 1) + flick * (k / (steps - 1)) ** 3)
                  for k, (d, r) in enumerate(zip(directions, distance))]

        def radius(t):
            return width / 2 * (0.78 + 0.22 * math.sin(math.pi * min(1.0, t / 0.4))) * max(0.0, 1 - t) ** 0.75

        return self._sweep(name, points, radius, self.hair_material, depth=depth, grooves=0.08, lobes=2, samples=30, ring=24,
                           facing=self._head_normal)

    def _build_locks(self):
        locks = [self._spike_lock(f"DragonBang{k}", *lock) for k, lock in enumerate(BANGS)]
        locks += [self._spike_lock(f"DragonOverBang{k}", *lock, start=45.0, root_lift=0.11, tip_lift=0.09, flick=0.08, depth=0.55)
                  for k, lock in enumerate(OVER_BANGS)]
        locks += [self._spike_lock(f"DragonSideLock{k}", *lock, start=52.0, flick=0.1) for k, lock in enumerate(SIDE_LOCKS)]
        locks += [self._spike_lock(f"DragonBackLock{k}", *lock, start=12.0, root_lift=0.085 + 0.03 * (k >= 9), tip_lift=0.08,
                                   flick=0.18, depth=0.55)
                  for k, lock in enumerate(BACK_LOCKS)]
        for side in (1, -1):
            for k, (phi, theta, length, width, droop) in enumerate(SIDE_SPIKES):
                d = self._direction(theta - 10, phi * side)
                root = HEAD_CENTRE + d * (self._head_surface(d[None, :])[0] + 0.05)
                out = normal(np.array([d[0], 0.0, d[2]]) * 1.2 + np.array([0, -droop, 0]) + np.array([0, 0, -0.2]))
                # Out from the head over a soft bulge, the tip flicking back up a little: a clump, not a strip.
                tip = root + out * length + np.array([0, 0.03, 0])
                bend = root + out * length * 0.45 + np.array([0, 0.05, 0])
                locks.append(self._sweep(f"DragonSideSpike{side}{k}", [root, bend, tip],
                                         lambda t, w=width: w / 2 * (0.75 + 0.25 * math.sin(math.pi * min(1.0, t / 0.3)))
                                         * max(0.0, 1 - t) ** 0.8, self.hair_material, depth=0.55,
                                         grooves=0.08, lobes=2, samples=22, ring=20))
        for k, (phi, start, reach, width) in enumerate(TOP_SPIKES):
            locks.append(self._spike_lock(f"DragonTopSpike{k}", phi, reach, width, 12 * (-1) ** k, start=start,
                                          root_lift=0.07, tip_lift=0.13, flick=0.18))
        return locks

    def _horn_line(self, side):
        flip = np.array([side, 1, 1])
        return _smooth([np.array(p) * flip for p in HORN], 300)

    def _build_horns(self):
        """Two thick black horns, ram-like: out from the side of the head, back and up, curling round to point in and
        forward, ringed with three pairs of fine gold bands."""
        horns, bands = [], []
        for side in (1, -1):
            flip = np.array([side, 1, 1])
            points = [np.array(p) * flip for p in HORN]

            def radius(t):
                return 0.16 * (1 - t) ** 0.55 + 0.005

            horns.append(self._sweep(f"DragonHorn{side}", points, radius, self.obsidian, samples=80, ring=28))
            line = self._horn_line(side)
            lengths = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
            for k, centre in enumerate(HORN_BANDS):
                for j, t in enumerate((centre - 0.022, centre + 0.022)):
                    i = int(np.searchsorted(lengths, t * lengths[-1]))
                    tangent = normal(line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)])
                    bands.append(self._ring(f"DragonHornBand{side}{k}{j}", line[i], tangent, radius(t) + 0.012, 0.02,
                                            self.gold))
        return horns, bands

    def _crown_point(self, theta, phi, lift=0.1):
        d = self._direction(theta, phi)
        return HEAD_CENTRE + d * (self._head_surface(d[None, :])[0] + lift)

    def _crown_place(self):
        """Wraps the flat crown round the front of the head: `place(u, y, out)` is where (u, y) of the drawing goes,
        `out` in front of it. Its bottom edge rests on the hair; from there it stands up, leaning back."""
        def bottom(u):
            return float(np.interp(abs(u), [p[0] for p in CROWN_BOTTOM], [p[1] for p in CROWN_BOTTOM]))
        us = np.linspace(-1.1, 1.1, 89)
        rest = self._crown_point(CROWN_POINT_THETA, 0.0)[1]
        bases = []
        for u in us:
            target = rest + CROWN_HEIGHT * bottom(u)
            low, high = 5.0, 85.0
            for _ in range(22):
                middle = (low + high) / 2
                if self._crown_point(middle, u * CROWN_PHI)[1] > target:
                    low = middle
                else:
                    high = middle
            bases.append(self._crown_point((low + high) / 2, u * CROWN_PHI))
        bases = np.array(bases)
        push = np.zeros(len(us))

        def place(u, y, out=0.0):
            base = np.array([np.interp(u, us, bases[:, k]) for k in range(3)])
            phi = math.radians(u * CROWN_PHI)
            outward = np.array([math.sin(phi), 0.0, math.cos(phi)])
            up = normal(np.array([0.0, 1.0, 0.0]) - CROWN_LEAN * outward)
            return (base + up * CROWN_HEIGHT * (y - bottom(u)) / up[1]
                    + outward * (out + float(np.interp(u, us, push))))

        # Then out in front of the hair wherever the hair stands proud of that (the bangs are thick at the front),
        # smoothly, so it rests on the hair rather than sinking into it.
        graph = bpy.context.evaluated_depsgraph_get()
        trees = [(BVHTree.FromObject(obj, graph), obj.matrix_world.inverted()) for obj in self.hair]

        def hair_reach(direction):
            start = space.point(HEAD_CENTRE + direction * 2.5)
            towards = space.point(-direction)
            nearest = 2.5
            for tree, inverse in trees:
                hit = tree.ray_cast(inverse @ start, (inverse.to_3x3() @ towards).normalized())
                if hit[0] is not None:
                    nearest = min(nearest, hit[3])
            return 2.5 - nearest

        need = []
        for u in us:
            deepest = 0.0
            for y in np.linspace(0.0, 0.7, 8):
                p = place(u, max(y, bottom(u)))
                reach = np.linalg.norm(p - HEAD_CENTRE)
                deepest = max(deepest, hair_reach(normal(p - HEAD_CENTRE)) + 0.012 - reach)
            need.append(deepest)
        need = np.array(need)
        widest = np.array([need[max(0, k - 3):k + 4].max() for k in range(len(need))])
        push[:] = np.convolve(np.pad(widest, 4, mode="edge"), np.ones(9) / 9, mode="valid")
        return place

    def _crown_plate(self, name, outline, place, out, thickness, material):
        """A piece of the crown cut from the drawing, bent round the head, `thickness` deep."""
        bm = bmesh.new()
        bm.faces.new([bm.verts.new((u, y, 0.0)) for u, y in outline])
        bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
        for _ in range(3):
            bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=1, use_grid_fill=True)
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        bm.verts.index_update()
        vertices = [place(v.co.x, v.co.y, out) for v in bm.verts]
        faces = [tuple(v.index for v in f.verts) for f in bm.faces]
        bm.free()
        plate = self._mesh(name, vertices, faces, material, merge=True)
        solid = plate.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = thickness
        solid.offset = 0
        return plate

    def _crown_line(self, outline, place, out, steps=6):
        """Points along a closed outline of the drawing, finely, placed on the head."""
        points = []
        for k, (a, b) in enumerate(zip(outline, outline[1:] + outline[:1])):
            for t in np.linspace(0, 1, steps, endpoint=False):
                points.append(place(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, out))
        return points

    def _build_crown(self):
        """The crown from the concept: a big ruby in a tall gold frame that rises to the middle spike and dips to a point
        under it, a side spike and an outer spike curling out on each side, a gold band along the bottom, obsidian
        panels between with a gold bead in each, all rimmed in gold. Gold, obsidian and ruby come apart for export."""
        place = self._crown_place()
        right = list(CROWN_HALF)
        outline = right + [(-u, y) for u, y in reversed(right[1:-1])]

        def both(points):
            return [points, [(-u, y) for u, y in reversed(points)]]

        inlay = self._crown_plate("DragonCrownInlay", outline, place, 0.0, 0.018, self.obsidian)
        gold = [self._crown_plate("DragonCrownFrame", CROWN_FRAME, place, 0.012, 0.014, self.gold)]
        for k, shape in enumerate(both(CROWN_BAND) + both(CROWN_SIDE_SPIKE) + both(CROWN_OUTER_SPIKE)):
            gold.append(self._crown_plate(f"DragonCrownGold{k}", shape, place, 0.01, 0.012, self.gold))
        gold.append(self._loop("DragonCrownRim", self._crown_line(outline, place, 0.012), 0.022, self.gold))
        y, w, h = CROWN_RUBY[0], CROWN_RUBY[1] * 1.12, CROWN_RUBY[2] * 1.1
        setting = [(0.0, y + h), (-w, y), (0.0, y - h), (w, y)]
        gold.append(self._loop("DragonCrownSetting", self._crown_line(setting, place, 0.022, 10), 0.018, self.gold))
        for k, (u, v) in enumerate(CROWN_BEADS + [(-u, v) for u, v in CROWN_BEADS]):
            gold.append(self._ellipsoid(f"DragonCrownBead{k}", place(u, v, 0.012), (0.017, 0.017, 0.017), self.gold,
                                        segments=12, rings=8))
        # The ruby, cut and standing proud of its frame.
        centre = place(0.0, y, 0.02)
        across = place(CROWN_RUBY[1], y, 0.02) - centre
        up = place(0.0, y + CROWN_RUBY[2], 0.02) - centre
        n = normal(np.cross(across, up))
        if n[2] < 0:
            n = -n
        ruby = self._gem("DragonCrownRuby", centre, normal(across), normal(up), n,
                         (np.linalg.norm(across), np.linalg.norm(up), 0.05), self.ruby)
        return self._join("DragonCrown", gold), self._join("DragonCrownInlay", [inlay]), [ruby]

    def _build_lids(self):
        """Fierce eyes: a thick black lash line over each eye, low at the inner corner, flicked up at the outer one."""
        lids = {}
        for side, name in ((1, "Left"), (-1, "Right")):
            points = []
            for k, a in enumerate(np.linspace(math.radians(190), math.radians(-10), 11)):
                # From the inner corner over the top to the outer one (side is the outward direction).
                x = anatomy.EYE_X * side + side * 0.122 * math.cos(a)
                y = anatomy.EYE_Y + 0.118 * max(0.0, math.sin(a)) + 0.02 + 0.03 * math.cos(a)
                points.append(self._surface_out(x, y, 0.016))
            outer = self._surface_out(anatomy.EYE_X * side + side * 0.155, anatomy.EYE_Y + 0.085, 0.016)
            points.append(outer)
            lids[name] = self._sweep("DragonLid" + name, points,
                                     lambda t: 0.018 + 0.012 * math.sin(math.pi * min(1.0, t * 1.1)) - 0.012 * max(0.0, t - 0.85) / 0.15,
                                     self.ink, depth=0.5, samples=30, ring=12)
        return lids

    def _build_fangs(self):
        """Two little fangs hanging from the top lip of each open mouth."""
        fangs = {}
        for key, half, size in (("smile", 0.048, 0.034), ("big", 0.068, 0.046)):
            pieces = []
            for side in (1, -1):
                x = half * side
                top = self._surface_out(x, anatomy.MOUTH_Y + 0.006, 0.02)
                n = normal(top - self._surface_out(x, anatomy.MOUTH_Y + 0.006, 0.0))
                outline = [(-size * 0.5, 0.0), (size * 0.5, 0.0), (size * 0.08 * side, -size * 1.15)]
                pieces.append(self._plate(f"DragonFang{key}{side}", outline, top, np.array([1.0, 0, 0]), np.array([0, 1.0, 0]),
                                          n, 0.006, materials.soft("DragonFang", (1, 1, 1, 1)), bevel=0.002))
            fangs[key] = self._join("DragonFangs" + key, pieces)
        return fangs

    # ---- wings and tail ------------------------------------------------------------------

    def _build_wing(self, side):
        """A bat wing on the fairy's wing frame: a ruby membrane scalloped between thick black finger bones, its edge
        trimmed in gold, a black hook at the top tip and a little gold thumb claw at the wrist."""
        matrix = wing_matrix(side)
        turn, origin = matrix[:3, :3], matrix[:3, 3]
        cup = -0.09 if side > 0 else 0.09
        span = 1.05

        def to_model(x, y, lift=0.0):
            r = math.hypot(x, y)
            return origin + turn @ np.array([x * WING_SCALE, y * WING_SCALE, cup * WING_SCALE * (r / span) ** 2 + lift])

        wrist = np.array(WING_WRIST)
        spokes = [np.array(p) for p in WING_TIPS] + [np.array(WING_ROOT)]
        rows, columns = 10, 16
        films, trim = [], []
        for k in range(len(spokes) - 1):
            a, b = spokes[k], spokes[k + 1]

            def point(i, j, a=a, b=b):
                u, v = j / columns, i / rows
                edge = a + (b - a) * u
                edge = edge + (wrist - edge) * 0.24 * math.sin(math.pi * u)
                p = wrist + (edge - wrist) * v
                return to_model(p[0], p[1])

            vertices, faces = self._grid(rows, columns, point)
            films.append(self._mesh(f"DragonWingFilm{side}{k}", vertices, faces, self.membrane, merge=True))
            trim.extend(point(rows, j) for j in range(columns + 1))
        film = self._join(f"DragonWingFilm{side}", films)
        solid = film.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = 0.012
        solid.offset = 0

        bones = [self._sweep(f"DragonWingArm{side}", [to_model(0.0, 0.0, 0.01), to_model(*(wrist * 0.5 + [0, 0.04]), 0.01),
                                                       to_model(*wrist, 0.01)], lambda t: (0.05 - 0.014 * t) * 1.15, self.obsidian,
                             samples=16, ring=14)]
        for k, tip in enumerate(spokes[:-1]):
            mid = wrist + (tip - wrist) * 0.5 + np.array([0, 0.02])
            bones.append(self._sweep(f"DragonWingFinger{side}{k}", [to_model(*wrist, 0.01), to_model(*mid, 0.01),
                                                                     to_model(*tip, 0.01)],
                                     lambda t: (0.034 - 0.024 * t) * 1.15, self.obsidian, samples=16, ring=12))
        claws = []
        top = spokes[0]
        out = normal(top - wrist)
        claws.append(self._sweep(f"DragonWingClaw{side}", [to_model(*top, 0.01), to_model(*(top + out * 0.06 + [0, 0.03]), 0.01),
                                                            to_model(*(top + out * 0.08 + [-0.03, 0.08]), 0.01)],
                                 lambda t: 0.03 * (1 - t) ** 0.9 + 0.002, self.obsidian, samples=14, ring=12))
        bones.append(claws.pop())
        # A thin gold line along the scalloped trailing edge, the membrane's rim.
        edge = [trim[0]] + [p for q, p in zip(trim, trim[1:]) if np.linalg.norm(p - q) > 1e-4]
        claws.append(self._sweep(f"DragonWingTrim{side}", edge, lambda t: 0.0075, self.gold, samples=240, ring=8))
        claws.append(self._sweep(f"DragonWingThumb{side}", [to_model(*wrist, 0.012), to_model(*(wrist + [0.0, 0.07]), 0.012),
                                                             to_model(*(wrist + [-0.05, 0.11]), 0.012)],
                                 lambda t: 0.022 * (1 - t) ** 0.9 + 0.002, self.gold, samples=14, ring=12))
        return {"film": film, "bones": self._join(f"DragonWingBones{side}", bones),
                "claws": self._join(f"DragonWingClaws{side}", claws)}

    @staticmethod
    def wing_paint(local):
        """0...1 per vertex of a wing's membrane, in the wing's own frame: dark maroon along the bones and the arm,
        brightening to ruby in the middle of each panel and out towards the edge."""
        points = np.asarray(local)[:, :2] / WING_SCALE
        wrist = np.array(WING_WRIST)
        segments = [(np.array([0.0, 0.0]), wrist)] + [(wrist, np.array(tip)) for tip in WING_TIPS]
        distance = np.full(len(points), np.inf)
        for a, b in segments:
            ab = b - a
            t = np.clip(((points - a) @ ab) / (ab @ ab), 0, 1)
            distance = np.minimum(distance, np.linalg.norm(points - (a + t[:, None] * ab), axis=1))
        near_root = np.clip(1 - np.linalg.norm(points - wrist * 0.5, axis=1) / 0.45, 0, 1)
        return np.clip(0.18 + 0.72 * np.exp(-distance / 0.075) + 0.3 * near_root, 0, 1)

    def tail_root(self):
        return np.array(TAIL[0])

    def _build_tail(self):
        """The tail: thick at the root, tapering as it curls up, covered in scales (painted), a big gold spade at the
        tip with a ridge down it and barbs sweeping back."""
        line = _smooth([np.array(p) for p in TAIL], 400)
        self._tail_line = line
        # A frame carried along the tail without twisting, so the scales can be laid out round it.
        tangents = np.array([normal(line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)]) for i in range(len(line))])
        frames = [normal(np.cross(tangents[0], [0.0, 1.0, 0.0]))]
        for k in range(1, len(line)):
            previous = frames[-1]
            frames.append(normal(previous - tangents[k] * np.dot(previous, tangents[k])))
        self._tail_frames = (tangents, np.array(frames))

        def radius(t):
            return 0.125 * (1 - t) ** 0.85 + 0.034 * t ** 2 + 0.006

        tail = self._sweep("DragonTail", [np.array(p) for p in TAIL], radius, self.membrane, samples=320, ring=48)
        tangent = normal(line[-1] - line[-12])
        n = normal(np.array([0, 0, 1.0]) - tangent * tangent[2])
        u = np.cross(tangent, n)
        outline = list(TAIL_SPADE) + [(-x, y) for x, y in reversed(TAIL_SPADE[1:])]
        spade = self._plate("DragonTailSpade", outline, line[-1] - n * 0.02 - tangent * 0.02, u, tangent, n, 0.04,
                            self.gold, bevel=0.012)
        ridge = self._sweep("DragonTailSpadeRidge", [line[-1] - tangent * 0.01 + n * 0.02,
                                                     line[-1] + tangent * 0.16 + n * 0.026,
                                                     line[-1] + tangent * 0.32 + n * 0.022],
                            lambda t: 0.018 * (1 - t) + 0.003, self.gold, depth=0.6, samples=24, ring=12)
        spade = self._join("DragonTailSpade", [spade, ridge])
        return tail, spade

    def tail_paint(self, model):
        """0...1 per vertex: maroon in the seams between the tail's scales (staggered rows of rounded scales pointing
        to the tip) and towards its root, ruby on the scales, like the wings."""
        line = self._tail_line
        tangents, frames = self._tail_frames
        model = np.asarray(model, dtype=np.float64)
        index = np.array([int(np.argmin(np.sum((line - p) ** 2, axis=1))) for p in model])
        t = index / (len(line) - 1)
        offset = model - line[index]
        side = np.cross(tangents[index], frames[index])
        angle = np.arctan2(np.sum(offset * side, axis=1), np.sum(offset * frames[index], axis=1))
        row = t * TAIL_SCALE_ROWS
        column = angle / (2 * math.pi) * TAIL_SCALE_COLUMNS + 0.5 * (np.floor(row) % 2)
        along = row - np.floor(row)
        across = column - np.floor(column) - 0.5
        # Each scale's free edge is a curve bowing towards the tip; the seam runs along it.
        edge = 0.92 - 2.4 * across ** 2
        seam = np.exp(-((along - edge) ** 2) / 0.006)
        return np.clip(0.15 + 0.75 * seam + 0.35 * (1 - t) ** 3, 0, 1)

    # ---- mantle, collar, cape ------------------------------------------------------------

    def _scale(self, name, root, along, across, n, length, width, material, thickness=0.014):
        """One pointed scale hanging from its root: widest a third of the way down, a ridge down the middle, the tip
        curling out a little."""
        rows, columns = 14, 8

        def half_width(t):
            return width / 2 * math.sin(math.pi * (0.25 + 0.75 * t)) ** 0.8

        def point(i, j):
            t, s = i / rows, -1 + 2 * j / columns
            v = s * half_width(t)
            w = -0.35 * abs(v) + 0.08 * t * t * length
            return root + along * (t * length) + across * v + n * w

        vertices, faces = self._grid(rows, columns, point)
        scale = self._mesh(name, vertices, faces, material, merge=True)
        solid = scale.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = thickness
        solid.offset = 0
        return scale

    def _build_mantle(self):
        """Three tiers of black scales round the shoulders, each edged in gold (a gold scale a little bigger behind it);
        shorter at the front, longest over the shoulders."""
        tiers = [(0.60, 15, 0.0, 60.0, 0.37, 0.25), (0.635, 14, 0.5, 47.0, 0.3, 0.21), (0.67, 12, 0.0, 34.0, 0.24, 0.17)]
        scales, rims = [], []
        for y, count, offset, droop, length, width in tiers:
            for k in range(count):
                phi = 2 * math.pi * (k + offset) / count
                root = self._wrap(y, phi, -0.01)
                outward = np.array([math.sin(phi), 0, math.cos(phi)])
                side = abs(math.sin(phi))
                front = max(0.0, math.cos(phi))
                d = math.radians(droop - 12 * side)
                along = normal(outward * math.cos(d) - np.array([0, 1, 0]) * math.sin(d))
                across = np.array([math.cos(phi), 0, -math.sin(phi)])
                n = normal(np.cross(along, across))
                size = 1 + 0.18 * side - 0.42 * front ** 2
                name = f"DragonScale{len(scales)}"
                scales.append(self._scale(name, root + n * 0.006, along, across, n, length * size, width * (0.9 + 0.15 * side),
                                          self.obsidian))
                rims.append(self._scale(name + "Rim", root, along, across, n, length * size * 1.08 + 0.008,
                                        width * (0.9 + 0.15 * side) * 1.16, self.gold, thickness=0.01))
        return scales, rims

    def _collar_point(self, i, j, rows, columns, lift=0.03):
        phi = 2 * math.pi * j / columns
        t = i / rows
        y = COLLAR[0] + (COLLAR[1] - COLLAR[0]) * t
        return self._wrap(y, phi, lift + 0.05 * t)

    def _build_collar(self):
        """A crimson collar round the neck over the mantle's roots, gold piping at its top and bottom edges."""
        rows, columns = 6, 120
        vertices, faces = self._grid(rows, columns, lambda i, j: self._collar_point(i, j, rows, columns))
        collar = self._mesh("DragonCollar", vertices, faces, self.crimson, merge=True)
        solid = collar.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = 0.018
        solid.offset = -1
        edges = [self._loop("DragonCollarTop", [self._collar_point(0, j, rows, 120, 0.035) for j in range(120)], 0.018, self.gold),
                 self._loop("DragonCollarLow", [self._collar_point(rows, j, rows, 120, 0.035) for j in range(120)], 0.024, self.gold)]
        # Little gold scrolls round the front of the collar.
        for phi in (-0.55, -0.3, 0.55, 0.85, -0.85):
            centre = self._wrap((COLLAR[0] + COLLAR[1]) / 2, phi, 0.065)
            n = normal(np.array([math.sin(phi), 0.1, math.cos(phi)]))
            u = np.array([math.cos(phi), 0, -math.sin(phi)])
            v = np.cross(n, u)
            curl = [centre + (u * math.cos(a) + v * math.sin(a)) * (0.012 + 0.006 * a) for a in np.linspace(0, 2.6 * math.pi, 26)]
            edges.append(self._sweep(f"DragonCollarCurl{phi}", curl, lambda t: 0.006, self.gold, samples=40, ring=8))
        return collar, self._join("DragonCollarTrim", edges)

    def _build_clasp(self):
        """A ruby in a gold diamond setting at the front of the collar, a little to the left."""
        phi = 0.28
        centre = self._wrap((COLLAR[0] + COLLAR[1]) / 2 - 0.005, phi, 0.07)
        n = normal(np.array([math.sin(phi), 0.15, math.cos(phi)]))
        u = normal(np.array([math.cos(phi), 0, -math.sin(phi)]))
        v = np.cross(n, u)
        setting = self._plate("DragonClaspSetting", [(0.0, -0.09), (0.07, 0.0), (0.0, 0.09), (-0.07, 0.0)], centre, u, v, n,
                              0.02, self.gold, bevel=0.008)
        gem = self._gem("DragonClaspRuby", centre + n * 0.02, u, v, n, (0.045, 0.06, 0.03), self.ruby)
        return setting, gem

    def _cape_point(self, phi, t):
        hem = 0.09 + 0.08 * abs(math.cos(phi)) ** 2
        y = CAPE_TOP + (hem - CAPE_TOP) * t
        rx = 0.31 + 0.5 * t ** 1.3
        rz = 0.28 + 0.24 * t ** 1.2
        fold = 1 + 0.03 * math.sin(phi * 9) * t
        return np.array([rx * fold * math.sin(phi), y, rz * fold * math.cos(phi)])

    def _build_cape(self):
        """The crimson cape: from under the mantle down the back, flaring to a hem near the floor, gold trimmed."""
        rows, columns = 16, 90
        start, end = (math.radians(a) for a in CAPE_PHI)
        vertices, faces = self._grid(rows, columns, lambda i, j: self._cape_point(start + (end - start) * j / columns, i / rows))
        cape = self._mesh("DragonCape", vertices, faces, self.crimson, merge=True)
        solid = cape.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = 0.02
        solid.offset = -1
        out = 0.012
        trim = []
        phis = np.linspace(start, end, 120)

        def lifted(phi, t, more=out):
            p = self._cape_point(phi, t)
            return p + normal(np.array([p[0], 0, p[2]])) * more

        trim.append(self._tube("DragonCapeHem", [lifted(phi, 1.0) for phi in phis], 0.026, self.gold))
        trim.append(self._tube("DragonCapeLine", [lifted(phi, 0.9) for phi in phis], 0.012, self.gold))
        for edge in (start, end):
            trim.append(self._tube("DragonCapeEdge", [lifted(edge, t) for t in np.linspace(0.1, 1.0, 12)], 0.02, self.gold))
        # Gold filigree curls along the hem band.
        for phi in np.linspace(start + 0.25, end - 0.25, 7):
            centre = lifted(phi, 0.95, 0.02)
            n = normal(np.array([centre[0], 0, centre[2]]))
            u = np.array([math.cos(phi), 0, -math.sin(phi)])
            v = np.cross(n, u)
            for s in (1, -1):
                curl = [centre + u * s * 0.03 + (u * s * math.cos(a) + v * math.sin(a)) * (0.008 + 0.009 * a)
                        for a in np.linspace(0, 2.2 * math.pi, 24)]
                trim.append(self._sweep(f"DragonCapeCurl{phi}{s}", curl, lambda t: 0.0065, self.gold, samples=36, ring=8))
        return cape, self._join("DragonCapeTrim", trim)

    def cape_paint(self, model):
        """0...1 per vertex: the folds in shadow, darker towards the hem."""
        phi = np.arctan2(model[:, 0], model[:, 2])
        t = np.clip((CAPE_TOP - model[:, 1]) / (CAPE_TOP - 0.1), 0, 1)
        return np.clip(0.12 + 0.45 * (0.5 - 0.5 * np.sin(phi * 9)) * t + 0.15 * t, 0, 1)

    # ---- the seal pouch ------------------------------------------------------------------

    def _build_pouch(self):
        """A brown leather strap from the left shoulder to a pouch on the right hip, the pouch's flap stamped with a gold
        dragon in a gold ring, a gold buckle on the strap."""
        bpy.ops.mesh.primitive_torus_add(major_radius=0.365, minor_radius=0.02, major_segments=64, minor_segments=10)
        strap = bpy.context.active_object
        strap.name = "DragonStrap"
        strap.data.shade_smooth()
        strap.location = space.point((0, 0.47, 0.0))
        strap.rotation_euler = (0, math.radians(-46), 0)
        strap.scale = (1.04, 0.9, 1.0)
        strap.data.materials.append(self.leather)
        bpy.context.view_layer.update()
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

        n = normal(np.array([-0.42, 0.05, 1.0]))
        u = normal(np.cross([0, 1.0, 0], n))
        v = np.cross(n, u)
        axes = np.stack([u, v, n], axis=1)
        body = self._box("DragonPouch", POUCH_CENTRE, axes, (0.19, 0.14, 0.06), self.leather, bevel=0.05)
        flap_outline = [(-0.2, 0.08), (0.2, 0.08)] + [(0.2 * math.cos(a), -0.1 * math.sin(a)) for a in np.linspace(0, math.pi, 22)]
        flap = self._plate("DragonPouchFlap", flap_outline, POUCH_CENTRE + v * 0.06 + n * 0.06, u, v, n, 0.016, self.leather,
                           bevel=0.008)
        pouch = self._join("DragonPouch", [body, flap])
        emblem_centre = POUCH_CENTRE + v * 0.02 + n * 0.077
        gold = [self._ring("DragonPouchRing", emblem_centre + n * 0.004, n, 0.068, 0.016, self.gold),
                self._plate("DragonPouchDragon", [(x * 0.05, y * 0.05) for x, y in DRAGON_GLYPH], emblem_centre, u, v, n, 0.01,
                            self.gold, bevel=0.002)]
        buckle_centre = np.array([0.135, 0.6, 0.285])
        bn = normal(np.array([0.3, 0.1, 1.0]))
        bu = normal(np.array([0.72, 0.69, 0.0]))
        bv = np.cross(bn, bu)
        gold.append(self._plate("DragonBuckle", [(-0.045, -0.035), (0.045, -0.035), (0.045, 0.035), (-0.045, 0.035)],
                                buckle_centre, bu, bv, bn, 0.012, self.gold, bevel=0.005))
        return strap, pouch, self._join("DragonPouchGold", gold)

    # ---- props ---------------------------------------------------------------------------

    def _build_scroll(self):
        """A parchment checklist held up in the left hand: rolled at top and bottom, three red ticks in boxes with ink
        lines beside them, a red wax seal with ribbon tails at the bottom corner."""
        side, raise_, swing = SCROLL_HOLD
        hand = hand_posed(side, raise_, swing)
        centre = hand + np.array([-0.06, 0.25, 0.08])
        n = normal(np.array([-0.25, 0.0, 1.0]))
        u = normal(np.cross([0, 1.0, 0], n))
        v = np.cross(n, u)
        half_w, half_h = 0.16, 0.22
        sheet = self._plate("ScrollSheet", [(-half_w, -half_h), (half_w, -half_h), (half_w, half_h), (-half_w, half_h)],
                            centre - n * 0.006, u, v, n, 0.012, self.parchment, bevel=0.004)
        rolls = []
        for y in (half_h, -half_h):
            axes = np.stack([v, u, n], axis=1)
            rolls.append(self._ellipsoid("ScrollRoll", centre + v * y, (0.035, half_w + 0.03, 0.035), self.parchment, axes=axes,
                                         segments=16, rings=16))
        parchment = self._join("ScrollParchment", [sheet] + rolls)
        red, ink = [], []
        for k in range(3):
            y = 0.12 - k * 0.1
            box_centre = centre + u * -0.085 + v * y + n * 0.008
            square = [(-0.028, -0.028), (0.028, -0.028), (0.028, 0.028), (-0.028, 0.028)]
            frame = [box_centre + u * a + v * b for a, b in square]
            red.append(self._loop(f"ScrollBox{k}", frame, 0.009, self.crimson))
            tick = [box_centre + u * -0.02 + v * 0.0, box_centre + u * -0.004 + v * -0.02, box_centre + u * 0.03 + v * 0.035]
            red.append(self._sweep(f"ScrollTick{k}", tick, lambda t: 0.009, self.crimson, depth=0.6, samples=10, ring=8))
            ink.append(self._sweep(f"ScrollLine{k}", [centre + u * 0.0 + v * y + n * 0.009, centre + u * 0.11 + v * y + n * 0.009],
                                   lambda t: 0.007, self.ink, depth=0.5, samples=4, ring=8))
        seal_centre = centre + u * 0.1 + v * -0.2 + n * 0.03
        red.append(self._ellipsoid("ScrollSeal", seal_centre, (0.055, 0.055, 0.016), self.crimson,
                                   axes=np.stack([u, v, n], axis=1), segments=24, rings=10))
        for s in (1, -1):
            red.append(self._plate("ScrollRibbon", [(-0.018, 0.0), (0.018, 0.0), (0.03 + 0.012 * s, -0.11), (0.0 + 0.012 * s, -0.09),
                                                    (-0.025 + 0.012 * s, -0.115)],
                                   seal_centre - n * 0.012 + u * 0.022 * s, u, v, n, 0.006, self.crimson, bevel=0.002))
        gold = [self._plate("ScrollSealDragon", [(x * 0.026, y * 0.026) for x, y in DRAGON_GLYPH], seal_centre + n * 0.014, u, v, n,
                            0.005, self.gold, bevel=0.0015)]
        pieces = {"parchment": parchment, "crimson": self._join("ScrollRed", red), "ink": self._join("ScrollInk", ink),
                  "gold": gold[0]}
        self._unpose(pieces.values(), SCROLL_HOLD, grow=1.35)
        return pieces

    def _build_coin(self):
        """A big gold coin from its hoard, held up beside its cheek between its fingers: a raised rim, and a crown with
        a ruby stamped on both faces."""
        side, raise_, swing = COIN_HOLD
        hand = hand_posed(side, raise_, swing)
        centre = hand + np.array([-0.05, 0.13, 0.13])
        n = normal(np.array([0.2, 0.0, 1.0]))
        u = normal(np.cross([0, 1.0, 0], n))
        v = np.cross(n, u)
        radius, thickness = 0.145, 0.034

        def flat(unit):
            # A thick disc: straight sides, flat faces.
            x, y, z = unit
            return np.array([x, y, math.copysign(abs(z) ** 0.25, z)])

        gold = [self._ellipsoid("CoinBody", centre, (radius, radius, thickness / 2), self.gold, axes=np.stack([u, v, n], axis=1),
                                shape=flat, segments=40, rings=12)]
        crown = [(-0.62, -0.42), (0.62, -0.42), (0.72, 0.42), (0.36, 0.06), (0.0, 0.6), (-0.36, 0.06), (-0.72, 0.42)]
        gems = []
        for face in (1, -1):
            front = n * face
            across = u * face
            gold.append(self._ring(f"CoinRim{face}", centre + front * thickness * 0.46, front, radius * 0.84, 0.011, self.gold))
            gold.append(self._plate(f"CoinCrown{face}", [(x * 0.07, y * 0.07) for x, y in crown],
                                    centre + front * thickness * 0.45, across, v, front, 0.01, self.gold, bevel=0.003))
            gems.append(self._gem(f"CoinRuby{face}", centre + front * (thickness * 0.45 + 0.012) - v * 0.008, across, v, front,
                                  (0.019, 0.024, 0.012), self.ruby))
        pieces = {"gold": self._join("CoinGold", gold), "ruby": self._join("CoinRubies", gems)}
        self._unpose(pieces.values(), COIN_HOLD, grow=1.4)
        return pieces

    def _build_mug(self):
        """A crimson mug of coffee in the right hand, a gold rim and handle and a gold dragon on its front."""
        side, raise_, swing = MUG_HOLD
        hand = hand_posed(side, raise_, swing)
        centre = hand + np.array([0.05, 0.1, 0.07])
        radius, height = 0.09, 0.2

        def cup(unit):
            # Nearly a cylinder: the sides pushed out straight, the top and bottom flattened.
            x, y, z = unit
            return np.array([x, math.copysign(abs(y) ** 0.3, y), z])

        body = self._ellipsoid("MugBody", centre, (radius, height / 2, radius), self.crimson, shape=cup, segments=32, rings=18)
        coffee = self._ellipsoid("MugCoffee", centre + np.array([0, height / 2 - 0.01, 0]), (radius * 0.86, 0.008, radius * 0.86),
                                 materials.soft("Coffee", (0.08, 0.03, 0.012, 1)), segments=24, rings=6)
        rim = self._ring("MugRim", centre + np.array([0, height / 2, 0]), [0, 1.0, 0], radius - 0.004, 0.018, self.gold)
        handle = [centre + np.array([-radius + 0.01, 0.055, 0.0]), centre + np.array([-radius - 0.06, 0.04, 0.0]),
                  centre + np.array([-radius - 0.065, -0.04, 0.0]), centre + np.array([-radius + 0.01, -0.055, 0.0])]
        gold = [rim, self._sweep("MugHandle", handle, lambda t: 0.017, self.gold, samples=20, ring=12)]
        front = centre + np.array([0.0, 0.0, radius])
        gold.append(self._plate("MugDragon", [(x * 0.04, y * 0.04) for x, y in DRAGON_GLYPH], front, np.array([1.0, 0, 0]),
                                np.array([0, 1.0, 0]), np.array([0, 0, 1.0]), 0.008, self.gold, bevel=0.002))
        pieces = {"crimson": body, "ink": coffee, "gold": self._join("MugGold", gold)}
        self._unpose(pieces.values(), MUG_HOLD, grow=1.15)
        return pieces

    def _build_laptop_mark(self):
        """A gold dragon in a gold ring on the back of the laptop's lid, where its glowing mark is."""
        if "LaptopMark" not in bpy.data.objects:
            return []
        mark = bpy.data.objects["LaptopMark"]
        lid = mark.parent
        bm = bmesh.new()
        outline = [(x * 0.05, y * 0.05) for x, y in DRAGON_GLYPH]
        ring = [bm.verts.new((x, 0.21 + y, 0.0262)) for x, y in outline]
        face = bm.faces.new(ring)
        extruded = bmesh.ops.extrude_face_region(bm, geom=[face])
        bmesh.ops.translate(bm, verts=[e for e in extruded["geom"] if isinstance(e, bmesh.types.BMVert)], vec=(0, 0, 0.006))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        mesh = bpy.data.meshes.new("DragonLaptopMark")
        bm.to_mesh(mesh)
        bm.free()
        dragon = bpy.data.objects.new("DragonLaptopMark", mesh)
        self.collection.objects.link(dragon)
        dragon.data.materials.append(self.gold)
        dragon.parent = lid
        bpy.ops.mesh.primitive_torus_add(major_radius=0.068, minor_radius=0.007, major_segments=48, minor_segments=8,
                                         location=(0, 0.21, 0.029))
        ring_obj = bpy.context.active_object
        ring_obj.name = "DragonLaptopRing"
        ring_obj.data.materials.append(self.gold)
        ring_obj.parent = lid
        return [dragon, ring_obj]
