"""Builds the character in Blender: skinned body, skeleton, face, scarf and pouch."""

import math

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

from . import anatomy, materials, space


class Character:
    def __init__(self, collection, cell=0.02):
        self.collection = collection
        self.body = anatomy.body()
        self.rig = self._build_rig()
        self.skin = self.build_skin(cell, self.body, "BuddySkin")
        self.eyes = {}
        self.mouths = {}
        self.brows = []
        self._eye_size = 1.0
        self._expression = None
        self._build_face()
        self._build_outfit()
        self.hands = self._build_hands()
        self.bubble_anchor = self._anchor("BubbleAnchor", 0.075, 1.0, lift=0.0)

    # ---- helpers -------------------------------------------------------------------------

    def _link(self, obj):
        self.collection.objects.link(obj)
        return obj

    def _add(self, name, data):
        return self._link(bpy.data.objects.new(name, data))

    def _activate(self, obj):
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj

    def attach(self, obj, bone):
        """Makes the object follow a bone, keeping it where it is now."""
        pose_bone = self.rig.pose.bones[bone]
        obj.parent = self.rig
        obj.parent_type = "BONE"
        obj.parent_bone = bone
        parent = self.rig.matrix_world @ pose_bone.matrix @ Matrix.Translation((0, pose_bone.bone.length, 0))
        obj.matrix_parent_inverse = parent.inverted()

    def surface(self, x, y, lift=0.0):
        """A point on the front of the head and the outward direction there, in Blender space."""
        p = self.body.surface_point(x, y)
        h = 0.01
        offsets = np.array([[h, 0, 0], [-h, 0, 0], [0, h, 0], [0, -h, 0], [0, 0, h], [0, 0, -h]], dtype=np.float32)
        d = self.body.distance(p + offsets)
        normal = np.array([d[0] - d[1], d[2] - d[3], d[4] - d[5]])
        normal /= np.linalg.norm(normal)
        return space.point(p + normal * lift), space.point(normal)

    def _anchor(self, name, x, y, lift=0.0):
        """An empty on the head surface, turned so its -y axis points out of the face."""
        location, normal = self.surface(x, y, lift)
        empty = self._add(name, None)
        empty.empty_display_size = 0.05
        empty.location = location
        empty.rotation_euler = Vector((0, -1, 0)).rotation_difference(normal).to_euler()
        bpy.context.view_layer.update()
        self.attach(empty, "head")
        return empty

    def _curve(self, name, points, thickness, material, parent, closed=False, location=(0, 0, 0), smooth=True):
        """A round tube through points given in the parent's x (right) and z (up) plane.
        A smooth tube bends through the points; otherwise it runs straight from point to point."""
        data = bpy.data.curves.new(name, "CURVE")
        data.dimensions = "3D"
        data.bevel_depth = thickness / 2
        data.bevel_resolution = 6
        data.use_fill_caps = True
        spline = data.splines.new("NURBS" if smooth else "POLY")
        spline.points.add(len(points) - 1)
        for spline_point, (x, z) in zip(spline.points, points):
            spline_point.co = (x, 0, z, 1)
        spline.use_cyclic_u = closed
        if smooth:
            spline.use_endpoint_u = True
            spline.order_u = min(4, len(points))
        data.resolution_u = 16
        obj = self._add(name, data)
        obj.data.materials.append(material)
        obj.parent = parent
        obj.location = location
        return obj

    def _sticker(self, name, outline, material, parent, location=(0, 0, 0), thickness=0.012):
        """A filled, slightly puffy flat shape from an outline in the parent's x and z plane."""
        mesh = bpy.data.meshes.new(name)
        bm = bmesh.new()
        ring = [bm.verts.new((x, 0, z)) for x, z in outline]
        bm.faces.new(ring)
        extruded = bmesh.ops.extrude_face_region(bm, geom=bm.faces[:])
        bmesh.ops.translate(bm, verts=[e for e in extruded["geom"] if isinstance(e, bmesh.types.BMVert)], vec=(0, -thickness, 0))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        bm.to_mesh(mesh)
        bm.free()
        mesh.shade_smooth()
        obj = self._add(name, mesh)
        obj.data.materials.append(material)
        bevel = obj.modifiers.new("round", "BEVEL")
        bevel.width = thickness * 0.45
        bevel.segments = 3
        obj.parent = parent
        obj.location = location
        return obj

    # ---- skeleton ------------------------------------------------------------------------

    def _build_rig(self):
        data = bpy.data.armatures.new("BuddyRig")
        rig = self._add("BuddyRig", data)
        self._activate(rig)
        bpy.ops.object.mode_set(mode="EDIT")
        bones = {}
        for name in ["ground", "pelvis"] + anatomy.BONES:
            bone = data.edit_bones.new(name)
            pivot = space.point(anatomy.PIVOTS.get(name, (0, 0, 0)))
            bone.head = pivot
            bone.tail = pivot + Vector((0, 0, 0.2))
            bone.roll = 0
            bones[name] = bone
        bones["pelvis"].parent = bones["ground"]
        for name in anatomy.BONES:
            bones[name].parent = bones[anatomy.PARENTS.get(name, "pelvis")]
        bpy.ops.object.mode_set(mode="OBJECT")
        return rig

    # ---- skin ----------------------------------------------------------------------------

    def build_skin(self, cell, body, name):
        """A skinned body mesh from the soft shapes of `body`, on this character's skeleton."""
        vertices, quads, weights, tint = body.mesh(cell)
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([space.point(v) for v in vertices], [], quads.tolist())
        mesh.shade_smooth()
        obj = self._add(name, mesh)

        # Paint: red = cool tint of the tips, green = pink cheeks.
        blush = np.zeros(len(vertices), dtype=np.float32)
        for side in (1, -1):
            centre = body.surface_point(anatomy.CHEEK_X * side, anatomy.CHEEK_Y)
            distance = np.linalg.norm(vertices - centre, axis=1) / 0.25
            falloff = np.clip(1 - distance, 0, 1)
            blush = np.maximum(blush, falloff * falloff * (3 - 2 * falloff))
        paint = np.stack([np.clip(tint, 0, 1), blush * 0.85, np.zeros_like(tint), np.ones_like(tint)], axis=1)
        attribute = mesh.color_attributes.new("paint", "FLOAT_COLOR", "POINT")
        attribute.data.foreach_set("color", paint.astype(np.float32).ravel())

        for index, bone in enumerate(anatomy.BONES):
            group = obj.vertex_groups.new(name=bone)
            for vertex in np.nonzero(weights[:, index] > 0.004)[0]:
                group.add([int(vertex)], float(weights[vertex, index]), "REPLACE")

        obj.data.materials.append(materials.skin())
        obj.parent = self.rig
        armature = obj.modifiers.new("skeleton", "ARMATURE")
        armature.object = self.rig
        smooth = obj.modifiers.new("smooth", "SUBSURF")
        smooth.levels = 1
        smooth.render_levels = 2
        return obj

    # ---- face ----------------------------------------------------------------------------

    def _arc(self, radius, start, end, steps=9):
        return [(radius * math.cos(math.radians(a)), radius * math.sin(math.radians(a)))
                for a in np.linspace(start, end, steps)]

    def _build_face(self):
        ink = materials.soft("Ink", materials.INK, roughness=0.45)
        shine = materials.glow("EyeShine", (1, 1, 1, 1), 4.0)
        eye_material = materials.eye()
        for side, name in ((1, "Left"), (-1, "Right")):
            anchor = self._anchor("Eye" + name, anatomy.EYE_X * side, anatomy.EYE_Y, lift=-0.014)
            # Open eye: a flattened dark ball with two highlights. Its group scales in z to blink.
            group = self._add("EyeOpen" + name, None)
            group.parent = anchor
            bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=1)
            ball = bpy.context.active_object
            ball.name = "EyeBall" + name
            ball.data.shade_smooth()
            ball.scale = (0.112, 0.052, 0.142)
            ball.data.materials.append(eye_material)
            ball.parent = group
            for x, z, radius in ((-0.036, 0.054, 0.035), (0.038, -0.050, 0.016)):
                bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=radius)
                dot = bpy.context.active_object
                dot.data.shade_smooth()
                dot.scale = (1, 0.35, 1)
                dot.location = (x, -0.044, z)
                dot.data.materials.append(shine)
                dot.parent = group
            up = self._curve("EyeUp" + name, self._arc(0.095, 22, 158), 0.036, ink, anchor, location=(0, -0.02, -0.05))
            down = self._curve("EyeDown" + name, self._arc(0.095, 202, 338), 0.032, ink, anchor, location=(0, -0.02, 0.06))
            self.eyes[name] = {"anchor": anchor, "open": group, "up": up, "down": down}

            brow_anchor = self._anchor("Brow" + name, anatomy.EYE_X * side, anatomy.BROW_Y, lift=0.004)
            brow = self._curve("BrowLine" + name, [(-0.075, 0), (0, 0.012), (0.075, 0)], 0.03, ink, brow_anchor)
            self.brows.append(brow)

        mouth = self._anchor("Mouth", 0, anatomy.MOUTH_Y, lift=0.002)
        red = materials.soft("MouthRed", materials.MOUTH, roughness=0.4, subsurface=0.4)
        pink = materials.soft("Tongue", materials.TONGUE, roughness=0.45, subsurface=0.5)
        self.mouths["smile"] = self._open_mouth("MouthSmile", 0.18, 0.125, red, pink, mouth)
        self.mouths["big"] = self._open_mouth("MouthBig", 0.25, 0.18, red, pink, mouth)
        self.mouths["line"] = self._curve("MouthLine", self._arc(0.075, 222, 318), 0.026, red, mouth, location=(0, 0, 0.05))
        self.mouths["flat"] = self._curve("MouthFlat", [(-0.035, 0), (0, 0), (0.035, 0)], 0.026, ink, mouth, location=(0, 0, -0.02))
        self.mouths["dot"] = self._sticker("MouthDot", self._oval(0.05, 0.045), red, mouth, location=(0, 0, -0.02))
        self.mouths["o"] = self._sticker("MouthO", self._oval(0.09, 0.105), red, mouth, location=(0, 0, -0.04))
        self.mouths["wide"] = self._sticker("MouthWide", self._oval(0.15, 0.18), red, mouth, location=(0, 0, -0.06))
        self.express("smile")

    def _oval(self, width, height, steps=28):
        return [(width / 2 * math.cos(a), height / 2 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, steps, endpoint=False)]

    def _open_mouth(self, name, width, height, red, pink, parent):
        """An open smile: nearly flat on top, round below, with the tongue showing."""
        half = width / 2
        top = [(x, 0.10 * height * (1 - (x / half) ** 2)) for x in np.linspace(-half, half, 12)]
        bottom = [(half * math.cos(a), height * math.sin(a)) for a in np.linspace(0, -math.pi, 22)[1:-1]]
        shape = self._sticker(name, top[::-1] + bottom[::-1], red, parent)
        tongue = self._sticker(name + "Tongue", [(x, z - height * 0.68) for x, z in self._oval(width * 0.6, height * 0.5)],
                               pink, shape, location=(0, -0.006, 0), thickness=0.01)
        return shape

    EXPRESSIONS = {
        # eyes, mouth, brow tilt (None hides the brows), brow raise, open-eye size
        "smile": ("open", "smile", None, 0.0, 1.0),
        "joy": ("up", "big", None, 0.0, 1.0),
        "calm": ("down", "line", None, 0.0, 1.0),
        "sleep": ("down", "dot", None, 0.0, 1.0),
        "focus": ("open", "flat", -0.38, 0.0, 0.86),
        "wow": ("open", "o", 0.12, 0.05, 1.16),
        "effort": ("up", "o", -0.45, 0.0, 1.0),
        "think": ("open", "flat", 0.2, 0.03, 1.0),
        "yawn": ("down", "wide", None, 0.0, 1.0),
    }

    def express(self, expression, frame=None):
        """Shows one facial expression. With a frame number the switch is keyed on that frame."""
        if expression == self._expression and frame is None:
            return
        self._expression = expression
        eyes, mouth, tilt, raise_, size = self.EXPRESSIONS[expression]
        self._eye_size = size
        changes = []
        for parts in self.eyes.values():
            for kind in ("open", "up", "down"):
                changes.append((parts[kind], kind != eyes))
            parts["open"].scale = (size, 1, size)
        for name, obj in self.mouths.items():
            changes.append((obj, name != mouth))
        for index, brow in enumerate(self.brows):
            changes.append((brow, tilt is None))
            side = 1 if index == 0 else -1
            # A negative tilt lowers the inner ends: a frown.
            brow.rotation_euler = (0, (tilt or 0.0) * side, 0)
            brow.location = (0, 0, raise_)
        for obj, hidden in changes:
            for target in [obj] + list(obj.children_recursive):
                target.hide_render = hidden
                target.hide_viewport = hidden
                if frame is not None:
                    target.keyframe_insert("hide_render", frame=frame)

    # ---- outfit --------------------------------------------------------------------------

    def _build_outfit(self):
        bpy.ops.mesh.primitive_torus_add(major_radius=0.40, minor_radius=0.105, major_segments=72, minor_segments=24)
        ring = bpy.context.active_object
        ring.name = "Scarf"
        ring.data.shade_smooth()
        ring.location = space.point((0, anatomy.SCARF_Y, 0.03))
        ring.scale = (1.08, 0.98, 1.0)
        ring.rotation_euler = (math.radians(-6), 0, 0)
        ring.data.materials.append(materials.scarf())
        bpy.context.view_layer.update()
        self.attach(ring, "torso")

        bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=0.078,
                                             location=space.point((0, anatomy.SCARF_Y - 0.05, 0.485)))
        pearl = bpy.context.active_object
        pearl.name = "Pearl"
        pearl.data.shade_smooth()
        pearl.data.materials.append(materials.glossy("PearlShine", materials.PEARL))
        bpy.context.view_layer.update()
        self.attach(pearl, "torso")

        # Two tails of the scarf hang behind the shoulders.
        self.tails = []
        length, width = 0.72, 0.42
        tail_material = materials.tail(length)
        for side in (1, -1):
            outline = [(-width * 0.34, 0)]
            for t in np.linspace(0.08, 1, 14):
                outline.append((-width * (0.34 + 0.36 * math.sin(t * math.pi)) * (1 - t) + width * 0.1 * t, -length * t))
            for t in np.linspace(1, 0.08, 14)[1:]:
                outline.append((width * (0.34 + 0.30 * math.sin(t * math.pi)) * (1 - t) + width * 0.1 * t, -length * t))
            outline.append((width * 0.34, 0))
            pivot = self._add("TailPivot", None)
            pivot.location = space.point((0.22 * side, anatomy.SCARF_Y, -0.33))
            pivot.rotation_euler = (math.radians(26), math.radians(-42 * side), 0)
            tail = self._sticker("ScarfTail", [(x * side, z) for x, z in outline][::side], tail_material, pivot, thickness=0.022)
            bpy.context.view_layer.update()
            self.attach(pivot, "torso")
            pivot["rest"] = tuple(pivot.rotation_euler)
            self.tails.append(pivot)

        # The strap runs from the left shoulder to the pouch on the right hip.
        bpy.ops.mesh.primitive_torus_add(major_radius=0.365, minor_radius=0.018, major_segments=64, minor_segments=10)
        strap = bpy.context.active_object
        strap.name = "Strap"
        strap.data.shade_smooth()
        strap.location = space.point((0, 0.47, 0.0))
        # The ring lies flat; tipping it about the front-to-back axis lifts the left side to the shoulder.
        strap.rotation_euler = (0, math.radians(-46), 0)
        strap.scale = (1.02, 0.86, 1.0)
        strap.data.materials.append(materials.soft("StrapDark", materials.STRAP, roughness=0.5))
        bpy.context.view_layer.update()
        self.attach(strap, "torso")

        bpy.ops.mesh.primitive_cube_add(size=1, location=space.point((-0.30, 0.31, 0.25)))
        pouch = bpy.context.active_object
        pouch.name = "Pouch"
        pouch.scale = (0.25, 0.11, 0.21)
        pouch.rotation_euler = (0, math.radians(-6), math.radians(-20))
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        bevel = pouch.modifiers.new("round", "BEVEL")
        bevel.width = 0.045
        bevel.segments = 8
        pouch.data.shade_smooth()
        pouch.data.materials.append(materials.soft("PouchViolet", materials.POUCH, roughness=0.42, subsurface=0.2))
        white = materials.glow("PouchMark", (1, 1, 1, 1), 1.2)
        # A rounded square with a tick in it.
        corner, half = 0.022, 0.064
        frame = []
        for cx, cz, start in ((half - corner, half - corner, 0), (-half + corner, half - corner, 90),
                              (-half + corner, -half + corner, 180), (half - corner, -half + corner, 270)):
            for angle in np.linspace(start, start + 90, 5):
                frame.append((cx + corner * math.cos(math.radians(angle)), cz + corner * math.sin(math.radians(angle))))
        self._curve("PouchFrame", frame, 0.013, white, pouch, closed=True, location=(0, -0.058, 0), smooth=False)
        self._curve("PouchTick", [(-0.032, 0.002), (-0.010, -0.024), (0.034, 0.028)], 0.017, white, pouch,
                    location=(0, -0.058, 0), smooth=False)
        bpy.context.view_layer.update()
        self.attach(pouch, "torso")

    # ---- hands ---------------------------------------------------------------------------

    def _build_hands(self):
        hands = []
        for side, name in ((1, "Left"), (-1, "Right")):
            hand = self._add("Hand" + name, None)
            hand.empty_display_size = 0.05
            hand.location = space.point((anatomy.HAND[0] * side, anatomy.HAND[1], anatomy.HAND[2]))
            bpy.context.view_layer.update()
            self.attach(hand, "arm" + name)
            hands.append(hand)
        return hands

    # ---- posing --------------------------------------------------------------------------

    def apply(self, pose, sway):
        """Puts the whole character into a pose (buddy.pose.Pose) with loose parts swung by `sway`."""
        width = 1 / math.sqrt(max(0.3, pose.squash))
        self.set_joint("ground", turn=space.rotation(pitch=pose.flip, yaw=pose.facing + pose.spin, roll=pose.tumble),
                       stretch=space.scale(width, pose.squash, width), shift=(pose.shift_x, pose.shift_y, 0))
        self.set_joint("pelvis", shift=(0, pose.lift, 0))
        self.set_joint("torso", turn=space.rotation(pitch=pose.pitch, yaw=pose.twist, roll=pose.roll))
        head_width = 1 / math.sqrt(max(0.3, pose.head_squash))
        self.set_joint("head", turn=space.rotation(pitch=pose.head_pitch, yaw=pose.head_yaw, roll=pose.head_roll),
                       stretch=space.scale(head_width, pose.head_squash, head_width))
        self.set_joint("armLeft", turn=space.rotation(pitch=-pose.arm_l_swing, roll=pose.arm_l_raise))
        self.set_joint("armRight", turn=space.rotation(pitch=-pose.arm_r_swing, roll=-pose.arm_r_raise))
        self.set_joint("legLeft", turn=space.rotation(pitch=-pose.leg_l_swing, roll=pose.leg_l_spread))
        self.set_joint("legRight", turn=space.rotation(pitch=-pose.leg_r_swing, roll=-pose.leg_r_spread))
        self.set_joint("tuftLow", turn=space.rotation(pitch=sway.tuft_forward, roll=sway.tuft_side))
        self.set_joint("tuftHigh", turn=space.rotation(pitch=sway.tuft_forward * 1.4, roll=sway.tuft_side * 1.6))
        self.set_joint("earLeft", turn=space.rotation(roll=sway.ears))
        self.set_joint("earRight", turn=space.rotation(roll=-sway.ears))
        for index, pivot in enumerate(self.tails):
            side = 1 if index == 0 else -1
            rest = pivot["rest"]
            pivot.rotation_euler = (rest[0] + sway.tails_back, rest[1] + sway.tails_side * side * 0.5, rest[2] + sway.tails_side)

    def set_face(self, expression, eye_open, look_x, look_y):
        self.express(expression)
        for parts in self.eyes.values():
            group = parts["open"]
            group.scale = (self._eye_size, 1, self._eye_size * max(0.05, eye_open))
            group.location = (look_x * 0.024, 0, look_y * 0.02)


    def set_joint(self, bone, turn=None, stretch=None, shift=None, frame=None):
        """Poses one bone. `turn` and `stretch` are Blender matrices from buddy.space; `shift` is a model-space offset."""
        pose_bone = self.rig.pose.bones[bone]
        rest = pose_bone.bone.matrix_local.to_3x3()
        matrix = (turn or Matrix.Identity(3)) @ (stretch or Matrix.Identity(3))
        basis = (rest.inverted() @ matrix @ rest).to_4x4()
        if shift is not None:
            basis.translation = rest.inverted() @ space.point(shift)
        pose_bone.matrix_basis = basis
        if frame is not None:
            pose_bone.rotation_mode = "QUATERNION"
            for path in ("location", "rotation_quaternion", "scale"):
                pose_bone.keyframe_insert(path, frame=frame)
