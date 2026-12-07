"""Export a hand-edited Blender source without regenerating or saving over it.

blender edited.blend --background --python export_open_scene.py -- --output file.glb
Only mesh objects in the selected Blender scene are exported. Update matching
collision/layout JSON if you change footprints, entrances or the ground scale.
"""
import argparse
import sys
from pathlib import Path
import bpy

parser = argparse.ArgumentParser()
parser.add_argument("--output", required=True)
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
target = Path(args.output).resolve()
if target.suffix.lower() != ".glb":
    raise ValueError("Output must be a .glb model")
target.parent.mkdir(parents=True,exist_ok=True)
bpy.ops.object.select_all(action="DESELECT")
objects = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
if not objects:
    raise ValueError("The selected Blender scene has no mesh geometry")
for obj in objects:
    obj.select_set(True)
bpy.context.view_layer.objects.active = objects[0]
bpy.ops.export_scene.gltf(filepath=str(target),export_format="GLB",use_selection=True,
                          export_cameras=False,export_lights=False,export_extras=True,export_yup=True)
print("HAND_EDITED_SOURCE_EXPORTED source_untouched=true meshes=" + str(len(objects)))
