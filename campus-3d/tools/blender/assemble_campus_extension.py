"""Assemble independently authored west/south/north buildings and native grounds.

Roads are authored explicitly, then audited; buildings are never moved to fit.
"""
import argparse
import copy
import json
import math
import random
import sys
from pathlib import Path
import bpy
from mathutils import Vector
sys.path.insert(0,str(Path(__file__).resolve().parent))
import build_d201 as lib
from build_hightech_living import ccw,surface,ribbon,PALETTE
from assemble_hightech_campus import track,on_track
from tunnel_aperture import Aperture

ROOT=Path(__file__).resolve().parents[2]
def read(path):return json.loads((ROOT/path).read_text(encoding="utf-8"))
def run(region):
    config=read("data/blender_models/"+region+"_campus_landscape_authored.json")
    architecture=read("data/blender_models/"+region+"_buildings.json")
    projection=architecture.get("reference_projection",architecture.get("projection"))
    origin,unit=Vector(projection["origin"]),projection["unit"]
    # Retain the authored overview coordinates when calibrating physical units.
    # Widths/radii were traced at reference_unit; scale the entire landscape,
    # never individual buildings to make an intersection disappear.
    layout_scale=unit/config.get("reference_unit",unit)
    config=copy.deepcopy(config)
    for path in config["paths"]:path["width"]*=layout_scale
    if config.get("track"):
        for key in ("radius","half_straight","lane_width"):config["track"][key]*=layout_scale
    right,up=projection["right"],projection["up"]
    projection_a,projection_b,projection_c,projection_d=right[0],right[1],-up[0],-up[1]
    det=projection_a*projection_d-projection_b*projection_c
    def ground(raw):
        p=(Vector(raw)-origin)*unit
        return Vector(((projection_d*p.x-projection_b*p.y)/det,(-projection_c*p.x+projection_a*p.y)/det))
    buildings,parts=architecture["buildings"],architecture["parts"]
    expected={b["id"] for b in read("data/reconstruction/individual_rebuild/"+region+".json")["buildings"]}
    if len(buildings)!=len(expected) or {b["id"] for b in buildings}!=expected:raise ValueError("Building inventory mismatch: "+region)
    out=ROOT/("assets/blender_campus/"+region+"_campus")
    source=ROOT/("art/blender/"+region+"_campus")
    files=[source/(region+"_landscape.blend")]
    lib.protect_hand_edits(out/"build_report.json",files)
    out.mkdir(parents=True,exist_ok=True);source.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT");bpy.ops.object.delete(use_global=False)
    for key,color in (PALETTE|{"track":"#b65d4e","pitch_light":"#839e58","pitch_dark":"#6b8d50","court":"#408d91","court_red":"#ad6a50"}|config.get("sports_palette",{})).items():lib.material(key,color)
    col=lib.collection(region+"_Editable_Landscape")
    outline=ccw([ground(v) for v in config["boundary"]])
    portal=Aperture.for_region(region,ground)
    base=lib.Mesh(region+"_Ground_ReferenceBoundary",col)
    base.prism(outline,-.3,-.01,"grass_dark","grass")
    if portal:portal.cut(base)
    base.finish()
    fence=lib.Mesh(region+"_Visible_Perimeter_Fence",col)
    from build_middle_sports import beam
    for a,b in zip(outline,outline[1:]+outline[:1]):
        beam(fence,(*a,.72),(*b,.72),.10,"rail")
        beam(fence,(*a,1.05),(*b,1.05),.10,"rail")
        count=max(1,math.ceil((b-a).length/3.0))
        for i in range(count):
            p=a.lerp(b,i/count)
            fence.box((p.x,p.y,.55),(.20,.20,1.10),"rail")
    fence.finish()
    roads=lib.Mesh(region+"_Authored_Roads_And_Walks",col)
    if config.get("avenues"):
        lib.material("lake_avenue","#69666b")
    segments=[]
    for spec in config["paths"]:
        p=[ground(v) for v in spec["points"]]
        ribbon(roads,p,spec["width"]+.8,.01,"path_dark")
        ribbon(roads,p,spec["width"],.02,spec.get("paving","road"))
        segments.extend((a,b,spec["width"]) for a,b in zip(p,p[1:]))
    if portal:
        portal.cut(roads)
        portal.apron(roads,next(p["width"] for p in config["paths"] if p["id"]=="tunnel_approach"))
    roads.finish()
    water=[];lakes=lib.Mesh(region+"_Lakes_And_Banks",col)
    if config.get("water_walks"):
        for k,v in {"lake_blue":"#467b94","lake_coping":"#c4c3a9","lake_stone":"#acb4af","lake_masonry":"#657c79",
                    "pavilion_pillar":"#925746","pavilion_tile":"#51575e","pavilion_tile_light":"#656c71"}.items():lib.material(k,v)
    landscaped_water = {spec["lake"] for spec in config.get("water_walks",[])}
    for lake in config.get("lakes",[]):
        p=ccw([ground(v) for v in lake["points"]])
        surface(lakes,p,.025,"lake_blue" if lake["id"] in landscaped_water else "water");ribbon(lakes,p,.45,.04,"water_edge",True)
        water.append({"id":lake["id"],"polygon":[list(v) for v in p],"height":.7})
    lakes.finish()
    from lake_walks import build as build_walks
    crossings,walklines,pavilion_posts=build_walks(col,config.get("water_walks",[]),ground)
    paving=[]
    if config.get("hardstands"):
        for key,color in {"sports_surround":"#62998c","apron_stone":"#bab4a3","pit_rim":"#8e8a7a","tree_soil":"#655d46"}.items():lib.material(key,color)
        for spec in config["hardstands"]:
            poly=[ground(v) for v in spec["points"]];paving.append(poly)
            pad=lib.Mesh(spec["id"]+"_Walkable_Surface",col)
            surface(pad,poly,.028,spec["material"])
            if spec.get("tree_wells"):
                inventory=read("data/blender_models/vegetation_reference/"+region+".json")
                bed=next(a for a in inventory["areas"] if a["id"]==spec["tree_wells"])
                side=(poly[1]-poly[0]).normalized();cross=Vector((-side.y,side.x))
                for tree in bed["trees"]:
                    p=ground(tree["at"])
                    for sz,level,tone in ((.66,.032,"pit_rim"),(.52,.036,"tree_soil")):
                        surface(pad,[p+sz*(i*side+j*cross) for i,j in ((-1,-1),(1,-1),(1,1),(-1,1))],level,tone)
            pad.finish()
    field=track(col,config["track"],ground) if config.get("track") else None
    sports=[]
    for spec in config.get("courts",[]):
        quad=[ground(v) for v in spec["points"]]
        def point(u,v):return quad[0].lerp(quad[1],u).lerp(quad[3].lerp(quad[2],u),v)
        if spec.get("kind")=="small_football":
            pitch=lib.Mesh(spec["id"]+"_Striped_Football_Pitch",col)
            for i in range(16):
                u0,u1=i/16,(i+1)/16
                surface(pitch,[point(u0,0),point(u1,0),point(u1,1),point(u0,1)],.045,"pitch_light" if i%2 else "pitch_dark")
            ribbon(pitch,[point(.025,.035),point(.975,.035),point(.975,.965),point(.025,.965)],.13,.062,"trim",True)
            ribbon(pitch,[point(.5,.035),point(.5,.965)],.13,.062,"trim")
            center=point(.5,.5);rad=min((quad[1]-quad[0]).length,(quad[3]-quad[0]).length)*.15
            ribbon(pitch,[center+Vector((math.cos(i*math.tau/48),math.sin(i*math.tau/48)))*rad for i in range(48)],.13,.062,"trim",True)
            for u,depth in ((.025,.14),(.975,.86)):
                ribbon(pitch,[point(u,.23),point(depth,.23),point(depth,.77),point(u,.77)],.13,.062,"trim")
            pitch.finish();sports.append({"id":spec["id"],"polygon":[list(v) for v in quad],"kind":"small_football"})
            continue
        court=lib.Mesh(spec["id"]+"_Editable_Courts_And_Lines",col)
        surface(court,quad,.04,"court")
        rows,columns=spec.get("rows",1),spec.get("columns",1)
        for i in range(rows):
            for j in range(columns):
                u0,u1=(j+.06)/columns,(j+.94)/columns
                v0,v1=(i+.05)/rows,(i+.95)/rows
                p=[point(u0,v0),point(u1,v0),point(u1,v1),point(u0,v1)]
                ribbon(court,p,.20,.07,"trim",True)
                mid_u,mid_v=(u0+u1)/2,(v0+v1)/2
                ribbon(court,[point(mid_u,v0),point(mid_u,v1)],.20,.07,"trim")
                if spec.get("kind")=="tennis":
                    for u in (u0+(u1-u0)*.23,u1-(u1-u0)*.23):
                        ribbon(court,[point(u,v0),point(u,v1)],.15,.07,"trim")
                    for v in (v0+(v1-v0)*.16,v1-(v1-v0)*.16):
                        ribbon(court,[point(u0,v),point(u1,v)],.15,.07,"trim")
                    left,right=point(mid_u,v0),point(mid_u,v1)
                    beam(court,(*left,1.0),(*right,1.0),.07,"trim")
                    beam(court,(*left,.08),(*left,1.12),.09,"rail")
                    beam(court,(*right,.08),(*right,1.12),.09,"rail")
                    count=max(1,math.ceil((right-left).length/.6))
                    for k in range(count+1):
                        p=left.lerp(right,k/count);beam(court,(*p,.15),(*p,.98),.025,"rail")
                    continue
                # Keys, center circle and goals are actual meshes, not painted
                # into a campus image; all share this reference quadrilateral.
                for end in [u0,u1]:
                    inward=1 if end==u0 else -1
                    key=[point(end,mid_v-.13/rows),point(end,mid_v+.13/rows),point(end+inward*.14/columns,mid_v+.13/rows),point(end+inward*.14/columns,mid_v-.13/rows)]
                    surface(court,key,.055,"court_red")
                    ribbon(court,key,.16,.07,"trim",True)
                    post=point(end+inward*.025/columns,mid_v)
                    court.box((post.x,post.y,1.55),(.12,.12,3.1),"rail")
                    board_axis=(quad[3]-quad[0]).normalized()*.75
                    board=[Vector((*(post+board_axis),2.85)),Vector((*(post-board_axis),2.85)),Vector((*(post-board_axis),3.75)),Vector((*(post+board_axis),3.75))]
                    court.face(board,"trim");court.face(list(reversed(board)),"trim")
                    if config.get("basketball_arc_markings"):
                        arc=[point(end+inward*.26/columns*math.cos(math.pi*(k/32-.5)),
                                   mid_v+.43/rows*math.sin(math.pi*(k/32-.5))) for k in range(33)]
                        ribbon(court,arc,.11,.075,"trim")
                        ft=[point(end+inward*(.14+.065*math.cos(math.pi*(k/24-.5)))/columns,
                                  mid_v+.13/rows*math.sin(math.pi*(k/24-.5))) for k in range(25)]
                        ribbon(court,ft,.10,.075,"trim")
                        fore=(point(u1,mid_v)-point(u0,mid_v)).normalized()*inward
                        rim=post+fore*.36
                        ring=[rim+Vector((math.cos(k*math.tau/16),math.sin(k*math.tau/16)))*.225 for k in range(16)]
                        ribbon(court,ring,.038,3.05,"hoop_enamel",True)
                center=point(mid_u,mid_v);radius=min((quad[1]-quad[0]).length/columns*.075,(quad[3]-quad[0]).length/rows*.11)
                circle=[center+Vector((math.cos(k*math.tau/40),math.sin(k*math.tau/40)))*radius for k in range(40)]
                ribbon(court,circle,.18,.07,"trim",True)
        court.finish();sports.append({"id":spec["id"],"polygon":[list(v) for v in quad]})
    polygons=[[Vector(v) for v in p["polygon"]] for p in parts]
    rng=random.Random(20261113+len(buildings));trees=[];candidates=[]
    for row in config.get("tree_rows",[]):
        for start,end in zip(row,row[1:]):
            start,end=ground(start),ground(end);n=max(1,int((end-start).length/8))
            for i in range(n):
                p=start.lerp(end,(i+.5)/n)
                candidates.append(p)
    for grove in config.get("groves",[]):
        poly=ccw([ground(v) for v in grove["points"]]);spacing=grove.get("spacing",6)
        x0,x1=min(v.x for v in poly),max(v.x for v in poly)
        y0,y1=min(v.y for v in poly),max(v.y for v in poly)
        for ix in range(math.ceil((x1-x0)/spacing)+1):
            for iy in range(math.ceil((y1-y0)/spacing)+1):
                p=Vector((x0+(ix+.5*(iy%2))*spacing+rng.uniform(-spacing*.38,spacing*.38),y0+iy*spacing+rng.uniform(-spacing*.38,spacing*.38)))
                if lib.inside(p,poly):candidates.append(p)
    from avenue_species import plant
    from reference_trees import build as build_reference_trees
    census_zones,reference_trunks,census=build_reference_trees(region,ground,col)
    trees.extend(reference_trunks)
    avenues=plant(col,config.get("avenues",[]),config["paths"],ground,trees)
    for p in candidates:
        # A counted area replaces (never supplements) the old decorative fill.
        if any(lib.inside(p,z) for z in census_zones):continue
        if any(lib.inside(p,z) for z in paving):continue
        if not lib.inside(p,outline):continue
        if any(lib.inside(p,poly) or any(lib.near_segment(p,a,b)<2 for a,b in zip(poly,poly[1:]+poly[:1])) for poly in polygons):continue
        if any(lib.inside(p,w["polygon"]) or any(lib.near_segment(p,a,b)<1.8 for a,b in zip(w["polygon"],w["polygon"][1:]+w["polygon"][:1])) for w in water):continue
        if any(lib.inside(p,w) or any(lib.near_segment(p,a,b)<1.8 for a,b in zip(w,w[1:]+w[:1])) for w in crossings):continue
        if field and on_track(p,field,2.5):continue
        if any(lib.inside(p,s["polygon"]) or any(lib.near_segment(p,a,b)<2 for a,b in zip(s["polygon"],s["polygon"][1:]+s["polygon"][:1])) for s in sports):continue
        if any(lib.near_segment(p,a,b)<w/2+2 for a,b,w in segments):continue
        if any((p-Vector(t[:2])).length<3.8 for t in trees):continue
        if (p-ground(config["spawn_overview"])).length<3 or (p-ground(config["entrance_overview"])).length<3:continue
        h=rng.uniform(4.6,6.2);lib.tree(col,p.x,p.y,h,len(trees))
        trees.append([p.x,p.y,h])
    grass=lib.Mesh(region+"_Native_Grass_Clusters",col)
    xmin,xmax=min(v.x for v in outline),max(v.x for v in outline)
    ymin,ymax=min(v.y for v in outline),max(v.y for v in outline)
    for _ in range(7000):
        p=Vector((rng.uniform(xmin,xmax),rng.uniform(ymin,ymax)))
        if not lib.inside(p,outline) or any(lib.inside(p,poly) for poly in polygons):continue
        if any(lib.inside(p,w["polygon"]) for w in water):continue
        if any(lib.inside(p,w) for w in crossings):continue
        if any(lib.inside(p,z) for z in paving):continue
        if field and on_track(p,field,1):continue
        if any(lib.inside(p,s["polygon"]) for s in sports):continue
        if any(lib.near_segment(p,a,b)<w/2+.6 for a,b,w in segments):continue
        grass_color="grass_light" if rng.random()<.4 else "grass_dark"
        if portal:
            x,z=portal.local(p)
            if abs(x)<portal.width+.6 and -portal.depth-.3<z<4.7:continue
        grass.box((p.x,p.y,.014),(.18,.22,.025),grass_color)
    grass.finish()
    lib.export(lib.ASSET_OBJECTS,out/(region+"_landscape.glb"))
    bpy.context.scene["source_reference"]=config["source_reference"]
    bpy.ops.wm.save_as_mainfile(filepath=str(files[0]))
    xmin,xmax=min(v.x for v in outline),max(v.x for v in outline)
    ymin,ymax=min(v.y for v in outline),max(v.y for v in outline)
    assets=[str((out/(region+"_landscape.glb")).relative_to(ROOT)).replace("\\","/")]+[b["glb"] for b in buildings]
    runtime={"schema_version":3,"id":region+"_campus","label":config["label"],"floor_height":architecture["floor_height"],"parts":parts,"buildings":buildings,"assets":assets,"trees":trees,"water":water,"bounds":[xmin,ymin,xmax,ymax],"ground_polygon":[list(v) for v in outline],"spawn":list(ground(config["spawn_overview"])),"entrance":list(ground(config["entrance_overview"])),"entrance_label":config["label"],"reference_projection":projection,"source_reference":config["source_reference"],"accuracy":architecture.get("accuracy","Official illustration interpretation, not surveyed")}
    if field:runtime["track"]=field
    if portal:runtime["tunnel_portal"]=portal.runtime
    if crossings:runtime.update(water_crossings=crossings,water_walks=walklines,sports_obstacles=pavilion_posts)
    runtime["sports_fields"]=sports
    if census:runtime["reference_trees"]=census
    if avenues:runtime["avenue_trees"]=avenues
    (ROOT/("data/blender_models/"+region+"_campus.json")).write_text(json.dumps(runtime,ensure_ascii=False,indent=2),encoding="utf-8")
    style=read("data/art_direction/blender_pixel.json");rect=config["review_rect"]
    focus=ground(((rect[0]+rect[2])/2,(rect[1]+rect[3])/2))
    style.update(overview_focus=[focus.x,0,-focus.y],overview_size=max(rect[3]-rect[1],(rect[2]-rect[0])/1.6)*unit,camera_distance=1100,camera_far=2400,status="Independent building inventory assembled; reference-based model review")
    (ROOT/("data/art_direction/blender_"+region+"_campus_pixel.json")).write_text(json.dumps(style,ensure_ascii=False,indent=2),encoding="utf-8")
    report={"image_textures":0,"all_mesh_objects":len(lib.ASSET_OBJECTS),"generated_sources":lib.source_hashes(files),"assembled_assets":assets,"trees":len(trees),"campus_building_instances":len(buildings),"status":"pending_geometry_and_gpu_review"}
    (out/"build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("CAMPUS_EXTENSION_ASSEMBLED",region,"buildings=",len(buildings))
if __name__=="__main__":
    argv=sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    parser=argparse.ArgumentParser();parser.add_argument("--region",required=True,choices=["west","south","north","east"])
    run(parser.parse_args(argv).region)
