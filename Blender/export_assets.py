"""Exports the character for the live app: meshes, skeleton, baked shadows in the creases, and matcaps.

A matcap is a ball of each material rendered by Cycles under the studio lights, seen from the app's camera.
The app shades every surface by looking up its facing direction in that picture, so the live character
gets the soft, film-quality light of the Blender render at any pose.

    Blender -b --factory-startup --python export_assets.py -- --out ../Resources/Buddy
"""

import argparse
import json
import math
import os
import sys
import time

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from buddy import anatomy, materials, space  # noqa: E402
from buddy.character import Character  # noqa: E402
from buddy.fairy import FairyOutfit, WING_LOBES, wing_matrix  # noqa: E402
from buddy.bellplume import BellplumeOutfit  # noqa: E402
from buddy.dragon import DragonOutfit  # noqa: E402
from buddy.foods import Meals  # noqa: E402
from buddy.life import Life  # noqa: E402
from buddy.props import Props  # noqa: E402
from buddy.studio import Studio  # noqa: E402

parser = argparse.ArgumentParser()
parser.add_argument("--out", required=True)
parser.add_argument("--matcap-size", type=int, default=512)
parser.add_argument("--matcap-samples", type=int, default=192)
parser.add_argument("--skip-matcaps", action="store_true")
parser.add_argument("--matcaps", help="render only these matcaps (comma separated), keeping the others as they are")
parser.add_argument("--reference", action="store_true", help="also render the rest pose with Cycles from the app camera")
arguments = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
OUT = os.path.abspath(arguments.out)
os.makedirs(os.path.join(OUT, "matcaps"), exist_ok=True)

FRAME_WIDTH = 3.6
GROUND_FRACTION = 0.12

# Blender (x, y, z) -> model (x, z, -y)
AXES = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], dtype=np.float64)


def model_matrix(obj):
    world = np.array(obj.matrix_world, dtype=np.float64)
    result = np.eye(4)
    result[:3, :3] = AXES @ world[:3, :3] @ AXES.T
    result[:3, 3] = AXES @ world[:3, 3]
    return result


started = time.time()
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
collection = scene.collection
character = Character(collection, cell=0.02)
studio = Studio(scene, collection)
props = Props(character, studio, collection)
fairy = FairyOutfit(character, cell=0.02)
bellplume = BellplumeOutfit(character, cell=0.02)
dragon = DragonOutfit(character, cell=0.02)
meals = Meals(collection)
life = Life(collection)
studio.frame_ortho(FRAME_WIDTH, GROUND_FRACTION)
props.bubble.scale = (1, 1, 1)
for obj in bpy.data.objects:
    obj.hide_viewport = False
    obj.hide_render = False
bpy.context.view_layer.update()
print(f"scene built in {time.time() - started:.1f}s")

blob = bytearray()
parts = []
anchors = {}


def store(array, dtype):
    data = np.ascontiguousarray(array, dtype=dtype).tobytes()
    while len(blob) % 16:
        blob.append(0)
    offset = len(blob)
    blob.extend(data)
    return {"offset": offset, "length": len(data)}


def add_anchor(name, matrix, parent, kind):
    """`kind` is "bone" (parent is a bone name) or "anchor" (parent is another anchor). The matrix is in model space."""
    anchors[name] = {"matrix": matrix.T.ravel().tolist(), "parent": parent, "kind": kind}


def mesh_of(obj, depsgraph):
    """Triangles, positions and normals of an object's evaluated mesh, in model space."""
    evaluated = obj.evaluated_get(depsgraph)
    mesh = evaluated.to_mesh()
    mesh.calc_loop_triangles()
    count = len(mesh.vertices)
    positions = np.empty(count * 3, dtype=np.float64)
    mesh.vertices.foreach_get("co", positions)
    normals = np.empty(count * 3, dtype=np.float64)
    mesh.vertices.foreach_get("normal", normals)
    triangles = np.empty(len(mesh.loop_triangles) * 3, dtype=np.int64)
    mesh.loop_triangles.foreach_get("vertices", triangles)
    evaluated.to_mesh_clear()
    world = np.array(obj.matrix_world, dtype=np.float64)
    positions = positions.reshape(-1, 3) @ world[:3, :3].T + world[:3, 3]
    normals = normals.reshape(-1, 3) @ np.linalg.inv(world[:3, :3])
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
    return positions @ AXES.T, normals @ AXES.T, triangles


def add_part(name, objects, anchor, shading, group=None, paint=None, emission=None, outfit=None):
    """One drawable piece. Its vertices are stored in the anchor's own frame. A part of one outfit ("classic",
    "forestFairy", "bellplume", "dragonPrince") shows only while the buddy wears it, a part of "!dragonPrince" in every
    outfit but that one; parts without an outfit are always there."""
    depsgraph = bpy.context.evaluated_depsgraph_get()
    all_positions, all_normals, all_triangles = [], [], []
    base = 0
    for obj in objects:
        positions, normals, triangles = mesh_of(obj, depsgraph)
        all_positions.append(positions)
        all_normals.append(normals)
        all_triangles.append(triangles + base)
        base += len(positions)
    positions = np.concatenate(all_positions)
    normals = np.concatenate(all_normals)
    triangles = np.concatenate(all_triangles)
    matrix = np.array(anchors[anchor]["matrix"]).reshape(4, 4).T
    inverse = np.linalg.inv(matrix)
    local = positions @ inverse[:3, :3].T + inverse[:3, 3]
    local_normals = normals @ matrix[:3, :3]
    local_normals /= np.maximum(np.linalg.norm(local_normals, axis=1, keepdims=True), 1e-9)
    if paint is None:
        paint = np.zeros((len(local), 4))
        paint[:, 3] = 1.0
    entry = {
        "name": name, "anchor": anchor, "group": group, "shading": shading,
        "vertexCount": len(local), "triangleCount": len(triangles) // 3,
        "positions": store(local, np.float32), "normals": store(local_normals, np.float32),
        "paint": store(paint(local, positions) if callable(paint) else paint, np.float32),
        "triangles": store(triangles, np.uint32),
        "outfit": outfit,
    }
    if emission is not None:
        entry["emission"] = store(emission(local, positions), np.float32)
    parts.append(entry)
    return entry


# ---- skeleton -------------------------------------------------------------------------------

bones = []
for name in anatomy.BONES:
    bones.append({"name": name, "pivot": list(anatomy.PIVOTS[name]), "parent": anatomy.PARENTS.get(name)})


def identity_anchor(name, bone):
    add_anchor(name, np.eye(4), bone, "bone")


# ---- skins ----------------------------------------------------------------------------------

identity_anchor("model", None)


def skin_part(name, source, wearing, shading, outfit):
    """Bakes the soft shadow in the creases of one body (only it and what it wears cast it) and stores it as a
    skinned part."""
    started = time.time()
    source.modifiers["skeleton"].show_viewport = False
    source.modifiers["smooth"].levels = 1
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    skin_mesh = bpy.data.meshes.new_from_object(source.evaluated_get(depsgraph), preserve_all_data_layers=True,
                                                depsgraph=depsgraph)
    skin = bpy.data.objects.new(name + "Bake", skin_mesh)
    collection.objects.link(skin)
    skin.matrix_world = source.matrix_world
    source.hide_render = True
    source.hide_viewport = True
    print(f"{name}: {len(skin_mesh.vertices)} vertices, {len(skin_mesh.polygons)} faces ({time.time() - started:.1f}s)")

    started = time.time()
    scene.render.engine = "CYCLES"
    scene.cycles.device = "GPU"
    scene.cycles.samples = 128
    scene.world.light_settings.distance = 0.45
    # Props, face parts and the other outfit must not cast the crease shadows.
    casting = {skin.name} | set(wearing)
    hidden_for_bake = [obj for obj in bpy.data.objects if obj.type in ("MESH", "CURVE", "FONT") and obj.name not in casting
                       and not obj.hide_render]
    for obj in hidden_for_bake:
        obj.hide_render = True
    ao = skin_mesh.color_attributes.new("ao", "FLOAT_COLOR", "POINT")
    skin_mesh.color_attributes.active_color = ao
    bpy.ops.object.select_all(action="DESELECT")
    skin.select_set(True)
    bpy.context.view_layer.objects.active = skin
    bpy.ops.object.bake(type="AO", target="VERTEX_COLORS")
    occlusion = np.empty(len(skin_mesh.vertices) * 4, dtype=np.float32)
    skin_mesh.color_attributes["ao"].data.foreach_get("color", occlusion)
    occlusion = occlusion.reshape(-1, 4)[:, 0]
    for obj in hidden_for_bake:
        obj.hide_render = False
    print(f"{name}: AO baked in {time.time() - started:.1f}s, range {occlusion.min():.2f}..{occlusion.max():.2f}")

    paint_layer = np.empty(len(skin_mesh.vertices) * 4, dtype=np.float32)
    skin_mesh.color_attributes["paint"].data.foreach_get("color", paint_layer)
    paint_layer = paint_layer.reshape(-1, 4)

    positions, normals, triangles = mesh_of(skin, bpy.context.evaluated_depsgraph_get())
    group_names = [group.name for group in skin.vertex_groups]
    indices = np.zeros((len(positions), 4), dtype=np.uint16)
    weights = np.zeros((len(positions), 4), dtype=np.float32)
    for vertex in skin_mesh.vertices:
        pairs = sorted(((g.weight, anatomy.BONES.index(group_names[g.group])) for g in vertex.groups), reverse=True)[:4]
        total = sum(weight for weight, _ in pairs) or 1.0
        for slot, (weight, bone) in enumerate(pairs):
            indices[vertex.index, slot] = bone
            weights[vertex.index, slot] = weight / total
    skin_paint = np.stack([paint_layer[:, 0], paint_layer[:, 1], np.zeros(len(positions)), occlusion], axis=1)
    parts.append({
        "name": name, "anchor": "model", "group": None, "shading": shading,
        "vertexCount": len(positions), "triangleCount": len(triangles) // 3,
        "positions": store(positions, np.float32), "normals": store(normals, np.float32),
        "paint": store(skin_paint, np.float32), "triangles": store(triangles, np.uint32),
        "boneIndices": store(indices, np.uint16), "boneWeights": store(weights, np.float32),
        "outfit": outfit,
    })
    # The baked copy stays hidden: the other body's bake must not see it.
    skin.hide_render = True
    skin.hide_viewport = True


classic_wearing = {"Scarf", "Pearl", "Strap", "Pouch"} | {child.name for pivot in character.tails for child in pivot.children}
skin_part("skin", character.skin, classic_wearing, "skin", "classic")
skin_part("fairySkin", fairy.skin, {obj.name for obj in fairy.worn()}, "skinFairy", "forestFairy")
skin_part("bellplumeSkin", bellplume.skin, {obj.name for obj in bellplume.worn()}, "skinBellplume", "bellplume")
skin_part("dragonSkin", dragon.skin, {obj.name for obj in dragon.worn()}, "skinDragon", "dragonPrince")
depsgraph = bpy.context.evaluated_depsgraph_get()

# ---- face -----------------------------------------------------------------------------------


def eye_glow(local, model):
    """The warm glow in the lower half of the eye, as linear emission per vertex (matches materials.eye)."""
    # The ball is a unit sphere scaled (0.112, 0.052, 0.142) in Blender; its own height is the anchor's z (model y).
    height = np.clip((local[:, 1] / 0.142 + 1) / 2, 0, 1)
    stops = [(0.0, np.array([0.95, 0.42, 0.10])), (0.30, np.array([0.30, 0.10, 0.30])), (0.55, np.zeros(3))]
    colour = np.zeros((len(local), 3))
    for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
        inside = (height >= p0) & (height <= p1)
        t = ((height - p0) / (p1 - p0))[:, None]
        colour[inside] = (c0 + (c1 - c0) * t)[inside]
    colour[height < stops[0][0]] = stops[0][1]
    result = np.zeros((len(local), 4))
    result[:, :3] = colour * 1.6
    return result


for side in ("Left", "Right"):
    eye = bpy.data.objects["Eye" + side]
    add_anchor("eye" + side, model_matrix(eye), "head", "bone")
    group = bpy.data.objects["EyeOpen" + side]
    ball = bpy.data.objects["EyeBall" + side]
    shines = [child for child in group.children if child is not ball]
    add_part("eyeBall" + side, [ball], "eye" + side, "eye", group="eyeOpen" + side, emission=eye_glow, outfit="!dragonPrince")
    # The Dragon Prince's eyes are ruby red, under a fierce black lash line.
    add_part("eyeBallDragon" + side, [ball], "eye" + side, "eyeRuby", group="eyeOpen" + side, emission=eye_glow,
             outfit="dragonPrince")
    add_part("eyeLidDragon" + side, [dragon.lids[side]], "eye" + side, "ink", group="eyeOpen" + side, outfit="dragonPrince")
    add_part("eyeShine" + side, shines, "eye" + side, "white", group="eyeOpen" + side)
    add_part("eyeUp" + side, [bpy.data.objects["EyeUp" + side]], "eye" + side, "ink", group="eyeUp" + side)
    add_part("eyeDown" + side, [bpy.data.objects["EyeDown" + side]], "eye" + side, "ink", group="eyeDown" + side)
    brow = bpy.data.objects["Brow" + side]
    add_anchor("brow" + side, model_matrix(brow), "head", "bone")
    add_part("brow" + side, [bpy.data.objects["BrowLine" + side]], "brow" + side, "ink", group="brow" + side)

mouth = bpy.data.objects["Mouth"]
add_anchor("mouth", model_matrix(mouth), "head", "bone")
for key, obj_name in (("smile", "MouthSmile"), ("big", "MouthBig")):
    shape = bpy.data.objects[obj_name]
    tongue = bpy.data.objects[obj_name + "Tongue"]
    add_part("mouth." + key, [shape], "mouth", "mouth", group="mouth." + key)
    add_part("mouth." + key + ".tongue", [tongue], "mouth", "tongue", group="mouth." + key)
    add_part("mouth." + key + ".fangs", [dragon.fangs[key]], "mouth", "white", group="mouth." + key, outfit="dragonPrince")
for key, obj_name, shading in (("line", "MouthLine", "mouth"), ("flat", "MouthFlat", "ink"), ("dot", "MouthDot", "mouth"),
                               ("o", "MouthO", "mouth"), ("wide", "MouthWide", "mouth")):
    add_part("mouth." + key, [bpy.data.objects[obj_name]], "mouth", shading, group="mouth." + key)

bubble_anchor = bpy.data.objects["BubbleAnchor"]
add_anchor("bubble", model_matrix(bubble_anchor), "head", "bone")
add_part("bubble", list(props.bubble.children), "bubble", "bubble", group="bubble")

# ---- outfit ---------------------------------------------------------------------------------

identity_anchor("torsoRest", "torso")


def scarf_paint(local, model):
    """Blue on the right, violet on the left: matcap A to B along x."""
    paint = np.zeros((len(local), 4))
    paint[:, 0] = np.clip((model[:, 0] + 0.5) / 1.0, 0, 1)
    paint[:, 3] = 1
    return paint


add_part("scarf", [bpy.data.objects["Scarf"]], "torsoRest", "scarf", paint=scarf_paint, outfit="classic")
add_part("pearl", [bpy.data.objects["Pearl"]], "torsoRest", "pearl", outfit="classic")
add_part("strap", [bpy.data.objects["Strap"]], "torsoRest", "strap", outfit="classic")
add_part("pouch", [bpy.data.objects["Pouch"]], "torsoRest", "pouch", outfit="classic")
add_part("pouchMark", [bpy.data.objects["PouchFrame"], bpy.data.objects["PouchTick"]], "torsoRest", "white", outfit="classic")

for index, pivot in enumerate(character.tails):
    side = "Left" if index == 0 else "Right"
    add_anchor("tail" + side, model_matrix(pivot), "torso", "bone")
    tail_objects = list(pivot.children)
    length = 0.72

    def tail_paint(local, model, length=length):
        """Pink at the tip, violet, blue at the knot: A to B by red, then to C by green."""
        s = np.clip(1 + local[:, 1] / length, 0, 1)
        paint = np.zeros((len(local), 4))
        paint[:, 0] = np.clip(s / 0.5, 0, 1)
        paint[:, 1] = np.clip((s - 0.5) / 0.5, 0, 1)
        paint[:, 3] = 1
        return paint

    add_part("tail" + side, tail_objects, "tail" + side, "tail", paint=tail_paint, outfit="classic")

# ---- forest fairy -----------------------------------------------------------------------------


def gradient(value):
    """Paint that blends matcap A to B by `value` (0...1 per vertex)."""
    paint = np.zeros((len(value), 4))
    paint[:, 0] = np.clip(value, 0, 1)
    paint[:, 3] = 1
    return paint


# The leaves darken towards their stalks, under the head; the top layer is the lighter green.
add_part("capeLow", fairy.cape_low, "torsoRest", "leaf", outfit="forestFairy",
         paint=lambda local, model: gradient(0.08 + (0.71 - model[:, 1]) / 0.42 * 0.62))
add_part("capeHigh", fairy.cape_high, "torsoRest", "leaf", outfit="forestFairy",
         paint=lambda local, model: gradient(0.5 + (0.745 - model[:, 1]) / 0.28 * 0.5))
add_part("capeVeins", fairy.cape_veins, "torsoRest", "leafVein", outfit="forestFairy")
add_part("claspPetals", fairy.daisy_petals, "torsoRest", "petal", outfit="forestFairy")
add_part("claspMiddle", [fairy.daisy_centre], "torsoRest", "daisyCentre", outfit="forestFairy")
add_part("fairyStrap", [fairy.strap], "torsoRest", "leather", outfit="forestFairy")
add_part("acorn", [fairy.acorn], "torsoRest", "acorn", outfit="forestFairy")
add_part("acornCap", [fairy.acorn_cap], "torsoRest", "acornCap", outfit="forestFairy")

identity_anchor("sproutRest", "tuftLow")
add_part("sproutStem", [fairy.sprout_stem, fairy.sprout_buds[2]], "sproutRest", "leafVein", outfit="forestFairy")
add_part("sproutLeaves", fairy.sprout_leaves, "sproutRest", "leaf", outfit="forestFairy",
         paint=lambda local, model: gradient(np.full(len(local), 0.85)))
add_part("sproutBuds", fairy.sprout_buds[:2], "sproutRest", "petal", outfit="forestFairy")
add_part("sproutCalyx", [fairy.sprout_calyx], "sproutRest", "leaf", outfit="forestFairy",
         paint=lambda local, model: gradient(np.full(len(local), 0.2)))

longest = max(length for _, _, length in WING_LOBES)
for side_sign, side in ((1, "Left"), (-1, "Right")):
    wing = fairy.wings[side_sign]
    add_anchor("wing" + side, wing_matrix(side_sign), "torso", "bone")
    # Warm and glowing towards the edges, clear in the middle.
    add_part("wingFilm" + side, wing["films"], "wing" + side, "wing", outfit="forestFairy",
             paint=lambda local, model: gradient((np.linalg.norm(local[:, :2], axis=1) / (longest * 0.85)) ** 3))
    add_part("wingVein" + side, wing["veins"], "wing" + side, "wingVein", outfit="forestFairy")

# ---- bellplume ------------------------------------------------------------------------------


def hair_paint(value):
    """Pink at the roots, through peach (red towards B) to gold at the tips (green towards C)."""
    value = np.clip(value, 0, 1)
    paint = np.zeros((len(value), 4))
    paint[:, 0] = np.clip(value * 2, 0, 1)
    paint[:, 1] = np.clip(value * 2 - 1, 0, 1)
    paint[:, 3] = 1
    return paint


identity_anchor("headRest", "head")
add_part("bellHair", [bellplume.hair] + bellplume.bangs, "headRest", "hair", outfit="bellplume",
         paint=lambda local, model: hair_paint((1.6 - model[:, 1]) / 0.9 * 0.3))
for side_sign, side in ((1, "Left"), (-1, "Right")):
    root = np.eye(4)
    root[:3, 3] = bellplume.pigtail_root(side_sign)
    add_anchor("pigtail" + side, root, "head", "bone")
    # The twin tails fade from pink through peach to gold down their curls.
    add_part("pigtail" + side, [bellplume.pigtails[side_sign]], "pigtail" + side, "hair", outfit="bellplume",
             paint=lambda local, model: hair_paint(0.05 + np.clip((-local[:, 1] - 0.3) / 0.95, 0, 1) ** 1.2 * 0.95))
add_part("bellBows", bellplume.bows, "headRest", "mulberry", outfit="bellplume")
add_part("bellBowBells", bellplume.bow_bells, "headRest", "gold", outfit="bellplume")
add_part("bellBowPearls", bellplume.bow_pearls, "headRest", "bellPearl", outfit="bellplume")
# The chime plumes sway on the tuft's bones, glowing brighter towards their tips.
add_part("bellPlumes", bellplume.plumes, "sproutRest", "plume", outfit="bellplume",
         paint=lambda local, model: gradient((model[:, 1] - 1.85) / 0.45))
add_part("bellTop", [bellplume.top], "torsoRest", "cream", outfit="bellplume")
add_part("bellCape", bellplume.cape, "torsoRest", "mulberry", outfit="bellplume")
add_part("bellCapePiping", [bellplume.cape_piping], "torsoRest", "gold", outfit="bellplume")
add_part("bellCollarBell", [bellplume.collar_bell], "torsoRest", "gold", outfit="bellplume")
add_part("bellCollarPearls", bellplume.collar_pearls, "torsoRest", "bellPearl", outfit="bellplume")
add_part("bellRibbon", [bellplume.ribbon], "torsoRest", "coral", outfit="bellplume")
add_part("bellSkirt", [bellplume.skirt], "torsoRest", "cream", outfit="bellplume")
add_part("bellUnderskirt", [bellplume.underskirt], "torsoRest", "peach", outfit="bellplume")
add_part("bellPeplum", [bellplume.peplum], "torsoRest", "mulberry", outfit="bellplume")
add_part("bellPeplumPiping", [bellplume.peplum_piping, bellplume.flourish], "torsoRest", "gold", outfit="bellplume")

# ---- the vicious dragon prince ----------------------------------------------------------------


def dragon_hair_paint(local, model):
    """Silver white, a cool lavender in the shadows low down and at the back."""
    shade = np.clip((1.62 - model[:, 1]) / 0.75, 0, 1) * 0.5 + np.clip(-model[:, 2] / 0.6, 0, 1) * 0.2
    return gradient(shade)


DRAGON = "dragonPrince"
add_part("dragonHair", dragon.hair, "headRest", "hairDragon", outfit=DRAGON, paint=dragon_hair_paint)
add_part("dragonHorns", dragon.horns, "headRest", "obsidian", outfit=DRAGON)
add_part("dragonHornBands", dragon.horn_bands, "headRest", "antiqueGold", outfit=DRAGON)
add_part("dragonCrown", [dragon.crown], "headRest", "antiqueGold", outfit=DRAGON)
add_part("dragonCrownInlay", [dragon.crown_inlay], "headRest", "obsidian", outfit=DRAGON)
add_part("dragonCrownGems", dragon.crown_gems, "headRest", "ruby", outfit=DRAGON)
add_part("dragonMantle", dragon.mantle, "torsoRest", "obsidian", outfit=DRAGON)
add_part("dragonMantleRims", dragon.mantle_rims, "torsoRest", "antiqueGold", outfit=DRAGON)
add_part("dragonCollar", [dragon.collar], "torsoRest", "crimson", outfit=DRAGON,
         paint=lambda local, model: gradient(np.full(len(local), 0.15)))
add_part("dragonGold", [dragon.collar_trim, dragon.clasp, dragon.cape_trim, dragon.pouch_gold], "torsoRest", "antiqueGold",
         outfit=DRAGON)
add_part("dragonClaspGem", [dragon.clasp_gem], "torsoRest", "ruby", outfit=DRAGON)
add_part("dragonCape", [dragon.cape], "torsoRest", "crimson", outfit=DRAGON,
         paint=lambda local, model: gradient(dragon.cape_paint(model)))
add_part("dragonPouch", [dragon.strap, dragon.pouch], "torsoRest", "dragonLeather", outfit=DRAGON)
for side_sign, side in ((1, "Left"), (-1, "Right")):
    wing = dragon.wings[side_sign]
    # The membrane is a ruby red, shading to maroon along the bones and where it grows from the arm.
    add_part("dragonWingFilm" + side, [wing["film"]], "wing" + side, "wingMembrane", outfit=DRAGON,
             paint=lambda local, model: gradient(dragon.wing_paint(local)))
    add_part("dragonWingBones" + side, [wing["bones"]], "wing" + side, "obsidian", outfit=DRAGON)
    add_part("dragonWingClaws" + side, [wing["claws"]], "wing" + side, "antiqueGold", outfit=DRAGON)
tail_root = np.eye(4)
tail_root[:3, 3] = dragon.tail_root()
add_anchor("dragonTail", tail_root, "torso", "bone")
# The tail matches the wings: ruby, maroon in the grooves between its rings and where it grows from the body.
add_part("dragonTail", [dragon.tail], "dragonTail", "wingMembrane", outfit=DRAGON,
         paint=lambda local, model: gradient(dragon.tail_paint(model)))
add_part("dragonTailSpade", [dragon.tail_spade], "dragonTail", "antiqueGold", outfit=DRAGON)

# ---- props ----------------------------------------------------------------------------------

for index, hand in enumerate(character.hands):
    side = "Left" if index == 0 else "Right"
    add_anchor("hand" + side, model_matrix(hand), "arm" + side, "bone")
    dumbbell = props.dumbbells[index]
    pieces = list(dumbbell.children)
    bars = [piece for piece in pieces if "Bar" in piece.data.materials[0].name]
    weights_ = [piece for piece in pieces if piece not in bars]
    add_part("dumbbellBar" + side, bars, "hand" + side, "strap", group="dumbbell" + side)
    add_part("dumbbellWeights" + side, weights_, "hand" + side, "dumbbell", group="dumbbell" + side)
    mic = bellplume.mics[1 if index == 0 else -1]
    add_part("bellMicHandle" + side, [mic["handle"]], "hand" + side, "mulberry", group="bellMic" + side)
    add_part("bellMicHead" + side, [mic["head"]], "hand" + side, "gold", group="bellMic" + side)
    add_part("bellMicPearl" + side, [mic["pearl"]], "hand" + side, "bellPearl", group="bellMic" + side)

# The Dragon Prince's props: the checklist scroll in its left hand, the gold coin and the mug in its right.
for prop, name, side in ((dragon.scroll, "dragonScroll", "Left"), (dragon.coin, "dragonCoin", "Right"),
                         (dragon.mug, "dragonMug", "Right")):
    for shading, obj in prop.items():
        shading = {"gold": "antiqueGold"}.get(shading, shading)
        add_part(f"{name}.{shading}", [obj], "hand" + side, shading, group=name,
                 paint=(lambda local, model: gradient(np.zeros(len(local)))) if shading == "crimson" else None)

# Meals: each dish hangs on its own anchor in the hand that holds it (so it pops and shrinks about its middle),
# coloured by its vertex paint over a white matcap. The fork and spoon hang in the right hand, a bite on their tip.


def translation(point):
    matrix = np.eye(4)
    matrix[:3, 3] = point
    return matrix


for food_id, dish in meals.dishes.items():
    anchor = "food." + food_id
    add_anchor(anchor, translation(dish["centre"]), "hand" + ("Left" if dish["hand"] > 0 else "Right"), "anchor")
    for shading, (obj, paint) in dish["objects"].items():
        add_part(f"{anchor}.{shading}", [obj], anchor, shading, group=anchor, paint=paint, outfit=dish["skin"])
add_anchor("utensil", translation(meals.utensil_root), "handRight", "anchor")
for (kind, skin), objects in meals.utensils.items():
    for shading, (obj, paint) in objects.items():
        add_part(f"{kind}.{skin}.{shading}", [obj], "utensil", shading, group=f"{kind}.{skin}", paint=paint, outfit=skin)
add_anchor("bite", translation(meals.bite_centre), "utensil", "anchor")
for food_id, objects in meals.bites.items():
    for shading, (obj, paint) in objects.items():
        add_part(f"bite.{food_id}.{shading}", [obj], "bite", shading, group="bite." + food_id, paint=paint,
                 outfit=meals.dishes[food_id]["skin"])

add_anchor("laptop", model_matrix(props.laptop), None, "free")
add_anchor("laptopLid", model_matrix(props.lid), "laptop", "anchor")
add_part("laptopBase", [bpy.data.objects["LaptopBase"]], "laptop", "laptopShell", group="laptop", outfit="!dragonPrince")
add_part("laptopLid", [bpy.data.objects["LaptopLidShell"]], "laptopLid", "laptopShell", group="laptop", outfit="!dragonPrince")
# The Dragon Prince's laptop is black, its gold dragon on the lid.
add_part("laptopBaseDragon", [bpy.data.objects["LaptopBase"]], "laptop", "laptopBlack", group="laptop", outfit="dragonPrince")
add_part("laptopLidDragon", [bpy.data.objects["LaptopLidShell"]], "laptopLid", "laptopBlack", group="laptop", outfit="dragonPrince")
add_part("laptopScreen", [bpy.data.objects["LaptopScreen"]], "laptopLid", "screen", group="laptop")
add_part("laptopMark", [bpy.data.objects["LaptopMark"]], "laptopLid", "white", group="laptop", outfit="!dragonPrince")
add_part("laptopMarkDragon", dragon.laptop_mark, "laptopLid", "antiqueGold", group="laptop", outfit="dragonPrince")


def free_part(name, obj, shading):
    """A loose prop, stored around its own origin with its own rotation removed."""
    obj.location = (0, 0, 0)
    obj.rotation_mode = "XYZ"
    obj.rotation_euler = (0, 0, 0)
    obj.scale = (1, 1, 1)
    bpy.context.view_layer.update()
    add_anchor(name, np.eye(4), None, "free")
    add_part(name, [obj], name, shading)


free_part("glyph.z", props.letters["z"][0], "letter")
free_part("glyph.Z", props.letters["Z"][0], "letter")
free_part("glyph.question", props.question, "letter")
free_part("sparkle", props.sparkles[0], "sparkle")
free_part("flame", props.flame, "sparkle")
free_part("drop", props.drops[0], "sweat")
free_part("confetti", props.confetti[0], "matte")
free_part("heart", props.heart, "heart")

# The forest fairy's: a leaf drifting down, petals, a butterfly.
fairy.prop_leaf.location = (0, 0, 0)
bpy.context.view_layer.update()
add_anchor("leaf", np.eye(4), None, "free")
add_part("leaf", [fairy.prop_leaf], "leaf", "leaf", paint=lambda local, model: gradient(0.3 + (0.25 - local[:, 2]) * 1.2))
free_part("petal", fairy.prop_petal, "petal")
add_anchor("butterfly", np.eye(4), None, "free")
add_part("butterfly", [fairy.prop_butterfly[0]], "butterfly", "butterfly")
add_part("butterflyBody", [fairy.prop_butterfly[1]], "butterfly", "ink")

# Bellplume's music notes: white, tinted as they are spawned.
free_part("note", bellplume.prop_note, "matte")
free_part("notes", bellplume.prop_notes, "matte")

# The buddy's life: homes, finds, easel, brush, palette, blocks, book, the garden and the picture frame. Loose props,
# coloured by their vertex paint over the white food matcaps.
for name, objects in life.props.items():
    add_anchor(name, np.eye(4), None, "free")
    for shading, (obj, paint) in objects.items():
        add_part(f"{name}.{shading}", [obj], name, shading, paint=paint)

manifest = {
    "frame": {"width": FRAME_WIDTH, "groundFraction": GROUND_FRACTION, "tiltDegrees": Studio.TILT,
              "bodyHeight": 2.3},
    "bones": bones,
    "anchors": anchors,
    "parts": parts,
    "matcapCrop": 0.98,
}

# ---- matcaps --------------------------------------------------------------------------------

MATCAPS = {
    "skinWhite": lambda: materials.solid("mSkinWhite", materials.WHITE, materials.SKIN),
    "skinCool": lambda: materials.solid("mSkinCool", materials.COOL, materials.SKIN),
    "skinBlush": lambda: materials.solid("mSkinBlush", materials.BLUSH, materials.SKIN),
    "eye": lambda: materials.solid("mEye", (0.012, 0.012, 0.045, 1), dict(Roughness=0.05, Coat_Weight=1.0, Coat_Roughness=0.02)),
    "ink": lambda: materials.soft("mInk", materials.INK, roughness=0.45),
    "mouth": lambda: materials.soft("mMouth", materials.MOUTH, roughness=0.4, subsurface=0.4),
    "tongue": lambda: materials.soft("mTongue", materials.TONGUE, roughness=0.45, subsurface=0.5),
    "scarfBlue": lambda: materials.solid("mScarfBlue", materials.SCARF_BLUE, materials.SATIN),
    "scarfViolet": lambda: materials.solid("mScarfViolet", materials.SCARF_VIOLET, materials.SATIN),
    "pearl": lambda: materials.glossy("mPearl", materials.PEARL),
    "strap": lambda: materials.soft("mStrap", materials.STRAP, roughness=0.5),
    "pouch": lambda: materials.soft("mPouch", materials.POUCH, roughness=0.42, subsurface=0.2),
    "tailPink": lambda: materials.solid("mTailPink", materials.SCARF_PINK, materials.TAIL, emission=True),
    "tailViolet": lambda: materials.solid("mTailViolet", materials.SCARF_VIOLET, materials.TAIL, emission=True),
    "tailBlue": lambda: materials.solid("mTailBlue", materials.SCARF_BLUE, materials.TAIL, emission=True),
    "laptopShell": lambda: materials.soft("mLaptop", (0.80, 0.80, 0.90, 1), roughness=0.3),
    "laptopBlack": lambda: materials.soft("mLaptopBlack", (0.018, 0.017, 0.022, 1), roughness=0.3),
    "dumbbell": lambda: materials.glossy("mDumbbell", (0.40, 0.42, 0.98, 1), coat=0.6),
    "letter": lambda: bpy.data.materials["Letterz"],
    "sweat": lambda: materials.glossy("mSweat", (0.55, 0.80, 1.0, 1), coat=1.0),
    "matte": lambda: materials.soft("mMatte", (1, 1, 1, 1), roughness=0.5),
    "bubble": lambda: bpy.data.materials["BubbleFilm"],
    "heart": lambda: bpy.data.materials["HeartPink"],
    "skinCream": lambda: materials.solid("mSkinCream", materials.CREAM, materials.SKIN),
    "leafDark": lambda: materials.solid("mLeafDark", materials.LEAF_DARK, materials.LEAF),
    "leafLight": lambda: materials.solid("mLeafLight", materials.LEAF_LIGHT, materials.LEAF),
    "leafVein": lambda: materials.soft("mLeafVein", materials.LEAF_VEIN, roughness=0.5),
    "petal": lambda: materials.soft("mPetal", materials.PETAL, roughness=0.45, sheen=0.4, subsurface=0.3),
    "daisyCentre": lambda: materials.soft("mDaisyCentre", materials.DAISY_CENTRE, roughness=0.6, subsurface=0.2),
    "acorn": lambda: materials.glossy("mAcorn", materials.ACORN, coat=0.5),
    "acornCap": lambda: materials.soft("mAcornCap", materials.ACORN_CAP, roughness=0.8),
    "leather": lambda: materials.soft("mLeather", materials.LEATHER, roughness=0.55),
    "wingFilm": lambda: materials.solid("mWingFilm", materials.WING_FILM, materials.FILM, emission=True),
    "wingGlow": lambda: materials.solid("mWingGlow", materials.WING_GLOW, materials.FILM, emission=True),
    "butterfly": lambda: materials.soft("mButterfly", materials.BUTTERFLY, roughness=0.4, sheen=0.5, subsurface=0.2),
    "hairPink": lambda: materials.solid("mHairPink", materials.BELL_HAIR_PINK, materials.HAIR),
    "hairPeach": lambda: materials.solid("mHairPeach", materials.BELL_HAIR_PEACH, materials.HAIR),
    "hairGold": lambda: materials.solid("mHairGold", materials.BELL_HAIR_GOLD, materials.HAIR),
    "mulberry": lambda: materials.soft("mMulberry", materials.BELL_MULBERRY, roughness=0.45, sheen=0.5),
    "cream": lambda: materials.soft("mCream", materials.BELL_CREAM, roughness=0.5, sheen=0.4, subsurface=0.2),
    "coral": lambda: materials.soft("mCoral", materials.BELL_CORAL, roughness=0.4, sheen=0.6),
    "peach": lambda: materials.soft("mPeach", materials.BELL_PEACH, roughness=0.45, sheen=0.5),
    "gold": lambda: materials.gold("mGold", materials.BELL_GOLD),
    "bellPearl": lambda: materials.glossy("mBellPearl", materials.BELL_PEARL, coat=1.0),
    "plumeGold": lambda: materials.solid("mPlumeGold", materials.BELL_PLUME, materials.FILM, emission=True),
    "plumeLight": lambda: materials.solid("mPlumeLight", materials.BELL_PLUME_LIGHT, materials.FILM, emission=True),
    "hairSilver": lambda: materials.solid("mHairSilver", materials.DRAGON_SILVER, materials.HAIR),
    "hairShade": lambda: materials.solid("mHairShade", materials.DRAGON_SILVER_SHADE, materials.HAIR),
    "crimson": lambda: materials.soft("mCrimson", materials.DRAGON_CRIMSON, roughness=0.45, sheen=0.6),
    "crimsonDark": lambda: materials.soft("mCrimsonDark", materials.DRAGON_CRIMSON_DARK, roughness=0.5, sheen=0.5),
    "wingRuby": lambda: materials.soft("mWingRuby", materials.DRAGON_WING_RUBY, roughness=0.36),
    "wingShadow": lambda: materials.soft("mWingShadow", materials.DRAGON_WING_SHADOW, roughness=0.4),
    "obsidian": lambda: materials.glossy("mObsidian", materials.DRAGON_OBSIDIAN, coat=0.8),
    "antiqueGold": lambda: materials.gold("mAntiqueGold", materials.DRAGON_GOLD),
    "ruby": lambda: materials.glossy("mRuby", materials.DRAGON_RUBY, coat=1.0),
    "eyeRuby": lambda: materials.solid("mEyeRuby", materials.DRAGON_EYE, dict(Roughness=0.05, Coat_Weight=1.0, Coat_Roughness=0.02)),
    "dragonLeather": lambda: materials.soft("mDragonLeather", materials.DRAGON_LEATHER, roughness=0.55),
    "parchment": lambda: materials.soft("mParchment", materials.DRAGON_PARCHMENT, roughness=0.6, subsurface=0.2),
    # White balls for the meals: the dishes carry their own colours in the vertex paint.
    "food": lambda: materials.soft("mFood", (0.86, 0.86, 0.86, 1), roughness=0.55, sheen=0.2, subsurface=0.15),
    "foodGloss": lambda: materials.glossy("mFoodGloss", (0.86, 0.86, 0.86, 1), coat=0.8),
}

if not arguments.skip_matcaps:
    started = time.time()
    studio.setup_render(arguments.matcap_size, arguments.matcap_size, arguments.matcap_samples)
    scene.cycles.film_transparent_glass = True
    for obj in list(bpy.data.objects):
        if obj.type in ("MESH", "CURVE", "FONT"):
            obj.hide_render = True
    radius = 0.6
    centre = space.point((0, 1.15, 0))
    bpy.ops.mesh.primitive_uv_sphere_add(segments=192, ring_count=96, radius=radius, location=centre)
    ball = bpy.context.active_object
    ball.data.shade_smooth()
    ball.hide_render = False
    camera = studio.camera
    direction = camera.matrix_world.to_3x3() @ space.Vector((0, 0, -1))
    camera.location = centre - direction * 10
    camera.data.ortho_scale = 2 * radius * manifest["matcapCrop"]
    camera.data.shift_x = 0
    camera.data.shift_y = 0
    wanted = set(arguments.matcaps.split(",")) if arguments.matcaps else None
    for key, build in MATCAPS.items():
        if wanted is not None and key not in wanted:
            continue
        ball.data.materials.clear()
        ball.data.materials.append(build())
        scene.render.filepath = os.path.join(OUT, "matcaps", key + ".png")
        bpy.ops.render.render(write_still=True)
    print(f"{len(MATCAPS)} matcaps in {time.time() - started:.1f}s")

with open(os.path.join(OUT, "buddy.bin"), "wb") as handle:
    handle.write(blob)
with open(os.path.join(OUT, "buddy.json"), "w") as handle:
    json.dump(manifest, handle, indent=1)
print(f"exported {len(parts)} parts, {len(blob) / 1e6:.1f} MB")

if arguments.reference:
    for obj in bpy.data.objects:
        obj.hide_render = obj.type == "MESH" and obj.name not in ("SkinBake",) and obj.parent is None and obj.name != "ContactShadow"
    print("reference render skipped: use render_still.py")
