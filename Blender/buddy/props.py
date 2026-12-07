"""Things around the character: laptop, dumbbells, sleepy letters, nose bubble, sweat, confetti, sparkles, flames."""

import math
import random

import bmesh
import bpy
from mathutils import Euler, Quaternion

from . import materials, space

FONT = "/System/Library/Fonts/Supplemental/Arial Rounded Bold.ttf"
PERIWINKLE = (0.42, 0.44, 0.98, 1)
CONFETTI_COLOURS = [(1.0, 0.45, 0.62, 1), (1.0, 0.80, 0.25, 1), (0.36, 0.62, 1.0, 1), (0.62, 0.45, 1.0, 1),
                    (0.35, 0.88, 0.75, 1)]


class Props:
    def __init__(self, character, studio, collection):
        self.character = character
        self.studio = studio
        self.collection = collection
        self.font = bpy.data.fonts.load(FONT)
        self.laptop, self.lid, self.screen_light = self._build_laptop()
        self.dumbbells = [self._build_dumbbell(hand) for hand in character.hands]
        self.letters = {glyph: [self._build_glyph(glyph, 0.36) for _ in range(3)] for glyph in ("z", "Z")}
        self.question = self._build_glyph("?", 0.5)
        self.bubble = self._build_bubble()
        self.drops = [self._build_drop() for _ in range(5)]
        self.sparkles = [self._build_sparkle() for _ in range(8)]
        self.flame = self._build_flame()
        self.heart = self._build_heart()
        self.confetti = self._build_confetti(44)

    # ---- construction --------------------------------------------------------------------

    def _add(self, name, data):
        obj = bpy.data.objects.new(name, data)
        self.collection.objects.link(obj)
        return obj

    def _box(self, name, size, centre, material, parent, bevel):
        bpy.ops.mesh.primitive_cube_add(size=1)
        box = bpy.context.active_object
        box.name = name
        box.scale = size
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        box.location = centre
        modifier = box.modifiers.new("round", "BEVEL")
        modifier.width = bevel
        modifier.segments = 5
        box.data.shade_smooth()
        box.data.materials.append(material)
        box.parent = parent
        return box

    def _build_laptop(self):
        """Opens towards the buddy; from the front you see the back of the lid with a glowing mark."""
        root = self._add("Laptop", None)
        shell = materials.soft("LaptopShell", (0.80, 0.80, 0.90, 1), roughness=0.3)
        self._box("LaptopBase", (0.62, 0.42, 0.034), (0, 0.21, -0.017), shell, root, 0.012)
        lid = self._add("LaptopLid", None)
        lid.parent = root
        self._box("LaptopLidShell", (0.62, 0.42, 0.024), (0, 0.21, 0.013), shell, lid, 0.01)
        bpy.ops.mesh.primitive_plane_add(size=1)
        screen = bpy.context.active_object
        screen.name = "LaptopScreen"
        screen.scale = (0.56, 0.36, 1)
        screen.location = (0, 0.21, -0.0005)
        screen.rotation_euler = (math.pi, 0, 0)
        screen.data.materials.append(materials.glow("ScreenGlow", (0.62, 0.78, 1.0, 1), 2.2))
        screen.parent = lid
        bpy.ops.mesh.primitive_circle_add(vertices=48, radius=0.05, fill_type="NGON")
        mark = bpy.context.active_object
        mark.name = "LaptopMark"
        mark.location = (0, 0.21, 0.0262)
        mark.data.materials.append(materials.glow("LaptopMarkGlow", (0.93, 0.92, 1.0, 1), 2.5))
        mark.parent = lid
        light_data = bpy.data.lights.new("ScreenLight", "AREA")
        light_data.shape = "RECTANGLE"
        light_data.size = 0.5
        light_data.size_y = 0.32
        light_data.color = (0.70, 0.82, 1.0)
        light_data.energy = 0
        light = self._add("ScreenLight", light_data)
        light.parent = lid
        light.location = (0, 0.21, -0.05)
        light.rotation_euler = (math.pi, 0, 0)
        return root, lid, light

    def _build_dumbbell(self, hand):
        root = self._add("Dumbbell", None)
        root.parent = hand
        root.location = (0, -0.06, -0.01)
        bar_material = materials.soft("DumbbellBar", materials.STRAP, roughness=0.35)
        weight_material = materials.glossy("DumbbellWeight", (0.40, 0.42, 0.98, 1), coat=0.6)
        bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.022, depth=0.24, rotation=(0, math.pi / 2, 0))
        bar = bpy.context.active_object
        bar.data.shade_smooth()
        bar.data.materials.append(bar_material)
        bar.parent = root
        for x in (-0.125, 0.125):
            bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=0.08, location=(x, 0, 0))
            weight = bpy.context.active_object
            weight.scale = (0.62, 1, 1)
            weight.data.shade_smooth()
            weight.data.materials.append(weight_material)
            weight.parent = root
        return root

    def _build_glyph(self, text, size):
        data = bpy.data.curves.new("Glyph", "FONT")
        data.body = text
        data.font = self.font
        data.size = size
        data.align_x = "CENTER"
        data.align_y = "CENTER"
        data.extrude = 0.02
        data.bevel_depth = 0.012
        data.bevel_resolution = 3
        material = materials.glossy("Letter" + text, PERIWINKLE, coat=0.8)
        material.node_tree.nodes["Principled BSDF"].inputs["Emission Color"].default_value = PERIWINKLE
        material.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 0.5
        data.materials.append(material)
        glyph = self._add("Glyph" + text, data)
        glyph.rotation_mode = "QUATERNION"
        glyph.hide_render = True
        return glyph

    def _build_bubble(self):
        root = self._add("Bubble", None)
        root.parent = self.character.bubble_anchor
        bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=0.13, location=(0, -0.13, 0))
        ball = bpy.context.active_object
        ball.data.shade_smooth()
        material, shader = materials._principled("BubbleFilm")
        materials._set(shader, Base_Color=(0.9, 0.95, 1.0, 1), Roughness=0.0, Transmission_Weight=1.0, IOR=1.05,
                       Thin_Film_Thickness=480.0, Thin_Film_IOR=1.33)
        ball.data.materials.append(material)
        ball.parent = root
        root.scale = (0.001, 0.001, 0.001)
        return root

    def _build_drop(self):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=0.034)
        drop = bpy.context.active_object
        drop.name = "SweatDrop"
        drop.data.shade_smooth()
        drop.data.materials.append(materials.glossy("Sweat", (0.55, 0.80, 1.0, 1), coat=1.0))
        drop.hide_render = True
        return drop

    def _build_flame(self):
        """A tongue of fire, flat like the sparkle (the app stands it up to face the camera): a round base and three
        flickering tongues, the middle one tallest. Glows in whatever colour the app tints it."""
        outline = [(0.5, 0.0), (0.44, 0.5), (0.4, 0.88), (0.24, 0.6), (0.12, 0.95), (0.0, 1.4), (-0.1, 1.0), (-0.22, 0.56),
                   (-0.42, 0.78), (-0.46, 0.42), (-0.5, 0.0)]
        outline += [(0.5 * math.cos(a), 0.5 * math.sin(a)) for a in [math.pi + math.pi * k / 10 for k in range(1, 10)]]
        mesh = bpy.data.meshes.new("Flame")
        bm = bmesh.new()
        ring = [bm.verts.new((x, y - 0.35, 0)) for x, y in outline]
        bm.faces.new(ring)
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        bm.to_mesh(mesh)
        bm.free()
        flame = self._add("Flame", mesh)
        flame.data.materials.append(materials.glow("FlameGlow", (1.0, 0.55, 0.15, 1), 4.0))
        flame.rotation_mode = "QUATERNION"
        flame.hide_render = True
        return flame

    def _build_sparkle(self):
        """A four-pointed star, like the ones on the character sheet."""
        mesh = bpy.data.meshes.new("Sparkle")
        bm = bmesh.new()
        ring = []
        for index in range(8):
            angle = index * math.pi / 4
            radius = 1.0 if index % 2 == 0 else 0.2
            ring.append(bm.verts.new((radius * math.cos(angle), radius * math.sin(angle), 0)))
        bm.faces.new(ring)
        bm.to_mesh(mesh)
        bm.free()
        sparkle = self._add("Sparkle", mesh)
        sparkle.data.materials.append(materials.glow("SparkleGlow", (1.0, 0.86, 0.40, 1), 4.0))
        sparkle.rotation_mode = "QUATERNION"
        sparkle.hide_render = True
        return sparkle

    def _build_heart(self):
        """A puffy heart, lying flat like the sparkle so the app can stand it up to face the camera."""
        outline = []
        for index in range(40):
            t = 2 * math.pi * index / 40
            x = 16 * math.sin(t) ** 3
            y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
            outline.append((x / 17.0, (y + 2.5) / 17.0))
        mesh = bpy.data.meshes.new("Heart")
        bm = bmesh.new()
        ring = [bm.verts.new((x, y, 0)) for x, y in outline]
        bm.faces.new(ring)
        extruded = bmesh.ops.extrude_face_region(bm, geom=bm.faces[:])
        bmesh.ops.translate(bm, verts=[e for e in extruded["geom"] if isinstance(e, bmesh.types.BMVert)], vec=(0, 0, 0.32))
        bmesh.ops.translate(bm, verts=bm.verts[:], vec=(0, 0, -0.16))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        bm.to_mesh(mesh)
        bm.free()
        heart = self._add("Heart", mesh)
        bevel = heart.modifiers.new("round", "BEVEL")
        bevel.width = 0.14
        bevel.segments = 4
        bevel.limit_method = "NONE"
        smooth = heart.modifiers.new("smooth", "SUBSURF")
        smooth.levels = 1
        heart.data.shade_smooth()
        heart.data.materials.append(materials.glossy("HeartPink", (1.0, 0.42, 0.60, 1), coat=1.0))
        heart.hide_render = True
        return heart

    def _build_confetti(self, count):
        generator = random.Random(7)
        palette = [materials.soft("Confetti", colour, roughness=0.5) for colour in CONFETTI_COLOURS]
        pieces = []
        for index in range(count):
            bpy.ops.mesh.primitive_plane_add(size=1)
            piece = bpy.context.active_object
            piece.name = "Confetti"
            piece.scale = (0.075, 0.034, 1)
            bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
            piece.data.materials.append(palette[index % len(palette)])
            piece.hide_render = True
            piece["velocity"] = (generator.uniform(-1.5, 1.5), generator.uniform(1.6, 3.0), generator.uniform(-0.4, 1.0))
            piece["spin"] = (generator.uniform(-9, 9), generator.uniform(-9, 9), generator.uniform(-9, 9))
            piece["flutter"] = generator.uniform(0, 6.28)
            pieces.append(piece)
        return pieces

    # ---- per frame -----------------------------------------------------------------------

    def _billboard(self, obj, position, scale, angle=0.0):
        obj.hide_render = scale <= 0.002
        obj.location = space.point(position)
        obj.scale = (scale, scale, scale)
        obj.rotation_quaternion = self.studio.camera.rotation_euler.to_quaternion() @ Quaternion((0, 0, 1), angle)

    def update(self, state):
        """Shows the props for one frame. `state` is the dict a clip returns from `props`."""
        laptop = state.get("laptop")
        self.laptop.hide_render = laptop is None
        for child in self.laptop.children_recursive:
            child.hide_render = laptop is None
        if laptop is not None:
            scale, lid, light, facing = laptop
            hinge = (math.sin(facing) * 0.73, 0.26, math.cos(facing) * 0.73)
            self.laptop.location = space.point(hinge)
            self.laptop.rotation_euler = (0, 0, facing)
            self.laptop.scale = (scale, scale, scale)
            self.lid.rotation_euler = (lid * math.radians(106), 0, 0)
            self.screen_light.data.energy = 0.9 * light

        dumbbells = state.get("dumbbells", 0.0)
        for dumbbell in self.dumbbells:
            dumbbell.scale = (max(0.001, dumbbells),) * 3
            for child in dumbbell.children:
                child.hide_render = dumbbells <= 0.002

        for glyph in ("z", "Z"):
            wanted = [entry for entry in state.get("letters", []) if entry[0] == glyph]
            for index, obj in enumerate(self.letters[glyph]):
                if index < len(wanted):
                    _, position, scale, angle = wanted[index]
                    self._billboard(obj, position, scale, angle)
                else:
                    obj.hide_render = True

        question = state.get("question")
        if question is None:
            self.question.hide_render = True
        else:
            self._billboard(self.question, *question)

        bubble = state.get("bubble", 0.0)
        self.bubble.scale = (max(0.001, bubble),) * 3
        for child in self.bubble.children:
            child.hide_render = bubble <= 0.02

        drops = state.get("drops", [])
        for index, drop in enumerate(self.drops):
            if index < len(drops):
                position, scale = drops[index]
                drop.hide_render = scale <= 0.002
                drop.location = space.point(position)
                drop.scale = (scale, scale, scale * 1.35)
            else:
                drop.hide_render = True

        sparkles = state.get("sparkles", [])
        for index, sparkle in enumerate(self.sparkles):
            if index < len(sparkles):
                self._billboard(sparkle, *sparkles[index])
            else:
                sparkle.hide_render = True

        confetti = state.get("confetti")
        for piece in self.confetti:
            if confetti is None:
                piece.hide_render = True
                continue
            origin, age, life = confetti
            vx, vy, vz = piece["velocity"]
            drag = 1.3
            spread = (1 - math.exp(-drag * age)) / drag
            x = origin[0] + vx * spread + 0.08 * math.sin(age * 7 + piece["flutter"])
            y = origin[1] + vy * spread - 3.2 * age * age
            z = origin[2] + vz * spread
            fade = 1 - max(0.0, (age - (life - 0.3)) / 0.3)
            piece.hide_render = fade <= 0.01
            piece.location = space.point((x, y, z))
            sx, sy, sz = piece["spin"]
            piece.rotation_euler = Euler((sx * age, sy * age, sz * age))
            piece.scale = (fade, fade, fade)
