"""Renders one still of the character.

    Blender -b --factory-startup --python render_still.py -- --out out/still.png [--size 900] [--samples 128]
        [--outfit classic|fairy|bellplume|dragon] [--turn degrees]
"""

import argparse
import os
import sys
import time

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from buddy import space  # noqa: E402
from buddy.character import Character  # noqa: E402
from buddy.fairy import FairyOutfit  # noqa: E402
from buddy.bellplume import BellplumeOutfit  # noqa: E402
from buddy.dragon import DragonOutfit  # noqa: E402
from buddy.studio import Studio  # noqa: E402

parser = argparse.ArgumentParser()
parser.add_argument("--out", required=True)
parser.add_argument("--size", type=int, default=900)
parser.add_argument("--samples", type=int, default=128)
parser.add_argument("--pose", default="wave")
parser.add_argument("--save")
parser.add_argument("--outfit", default="classic", choices=["classic", "fairy", "bellplume", "dragon"])
parser.add_argument("--turn", type=float, default=0.0, help="extra turn of the whole body, degrees (180 shows the back)")
arguments = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])

started = time.time()
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
collection = scene.collection
character = Character(collection)
studio = Studio(scene, collection)
if arguments.outfit != "classic":
    outfit = {"fairy": FairyOutfit, "bellplume": BellplumeOutfit, "dragon": DragonOutfit}[arguments.outfit](character)
    if arguments.outfit == "dragon":
        for prop in (outfit.scroll, outfit.chart, outfit.mug):
            for obj in prop.values():
                obj.hide_render = True
        for key, fangs in outfit.fangs.items():
            fangs.hide_render = key != "smile"
    if arguments.outfit == "bellplume":
        for mic in outfit.mics.values():
            for obj in mic.values():
                obj.hide_render = True
        for obj in (outfit.prop_note, outfit.prop_notes):
            obj.hide_render = True
    classic = [character.skin] + [bpy.data.objects[name] for name in ("Scarf", "Pearl", "Strap", "Pouch")]
    classic += [child for pivot in character.tails for child in pivot.children_recursive]
    for obj in classic:
        for target in [obj] + list(obj.children_recursive):
            target.hide_render = True
print(f"built in {time.time() - started:.1f}s: {len(character.skin.data.vertices)} vertices")

if arguments.pose in ("wave", "cheer"):
    character.express("smile" if arguments.pose == "wave" else "joy")
    character.set_joint("ground", turn=space.rotation(yaw=space.radians(-16 + arguments.turn)))
    character.set_joint("head", turn=space.rotation(roll=space.radians(-7), pitch=space.radians(-3)))
    character.set_joint("armLeft", turn=space.rotation(pitch=space.radians(-48), roll=space.radians(72)))
    character.set_joint("armRight", turn=space.rotation(roll=space.radians(-8)))
    character.set_joint("legLeft", turn=space.rotation(roll=space.radians(6)))

if arguments.pose not in ("wave", "cheer"):
    character.set_joint("ground", turn=space.rotation(yaw=space.radians(arguments.turn)))
studio.frame(centre_y=1.13, height=2.75)
studio.setup_render(arguments.size, arguments.size, arguments.samples)
scene.render.filepath = os.path.abspath(arguments.out)
started = time.time()
bpy.ops.render.render(write_still=True)
print(f"rendered in {time.time() - started:.1f}s -> {scene.render.filepath}")
if arguments.save:
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(arguments.save))
