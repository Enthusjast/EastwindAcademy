"""Three separately authored Blender sports buildings, following the official map.

The shared mesh utility only assembles primitives/materials. Each hall has its own
roof construction, component collection, .blend source and GLB resource.
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as meshlib

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/blender_campus/middle_sports"
SOURCE = ROOT / "art/blender/middle_sports"
Mesh = meshlib.Mesh
ORIGIN = Vector((495,365))
UNIT = 0.575
VIEW = Vector((90,-250,260)).normalized()
RIGHT = Vector((250,90,0)).normalized()
UP = RIGHT.cross(VIEW).normalized()
# right.cross(view) points screen-down; use the upward direction explicitly.
UP = Vector((-VIEW.x*VIEW.z/math.hypot(VIEW.x,VIEW.y),
             -VIEW.y*VIEW.z/math.hypot(VIEW.x,VIEW.y),
             math.hypot(VIEW.x,VIEW.y)))
PALETTE = {"wall":"#b6b9ab","trim":"#e7dcc0","glass":"#426370","glass_light":"#6e9296",
           "glass_shadow":"#314d5a","red":"#b76347","red_light":"#c97651","red_side":"#bd6b4a","red_dark":"#974b39",
           "roof":"#b5bfb8","roof_light":"#d8d9c5","steel":"#858f84","drum":"#879faa",
           "ground":"#79934d","path":"#c1ad84","curb":"#e0cba3"}


def ground(raw):
    p = (Vector(raw)-ORIGIN)*UNIT
    # Invert the fixed orthographic ground projection, never change traced points.
    a,b,c,d = RIGHT.x,RIGHT.y,-UP.x,-UP.y
    det = a*d-b*c
    return Vector(((d*p.x-b*p.y)/det,(-c*p.x+a*p.y)/det))


def quad(poly,u,v,z):
    a = Vector(poly[0]).lerp(Vector(poly[3]),u)
    b = Vector(poly[1]).lerp(Vector(poly[2]),u)
    p = a.lerp(b,v)
    return Vector((p.x,p.y,z))


def beam(mesh,a,b,width,color):
    a,b = Vector(a),Vector(b)
    direction = (b-a).normalized()
    side = direction.cross(Vector((0,0,1)))
    if side.length < 0.01: side = direction.cross(Vector((0,1,0)))
    side.normalize()
    up = direction.cross(side).normalized()
    points = [p+side*s*width/2+up*t*width/2 for p in (a,b) for s,t in [(-1,-1),(1,-1),(1,1),(-1,1)]]
    for face in [(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)]:
        mesh.face([points[i] for i in face],color)


def shell(col,poly,height,prefix,arena=False):
    mesh = Mesh(prefix+"_Terrace_GlassFacade",col)
    outward = list(reversed(poly))
    mesh.prism(outward,0,height,"glass_shadow","roof")
    for i,a in enumerate(outward):
        b = outward[(i+1)%len(outward)]
        length = (Vector(b)-Vector(a)).length
        count = max(3,round(length/2.3))
        for bay in range(count):
            u = (bay+0.5)/count
            meshlib.wall_box(mesh,a,b,u,height*0.52,length/count-0.2,height*0.78,0.2,
                             "glass_light" if bay%5==0 else "glass",0.14)
        for bay in range(count+1):
            meshlib.wall_box(mesh,a,b,bay/count,height/2,0.25,height,0.5,"trim",0.2)
        meshlib.wall_box(mesh,a,b,0.5,height*0.06,length,height*0.12,0.4,"wall",0.2)
        meshlib.wall_box(mesh,a,b,0.5,height-0.2,length,0.45,0.65,"trim",0.22)
        if i==2:
            meshlib.wall_box(mesh,a,b,0.5,1.2,2.6,2.4,0.45,"glass_shadow",0.45)
            meshlib.wall_box(mesh,a,b,0.5,2.5,3.1,0.2,0.7,"trim",0.5)
    mesh.finish()


def arena(col,poly,height,rise):
    shell(col,poly,height,"Arena",True)
    roof = Mesh("Arena_Four_Curved_Red_Roof_Sectors",col)
    glazing = Mesh("Arena_Central_Recessed_Glazing",col)
    ribs = Mesh("Arena_Fan_Supports_And_Roof_Edges",col)
    def p(u,v):
        z = height+rise*((2*u-1)**2+(2*v-1)**2)*0.5
        return quad(poly,u,v,z)
    n = 32
    for x in range(n):
        for y in range(n):
            u,v = x/n,y/n
            panel = [p(u,v),p(u+1/n,v),p(u+1/n,v+1/n),p(u,v+1/n)]
            if 10 <= x < 22 and 10 <= y < 22:
                glazing.face(panel,"glass_light" if (x+y)%3==0 else "glass")
                if x%2==0: beam(glazing,p(u,v),p(u,v+1/n),0.1,"trim")
                if y%2==0: beam(glazing,p(u,v),p(u+1/n,v),0.1,"trim")
            else:
                edge = min(range(4),key=lambda k:(v,1-u,1-v,u)[k])
                color = ("red","red_light","red_side","red")[edge]
                roof.face(panel,color)
    for a,b in [((0,0),(0.3125,0.3125)),((1,0),(0.6875,0.3125)),
                ((1,1),(0.6875,0.6875)),((0,1),(0.3125,0.6875))]:
        for i in range(20):
            first = Vector(a).lerp(Vector(b),i/20)
            second = Vector(a).lerp(Vector(b),(i+1)/20)
            beam(ribs,p(*first),p(*second),0.13,"red_dark")
    for edge in range(4):
        for i in range(32):
            t,s = i/32,(i+1)/32
            ends = [(p(t,0),p(s,0)),(p(1,t),p(1,s)),(p(1-t,1),p(1-s,1)),(p(0,1-t),p(0,1-s))]
            a,b = ends[edge]
            beam(ribs,a,b,0.38,"red_dark")
            # Raised membrane edge is enclosed, not a floating detached roof.
            roof.face([a,b,Vector((b.x,b.y,height)),Vector((a.x,a.y,height))],"red_dark")
    foot = quad(poly,0.5,0,height*0.12)
    for i in range(13):
        end = p(0.31+i*0.38/12,0)
        beam(ribs,foot+Vector((0,-0.35,0)),end,0.24,"red")
    roof.finish(); glazing.finish(); ribs.finish()


def drum_hall(col,poly,height,rise,center_raw):
    shell(col,poly,height,"WestTraining")
    roof = Mesh("WestHall_Roof_And_Recessed_Lightwell",col)
    roof.prism(list(reversed(poly)),height,height+0.25,"roof")
    # Rectangular sunken lightwell on the western roof area.
    well = [quad(poly,u,v,height+0.26) for u,v in [(0.08,0.22),(0.30,0.22),(0.30,0.82),(0.08,0.82)]]
    roof.face(well,"glass_shadow")
    for i in range(4): beam(roof,well[i],well[(i+1)%4],0.32,"trim")
    roof.finish()
    drum = Mesh("WestHall_Circular_Drum_Radial_Roof",col)
    center = ground(center_raw)
    radius = 18.3
    low, high = height+0.25,height+rise
    for i in range(64):
        a,b = i*math.tau/64,(i+1)*math.tau/64
        pa = Vector((center.x+math.cos(a)*radius,center.y+math.sin(a)*radius,high))
        pb = Vector((center.x+math.cos(b)*radius,center.y+math.sin(b)*radius,high))
        drum.face([(pa.x,pa.y,low),(pb.x,pb.y,low),pb,pa],"drum")
        small_a = Vector((center.x+math.cos(a)*radius*0.26,center.y+math.sin(a)*radius*0.26,high+0.4))
        small_b = Vector((center.x+math.cos(b)*radius*0.26,center.y+math.sin(b)*radius*0.26,high+0.4))
        drum.face([pa,pb,small_b,small_a],"roof")
        drum.face([small_a,small_b,Vector((center.x,center.y,high+1.1))],"glass_light")
        if i%2==0:
            beam(drum,small_a,pa,0.09,"steel")
            beam(drum,Vector((center.x,center.y,high+1.1)),small_a,0.07,"trim")
    drum.finish()


def sawtooth_hall(col,poly,height,rise):
    shell(col,poly,height,"NorthSports")
    roof = Mesh("NorthHall_16_Sawtooth_Roof_And_Clerestories",col)
    for i in range(16):
        a,b = i/16,(i+1)/16
        # Parallel single slopes, with genuine vertical glazed clerestories.
        p0,p1,p2,p3 = quad(poly,a,0,height),quad(poly,a,1,height),quad(poly,b,1,height+rise),quad(poly,b,0,height+rise)
        roof.face([p3,p2,p1,p0],"roof_light")
        roof.face([p2,p3,quad(poly,b,0,height),quad(poly,b,1,height)],"glass")
        roof.face([p0,p3,quad(poly,b,0,height)],"roof")
        roof.face([p1,quad(poly,b,1,height),p2],"roof")
        beam(roof,p3,p2,0.22,"trim")
        for mullion in range(1,6):
            p = p3.lerp(p2,mullion/6)
            beam(roof,p,p-Vector((0,0,rise)),0.11,"steel")
    roof.finish()


def run():
    authored_files = [SOURCE/(bid+".blend") for bid in ("p10777","p10776","p10778","middle_sports_group")]
    meshlib.protect_hand_edits(OUT/"build_report.json",authored_files)
    OUT.mkdir(parents=True,exist_ok=True)
    SOURCE.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for key,color in PALETTE.items(): meshlib.material(key,color)
    original = json.loads((ROOT/"data/reconstruction/individual_rebuild/middle.json").read_text(encoding="utf-8"))
    records, parts = [],[]
    for bid in ("p10777","p10776","p10778"):
        record = next(b for b in original["buildings"] if b["id"]==bid)
        raw = record["parts"][0]
        poly = [list(ground(p)) for p in raw["footprint"]]
        h = raw["height_overview"]*UNIT/UP.z
        rise = raw["roof_rise_overview"]*UNIT/UP.z
        col = meshlib.collection(bid+"_IndependentArchitecture")
        if bid == "p10777": arena(col,poly,h,rise)
        elif bid == "p10776": drum_hall(col,poly,h,rise,raw["feature_center"])
        else: sawtooth_hall(col,poly,h,rise)
        for obj in col.objects:
            obj["building_id"] = bid
            obj["reference"] = record["source_reference"]
            obj["accuracy"] = "oblique_reference_interpretation_not_surveyed"
        meshlib.export(list(col.objects),OUT/(bid+".glb"))
        independent = bpy.data.scenes.new(bid+"_EditableScene")
        independent.collection.children.link(col)
        bpy.data.libraries.write(str(SOURCE/(bid+".blend")),{independent},fake_user=True)
        bpy.data.scenes.remove(independent)
        parts.append({"id":bid,"polygon":poly,"floors":2,"height":h})
        records.append({"id":bid,"label":record["label"],"mesh_objects":len(col.objects),
                        "blend":"art/blender/middle_sports/"+bid+".blend",
                        "glb":"assets/blender_campus/middle_sports/"+bid+".glb",
                        "reference_status":"roof_silhouette_interpreted_back_facades_and_interior_unverified"})
    all_points = [p for part in parts for p in part["polygon"]]
    xmin,xmax = min(p[0] for p in all_points)-14,max(p[0] for p in all_points)+14
    ymin,ymax = min(p[1] for p in all_points)-18,max(p[1] for p in all_points)+14
    ground_col = meshlib.collection("Sports_Court_Ground")
    base = Mesh("SportsGround_And_Approach",ground_col)
    base.box(((xmin+xmax)/2,(ymin+ymax)/2,-0.18),(xmax-xmin,ymax-ymin,0.3),"ground")
    for part in parts:
        for i,a in enumerate(part["polygon"]):
            b = part["polygon"][(i+1)%4]
            d = Vector(b)-Vector(a)
            p = (Vector(a)+Vector(b))/2
            base.box((p.x,p.y,0.01),(d.length,3.5,0.12),"path",math.atan2(d.y,d.x))
    base.finish()
    meshlib.export(meshlib.ASSET_OBJECTS,OUT/"middle_sports_group.glb")
    scene = bpy.context.scene
    scene["reference"] = "map.ustc.edu.cn — saved official oblique drawing"
    scene["accuracy"] = "not_surveyed"
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/"middle_sports_group.blend"))
    total_mesh_objects = len(meshlib.ASSET_OBJECTS)
    # Convert library subsets into normal, directly openable Blender documents.
    # The active scene contains only that hall, with the viewport framed on it.
    for record in records:
        path = ROOT/record["blend"]
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        points = [obj.matrix_world @ Vector(corner) for obj in bpy.context.scene.objects
                  if obj.type == "MESH" for corner in obj.bound_box]
        center = sum(points,Vector((0,0,0)))/len(points)
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type == "VIEW_3D":
                    area.spaces.active.region_3d.view_location = center
                    area.spaces.active.region_3d.view_distance = 140
                    area.spaces.active.region_3d.view_perspective = "ORTHO"
                    area.spaces.active.region_3d.view_rotation = (-VIEW).to_track_quat("-Z","Y")
        bpy.ops.wm.save_as_mainfile(filepath=str(path))
    entrance = list(quad(parts[0]["polygon"],0.5,0,0))[:2]
    spawn = [entrance[0],entrance[1]-8]
    data = {"schema_version":1,"id":"middle_sports","label":"中区三馆 · Blender 像素模型",
            "accuracy":"Reference-inferred oblique geometry, not measured building dimensions",
            "source_reference":"assets/reconstruction/references/full_middle/official_zoom2.png",
            "floor_height":3.2,"parts":parts,"trees":[],"bounds":[xmin,ymin,xmax,ymax],
            "entrance":entrance,"entrance_label":"中区综合体育馆","spawn":spawn}
    (ROOT/"data/blender_models/middle_sports.json").write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding="utf-8")
    style = json.loads((ROOT/"data/art_direction/blender_pixel.json").read_text(encoding="utf-8"))
    style["overview_focus"] = [(xmin+xmax)/2,4,-(ymin+ymax)/2]
    style["overview_size"] = 135
    style["status"] = "Three independently modeled sports halls; not a complete campus migration"
    (ROOT/"data/art_direction/blender_sports_pixel.json").write_text(json.dumps(style,ensure_ascii=False,indent=2),encoding="utf-8")
    report = {"blender_version":bpy.app.version_string,"buildings":records,"image_textures":0,
              "all_mesh_objects":total_mesh_objects,"status":"exported_pending_godot_visual_review",
              "generated_sources":meshlib.source_hashes(authored_files)}
    (OUT/"build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("BLENDER_SPORTS_COMPLETE",json.dumps(report,ensure_ascii=False))


if __name__ == "__main__": run()
