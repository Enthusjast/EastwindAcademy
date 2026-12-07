"""Middle campus: fourteen independent building instances plus editable grounds."""
import json
import math
import random
import sys
from pathlib import Path
import bpy
from mathutils import Vector
sys.path.insert(0,str(Path(__file__).resolve().parent))
import build_d201 as lib
from build_middle_sports import ground,ORIGIN,UNIT,VIEW,RIGHT,UP
from build_hightech_living import ccw,surface,ribbon,PALETTE
from tunnel_aperture import Aperture

ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/"assets/blender_campus/middle_campus"
SOURCE=ROOT/"art/blender/middle_campus"
Mesh=lib.Mesh
def read(path):return json.loads((ROOT/path).read_text(encoding="utf-8"))

def run():
    config=read("data/blender_models/middle_campus_landscape_authored.json")
    academic=read("data/blender_models/middle_academic.json")
    sports=read("data/blender_models/middle_sports.json")
    sports_report=read("assets/blender_campus/middle_sports/build_report.json")
    buildings=academic["buildings"]+sports_report["buildings"]
    ids=[b["id"] for b in buildings]
    expected={b["id"] for b in read("data/reconstruction/individual_rebuild/middle.json")["buildings"]}
    if len(ids)!=14 or set(ids)!=expected:raise ValueError("Incomplete/duplicate middle inventory")
    parts=[dict(p,building_id=p.get("building_id",p["id"])) for batch in (academic,sports) for p in batch["parts"]]
    polygons=[[Vector(v) for v in p["polygon"]] for p in parts]
    files=[SOURCE/"middle_landscape.blend"]
    lib.protect_hand_edits(OUT/"build_report.json",files)
    OUT.mkdir(parents=True,exist_ok=True);SOURCE.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT");bpy.ops.object.delete(use_global=False)
    for key,color in (PALETTE|{"court":"#408d91","court_red":"#ad6a50"}).items():lib.material(key,color)
    col=lib.collection("Middle_Editable_Landscape")
    boundary=ccw([ground(v) for v in config["boundary"]])
    portal=Aperture.for_region("middle",ground)
    base=Mesh("MiddleGround_ReferenceBoundary",col)
    base.prism(boundary,-.3,-.01,"grass_dark","grass");portal.cut(base);base.finish()
    roads=Mesh("Middle_Roads_Paths_And_Curbs",col)
    segments=[]
    for spec in config["paths"]:
        p=[ground(v) for v in spec["points"]]
        ribbon(roads,p,spec["width"]+.7,.01,"path_dark")
        ribbon(roads,p,spec["width"],.02,"road")
        segments.extend((a,b,spec["width"]) for a,b in zip(p,p[1:]))
    portal.cut(roads)
    portal.apron(roads,next(p["width"] for p in config["paths"] if p["id"]=="central_road"))
    roads.finish()
    courts=Mesh("Six_OutdoorCourts_And_WhiteLines",col)
    quad=[ground(v) for v in config["courts"]]
    def point(u,v):return quad[0].lerp(quad[1],u).lerp(quad[3].lerp(quad[2],u),v)
    surface(courts,quad,.04,"court_red")
    for i in range(3):
        for j in range(2):
            u0,u1=.04+j*.48,.46+j*.48
            v0,v1=.03+i*.32,.32+i*.32
            p=[point(u0,v0),point(u1,v0),point(u1,v1),point(u0,v1)]
            surface(courts,p,.05,"court");ribbon(courts,p,.06,.06,"trim",True)
            ribbon(courts,[point((u0+u1)/2,v0),point((u0+u1)/2,v1)],.07,.06,"trim")
    courts.finish()
    from reference_trees import build as build_reference_trees
    zones,trees,census=build_reference_trees("middle",ground,col)
    verified=[Vector(t[:2]) for t in trees];rng=random.Random(10777)
    for row in config["tree_rows"]:
        for a,b in zip(row,row[1:]):
            a,b=ground(a),ground(b)
            for i in range(max(1,int((b-a).length/7))):
                n=max(1,int((b-a).length/7));p=a.lerp(b,(i+.5)/n)
                if any(lib.inside(p,z) for z in zones) or any((p-v).length<2 for v in verified):continue
                if not lib.inside(p,boundary):continue
                if lib.inside(p,quad) or any(lib.near_segment(p,x,y)<1.5 for x,y in zip(quad,quad[1:]+quad[:1])):continue
                if any(lib.inside(p,poly) or any(lib.near_segment(p,x,y)<1 for x,y in zip(poly,poly[1:]+poly[:1])) for poly in polygons):continue
                if any(lib.near_segment(p,x,y)<w/2+.7 for x,y,w in segments):continue
                h=rng.uniform(4.5,6)
                lib.tree(col,p.x,p.y,h,len(trees));trees.append([p.x,p.y,h])
    lib.export(lib.ASSET_OBJECTS,OUT/"middle_landscape.glb")
    bpy.context.scene["geometry_only"]=True
    bpy.ops.wm.save_as_mainfile(filepath=str(files[0]))
    xmin,xmax=min(v.x for v in boundary),max(v.x for v in boundary)
    ymin,ymax=min(v.y for v in boundary),max(v.y for v in boundary)
    assets=["assets/blender_campus/middle_campus/middle_landscape.glb"]+[b["glb"] for b in buildings]
    runtime={"schema_version":3,"id":"middle_campus","label":"中区 · 全部十四栋建筑","floor_height":3.2,"parts":parts,"buildings":buildings,"assets":assets,"trees":trees,"bounds":[xmin,ymin,xmax,ymax],"ground_polygon":[list(v) for v in boundary],"water":[],"spawn":list(ground(config["spawn_overview"])),"entrance":list(ground(config["entrance_overview"])),"entrance_label":"中区综合体育馆","accuracy":academic["accuracy"],"reference_projection":{"origin":list(ORIGIN),"unit":UNIT,"right":list(RIGHT),"up":list(UP)},"source_reference":academic["source_reference"]}
    runtime["tunnel_portal"]=portal.runtime
    if census:runtime["reference_trees"]=census
    (ROOT/"data/blender_models/middle_campus.json").write_text(json.dumps(runtime,ensure_ascii=False,indent=2),encoding="utf-8")
    style=read("data/art_direction/blender_sports_pixel.json")
    rect=config["review_rect"];focus=ground(((rect[0]+rect[2])/2,(rect[1]+rect[3])/2))
    view_height=max(rect[3]-rect[1],(rect[2]-rect[0])/1.6)
    style.update(overview_focus=[focus.x,0,-focus.y],overview_size=view_height*UNIT,camera_distance=750,camera_far=1700,status="All fourteen declared middle-campus building instances; reference interpretation, not surveyed dimensions")
    (ROOT/"data/art_direction/blender_middle_campus_pixel.json").write_text(json.dumps(style,ensure_ascii=False,indent=2),encoding="utf-8")
    report={"image_textures":0,"all_mesh_objects":len(lib.ASSET_OBJECTS),"generated_sources":lib.source_hashes(files),"campus_building_instances":14,"campus_unique_buildings":11,"assembled_assets":assets,"trees":len(trees),"status":"pending_visual_and_runtime_review"}
    (OUT/"build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("MIDDLE_CAMPUS_ASSEMBLED buildings=14 trees=",len(trees))

if __name__=="__main__":run()
