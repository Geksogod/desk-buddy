"""The forest fairy outfit: a body without ear-wings, a cape of layered leaves with a daisy clasp, an acorn bag on a
leather strap, a sprout on the head, and translucent veined wings on the back. Built in model space (x to the
character's left, y up, z towards the face) and hung on the same skeleton as the classic outfit."""

import math

import bmesh
import bpy
import numpy as np

from . import anatomy, materials, space

# Where the wings grow from the back, and how far they sweep back at rest (radians).
WING_ROOT = (0.10, 0.62, -0.21)
WING_SWEEP = 0.25
# Each wing has an upper and a lower lobe: angles (degrees, from the outward axis up) and length.
WING_LOBES = [(2.0, 72.0, 1.15), (-72.0, -8.0, 0.72)]
CAPE_CENTRE = (0.0, 0.71, 0.03)
DAISY_CENTRE = (0.0, 0.665, 0.50)
ACORN_CENTRE = (-0.30, 0.30, 0.25)
SPROUT_BASE = (-0.11, 1.84, 0.07)


def _normal(v):
    v = np.asarray(v, dtype=np.float64)
    return v / np.linalg.norm(v)


def wing_matrix(side):
    """The model-space frame of one wing: x outward along the span, y up, the origin at the root."""
    angle = WING_SWEEP if side > 0 else math.pi - WING_SWEEP
    c, s = math.cos(angle), math.sin(angle)
    matrix = np.eye(4)
    # A turn about y: x goes outward and back, y stays up.
    matrix[:3, :3] = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    matrix[:3, 3] = (WING_ROOT[0] * side, WING_ROOT[1], WING_ROOT[2])
    return matrix


def lobe_radius(fraction, length):
    """How far a lobe reaches at a point of its sweep, 0...1: round at the tip, pinched at the root."""
    return length * math.sin(math.pi * fraction) ** 0.55


class FairyOutfit:
    def __init__(self, character, cell=0.02):
        self.character = character
        self.collection = character.collection
        self.skin = character.build_skin(cell, anatomy.body(ears=False), "FairySkin")
        self.leaf = materials.solid("FairyLeaf", materials.LEAF_DARK, materials.LEAF)
        self.vein = materials.soft("FairyLeafVein", materials.LEAF_VEIN, roughness=0.5)
        self.cape_low, self.cape_high, self.cape_veins = self._build_cape()
        self.daisy_petals, self.daisy_centre = self._build_daisy(DAISY_CENTRE, (0, 0.35, 0.94), 0.062, "Clasp")
        self.strap, self.acorn, self.acorn_cap = self._build_acorn()
        self.sprout_stem, self.sprout_leaves, self.sprout_buds, self.sprout_calyx = self._build_sprout()
        self.wings = {side: self._build_wing(side) for side in (1, -1)}
        self.prop_leaf = self._build_prop_leaf()
        self.prop_petal = self._build_prop_petal()
        self.prop_butterfly = self._build_prop_butterfly()
        for obj in self.worn():
            bpy.context.view_layer.update()
            self.character.attach(obj, "torso")
        for obj in [self.sprout_stem, self.sprout_calyx] + self.sprout_leaves + self.sprout_buds:
            bpy.context.view_layer.update()
            self.character.attach(obj, "tuftLow")
        for wing in self.wings.values():
            for obj in wing["films"] + wing["veins"]:
                bpy.context.view_layer.update()
                self.character.attach(obj, "torso")

    def worn(self):
        """Everything on the body that casts the soft shadow in its creases, as the scarf and pouch do."""
        return self.cape_low + self.cape_high + self.cape_veins + self.daisy_petals + [self.daisy_centre,
                                                                                         self.strap, self.acorn, self.acorn_cap]

    # ---- helpers -------------------------------------------------------------------------

    def _mesh(self, name, vertices, faces, material, smooth=True, merge=False):
        """A mesh from model-space vertices."""
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([space.point(v) for v in vertices], [], faces)
        if merge:
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            bm.to_mesh(mesh)
            bm.free()
        if smooth:
            mesh.shade_smooth()
        obj = bpy.data.objects.new(name, mesh)
        self.collection.objects.link(obj)
        obj.data.materials.append(material)
        return obj

    def _grid(self, rows, columns, point):
        """Vertices and quads of a (rows+1) by (columns+1) grid, `point(i, j)` giving each vertex."""
        vertices = [point(i, j) for i in range(rows + 1) for j in range(columns + 1)]
        faces = []
        for i in range(rows):
            for j in range(columns):
                a = i * (columns + 1) + j
                faces.append((a, a + 1, a + columns + 2, a + columns + 1))
        return vertices, faces

    def _ellipsoid(self, name, centre, radii, material, axes=None, shape=None, segments=32, rings=16):
        """A UV ellipsoid in model space. `axes` turns it (columns: its own x, y, z); `shape` may bend each unit point."""
        axes = np.eye(3) if axes is None else np.asarray(axes, dtype=np.float64)

        def point(i, j):
            theta = math.pi * i / rings
            phi = 2 * math.pi * j / segments
            unit = np.array([math.sin(theta) * math.cos(phi), math.cos(theta), math.sin(theta) * math.sin(phi)])
            if shape is not None:
                unit = shape(unit)
            return np.asarray(centre) + axes @ (unit * np.asarray(radii))

        vertices, faces = self._grid(rings, segments, point)
        # Merging the doubled points closes the seam and the poles.
        return self._mesh(name, vertices, faces, material, merge=True)

    def _tube(self, name, points, thickness, material):
        """A round tube through model-space points."""
        data = bpy.data.curves.new(name, "CURVE")
        data.dimensions = "3D"
        data.bevel_depth = thickness / 2
        data.bevel_resolution = 4
        data.use_fill_caps = True
        spline = data.splines.new("NURBS")
        spline.points.add(len(points) - 1)
        for spline_point, p in zip(spline.points, points):
            b = space.point(p)
            spline_point.co = (b.x, b.y, b.z, 1)
        spline.use_endpoint_u = True
        spline.order_u = min(4, len(points))
        data.resolution_u = 10
        obj = bpy.data.objects.new(name, data)
        self.collection.objects.link(obj)
        obj.data.materials.append(material)
        return obj

    def _leaf(self, name, root, along, across, normal, length, width, fold=0.3, curl=0.12, material=None,
              thickness=0.012, vein=True):
        """A leaf: pointed at the tip, narrow at the stalk, the halves bent back from the midrib, the tip curling
        out along `normal`. Returns the leaf and its midrib."""
        root, along, across, normal = (np.asarray(v, dtype=np.float64) for v in (root, along, across, normal))
        rows, columns = 16, 8

        def half_width(t):
            return width / 2 * math.sin(math.pi * t) ** 0.7 * (1 - 0.15 * t)

        def offset(t, s):
            v = s * half_width(t)
            w = -fold * abs(v) + curl * t * t * length
            return along * (t * length) + across * v + normal * w

        vertices, faces = self._grid(rows, columns, lambda i, j: root + offset(i / rows, -1 + 2 * j / columns))
        leaf = self._mesh(name, vertices, faces, material or self.leaf, merge=True)
        solid = leaf.modifiers.new("thickness", "SOLIDIFY")
        solid.thickness = thickness
        solid.offset = 0
        midrib = None
        if vein:
            midrib = self._tube(name + "Vein", [root + offset(t, 0) + normal * thickness * 0.6 for t in np.linspace(0.04, 0.82, 6)],
                                thickness * 0.55, self.vein)
        return leaf, midrib

    # ---- cape ----------------------------------------------------------------------------

    def _build_cape(self):
        """Two layers of leaves around the neck, drooping over the shoulders; shorter at the sides, where the arms are."""
        low, high, veins = [], [], []
        centre = np.array(CAPE_CENTRE)
        layers = [
            # count, start angle (degrees), radii (x, z), height, droop (degrees), length, width, list
            (12, 15.0, (0.36, 0.31), 0.0, 62.0, 0.46, 0.27, low),
            (10, 0.0, (0.33, 0.285), 0.035, 38.0, 0.34, 0.22, high),
        ]
        for count, start, (rx, rz), height, droop, length, width, target in layers:
            for index in range(count):
                theta = math.radians(start + 360.0 * index / count)
                outward = np.array([math.sin(theta), 0, math.cos(theta)])
                root = centre + np.array([rx * math.sin(theta), height, rz * math.cos(theta)])
                side = abs(math.sin(theta))
                d = math.radians(droop + 10 * side)
                along = _normal(outward * math.cos(d) - np.array([0, 1, 0]) * math.sin(d))
                across = np.array([math.cos(theta), 0, -math.sin(theta)])
                normal = _normal(np.cross(along, across))
                scale = 1 - 0.3 * side ** 2
                leaf, vein = self._leaf(f"CapeLeaf{len(target)}", root, along, across, normal, length * scale,
                                        width * (0.85 + 0.15 * (1 - side)), fold=0.32, curl=0.1)
                target.append(leaf)
                veins.append(vein)
        return low, high, veins

    def _build_daisy(self, centre, facing, size, name):
        """A daisy: white petals around a domed yellow middle, facing along `facing`."""
        centre = np.asarray(centre, dtype=np.float64)
        normal = _normal(facing)
        side = _normal(np.cross([0, 1, 0], normal)) if abs(normal[1]) < 0.95 else np.array([1.0, 0, 0])
        up = np.cross(normal, side)
        white = materials.soft(name + "Petal", materials.PETAL, roughness=0.45, sheen=0.4, subsurface=0.3)
        petals = []
        for index in range(8):
            angle = 2 * math.pi * index / 8 + 0.2
            direction = side * math.cos(angle) + up * math.sin(angle)
            across = np.cross(normal, direction)
            axes = np.stack([direction, normal, across], axis=1)
            # Each petal tips forward a little, so the flower is a shallow cup.
            petal_centre = centre + direction * size * 0.95 + normal * size * 0.08
            petals.append(self._ellipsoid(f"{name}Petal{index}", petal_centre, (size * 0.75, size * 0.2, size * 0.36), white,
                                          axes=axes, segments=20, rings=10))
        yellow = materials.soft(name + "Middle", materials.DAISY_CENTRE, roughness=0.6, subsurface=0.2)
        axes = np.stack([side, normal, up], axis=1)
        middle = self._ellipsoid(name + "Middle", centre + normal * size * 0.12, (size * 0.48, size * 0.3, size * 0.48), yellow,
                                 axes=axes, segments=24, rings=12)
        return petals, middle

    # ---- acorn bag -----------------------------------------------------------------------

    def _build_acorn(self):
        """A leather strap from the left shoulder to an acorn bag on the right hip."""
        bpy.ops.mesh.primitive_torus_add(major_radius=0.365, minor_radius=0.018, major_segments=64, minor_segments=10)
        strap = bpy.context.active_object
        strap.name = "FairyStrap"
        strap.data.shade_smooth()
        strap.location = space.point((0, 0.47, 0.0))
        strap.rotation_euler = (0, math.radians(-46), 0)
        strap.scale = (1.02, 0.86, 1.0)
        strap.data.materials.append(materials.soft("Leather", materials.LEATHER, roughness=0.55))

        tilt = math.radians(-18)
        axes = np.array([[math.cos(tilt), -math.sin(tilt), 0], [math.sin(tilt), math.cos(tilt), 0], [0, 0, 1]])
        centre = np.array(ACORN_CENTRE)

        def nut_shape(unit):
            # Rounder above, narrowing to a soft point below.
            x, y, z = unit
            if y < 0:
                pinch = 1 - 0.42 * y * y
                return np.array([x * pinch, y * 1.18, z * pinch])
            return unit

        nut = self._ellipsoid("AcornNut", centre, (0.14, 0.16, 0.125), materials.glossy("AcornShine", materials.ACORN, coat=0.5),
                              axes=axes, shape=nut_shape)

        def cap_shape(unit):
            # A shallow dome: the lower half is pressed flat against the top of the nut.
            x, y, z = unit
            return np.array([x, max(y, -0.2), z])

        top = centre + axes @ np.array([0, 0.075, 0])
        cap = self._ellipsoid("AcornCap", top, (0.17, 0.115, 0.155), materials.soft("AcornCap", materials.ACORN_CAP, roughness=0.8),
                              axes=axes, shape=cap_shape)
        return strap, nut, cap

    # ---- sprout --------------------------------------------------------------------------

    def _build_sprout(self):
        """A little stem growing from the tuft, two leaves, and two white flower buds on green cups."""
        base = np.array(SPROUT_BASE)
        path = [base, base + (-0.045, 0.15, 0.04), base + (-0.09, 0.30, 0.06), base + (-0.095, 0.41, 0.06)]
        stem = self._tube("SproutStem", path, 0.042, self.vein)
        leaves = []
        for along, length, width, point in (((-0.95, 0.45, 0.25), 0.25, 0.14, path[1] + (-0.01, 0.03, 0.0)),
                                            ((0.75, 0.55, 0.35), 0.2, 0.12, path[2] + (0.0, -0.03, 0.0))):
            along = _normal(along)
            across = _normal(np.cross([0, 0, 1], along))
            normal = _normal(np.cross(along, across))
            leaf, _ = self._leaf(f"SproutLeaf{len(leaves)}", point, along, across, normal, length, width, fold=0.25, curl=0.15,
                                 material=materials.solid("SproutLeaf", materials.LEAF_LIGHT, materials.LEAF), thickness=0.01,
                                 vein=False)
            leaves.append(leaf)
        white = materials.soft("Bud", materials.PETAL, roughness=0.45, sheen=0.4, subsurface=0.3)
        green = materials.solid("Calyx", materials.LEAF_DARK, materials.LEAF)

        def bud_shape(unit):
            # A drop: rounder below, pointed on top.
            x, y, z = unit
            narrow = 1 - 0.45 * max(0.0, y) ** 1.5
            return np.array([x * narrow, y, z * narrow])

        top = path[3]
        twig_end = path[2] + (-0.12, 0.06, 0.02)
        twig = self._tube("SproutTwig", [path[2] + (0, 0.02, 0), path[2] + (-0.05, 0.05, 0.01), twig_end], 0.024, self.vein)
        buds = [
            self._ellipsoid("SproutBud0", top + (0, 0.065, 0), (0.055, 0.082, 0.055), white, shape=bud_shape, segments=24, rings=12),
            self._ellipsoid("SproutBud1", twig_end + (-0.012, 0.048, 0), (0.042, 0.062, 0.042), white, shape=bud_shape,
                            axes=self._tilt_z(0.5), segments=24, rings=12),
            twig,
        ]
        calyx_parts = [self._ellipsoid("SproutCalyx0", top + (0, 0.014, 0), (0.048, 0.036, 0.048), green, segments=16, rings=8),
                       self._ellipsoid("SproutCalyx1", twig_end + (0, 0.006, 0), (0.037, 0.028, 0.037), green, segments=16, rings=8)]
        calyx = self._join("SproutCalyx", calyx_parts)
        return stem, leaves, buds, calyx

    def _tilt_z(self, angle):
        c, s = math.cos(angle), math.sin(angle)
        return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])

    def _join(self, name, objects):
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = objects[0]
        bpy.ops.object.join()
        joined = bpy.context.active_object
        joined.name = name
        return joined

    # ---- wings ---------------------------------------------------------------------------

    def _build_wing(self, side):
        """One wing, an upper and a lower lobe of thin film with veins and a glowing rim. Returns its frame (model
        space) and its film and vein objects."""
        matrix = wing_matrix(side)
        turn, origin = matrix[:3, :3], matrix[:3, 3]
        # Bent back a little towards the tips, away from the body.
        cup = -0.07 if side > 0 else 0.07

        def to_model(x, y, depth):
            return origin + turn @ np.array([x, y, depth])

        film = materials.solid("WingFilm", materials.WING_FILM, materials.FILM, emission=True)
        glow = materials.glow("WingVein", materials.WING_GLOW, 1.5)
        films, veins = [], []
        for lobe_index, (start, end, length) in enumerate(WING_LOBES):
            rows, columns = 10, 30

            def point(i, j, start=start, end=end, length=length):
                fraction = j / columns
                angle = math.radians(start + (end - start) * fraction)
                reach = lobe_radius(fraction, length) * i / rows
                spread = reach / length
                return to_model(reach * math.cos(angle), reach * math.sin(angle), cup * spread * spread)

            vertices, faces = self._grid(rows, columns, point)
            films.append(self._mesh(f"WingFilm{lobe_index}", vertices, faces, film, merge=True))
            # Veins fan out from the root, curving a little; the rim follows the edge.
            for vein_index, fraction in enumerate((0.18, 0.4, 0.62, 0.84)):
                points = []
                for reach in np.linspace(0.04, 0.86, 7):
                    f = fraction + 0.06 * (reach - 0.4) * (1 if start > 0 else -1)
                    f = min(0.97, max(0.03, f))
                    angle = math.radians(start + (end - start) * f)
                    r = lobe_radius(f, length) * reach
                    points.append(to_model(r * math.cos(angle), r * math.sin(angle), cup * (r / length) ** 2))
                veins.append(self._tube(f"WingVein{lobe_index}{vein_index}", points, 0.011, glow))
            rim = []
            for fraction in np.linspace(0.0, 1.0, 40):
                angle = math.radians(start + (end - start) * fraction)
                r = lobe_radius(fraction, length) * 0.985
                rim.append(to_model(r * math.cos(angle), r * math.sin(angle), cup * (r / length) ** 2))
            veins.append(self._tube(f"WingRim{lobe_index}", rim, 0.015, glow))
        return {"matrix": matrix, "films": films, "veins": veins}

    # ---- loose props for the effects -----------------------------------------------------

    def _build_prop_leaf(self):
        """A single leaf lying flat (facing up), centred on the origin: it drifts down past the buddy."""
        length, width = 0.5, 0.28
        leaf, vein = self._leaf("PropLeaf", (0, 0, length / 2), (0, 0, -1), (1, 0, 0), (0, 1, 0), length, width, fold=0.2, curl=0.08)
        return leaf

    def _build_prop_petal(self):
        """A daisy petal lying flat: they swirl and fall."""
        white = materials.soft("PropPetal", materials.PETAL, roughness=0.45, sheen=0.4, subsurface=0.3)
        return self._ellipsoid("PropPetal", (0, 0, 0), (0.5, 0.09, 0.22), white, segments=20, rings=10)

    def _build_prop_butterfly(self):
        """A little butterfly lying flat: two pairs of rounded wings and a dark body. The app flutters it by
        squeezing it across."""
        pink = materials.soft("Butterfly", materials.BUTTERFLY, roughness=0.4, sheen=0.5, subsurface=0.2)
        wings = []
        for side in (1, -1):
            for start, end, length in ((10.0, 80.0, 0.62), (-70.0, -15.0, 0.42)):
                rows, columns = 6, 18

                def point(i, j, start=start, end=end, length=length, side=side):
                    fraction = j / columns
                    angle = math.radians(start + (end - start) * fraction)
                    reach = lobe_radius(fraction, length) * i / rows
                    # Lying flat: x across, z towards the head (up once stood up).
                    return np.array([side * reach * math.cos(angle), 0.0, -reach * math.sin(angle)])

                vertices, faces = self._grid(rows, columns, point)
                wings.append(self._mesh(f"ButterflyWing{len(wings)}", vertices, faces, pink, merge=True))
        body = self._ellipsoid("ButterflyBody", (0, 0.02, 0), (0.06, 0.06, 0.32),
                               materials.soft("ButterflyBody", materials.INK, roughness=0.5), segments=16, rings=10)
        return self._join("ButterflyWings", wings), body
