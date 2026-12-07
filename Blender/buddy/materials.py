"""Materials. Every function builds one node material."""

import bpy

WHITE = (1.0, 0.985, 0.99, 1)
COOL = (0.74, 0.80, 1.0, 1)
BLUSH = (1.0, 0.50, 0.60, 1)
INK = (0.025, 0.025, 0.085, 1)
MOUTH = (0.80, 0.16, 0.26, 1)
TONGUE = (1.0, 0.50, 0.58, 1)
SCARF_BLUE = (0.16, 0.36, 0.95, 1)
SCARF_VIOLET = (0.42, 0.30, 0.92, 1)
SCARF_PINK = (0.98, 0.56, 0.86, 1)
PEARL = (0.86, 0.90, 1.0, 1)
POUCH = (0.36, 0.30, 0.84, 1)
STRAP = (0.10, 0.10, 0.22, 1)

# The forest fairy: leaf greens, cream, acorn brown, a daisy, and wings like a dragonfly's.
CREAM = (1.0, 0.93, 0.80, 1)
LEAF_DARK = (0.155, 0.323, 0.076, 1)
LEAF_LIGHT = (0.462, 0.604, 0.195, 1)
LEAF_VEIN = (0.50, 0.66, 0.22, 1)
PETAL = (1.0, 0.985, 0.95, 1)
DAISY_CENTRE = (1.0, 0.66, 0.08, 1)
ACORN = (0.485, 0.195, 0.048, 1)
ACORN_CAP = (0.23, 0.11, 0.04, 1)
LEATHER = (0.20, 0.085, 0.03, 1)
WING_FILM = (0.86, 0.96, 0.93, 1)
WING_GLOW = (1.0, 0.84, 0.52, 1)
BUTTERFLY = (1.0, 0.42, 0.55, 1)

# Bellplume, the magical idol: pink hair fading to peach and gold, a mulberry capelet with gold piping, a cream dress.
BELL_HAIR_PINK = (0.80, 0.16, 0.23, 1)
BELL_HAIR_PEACH = (0.93, 0.33, 0.21, 1)
BELL_HAIR_GOLD = (0.96, 0.56, 0.16, 1)
BELL_MULBERRY = (0.16, 0.014, 0.05, 1)
BELL_CREAM = (0.95, 0.85, 0.74, 1)
BELL_CORAL = (0.84, 0.12, 0.15, 1)
BELL_PEACH = (0.96, 0.44, 0.25, 1)
BELL_GOLD = (0.92, 0.52, 0.10, 1)
BELL_PEARL = (0.92, 0.88, 0.84, 1)
BELL_PLUME = (1.0, 0.62, 0.12, 1)
BELL_PLUME_LIGHT = (1.0, 0.86, 0.45, 1)

# The Vicious Dragon Prince: crimson, obsidian, antique gold, ruby and silver white.
DRAGON_SILVER = (0.80, 0.79, 0.86, 1)
DRAGON_SILVER_SHADE = (0.40, 0.38, 0.52, 1)
DRAGON_CRIMSON = (0.36, 0.012, 0.03, 1)
DRAGON_CRIMSON_DARK = (0.10, 0.004, 0.012, 1)
# The wing membrane: a saturated ruby red, shading to a deep maroon by the bones.
DRAGON_WING_RUBY = (0.52, 0.006, 0.028, 1)
DRAGON_WING_SHADOW = (0.055, 0.002, 0.008, 1)
DRAGON_OBSIDIAN = (0.016, 0.014, 0.02, 1)
DRAGON_GOLD = (0.70, 0.42, 0.11, 1)
DRAGON_RUBY = (0.55, 0.0, 0.025, 1)
DRAGON_EYE = (0.30, 0.0, 0.02, 1)
DRAGON_LEATHER = (0.13, 0.05, 0.022, 1)
DRAGON_PARCHMENT = (0.86, 0.66, 0.36, 1)


def _principled(name):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    return material, material.node_tree.nodes["Principled BSDF"]


def _set(node, **inputs):
    """Sets inputs by their names; names that this Blender version does not have are skipped."""
    for key, value in inputs.items():
        label = key.replace("_", " ")
        if label in node.inputs:
            node.inputs[label].default_value = value


SKIN = dict(Roughness=0.46, Subsurface_Weight=1.0, Subsurface_Radius=(1.0, 0.72, 0.86), Subsurface_Scale=0.08,
            Sheen_Weight=0.25, Sheen_Tint=(0.78, 0.80, 1.0, 1), Coat_Weight=0.06)
SATIN = dict(Roughness=0.62, Sheen_Weight=1.0, Sheen_Tint=(0.75, 0.85, 1.0, 1), Subsurface_Weight=0.3,
             Subsurface_Radius=(0.4, 0.5, 1.0), Subsurface_Scale=0.03)
LEAF = dict(Roughness=0.48, Subsurface_Weight=0.3, Subsurface_Radius=(0.6, 1.0, 0.3), Subsurface_Scale=0.03,
            Sheen_Weight=0.35, Sheen_Tint=(0.9, 1.0, 0.8, 1), Coat_Weight=0.12)
FILM = dict(Roughness=0.12, Coat_Weight=1.0, Coat_Roughness=0.03, Sheen_Weight=0.6, Sheen_Tint=(1.0, 0.9, 1.0, 1),
            Emission_Strength=0.35)
HAIR = dict(Roughness=0.32, Sheen_Weight=0.8, Sheen_Tint=(0.8, 1.0, 1.0, 1), Subsurface_Weight=0.35,
            Subsurface_Radius=(0.4, 1.0, 0.9), Subsurface_Scale=0.04, Coat_Weight=0.35, Coat_Roughness=0.15)
TAIL = dict(Roughness=0.5, Sheen_Weight=1.0, Emission_Strength=0.25, Subsurface_Weight=0.4,
            Subsurface_Radius=(1.0, 0.6, 1.0), Subsurface_Scale=0.05)


def solid(name, color, settings, emission=False):
    """One flat colour with a given set of shader settings: what the matcaps are rendered from."""
    material, shader = _principled(name)
    _set(shader, Base_Color=color, **settings)
    if emission:
        _set(shader, Emission_Color=color)
    return material


def skin():
    """Soft white skin that light sinks into. The mesh carries a 'paint' colour: red = cool tips, green = blush."""
    material, shader = _principled("Skin")
    nodes, links = material.node_tree.nodes, material.node_tree.links
    paint = nodes.new("ShaderNodeAttribute")
    paint.attribute_name = "paint"
    split = nodes.new("ShaderNodeSeparateColor")
    links.new(paint.outputs["Color"], split.inputs["Color"])
    tips = nodes.new("ShaderNodeMix")
    tips.data_type = "RGBA"
    tips.inputs["A"].default_value = WHITE
    tips.inputs["B"].default_value = COOL
    links.new(split.outputs["Red"], tips.inputs["Factor"])
    blush = nodes.new("ShaderNodeMix")
    blush.data_type = "RGBA"
    blush.inputs["B"].default_value = BLUSH
    links.new(tips.outputs["Result"], blush.inputs["A"])
    links.new(split.outputs["Green"], blush.inputs["Factor"])
    links.new(blush.outputs["Result"], shader.inputs["Base Color"])
    _set(shader, **SKIN)
    return material


def soft(name, color, roughness=0.5, sheen=0.0, subsurface=0.0):
    material, shader = _principled(name)
    _set(shader, Base_Color=color, Roughness=roughness, Sheen_Weight=sheen, Subsurface_Weight=subsurface,
         Subsurface_Radius=(1.0, 0.5, 0.5), Subsurface_Scale=0.04)
    return material


def glossy(name, color, coat=1.0):
    material, shader = _principled(name)
    _set(shader, Base_Color=color, Roughness=0.10, Coat_Weight=coat, Coat_Roughness=0.03)
    return material


def glow(name, color, strength):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    nodes.clear()
    emission = nodes.new("ShaderNodeEmission")
    emission.inputs["Color"].default_value = color
    emission.inputs["Strength"].default_value = strength
    output = nodes.new("ShaderNodeOutputMaterial")
    links.new(emission.outputs["Emission"], output.inputs["Surface"])
    return material


def _gradient(material, axis, stops, low=-1.0, high=1.0):
    """A colour ramp along one of the object's own axes. Returns the ramp's colour output."""
    nodes, links = material.node_tree.nodes, material.node_tree.links
    coordinates = nodes.new("ShaderNodeTexCoord")
    split = nodes.new("ShaderNodeSeparateXYZ")
    links.new(coordinates.outputs["Object"], split.inputs["Vector"])
    remap = nodes.new("ShaderNodeMapRange")
    remap.inputs["From Min"].default_value = low
    remap.inputs["From Max"].default_value = high
    links.new(split.outputs[axis], remap.inputs["Value"])
    ramp = nodes.new("ShaderNodeValToRGB")
    elements = ramp.color_ramp.elements
    while len(elements) < len(stops):
        elements.new(0.5)
    for element, (position, color) in zip(elements, stops):
        element.position = position
        element.color = color
    links.new(remap.outputs["Result"], ramp.inputs["Fac"])
    return ramp.outputs["Color"]


def eye():
    """A dark glossy eye with a warm glow in its lower half."""
    material, shader = _principled("Eye")
    _set(shader, Base_Color=(0.012, 0.012, 0.045, 1), Roughness=0.05, Coat_Weight=1.0, Coat_Roughness=0.02)
    color = _gradient(material, "Z", [(0.0, (0.95, 0.42, 0.10, 1)), (0.30, (0.30, 0.10, 0.30, 1)), (0.55, (0, 0, 0, 1))])
    material.node_tree.links.new(color, shader.inputs["Emission Color"])
    _set(shader, Emission_Strength=1.6)
    return material


def scarf():
    material, shader = _principled("Scarf")
    color = _gradient(material, "X", [(0.0, SCARF_BLUE), (1.0, SCARF_VIOLET)], low=-0.5, high=0.5)
    material.node_tree.links.new(color, shader.inputs["Base Color"])
    _set(shader, **SATIN)
    return material


def tail(length):
    """Scarf tails: blue at the knot, violet, then pink at the tip, glowing a little."""
    material, shader = _principled("ScarfTail")
    color = _gradient(material, "Z", [(0.0, SCARF_PINK), (0.5, SCARF_VIOLET), (1.0, SCARF_BLUE)], low=-length, high=0.0)
    links = material.node_tree.links
    links.new(color, shader.inputs["Base Color"])
    links.new(color, shader.inputs["Emission Color"])
    _set(shader, **TAIL)
    return material


def contact_shadow():
    """A soft dark spot under the feet that fades to nothing: the shadow on a floor that is not there.
    The mesh carries a 'fade' value per vertex: 1 in the middle, 0 at the rim."""
    material = bpy.data.materials.new("ContactShadow")
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    nodes.clear()
    fade = nodes.new("ShaderNodeAttribute")
    fade.attribute_name = "fade"
    clear = nodes.new("ShaderNodeBsdfTransparent")
    dark = nodes.new("ShaderNodeEmission")
    dark.inputs["Color"].default_value = (0.03, 0.025, 0.12, 1)
    mix = nodes.new("ShaderNodeMixShader")
    links.new(fade.outputs["Fac"], mix.inputs[0])
    links.new(clear.outputs["BSDF"], mix.inputs[1])
    links.new(dark.outputs["Emission"], mix.inputs[2])
    output = nodes.new("ShaderNodeOutputMaterial")
    links.new(mix.outputs["Shader"], output.inputs["Surface"])
    return material


def gold(name, color):
    """Polished brass: the bells, the piping and the mic."""
    material, shader = _principled(name)
    _set(shader, Base_Color=color, Metallic=0.85, Roughness=0.24, Coat_Weight=0.4, Coat_Roughness=0.08)
    return material
