"""Blender-first hightech dining and eight dormitories; no map textures.

Unique architecture is authored in hightech_living_authored.json. Only the two
explicit residential prototypes may share mesh data. All coordinates stay in one
inverse projection, including the lake, paths, collisions and character.
"""
import json
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.geometry import tessellate_polygon

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as lib
from build_middle_sports import beam

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/blender_campus/hightech_living"
SOURCE = ROOT / "art/blender/hightech_living"
AUTHOR = ROOT / "data/blender_models/hightech_living_authored.json"
DATA = json.loads(AUTHOR.read_text(encoding="utf-8"))
ORIGIN = Vector(DATA["origin"])
VIEW = Vector(DATA["camera_blender"]).normalized()
RIGHT = Vector((-VIEW.y,VIEW.x,0)).normalized()
UP = Vector((-VIEW.x*VIEW.z/math.hypot(VIEW.x,VIEW.y),
             -VIEW.y*VIEW.z/math.hypot(VIEW.x,VIEW.y),math.hypot(VIEW.x,VIEW.y)))
# Vertical map elevations use design units. The fixed matrix exactly reproduces
# each traced visible silhouette; this is explicitly not survey metrology.
UNIT = UP.z
Mesh = lib.Mesh
PALETTE = {"wall":"#c8c5b5","trim":"#dedac9","roof":"#abb5af",
           "roof_light":"#cbd0c4","roof_dark":"#a4ad9f","brick":"#a86d54",
           "brick_dark":"#815644","glass":"#496675","glass_light":"#73949d",
           "glass_shadow":"#334c5b","rail":"#9eacaa","solar":"#3e5473",
           "solar_grid":"#8799a6","path":"#c4b48e","path_dark":"#aa9e7e",
           "road":"#737d72","grass":"#788f50","grass_dark":"#6c8048",
           "grass_light":"#899b59","water":"#538c97","water_edge":"#719f9c",
           "water_light":"#8db4af","trunk":"#79573e","wood_light":"#a78252",
           "leaf_dark":"#4e713d","leaf":"#6f9046","leaf_light":"#92a64f",
           "leaf_tip":"#adba68","flower":"#c89965","terrace":"#9d765b"}


def ground(raw):
    p = (Vector(raw)-ORIGIN)*UNIT
    a,b,c,d = RIGHT.x,RIGHT.y,-UP.x,-UP.y
    det = a*d-b*c
    return Vector(((d*p.x-b*p.y)/det,(-c*p.x+a*p.y)/det))


def ccw(poly):
    poly = [Vector(p) for p in poly]
    area = sum(a.x*b.y-b.x*a.y for a,b in zip(poly,poly[1:]+poly[:1]))
    return poly if area>0 else list(reversed(poly))


def surface(mesh,poly,z,color):
    points = [Vector((p[0],p[1],z)) for p in ccw(poly)]
    for tri in tessellate_polygon([points]):
        mesh.face([points[p] if isinstance(p,int) else p for p in tri],color)


def ribbon(mesh,points,width,z,color,closed=False):
    points = [Vector(p) for p in points]
    if closed: points.append(points[0])
    for a,b in zip(points,points[1:]):
        d = b-a
        if d.length<0.01: continue
        side = Vector((-d.y,d.x)).normalized()*width/2
        surface(mesh,[a-side,b-side,b+side,a+side],z,color)
    # Fill joints without spikes; every piece is a real polygon.
    for p in points[1:-1]:
        ring = [p+Vector((math.cos(i*math.tau/10),math.sin(i*math.tau/10)))*width/2 for i in range(10)]
        surface(mesh,ring,z+0.002,color)


def projected_rect(cx,cy,w,d,z):
    # Roof service rectangles follow the two axes visible in the reference.
    u,v = Vector((1,0.37)),Vector((-0.75,0.72))
    raw = [Vector((cx,cy))+u*x+v*y for x,y in [(-w/2,-d/2),(w/2,-d/2),(w/2,d/2),(-w/2,d/2)]]
    # cx/cy are roof-image coordinates; raise their base back to ground space.
    return ccw([ground((p.x,p.y+z)) for p in raw])


def bounded_rect(cx,cy,w,d,z,footprint):
    points = projected_rect(cx,cy,w,d,z)
    return points if all(lib.inside(p,footprint) for p in points) else None


def roof_equipment(col,spec,poly,height):
    roof = Mesh(spec["id"]+"_Roof_Parapets_And_PlantRooms",col)
    for a,b in zip(poly,poly[1:]+poly[:1]):
        d = b-a
        lib.wall_box(roof,a,b,0.5,height+0.5,d.length+0.08,1.0,0.45,"trim",0.01)
    for cx,cy,w,d,h in spec.get("plant_rooms",[]):
        footprint = bounded_rect(cx,cy,w,d,height,poly)
        if not footprint:
            raise ValueError("Roof plant room lies outside its authored building: "+spec["id"]+" "+str((cx,cy,w,d)))
        roof.prism(footprint,height,height+h,"wall","roof_light")
        for a,b in zip(footprint,footprint[1:]+footprint[:1]):
            lib.wall_box(roof,a,b,0.5,height+h-0.08,(b-a).length+0.15,0.16,0.28,"trim")
            length = (b-a).length
            for i in range(max(1,int(length/2.7))):
                lib.wall_box(roof,a,b,(i+0.5)/max(1,int(length/2.7)),height+1.2,0.6,0.65,0.14,"glass",0.1)
    roof.finish()
    solar = Mesh(spec["id"]+"_Individual_Solar_Panels",col)
    for cx,cy,w,d in spec.get("solar_areas",[]):
        corners = bounded_rect(cx,cy,w,d,height,poly)
        if not corners:
            raise ValueError("Solar panel group lies outside its authored roof: "+spec["id"]+" "+str((cx,cy,w,d)))
        # Fine panel cells and racking, not oversized black squares pasted on a roof.
        for ix in range(max(2,int(w/1.7))):
            nx = max(2,int(w/1.7))
            for iy in range(max(2,int(d/1.4))):
                ny = max(2,int(d/1.4))
                u0,u1 = (ix+0.06)/nx,(ix+0.94)/nx
                v0,v1 = (iy+0.06)/ny,(iy+0.94)/ny
                def panel_p(u,v):
                    p = corners[0].lerp(corners[1],u).lerp(corners[3].lerp(corners[2],u),v)
                    return Vector((p.x,p.y,height+0.22+v*0.55))
                p = [panel_p(u0,v0),panel_p(u1,v0),panel_p(u1,v1),panel_p(u0,v1)]
                solar.face(p,"solar")
                for j in range(4): beam(solar,p[j],p[(j+1)%4],0.055,"solar_grid")
                beam(solar,p[0],p[0]-Vector((0,0,0.22)),0.08,"rail")
    solar.finish()


def dorm(col,spec,poly,height):
    bid,kind,floors = spec["id"],spec["kind"],spec["floors"]
    shell = Mesh(bid+"_Independent_"+kind+"_Shell",col)
    shell.prism(poly,0,height,"glass_shadow","roof")
    shell.finish()
    facade = Mesh(bid+"_Recessed_Windows_Balcony_Bands",col)
    columns = Mesh(bid+"_Vertical_Columns_And_Entrances",col)
    floor_h = height/floors
    for edge,a in enumerate(poly):
        b = poly[(edge+1)%len(poly)]
        d = b-a
        length = d.length
        outward = Vector((d.y,-d.x)).normalized()
        visible_front = outward.dot(Vector((VIEW.x,VIEW.y)))>0.1
        # West slabs have a blue stairwell on the narrow face and brown recessed
        # balconies on their broad face; towers have prominent white pilasters.
        broad = length>19 if kind=="west_slab" else length>6
        bays = max(1,round(length/(2.5 if kind=="stepped_slab" else 3.2)))
        for floor in range(floors):
            base = floor*floor_h
            if (kind=="west_slab" and broad) or (kind=="tower" and broad and visible_front):
                lib.wall_box(facade,a,b,0.5,base+floor_h*0.48,length-0.1,floor_h*0.78,0.22,"brick",0.05)
            for i in range(bays):
                u = (i+0.5)/bays
                width = length/bays*0.72
                lib.wall_box(facade,a,b,u,base+floor_h*0.53,width,floor_h*0.55,0.18,"glass",0.18)
                lib.wall_box(facade,a,b,u,base+floor_h*0.53,0.06,floor_h*0.55,0.22,"glass_light",0.27)
                if kind=="stepped_slab":
                    lib.wall_box(facade,a,b,u,base+floor_h*0.34,width,0.065,0.25,"rail",0.32)
                elif broad:
                    # The physical slab projects past recessed glazing.
                    lib.wall_box(facade,a,b,u,base+floor_h*0.24,width,0.1,0.14,"rail",0.72)
                    for divider in (-0.44,0.44):
                        lib.wall_box(facade,a,b,u+divider/bays,base+floor_h*0.49,0.12,floor_h*0.72,0.8,"wall",0.4)
            lib.wall_box(facade,a,b,0.5,base+0.1,length+0.14,0.20,0.95 if broad else 0.35,"trim",0.32 if broad else 0.1)
        if kind=="tower":
            for u in (0.02,0.98):
                lib.wall_box(columns,a,b,u,height*0.5,0.7,height,0.58,"trim",0.34)
            if not visible_front and length>10:
                lib.wall_box(columns,a,b,0.5,height*0.5,1.1,height,0.3,"wall",0.17)
        elif kind=="west_slab" and not broad:
            lib.wall_box(columns,a,b,0.5,height*0.5,length*0.26,height-0.8,0.2,"glass",0.3)
            for u in (0.30,0.70):
                lib.wall_box(columns,a,b,u,height*0.5,0.65,height,0.7,"trim",0.38)
        for u in (0.0,1.0):
            lib.wall_box(columns,a,b,u,height*0.5,0.25,height,0.35,"wall",0.16)
    # A real 2.4-unit entrance on a front-facing edge, never scaled per building.
    fronts = [(i,(b-a).length) for i,(a,b) in enumerate(zip(poly,poly[1:]+poly[:1]))
              if Vector(((b-a).y,-(b-a).x)).normalized().dot(Vector((VIEW.x,VIEW.y)))>0.2]
    edge = max(fronts,key=lambda item:item[1])[0]
    a,b = poly[edge],poly[(edge+1)%len(poly)]
    lib.wall_box(columns,a,b,0.5,1.2,2.4,2.4,0.25,"glass_shadow",0.8)
    lib.wall_box(columns,a,b,0.5,2.55,3.3,0.3,1.7,"trim",0.9)
    facade.finish(); columns.finish()
    roof_equipment(col,spec,poly,height)


def dining(col,spec,poly,height,legacy):
    body = Mesh("p18007_Continuous_Concave_DiningShell",col)
    body.prism(poly,0,height,"brick","grass")
    body.finish()
    facade = Mesh("p18007_Curved_Glass_Colonnade",col)
    roof = Mesh("p18007_Garden_Roof_Parapets_And_Beds",col)
    for a,b in zip(poly,poly[1:]+poly[:1]):
        length = (b-a).length
        bays = max(1,round(length/2.2))
        for i in range(bays):
            u = (i+0.5)/bays
            lib.wall_box(facade,a,b,u,height*0.49,length/bays*0.63,height*0.81,0.25,"glass",0.12)
            for z in (height*0.32,height*0.64):
                lib.wall_box(facade,a,b,u,z,length/bays*0.63,0.16,0.3,"trim",0.18)
        for i in range(bays+1):
            lib.wall_box(facade,a,b,i/bays,height*0.5,0.20,height,0.4,"trim",0.2)
        lib.wall_box(roof,a,b,0.5,height+0.28,length+0.1,0.56,0.42,"trim",0.02)
        lib.wall_box(roof,a,b,0.5,height-0.3,length+0.1,0.45,0.5,"roof_light",0.12)
    # Terrace paths and planted beds are meshes, clipped to the actual roof.
    path = [ground(p) for p in legacy["roof_path"]]
    ribbon(roof,path,2.0*UNIT,height+0.08,"path")
    rng = random.Random(18007)
    minx,maxx = min(p.x for p in poly),max(p.x for p in poly)
    miny,maxy = min(p.y for p in poly),max(p.y for p in poly)
    for _ in range(140):
        p = Vector((rng.uniform(minx,maxx),rng.uniform(miny,maxy)))
        rad = rng.uniform(0.45,1.65)
        ring = [p+Vector((math.cos(i*math.tau/7),math.sin(i*math.tau/7)))*rad for i in range(7)]
        if not all(lib.inside(q,poly) for q in ring): continue
        if any(lib.near_segment(p,a,b)<rad+1.2 for a,b in zip(path,path[1:])): continue
        surface(roof,ring,height+0.045,rng.choice(["grass_dark","grass_light","terrace"]))
    roof.finish(); facade.finish()
    pavilions = Mesh("p18007_Terrace_White_Shade_Pavilions",col)
    for cx,cy,w,d in DATA["dining_pavilions"]:
        # The source points are footprint coordinates, unlike dorm roof points.
        points = projected_rect(cx,cy-height,w,d,height)
        if not all(lib.inside(p,poly) for p in points): continue
        pavilions.prism(points,height,height+1.7,"glass","roof_light")
        for a,b in zip(points,points[1:]+points[:1]):
            lib.wall_box(pavilions,a,b,0.5,height+1.65,(b-a).length+0.3,0.25,0.4,"trim",0.1)
    pavilions.finish()
    entrance = Mesh("p18007_ScaleCalibrated_Entrance_Doors",col)
    target = ground(DATA["entrance_overview"])
    a,b = min(zip(poly,poly[1:]+poly[:1]),key=lambda edge:lib.near_segment(target,*edge))
    delta = b-a
    u = max(0.1,min(0.9,(target-a).dot(delta)/delta.length_squared))
    lib.wall_box(entrance,a,b,u,1.2,3.0,2.4,0.32,"glass_shadow",0.38)
    lib.wall_box(entrance,a,b,u,1.2,0.1,2.4,0.38,"trim",0.59)
    lib.wall_box(entrance,a,b,u,2.55,3.5,0.3,0.5,"trim",0.4)
    lib.wall_box(entrance,a,b,u,2.9,3.9,0.2,1.9,"roof_light",0.7)
    entrance.finish()


def environment(polygons):
    col = lib.collection("Hightech_Landscape_EDITABLE")
    raw = DATA["bounds_overview"]
    rectangle = [ground(p) for p in [(raw[0],raw[1]),(raw[2],raw[1]),(raw[2],raw[3]),(raw[0],raw[3])]]
    base = Mesh("LivingArea_Ground",col)
    base.prism(ccw(rectangle),-0.35,-0.02,"grass")
    base.finish()
    paths = Mesh("LivingArea_Roads_And_Footpaths",col)
    for road in DATA["paths"]:
        points = [ground(p) for p in road["points"]]
        ribbon(paths,points,road["width"]+0.5,0.02,"path_dark")
        ribbon(paths,points,road["width"],0.05,"road" if road["id"]=="lakeside_road" else "path")
    paths.finish()
    source = json.loads((ROOT/"data/reconstruction/authored/hightech.json").read_text(encoding="utf-8"))
    lake = next(item for item in source["lakes"] if item["id"]=="hightech_central_lake")
    water_poly = ccw([ground(p) for p in lake["points"]])
    water = Mesh("CentralLake_Editable_Bank_And_Water",col)
    water.prism(water_poly,-0.12,0.025,"water_edge","water")
    ribbon(water,water_poly,0.5,0.04,"water_edge",closed=True)
    rng = random.Random(461)
    for _ in range(250):
        p = ground((rng.uniform(348,439),rng.uniform(308,441)))
        if lib.inside(p,water_poly):
            d = RIGHT.xy* rng.uniform(0.6,2.0)
            if lib.inside(p+d,water_poly): ribbon(water,[p,p+d],0.1,0.055,"water_light")
    water.finish()
    detail = Mesh("LivingArea_Grass_Clumps_And_Lakeside_Furniture",col)
    road_segments = [(ground(a),ground(b),road["width"]) for road in DATA["paths"]
                     for a,b in zip(road["points"],road["points"][1:])]
    for _ in range(2300):
        p = ground((rng.uniform(raw[0]+3,raw[2]-3),rng.uniform(raw[1]+3,raw[3]-3)))
        if any(lib.inside(p,poly) for poly in polygons) or lib.inside(p,water_poly): continue
        if any(lib.near_segment(p,a,b)<w/2+0.6 for a,b,w in road_segments): continue
        # Restrained original ground pixels are geometry, not image textures.
        detail.box((p.x,p.y,0.015),(rng.uniform(0.18,0.55),rng.uniform(0.16,0.42),0.035),
                   "grass_light" if rng.random()<0.4 else "grass_dark")
    for raw_point in ((331,414),(344,389),(362,363),(379,332)):
        p = ground(raw_point)
        for offset in (-0.75,0.75):
            detail.box((p.x+offset,p.y,0.22),(0.12,0.5,0.44),"trunk")
        for row in range(3):
            detail.box((p.x,p.y-0.18+row*0.18,0.5),(2,0.14,0.1),"wood_light")
            detail.box((p.x,p.y+0.28,0.7+row*0.16),(2,0.1,0.10),"trunk")
    detail.finish()
    # Trees have actual trunks and layered canopies; same species can share shape.
    trees = []
    for index,(x,y,h) in enumerate(DATA["trees_overview"]):
        p = ground((x,y))
        if any(lib.inside(p,poly) for poly in polygons) or lib.inside(p,water_poly):
            raise ValueError("Authored tree intersects a building/lake; inspect tree %s"%index)
        lib.tree(col,p.x,p.y,h,index)
        trees.append([p.x,p.y,h])
    ground_points = [list(p) for p in rectangle]
    return ground_points,trees,[{"id":"central_lake","polygon":[list(p) for p in water_poly],"height":0.7}]


def save_independent(col,bid):
    scene = bpy.data.scenes.new(bid+"_EditableScene")
    scene.collection.children.link(col)
    bpy.data.libraries.write(str(SOURCE/(bid+".blend")),{scene},fake_user=True)
    bpy.data.scenes.remove(scene)


def run():
    unique = [b for b in DATA["buildings"] if "clone_of" not in b]
    source_files = [SOURCE/(b["id"]+".blend") for b in unique]+[SOURCE/"hightech_living_group.blend"]
    lib.protect_hand_edits(OUT/"build_report.json",source_files)
    OUT.mkdir(parents=True,exist_ok=True); SOURCE.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT"); bpy.ops.object.delete(use_global=False)
    for name,color in PALETTE.items(): lib.material(name,color)
    originals = json.loads((ROOT/"data/reconstruction/individual_rebuild/hightech.json").read_text(encoding="utf-8"))["buildings"]
    dining_raw = next(b for b in originals if b["id"]=="p18007")["parts"][0]
    registry,parts,prototypes,polygons = [],[],{},[]
    for spec in DATA["buildings"]:
        bid = spec["id"]
        col = lib.collection(bid+"_IndependentArchitecture")
        if "clone_of" in spec:
            assert spec["reuse_kind"]=="dormitory" and spec["reuse_evidence"]
            proto = prototypes[spec["clone_of"]]
            offset = ground(ORIGIN+Vector(spec["offset"]))
            for original in proto["collection"].objects:
                obj = original.copy()
                obj.data = original.data  # Explicit true dormitory mesh instancing.
                obj.name = obj.name.replace(spec["clone_of"],bid)
                obj.location += Vector((offset.x,offset.y,0))
                obj["building_id"] = bid
                obj["clone_of"] = spec["clone_of"]
                col.objects.link(obj); lib.ASSET_OBJECTS.append(obj)
            poly = [p+offset for p in proto["poly"]]
            height,floors = proto["height"],proto["floors"]
            blend_path = "art/blender/hightech_living/"+spec["clone_of"]+".blend"
        else:
            height = spec["height_overview"]*UNIT/UP.z
            floors = spec["floors"]
            raw_poly = dining_raw["footprint"] if spec.get("legacy_trace") else [[p[0],p[1]+spec["height_overview"]] for p in spec["roof_outline"]]
            poly = ccw([ground(p) for p in raw_poly])
            if spec["kind"]=="dining": dining(col,spec,poly,height,dining_raw)
            else: dorm(col,spec,poly,height)
            prototypes[bid] = {"collection":col,"poly":poly,"height":height,"floors":floors}
            for obj in col.objects:
                obj["building_id"] = bid
                obj["accuracy"] = "map_interpretation_not_surveyed"
                obj["source_reference"] = DATA["source_reference"]
            blend_path = "art/blender/hightech_living/"+bid+".blend"
        lib.export(list(col.objects),OUT/(bid+".glb"))
        polygons.append(poly)
        parts.append({"id":bid,"polygon":[list(p) for p in poly],"height":height,"floors":floors})
        registry.append({"id":bid,"label":spec["label"],"mesh_objects":len(col.objects),"floors":floors,
                         "blend":blend_path,"glb":"assets/blender_campus/hightech_living/"+bid+".glb",
                         "clone_of":spec.get("clone_of",""),"reuse_kind":spec.get("reuse_kind",""),
                         "reference_status":"visible_silhouette_traced_hidden_facades_interpreted"})
    ground_poly,trees,water = environment(polygons)
    for bid,proto in prototypes.items(): save_independent(proto["collection"],bid)
    lib.export(lib.ASSET_OBJECTS,OUT/"hightech_living_group.glb")
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene["source_reference"] = DATA["source_reference"]
    scene["scale_notice"] = DATA["scale_policy"]
    scene["no_map_texture"] = True
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/"hightech_living_group.blend"))
    total_objects = len(lib.ASSET_OBJECTS)
    # Make normal Blender documents rather than library-only data blocks.
    for record in registry:
        if record["clone_of"]: continue
        path = ROOT/record["blend"]
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        corners = [obj.matrix_world@Vector(corner) for obj in bpy.context.scene.objects if obj.type=="MESH" for corner in obj.bound_box]
        center = sum(corners,Vector((0,0,0)))/len(corners)
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type=="VIEW_3D":
                    region = area.spaces.active.region_3d
                    region.view_location = center
                    region.view_distance = 150 if record["id"]=="p18007" else 100
                    region.view_perspective = "ORTHO"
                    region.view_rotation = (-VIEW).to_track_quat("-Z","Y")
        bpy.ops.wm.save_as_mainfile(filepath=str(path))
    xmin,xmax = min(p[0] for p in ground_poly),max(p[0] for p in ground_poly)
    ymin,ymax = min(p[1] for p in ground_poly),max(p[1] for p in ground_poly)
    runtime = {"schema_version":2,"id":"hightech_living","label":DATA["label"],"floor_height":3.2,
               "accuracy":DATA["scale_policy"],"parts":parts,"trees":trees,"water":water,
               "bounds":[xmin,ymin,xmax,ymax],"ground_polygon":ground_poly,
               "entrance":list(ground(DATA["entrance_overview"])),"entrance_label":DATA["entrance_label"],
               "entrance_status":DATA["entrance_status"],
               "spawn":list(ground(DATA["spawn_overview"])),"source_reference":DATA["source_reference"],
               "reference_projection":{"origin":list(ORIGIN),"unit":UNIT,"right":list(RIGHT),"up":list(UP)},
               "review_screen_rect":DATA["overview_screen_rect"],"buildings":registry}
    (ROOT/"data/blender_models/hightech_living.json").write_text(json.dumps(runtime,ensure_ascii=False,indent=2),encoding="utf-8")
    style = json.loads((ROOT/"data/art_direction/blender_pixel.json").read_text(encoding="utf-8"))
    rect = DATA["overview_screen_rect"]
    center = ground(((rect[0]+rect[2])/2,(rect[1]+rect[3])/2))
    style.update({"overview_focus":[center.x,0,-center.y],"overview_size":(rect[3]-rect[1])*UNIT,
                  "status":"Nine hightech living-area buildings, not a complete campus conversion"})
    (ROOT/"data/art_direction/blender_hightech_pixel.json").write_text(json.dumps(style,ensure_ascii=False,indent=2),encoding="utf-8")
    report = {"blender_version":bpy.app.version_string,"buildings":registry,"all_mesh_objects":total_objects,
              "unique_buildings":len(unique),"residential_copies":len(registry)-len(unique),"image_textures":0,
              "generated_sources":lib.source_hashes(source_files),"authoring":str(AUTHOR.relative_to(ROOT)),
              "status":"exported_pending_same_camera_godot_review"}
    (OUT/"build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("BLENDER_HIGHTECH_COMPLETE buildings=%s unique=%s copies=%s meshes=%s"%(len(registry),len(unique),len(registry)-len(unique),total_objects))


if __name__=="__main__": run()
