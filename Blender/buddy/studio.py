"""Lights, camera and render settings."""

import math

import bpy

from . import materials, space


class Studio:
    def __init__(self, scene, collection):
        self.scene = scene
        self.collection = collection
        self._build_world()
        self._build_lights()
        self.camera = self._build_camera()
        self._build_floor()

    def _add(self, name, data):
        obj = bpy.data.objects.new(name, data)
        self.collection.objects.link(obj)
        return obj

    def _build_world(self):
        """Soft light from everywhere: pale sky above, a warm pink bounce from below."""
        world = bpy.data.worlds.new("Studio")
        world.use_nodes = True
        nodes, links = world.node_tree.nodes, world.node_tree.links
        background = nodes["Background"]
        coordinates = nodes.new("ShaderNodeTexCoord")
        split = nodes.new("ShaderNodeSeparateXYZ")
        links.new(coordinates.outputs["Generated"], split.inputs["Vector"])
        ramp = nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = 0.25
        ramp.color_ramp.elements[0].color = (1.0, 0.72, 0.82, 1)
        ramp.color_ramp.elements[1].position = 0.75
        ramp.color_ramp.elements[1].color = (0.80, 0.86, 1.0, 1)
        remap = nodes.new("ShaderNodeMapRange")
        remap.inputs["From Min"].default_value = -1
        remap.inputs["From Max"].default_value = 1
        links.new(split.outputs["Z"], remap.inputs["Value"])
        links.new(remap.outputs["Result"], ramp.inputs["Fac"])
        links.new(ramp.outputs["Color"], background.inputs["Color"])
        background.inputs["Strength"].default_value = 0.6
        self.scene.world = world

    def _light(self, name, position, energy, color, size):
        data = bpy.data.lights.new(name, "AREA")
        data.energy = energy
        data.color = color
        data.shape = "DISK"
        data.size = size
        light = self._add(name, data)
        light.location = space.point(position)
        light.rotation_euler = space.aim(light.location, space.point((0, 1.15, 0)))
        return light

    def _build_lights(self):
        self._light("Key", (-3.4, 5.2, 5.6), 330, (1.0, 0.96, 0.90), 5.0)
        self._light("Fill", (5.5, 2.0, 3.5), 60, (0.72, 0.80, 1.0), 6.0)
        self._light("RimPink", (2.8, 4.6, -5.5), 170, (1.0, 0.66, 0.90), 3.0)
        self._light("RimBlue", (-3.8, 2.8, -5.0), 110, (0.60, 0.74, 1.0), 3.0)

    def _build_camera(self):
        data = bpy.data.cameras.new("Camera")
        data.sensor_fit = "VERTICAL"
        camera = self._add("Camera", data)
        self.scene.camera = camera
        return camera

    TILT = 8.0

    def frame_ortho(self, width, ground_fraction, distance=14.0):
        """The live view: orthographic, `width` body units wide and high, the ground `ground_fraction` up from the bottom."""
        tilt = math.radians(self.TILT)
        centre_y = (width / 2 - ground_fraction * width) / math.cos(tilt)
        location = space.point((0, centre_y + distance * math.sin(tilt), distance * math.cos(tilt)))
        self.camera.data.type = "ORTHO"
        self.camera.data.ortho_scale = width
        self.camera.location = location
        self.camera.rotation_euler = space.aim(location, space.point((0, centre_y, 0)))

    def frame(self, centre_y, height, tilt_degrees=8.0, distance=14.0):
        """Aims the camera at a point `centre_y` above the ground so that `height` body units fill the picture."""
        tilt = math.radians(tilt_degrees)
        location = space.point((0, centre_y + distance * math.sin(tilt), distance * math.cos(tilt)))
        self.camera.location = location
        self.camera.rotation_euler = space.aim(location, space.point((0, centre_y, 0)))
        self.camera.data.angle_y = 2 * math.atan(height / 2 / distance)

    def _build_floor(self):
        """There is no floor on a desktop, only a soft spot of shadow under the feet."""
        rings, segments = 16, 48
        vertices, faces, fade = [(0.0, 0.0, 0.0)], [], [1.0]
        for ring in range(1, rings + 1):
            radius = ring / rings
            for segment in range(segments):
                angle = 2 * math.pi * segment / segments
                vertices.append((radius * math.cos(angle), radius * math.sin(angle), 0.0))
                # Darkest in the middle, gone at the rim.
                fade.append(0.55 * (1 - radius) ** 1.6)
        for segment in range(segments):
            faces.append((0, 1 + segment, 1 + (segment + 1) % segments))
        for ring in range(1, rings):
            inner, outer = 1 + (ring - 1) * segments, 1 + ring * segments
            for segment in range(segments):
                following = (segment + 1) % segments
                faces.append((inner + segment, outer + segment, outer + following, inner + following))
        mesh = bpy.data.meshes.new("ContactShadow")
        mesh.from_pydata(vertices, [], faces)
        attribute = mesh.attributes.new("fade", "FLOAT", "POINT")
        attribute.data.foreach_set("value", fade)
        shadow = self._add("ContactShadow", mesh)
        shadow.location = (0, 0, 0.003)
        shadow.scale = (1.15, 0.9, 1)
        shadow.data.materials.append(materials.contact_shadow())
        # It is only seen by the camera: it must not darken or reflect onto the character.
        for ray in ("diffuse", "glossy", "transmission", "volume_scatter", "shadow"):
            setattr(shadow, "visible_" + ray, False)
        self.shadow = shadow

    def setup_render(self, width, height, samples=96):
        scene = self.scene
        render = scene.render
        render.engine = "CYCLES"
        render.resolution_x = width
        render.resolution_y = height
        render.resolution_percentage = 100
        render.film_transparent = True
        render.image_settings.file_format = "PNG"
        render.image_settings.color_mode = "RGBA"
        scene.view_settings.view_transform = "Standard"
        scene.view_settings.look = "None"
        scene.cycles.samples = samples
        scene.cycles.use_denoising = True
        scene.cycles.device = "GPU"
        try:
            preferences = bpy.context.preferences.addons["cycles"].preferences
            preferences.compute_device_type = "METAL"
            preferences.get_devices()
            for device in preferences.devices:
                device.use = True
        except Exception as error:  # No GPU: Cycles falls back to the processor.
            print("GPU not set:", error)
