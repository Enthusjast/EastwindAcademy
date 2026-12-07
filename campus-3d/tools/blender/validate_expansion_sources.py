"""Read-only audit of newly added independent .blend sources and landscapes."""
import hashlib
import json
import sys
from pathlib import Path
import bpy
sys.path.insert(0,str(Path(__file__).resolve().parent))
from validate_sources import contains_image_texture
ROOT=Path(__file__).resolve().parents[2]
checks=0
def check(ok,message):
    global checks
    checks+=1
    if not ok:raise AssertionError(message)
def digest(path):return hashlib.sha256(path.read_bytes()).hexdigest()
def run():
    sources=0
    for batch in ("hightech_academic","hightech_landmarks","middle_academic","hightech_campus","middle_campus",
                  "west_buildings","south_buildings","west_campus","south_campus","north_buildings","north_campus",
                  "east_buildings","east_campus"):
        report=json.loads((ROOT/"assets/blender_campus"/batch/"build_report.json").read_text(encoding="utf-8"))
        records=report.get("buildings",[])
        counts={b["blend"]:b["mesh_objects"] for b in records if not b.get("clone_of")}
        names={b["blend"]:b["id"] for b in records if not b.get("clone_of")}
        registered=report["generated_sources"]
        check(registered,batch+" has generated source guards")
        for relative,known in registered.items():
            path=ROOT/relative
            before=digest(path)
            check(before==known,relative+" source matches guarded hash")
            bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
            meshes=[o for o in bpy.context.scene.objects if o.type=="MESH"]
            expected=counts.get(relative,report["all_mesh_objects"])
            check(len(meshes)==expected,relative+" active saved scene has all meshes")
            for obj in meshes:
                check(obj.data.vertices and obj.data.polygons,relative+" nonempty editable mesh "+obj.name)
                check(obj.library is None and obj.data.library is None,relative+" standalone geometry")
                check(not any(contains_image_texture(s.material.node_tree) for s in obj.material_slots if s.material and s.material.use_nodes),relative+" no image materials")
                if relative in names:check(obj.get("building_id")==names[relative],relative+" only its own independent building")
            check(digest(path)==before,relative+" read-only audit preserves source")
            sources+=1
        for b in records:
            if b.get("clone_of"):
                check(b.get("reuse_kind") in ("dormitory","residential"),b["id"]+" explicit residential reuse")
                prototype=next(p for p in records if p["id"]==b["clone_of"])
                check(b["blend"]==prototype["blend"],b["id"]+" uses declared source only")
    print("BLENDER_EXPANSION_SOURCE_TEST checks=",checks,"failures=0 sources=",sources)
if __name__=="__main__":run()
