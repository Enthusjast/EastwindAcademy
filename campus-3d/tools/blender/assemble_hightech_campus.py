"""Build editable landscape and assemble the complete declared hightech inventory.

Buildings stay independently editable: the Godot scene loads their original GLBs
without moving/scaling them. Landscape is a separate Blender source and GLB.
"""
import json
import math
import random
import sys
from pathlib import Path
import bpy
from mathutils import Vector

sys.path.insert(0,str(Path(__file__).resolve().parent))
import build_d201 as lib
from build_hightech_living import ground,ccw,surface,ribbon,PALETTE,UNIT,ORIGIN,VIEW,RIGHT,UP
from build_middle_sports import beam
import hightech_living_courts as courts

ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/"assets/blender_campus/hightech_campus"
SOURCE=ROOT/"art/blender/hightech_campus"
Mesh=lib.Mesh


def read(path):return json.loads((ROOT/path).read_text(encoding="utf-8"))


def capsule(center,axis,cross,half,radius):
    # Two straight tangents and two equal-radius semicircles, in physical space.
    points=[]
    for end,start in ((1,-math.pi/2),(-1,math.pi/2)):
        for i in range(49):
            theta=start+i*math.pi/48
            points.append(center+axis*(end*half+math.cos(theta)*radius)+cross*(math.sin(theta)*radius))
    return ccw(points)


def on_track(point,track_data,padding=0):
    delta=point-Vector(track_data["center"])
    along=delta.dot(Vector(track_data["axis"]))
    off=delta.dot(Vector(track_data["cross"]))
    return max(0,abs(along)-track_data["half_straight"])**2+off**2<(track_data["radius"]+padding)**2


def track(col,spec,ground_fn=ground):
    center=ground_fn(spec["center"])
    axis=(ground_fn(spec["axis_points"][1])-ground_fn(spec["axis_points"][0])).normalized()
    cross=Vector((-axis.y,axis.x))
    radius,half=spec["radius"],spec["half_straight"]
    width=spec["lanes"]*spec["lane_width"]
    field=Mesh("Athletics_ParallelStraights_TangentSemicircles",col)
    surface(field,capsule(center,axis,cross,half,radius),.035,"track")
    surface(field,capsule(center,axis,cross,half,radius-width),.045,spec.get("infield_material","grass_dark"))
    for lane in range(spec["lanes"]+1):
        ribbon(field,capsule(center,axis,cross,half,radius-lane*spec["lane_width"]),spec.get("marking_width",.22),.06,"trim",True)
    # A football rectangle uses the 105:68 design ratio, wholly inside the
    # inner capsule. Solve its corner against the circular cap, then inset it.
    inner=radius-width-1.4
    ratio=105/68
    pitch_w=min(inner,(ratio*half+math.sqrt(max(0,(ratio*half)**2-(ratio*ratio+1)*(half*half-inner*inner))))/(ratio*ratio+1))*.94
    pitch_half=pitch_w*ratio
    def point(x,y):return center+axis*x+cross*y
    for i in range(16):
        x0=-pitch_half+2*pitch_half*i/16;x1=-pitch_half+2*pitch_half*(i+1)/16
        surface(field,[point(x0,-pitch_w),point(x1,-pitch_w),point(x1,pitch_w),point(x0,pitch_w)],.07,"pitch_light" if i%2 else "pitch_dark")
    ribbon(field,[point(-pitch_half,-pitch_w),point(pitch_half,-pitch_w),point(pitch_half,pitch_w),point(-pitch_half,pitch_w)],.25,.08,"trim",True)
    ribbon(field,[point(0,-pitch_w),point(0,pitch_w)],.25,.08,"trim")
    circle=[point(math.cos(i*math.tau/64)*5.8,math.sin(i*math.tau/64)*5.8) for i in range(64)]
    ribbon(field,circle,.25,.08,"trim",True)
    for end in (-1,1):
        ribbon(field,[point(end*pitch_half,-pitch_w*.64),point(end*(pitch_half-10),-pitch_w*.64),point(end*(pitch_half-10),pitch_w*.64),point(end*pitch_half,pitch_w*.64)],.25,.08,"trim")
    field.finish()
    return {"center":list(center),"axis":list(axis),"cross":list(cross),"radius":radius,"half_straight":half,"lane_width":spec["lane_width"],"lanes":spec["lanes"],"geometry":"equal_radius_tangent_capsule"}


def run():
    config=read("data/blender_models/hightech_campus_landscape_authored.json")
    batches=[read("data/blender_models/"+name+".json") for name in ("hightech_living","hightech_academic","hightech_landmarks")]
    buildings=[b for batch in batches for b in batch["buildings"]]
    ids=[b["id"] for b in buildings]
    expected={b["id"] for b in read("data/reconstruction/individual_rebuild/hightech.json")["buildings"]}
    if len(ids)!=20 or set(ids)!=expected:raise ValueError("Incomplete/duplicate hightech building inventory")
    for b in buildings:
        if not (ROOT/b["glb"]).is_file():raise FileNotFoundError(b["glb"])
    parts=[dict(p,building_id=p.get("building_id",p["id"])) for batch in batches for p in batch["parts"]]
    polygons=[[Vector(p) for p in part["polygon"]] for part in parts]
    files=[SOURCE/"hightech_landscape.blend"]
    lib.protect_hand_edits(OUT/"build_report.json",files)
    OUT.mkdir(parents=True,exist_ok=True);SOURCE.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT");bpy.ops.object.delete(use_global=False)
    for key,color in (PALETTE|courts.PALETTE|{"track":"#b65d4e","pitch_light":"#839e58","pitch_dark":"#6b8d50"}).items():lib.material(key,color)
    col=lib.collection("Hightech_Editable_Landscape")
    base=Mesh("CampusGround_ActualBoundary",col)
    outline=ccw([ground(v) for v in config["boundary"]])
    base.prism(outline,-.3,-.01,"grass_dark","grass");base.finish()
    living=read("data/blender_models/hightech_living_authored.json")
    paths=living["paths"]+config["paths"]
    roads=Mesh("CampusRoads_Walks_And_Curbs",col)
    road_segments=[]
    for road in paths:
        points=[ground(v) for v in road["points"]]
        ribbon(roads,points,road["width"]+.8,.01,"path_dark")
        ribbon(roads,points,road["width"],.02,"road" if road["width"]>=5 else "path")
        road_segments.extend((a,b,road["width"]) for a,b in zip(points,points[1:]))
    roads.finish()
    water=[]
    lakes=Mesh("ThreeWaterways_IndependentBanks",col)
    for lake in read("data/reconstruction/authored/hightech.json")["lakes"]:
        p=ccw([ground(v) for v in lake["points"]])
        surface(lakes,p,.025,"water");ribbon(lakes,p,.45,.035,"water_edge",True)
        water.append({"id":lake["id"],"polygon":[list(v) for v in p],"height":.7})
    lakes.finish()
    bridge=Mesh("ThreeFlatFootbridges_Decks_And_Rails",col)
    cuts=[]
    for spec in config["bridges"]:
        a,b=[ground(v) for v in spec["points"]]
        side=Vector((-(b-a).y,(b-a).x)).normalized()*spec["width"]/2
        deck=ccw([a-side,b-side,b+side,a+side])
        surface(bridge,deck,.06,"path")
        cuts.append([list(v) for v in deck])
        # A flush deck avoids a non-climbable step at either end. Actual upright
        # rail posts and handrails distinguish the bridge from a road on water.
        for s in (-1,1):
            left,right=a+side*s,b+side*s
            beam(bridge,(*left,.9),(*right,.9),.10,"wood_light")
            beam(bridge,(*left,.5),(*right,.5),.065,"wood_light")
            n=max(1,math.ceil((b-a).length/2.2))
            for i in range(n+1):
                p=left.lerp(right,i/n)
                beam(bridge,(*p,.06),(*p,.95),.12,"trunk")
    bridge.finish()
    track_data=track(col,config["track"])
    sports=courts.build(col,config["courts"],ground,surface,ribbon)
    pads=[[Vector(v) for v in s["polygon"]] for s in sports]
    rng=random.Random(20261112)
    from reference_trees import build as build_reference_trees
    zones,trees,census=build_reference_trees("hightech",ground,col)
    verified=[Vector(t[:2]) for t in trees]
    tree_points=[]
    for raw in living["trees_overview"]:tree_points.append((ground(raw[:2]),raw[2]))
    for row in config["tree_rows"]:
        for a,b in zip(row,row[1:]):
            a,b=ground(a),ground(b)
            n=max(1,int((b-a).length/config["tree_spacing"]))
            for i in range(n):tree_points.append((a.lerp(b,(i+.5)/n),rng.uniform(4.8,6.8)))
    for raw_grove in config.get("groves",[]):
        grove=ccw([ground(p) for p in raw_grove])
        x0,x1=min(p.x for p in grove),max(p.x for p in grove)
        y0,y1=min(p.y for p in grove),max(p.y for p in grove)
        for ix in range(int((x1-x0)/5.5)+1):
            for iy in range(int((y1-y0)/5.5)+1):
                p=Vector((x0+ix*5.5+rng.uniform(-.8,.8),y0+iy*5.5+rng.uniform(-.8,.8)))
                if lib.inside(p,grove):tree_points.append((p,rng.uniform(4.4,6)))
    for p,h in tree_points:
        if any(lib.inside(p,z) for z in zones) or any((p-v).length<2 for v in verified):continue
        if any(lib.inside(p,poly) or any(lib.near_segment(p,a,b)<1.2 for a,b in zip(poly,poly[1:]+poly[:1])) for poly in polygons):continue
        if any(lib.inside(p,w["polygon"]) for w in water):continue
        if any(lib.near_segment(p,a,b)<w/2+.8 for a,b,w in road_segments):continue
        if on_track(p,track_data,2):continue
        if any(lib.inside(p,pad) for pad in pads):continue
        if any(lib.inside(p,cut) for cut in cuts):continue
        if not lib.inside(p,outline):continue
        lib.tree(col,p.x,p.y,h,len(trees));trees.append([p.x,p.y,h])
    texture=Mesh("SmallGrassClusters_ActualGeometry",col)
    xmin,xmax=min(v.x for v in outline),max(v.x for v in outline)
    ymin,ymax=min(v.y for v in outline),max(v.y for v in outline)
    for _ in range(10000):
        p=Vector((rng.uniform(xmin,xmax),rng.uniform(ymin,ymax)))
        if not lib.inside(p,outline) or any(lib.inside(p,poly) for poly in polygons):continue
        if any(lib.inside(p,w["polygon"]) for w in water):continue
        if any(lib.near_segment(p,a,b)<w/2+.7 for a,b,w in road_segments):continue
        if on_track(p,track_data,1):continue
        if any(lib.inside(p,pad) for pad in pads):continue
        texture.box((p.x,p.y,.012),(.25,.30,.025),"grass_light" if rng.random()<.4 else "grass_dark")
    texture.finish()
    lib.export(lib.ASSET_OBJECTS,OUT/"hightech_landscape.glb")
    bpy.context.scene["source_reference"]=config["source_reference"]
    bpy.context.scene["geometry_only"]=True
    bpy.ops.wm.save_as_mainfile(filepath=str(files[0]))
    assets=["assets/blender_campus/hightech_campus/hightech_landscape.glb"]+[b["glb"] for b in buildings]
    data={"schema_version":3,"id":"hightech_campus","label":"高新校区 · 全部二十栋建筑","floor_height":3.2,"parts":parts,"buildings":buildings,"assets":assets,"trees":trees,"water":water,"water_crossings":cuts,"track":track_data,"bounds":[xmin,ymin,xmax,ymax],"ground_polygon":[list(v) for v in outline],"spawn":list(ground(config["spawn_overview"])),"entrance":list(ground(config["entrance_overview"])),"entrance_label":"高新食堂","accuracy":batches[0]["accuracy"],"reference_projection":batches[0]["reference_projection"],"source_reference":config["source_reference"]}
    data["sports_fields"]=sports
    if census:data["reference_trees"]=census
    (ROOT/"data/blender_models/hightech_campus.json").write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding="utf-8")
    style=read("data/art_direction/blender_hightech_pixel.json")
    rect=config["review_rect"];focus=ground(((rect[0]+rect[2])/2,(rect[1]+rect[3])/2))
    view_height=max(rect[3]-rect[1],(rect[2]-rect[0])/1.6)
    style.update(overview_focus=[focus.x,0,-focus.y],overview_size=view_height*UNIT,camera_distance=1000,camera_far=2200,status="All twenty declared building instances in a connected native 3D campus; illustration interpretation, not surveyed dimensions")
    (ROOT/"data/art_direction/blender_hightech_campus_pixel.json").write_text(json.dumps(style,ensure_ascii=False,indent=2),encoding="utf-8")
    report={"image_textures":0,"all_mesh_objects":len(lib.ASSET_OBJECTS),"generated_sources":lib.source_hashes(files),"campus_building_instances":20,"campus_unique_buildings":17,"assembled_assets":assets,"trees":len(trees),"status":"pending_runtime_and_visual_review"}
    (OUT/"build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("HIGHTECH_CAMPUS_ASSEMBLED buildings=20 trees=",len(trees))


if __name__=="__main__":run()
