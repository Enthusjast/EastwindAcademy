"""Ray-test the actual saved Blender slabs and pavement, independently of Godot physics."""
import json
from pathlib import Path
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT=Path(__file__).resolve().parents[2]
def read(path):
    return json.loads((ROOT/path).read_text(encoding="utf-8"))

def run():
    g=read("data/blender_models/tunnel_portals.json")["geometry"]
    checks=0
    for region in ("east","middle"):
        p=read(f"data/blender_models/{region}_campus.json")["tunnel_portal"]
        anchor, out=Vector(p["anchor"]),Vector(p["outward"])
        right=Vector((-out.y,out.x))
        bpy.ops.wm.open_mainfile(filepath=str(ROOT/f"art/blender/{region}_campus/{region}_landscape.blend"),load_ui=False)
        def geometry(part):
            obj=next(obj for obj in bpy.context.scene.objects if part in obj.name)
            return BVHTree.FromObject(obj,bpy.context.evaluated_depsgraph_get())
        slab=geometry("ReferenceBoundary")
        road=geometry("Roads_")
        def hit(mesh,x,z):
            xy=anchor+right*x+out*z
            return mesh.ray_cast(Vector((xy.x,xy.y,2)),Vector((0,0,-1)),4)[0] is not None
        for z in (-.08,-1,-2.6,-float(g["ramp_length"]),-float(g["end_depth"])+.08):
            for x in (0,-float(g["half_width"])+.08,float(g["half_width"])-.08):
                for layer in (slab,road):
                    assert not hit(layer,x,z),(region,"ground covers descent",x,z)
                    checks+=1
        for x,z in ((-3.6,-2),(3.6,-2),(0,-5.75),(0,.25),(0,4.5)):
            assert hit(slab,x,z),(region,"missing slab outside the opening",x,z)
            checks+=1
        for z in (.12,1,2,3,4.5,5):
            assert hit(road,0,z),(region,"approach leaves road",z)
            checks+=1
    print(f"TUNNEL_BLENDER_GROUND_TEST checks={checks} failures=0")

if __name__=="__main__":run()
