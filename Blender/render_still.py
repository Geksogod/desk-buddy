"""Renders one still of the character.

    Blender -b --factory-startup --python render_still.py -- --out out/still.png [--size 900] [--samples 128]
"""

import argparse
import os
import sys
import time

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from buddy import space  # noqa: E402
from buddy.character import Character  # noqa: E402
from buddy.studio import Studio  # noqa: E402

parser = argparse.ArgumentParser()
parser.add_argument("--out", required=True)
parser.add_argument("--size", type=int, default=900)
parser.add_argument("--samples", type=int, default=128)
parser.add_argument("--pose", default="wave")
parser.add_argument("--save")
arguments = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])

started = time.time()
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
collection = scene.collection
character = Character(collection)
studio = Studio(scene, collection)
print(f"built in {time.time() - started:.1f}s: {len(character.skin.data.vertices)} vertices")

if arguments.pose in ("wave", "cheer"):
    character.express("smile" if arguments.pose == "wave" else "joy")
    character.set_joint("ground", turn=space.rotation(yaw=space.radians(-16)))
    character.set_joint("head", turn=space.rotation(roll=space.radians(-7), pitch=space.radians(-3)))
    character.set_joint("armLeft", turn=space.rotation(pitch=space.radians(-48), roll=space.radians(72)))
    character.set_joint("armRight", turn=space.rotation(roll=space.radians(-8)))
    character.set_joint("legLeft", turn=space.rotation(roll=space.radians(6)))

studio.frame(centre_y=1.13, height=2.75)
studio.setup_render(arguments.size, arguments.size, arguments.samples)
scene.render.filepath = os.path.abspath(arguments.out)
started = time.time()
bpy.ops.render.render(write_still=True)
print(f"rendered in {time.time() - started:.1f}s -> {scene.render.filepath}")
if arguments.save:
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(arguments.save))
