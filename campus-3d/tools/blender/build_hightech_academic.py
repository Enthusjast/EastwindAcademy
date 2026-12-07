"""Eight independently authored hightech buildings, preserving all traced wings.

Run with portable Blender --background --factory-startup --python-exit-code 1.
Architecture profiles and equipment are explicit per-building authoring data;
only mesh construction helpers and the hightech coordinate transform are shared.
No source map, facade texture, imported game art, or reused building prototype.
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as lib
from build_hightech_living import ground, ccw, surface, PALETTE, VIEW, RIGHT, UP, UNIT, ORIGIN
from build_middle_sports import beam

ROOT = Path(__file__).resolve().parents[2]
AUTHOR = ROOT / "data/blender_models/hightech_academic_authored.json"
OUT = ROOT / "assets/blender_campus/hightech_academic"
SOURCE = ROOT / "art/blender/hightech_academic"
Mesh = lib.Mesh
ACADEMIC_PALETTE = dict(PALETTE, academic_red="#a75746",academic_red_light="#bc7157",
                        academic_red_dark="#874939",academic_white="#d7d7c9",
                        academic_silver="#b8c2bd",academic_blue="#416d80",
                        academic_blue_light="#7b9ca4",academic_coping="#d9ddcf")


def quad(poly,u,v,z):
    """Bilinear coordinates retain the actual authored four-corner footprint."""
    a = poly[0].lerp(poly[1],u)
    b = poly[3].lerp(poly[2],u)
    p = a.lerp(b,v)
    return Vector((p.x,p.y,z))


def on_roof(poly,rect,z):
    if len(poly)!=4: raise ValueError("Roof rectangle requires explicit quad footprint")
    u0,v0,u1,v1 = rect[:4]
    if not (0<u0<u1<1 and 0<v0<v1<1): raise ValueError("Roof equipment outside authored UV extent")
    return [quad(poly,u,v,z) for u,v in [(u0,v0),(u1,v0),(u1,v1),(u0,v1)]]


def exterior(a,b,u,z,part,parts):
    d = (b-a).normalized()
    p = a.lerp(b,u)+Vector((d.y,-d.x))*0.08
    return not any(other is not part and other["height"]>z+0.05 and lib.inside(p,other["polygon"])
                   for other in parts)


def original_edge_index(a,b,part):
    for i,p in enumerate(part["raw_world"]):
        q = part["raw_world"][(i+1)%len(part["raw_world"])]
        if (a-p).length<0.001 and (b-q).length<0.001 or (a-q).length<0.001 and (b-p).length<0.001:
            return i
    raise ValueError("Edge lost its source index")


def wall(mesh,a,b,u,z,w,h,d,color,offset=0.1):
    lib.wall_box(mesh,a,b,u,z,w,h,d,color,offset)


def facade(col,part,parts):
    spec,poly,height = part["spec"],part["polygon"],part["height"]
    pid = part["id"]
    shell = Mesh(pid+"_TracedShell",col)
    base_color = "academic_red"
    if spec["facade"]=="white_grid": base_color="academic_white"
    if spec["facade"] in ("red_fins","white_red_fins"): base_color="glass_shadow"
    shell.prism(poly,0,height,base_color,"roof_light")
    shell.finish()
    windows = Mesh(pid+"_AuthoredFacade",col)
    ribs = Mesh(pid+"_StructuralReliefAndDoors",col)
    floors = part["floors"]
    floor_h = height/floors
    for edge,a in enumerate(poly):
        b = poly[(edge+1)%len(poly)]
        length = (b-a).length
        raw_edge = original_edge_index(a,b,part)
        profile = spec.get("edge_profiles",{}).get(str(raw_edge),spec["facade"])
        bays = max(1,round(length/spec.get("pitch",2.25)))
        pitch = length/bays
        for floor in range(floors):
            base = floor*floor_h
            for bay in range(bays):
                u = (bay+0.5)/bays
                if not exterior(a,b,u,base+floor_h*0.5,part,parts): continue
                if floor==0 and raw_edge in spec.get("door_edges",[]) and abs(u-0.5)<1/bays: continue
                if profile=="red_screen":
                    # The recognizable high end-walls are red panels, not an
                    # ordinary white window grid wrapped around a generic box.
                    if bay%6==2:
                        wall(windows,a,b,u,base+floor_h*0.54,pitch*0.17,floor_h*0.61,0.16,"glass_shadow")
                    wall(ribs,a,b,u,base+floor_h*0.5,0.08,floor_h,0.17,"academic_red_dark",0.13)
                    wall(ribs,a,b,u,base+0.07,pitch,0.10,0.16,"academic_red_light",0.13)
                elif profile=="red_hall":
                    if floor==0 and bay%3!=0:
                        wall(windows,a,b,u,base+floor_h*0.55,pitch*0.65,floor_h*0.76,0.18,"academic_blue")
                    elif floor==floors-1 and bay%5==2:
                        wall(windows,a,b,u,base+floor_h*0.65,pitch*0.5,0.4,0.18,"glass_shadow")
                    wall(ribs,a,b,u,height/2,0.055,height,0.1,"academic_red_dark",0.12)
                elif profile in ("red_fins","white_red_fins"):
                    wall(windows,a,b,u,base+floor_h*0.52,pitch*0.87,floor_h*0.92,0.17,"academic_blue",0.08)
                    wall(windows,a,b,u,base+floor_h*0.52,0.065,floor_h*0.92,0.20,"academic_blue_light",0.19)
                    wall(windows,a,b,u,base+floor_h*0.13,pitch,0.1,0.22,"academic_silver",0.19)
                elif profile=="white_grid":
                    wall(windows,a,b,u,base+floor_h*0.56,pitch*0.75,floor_h*0.67,0.2,"academic_blue",0.12)
                    wall(windows,a,b,u,base+floor_h*0.56,0.07,floor_h*0.67,0.22,"academic_blue_light",0.22)
                    wall(ribs,a,b,u,base+0.13,pitch+0.04,0.22,0.7,"academic_white",0.35)
                    wall(ribs,a,b,bay/bays,base+floor_h*0.5,0.21,floor_h,0.7,"academic_white",0.35)
                elif profile=="wrapped_glass":
                    glass_height = floor_h*(0.81 if floor<2 else 0.63)
                    wall(windows,a,b,u,base+floor_h*0.53,pitch*0.95,glass_height,0.2,"academic_blue",0.16)
                    wall(windows,a,b,u,base+floor_h*0.53,0.08,glass_height,0.24,"academic_blue_light",0.28)
                    wall(ribs,a,b,u,base+0.10,pitch+0.02,0.20,0.28,"academic_white",0.28)
                    if floor>=2 and bay%2==0:
                        wall(ribs,a,b,bay/bays,base+floor_h*0.5,0.32,floor_h,0.3,"academic_white",0.23)
                elif profile=="apartment_frame":
                    wall(windows,a,b,u,base+floor_h*0.54,pitch*0.63,floor_h*0.61,0.2,"academic_blue",0.12)
                    wall(windows,a,b,u,base+floor_h*0.54,0.055,floor_h*0.61,0.24,"academic_blue_light",0.23)
                    wall(ribs,a,b,u,base+floor_h*0.13,pitch,0.18,0.3,"academic_red_light",0.18)
                else:  # continuous red spandrels and separated blue glass bands
                    wall(windows,a,b,u,base+floor_h*0.55,pitch*0.83,floor_h*0.58,0.2,"academic_blue",0.13)
                    wall(windows,a,b,u,base+floor_h*0.55,0.07,floor_h*0.58,0.24,"academic_blue_light",0.25)
                    wall(ribs,a,b,u,base+floor_h*0.15,pitch+0.02,0.14,0.3,"academic_silver",0.20)
        # Full-height relief has an independent silhouette rather than paint.
        for bay in range(bays+1):
            u=bay/bays
            if not exterior(a,b,u,height/2,part,parts): continue
            if profile=="red_fins":
                wall(ribs,a,b,u,height*0.5,0.32,height,0.66,"academic_red_light" if bay%4 else "academic_white",0.3)
            elif profile=="white_red_fins":
                wall(ribs,a,b,u,height*0.5,0.38 if bay%3 else 0.65,height,0.95,
                     "academic_white" if bay%3==0 else "academic_red",0.42)
            elif profile=="apartment_frame" and (bay%4==0 or bay==bays):
                wall(ribs,a,b,u,height*0.5,0.78,height,0.75,"academic_white",0.3)
            elif profile=="red_band" and (bay%7==0 or bay==bays):
                wall(ribs,a,b,u,height*0.5,0.28,height,0.4,"academic_white",0.22)
        if raw_edge in spec.get("door_edges",[]) and exterior(a,b,0.5,1.2,part,parts):
            wall(ribs,a,b,0.5,1.2,2.8,2.4,0.35,"glass_shadow",0.5)
            wall(ribs,a,b,0.5,1.2,0.1,2.4,0.4,"academic_white",0.7)
            wall(ribs,a,b,0.5,2.60,3.2,0.25,1.5,"academic_white",0.65)
    windows.finish(); ribs.finish()


def roof_details(col,part,parts):
    spec,poly,height = part["spec"],part["polygon"],part["height"]
    roof = Mesh(part["id"]+"_RoofParapetsAndPaving",col)
    for a,b in zip(poly,poly[1:]+poly[:1]):
        length = (b-a).length
        if exterior(a,b,0.5,height-0.05,part,parts):
            wall(roof,a,b,0.5,height+0.27,length+0.12,0.54,0.40,"academic_coping",0.02)
            wall(roof,a,b,0.5,height-0.16,length+0.15,0.22,0.7,"academic_white",0.12)
    if len(poly)==4:
        # Fine low-relief roof seams are actual geometry, not raster paving.
        for u in (0.2,0.4,0.6,0.8):
            beam(roof,quad(poly,u,0.05,height+0.015),quad(poly,u,0.95,height+0.015),0.045,"roof_dark")
        for v in (0.33,0.66):
            beam(roof,quad(poly,0.03,v,height+0.015),quad(poly,0.97,v,height+0.015),0.04,"roof_dark")
    roof.finish()
    equipment = Mesh(part["id"]+"_PlantRoomsAndAirHandling",col)
    for rect in spec.get("plant_rooms",[])+spec.get("hvac",[]):
        p=on_roof(poly,rect,height)
        hp=rect[4]
        outline=ccw([point.xy for point in p])
        mechanical = rect in spec.get("hvac",[])
        equipment.prism(outline,height,height+hp,"academic_silver" if mechanical else "wall","roof_light")
        for a,b in zip(outline,outline[1:]+outline[:1]):
            if mechanical:
                for level in range(4): wall(equipment,a,b,0.5,height+0.3+level*0.22,(b-a).length*0.82,0.08,0.1,"glass_shadow",0.07)
            else:
                wall(equipment,a,b,0.5,height+hp-0.08,(b-a).length+0.1,0.16,0.24,"academic_white",0.08)
                wall(equipment,a,b,0.5,height+hp*0.5,0.6,hp*0.4,0.13,"academic_blue",0.12)
        if mechanical:
            center = sum(p,Vector((0,0,0)))/4
            for ix in (-0.27,0.27):
                fan = center+Vector((ix*(p[1]-p[0]).length,0,hp+0.06))
                radius = min((p[1]-p[0]).length,(p[3]-p[0]).length)*0.18
                ring=[fan+Vector((math.cos(i*math.tau/12)*radius,math.sin(i*math.tau/12)*radius,0)) for i in range(12)]
                for i in range(12): equipment.face([fan,ring[i],ring[(i+1)%12]],"glass_shadow")
    equipment.finish()
    solar=Mesh(part["id"]+"_SolarArray",col)
    for rect in spec.get("solar",[]):
        # Roof strips follow the long wing. ccw() reverses the source quad,
        # exchanging its long/short UV axes on the common slender footprints.
        if (poly[3]-poly[0]).length>(poly[1]-poly[0]).length:
            rect=[rect[1],rect[0],rect[3],rect[2]]
        corners=on_roof(poly,rect,height)
        width=(corners[1]-corners[0]).length
        depth=(corners[3]-corners[0]).length
        nx,ny=max(2,int(width/1.5)),max(2,int(depth/1.2))
        def p(u,v):
            point=corners[0].lerp(corners[1],u).lerp(corners[3].lerp(corners[2],u),v)
            point.z=height+0.18+v*0.45
            return point
        for x in range(nx):
            for y in range(ny):
                u0,u1=(x+0.05)/nx,(x+0.95)/nx
                v0,v1=(y+0.06)/ny,(y+0.94)/ny
                panel=[p(u0,v0),p(u1,v0),p(u1,v1),p(u0,v1)]
                solar.face(panel,"solar")
                for i in range(4): beam(solar,panel[i],panel[(i+1)%4],0.055,"solar_grid")
    solar.finish()
    if spec.get("roof") in ("truss","truss_path"):
        trusses=Mesh(part["id"]+"_ExposedWhiteRoofTrusses",col)
        count=spec.get("truss_count",8)
        if spec["roof"]=="truss":
            if (poly[3]-poly[0]).length>(poly[1]-poly[0]).length:
                pairs=[(quad(poly,0.10,(i+0.5)/count,height+0.15),quad(poly,0.90,(i+0.5)/count,height+0.15)) for i in range(count)]
            else:
                pairs=[(quad(poly,(i+0.5)/count,0.10,height+0.15),quad(poly,(i+0.5)/count,0.90,height+0.15)) for i in range(count)]
        else:
            a,b=(ground(p) for p in spec["truss_path"])
            d=(b-a).normalized()
            side=Vector((-d.y,d.x))*spec["truss_width"]*0.5
            pairs=[(Vector((p.x-side.x,p.y-side.y,height+0.15)),Vector((p.x+side.x,p.y+side.y,height+0.15)))
                   for p in (a.lerp(b,i/(count-1)) for i in range(count))]
        for a,b in pairs:
            peak=(a+b)/2+Vector((0,0,1.9))
            beam(trusses,a,b,0.18,"academic_white")
            beam(trusses,a,peak,0.2,"academic_white")
            beam(trusses,b,peak,0.2,"academic_white")
            beam(trusses,(a+b)/2,peak,0.15,"academic_white")
        for first,second in zip(pairs,pairs[1:]):
            for i in (0,1): beam(trusses,first[i],second[i],0.16,"academic_white")
            beam(trusses,(first[0]+first[1])/2+Vector((0,0,1.9)),(second[0]+second[1])/2+Vector((0,0,1.9)),0.16,"academic_white")
        trusses.finish()
    if spec.get("roof_fins"):
        fins=Mesh(part["id"]+"_WhiteServiceScreen",col)
        a,b=quad(poly,0.04,0.9,height),quad(poly,0.95,0.9,height)
        count=max(4,round((b-a).length/0.8))
        for i in range(count+1):
            p=a.lerp(b,i/count)
            beam(fins,p,p+Vector((0,0,1.7)),0.22,"academic_white")
        beam(fins,a+Vector((0,0,1.7)),b+Vector((0,0,1.7)),0.22,"academic_white")
        fins.finish()


def save_subset(col,bid):
    independent=bpy.data.scenes.new(bid+"_EditableScene")
    independent.collection.children.link(col)
    bpy.data.libraries.write(str(SOURCE/(bid+".blend")),{independent},fake_user=True)
    bpy.data.scenes.remove(independent)


def frame_active_document():
    objects=[obj for obj in bpy.context.scene.objects if obj.type=="MESH"]
    points=[obj.matrix_world@Vector(corner) for obj in objects for corner in obj.bound_box]
    center=sum(points,Vector((0,0,0)))/len(points)
    radius=max((p-center).length for p in points)
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type=="VIEW_3D":
                region=area.spaces.active.region_3d
                region.view_location=center
                region.view_distance=max(60,radius*2.2)
                region.view_perspective="ORTHO"
                region.view_rotation=(-VIEW).to_track_quat("-Z","Y")


def run():
    data=json.loads(AUTHOR.read_text(encoding="utf-8"))
    legacy=json.loads((ROOT/data["footprint_source"]).read_text(encoding="utf-8"))
    by_id={b["id"]:b for b in legacy["buildings"]}
    source_files=[SOURCE/(b["id"]+".blend") for b in data["buildings"]]+[SOURCE/"hightech_academic_group.blend"]
    lib.protect_hand_edits(OUT/"build_report.json",source_files)
    SOURCE.mkdir(parents=True,exist_ok=True); OUT.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT"); bpy.ops.object.delete(use_global=False)
    for key,value in ACADEMIC_PALETTE.items(): lib.material(key,value)
    runtime_parts=[]; records=[]; collections={}
    for building in data["buildings"]:
        bid=building["id"]
        original=by_id[bid]
        assert len(building["parts"])==len(original["parts"]),bid+" missing a traced wing"
        assert sorted(p["source_part"] for p in building["parts"])==list(range(len(original["parts"])))
        col=lib.collection(bid+"_IndependentArchitecture")
        collections[bid]=col
        parts=[]
        for spec in building["parts"]:
            raw=original["parts"][spec["source_part"]]
            points=[ground(p) for p in raw["footprint"]]
            height=float(spec.get("height_overview",raw.get("height_overview",raw["floors"]*31/(3840*2/760))))
            part={"id":bid+"_"+spec["name"],"building_id":bid,"spec":spec,"polygon":ccw(points),
                  "raw_world":points,"floors":int(spec.get("floors",raw["floors"])),"height":height}
            parts.append(part)
        for part in parts:
            before=set(obj.name for obj in col.objects)
            facade(col,part,parts)
            roof_details(col,part,parts)
            for obj in col.objects:
                if obj.name not in before:
                    obj["part_id"]=part["id"]
                    obj["building_id"]=bid
                    obj["source_reference"]=data["reference"]
                    obj["accuracy"]="reference_interpretation_not_surveyed"
            runtime_parts.append({"id":part["id"],"building_id":bid,"polygon":[list(p) for p in part["polygon"]],
                                  "height":part["height"],"floors":part["floors"]})
        lib.export(list(col.objects),OUT/(bid+".glb"))
        records.append({"id":bid,"label":building["label"],"kind":building["kind"],"clone_of":"","reuse_kind":"",
                        "blend":"art/blender/hightech_academic/"+bid+".blend",
                        "glb":"assets/blender_campus/hightech_academic/"+bid+".glb",
                        "mesh_objects":len(col.objects),"parts":len(parts),"features":building["features"],
                        "reference_status":"all_wings_preserved_unique_facades_roof_details_hidden_sides_interpreted"})
    for bid,col in collections.items(): save_subset(col,bid)
    lib.export(lib.ASSET_OBJECTS,OUT/"hightech_academic_group.glb")
    mesh_count=len(lib.ASSET_OBJECTS)
    vertices=sum(len(obj.data.vertices) for obj in lib.ASSET_OBJECTS)
    polygons=sum(len(obj.data.polygons) for obj in lib.ASSET_OBJECTS)
    bpy.context.scene.unit_settings.system="METRIC"
    bpy.context.scene["reference"]=data["reference"]
    bpy.context.scene["accuracy"]=data["accuracy"]
    bpy.context.scene["no_image_textures"]=True
    frame_active_document()
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/"hightech_academic_group.blend"))
    # Convert the subsets into normal Blender documents with useful saved views.
    for record in records:
        path=ROOT/record["blend"]
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        frame_active_document()
        bpy.ops.wm.save_as_mainfile(filepath=str(path))
    all_points=[p for part in runtime_parts for p in part["polygon"]]
    xmin,xmax=min(p[0] for p in all_points)-12,max(p[0] for p in all_points)+12
    ymin,ymax=min(p[1] for p in all_points)-12,max(p[1] for p in all_points)+12
    runtime={"schema_version":2,"id":data["id"],"label":data["label"],"parts":runtime_parts,"buildings":records,
             "floor_height":3.2,"trees":[],"water":[],"bounds":[xmin,ymin,xmax,ymax],
             "entrance":list(ground((595,335))),"spawn":list(ground((580,340))),
             "entrance_label":"人才公寓模型预览","accuracy":data["accuracy"],"source_reference":data["reference"],
             "reference_projection":{"origin":list(ORIGIN),"unit":UNIT,"right":list(RIGHT),"up":list(UP)},
             "style_policy":"Inherited hightech living camera, one fixed 1.7 student and 2.4 door scale"}
    (ROOT/"data/blender_models/hightech_academic.json").write_text(json.dumps(runtime,ensure_ascii=False,indent=2),encoding="utf-8")
    report={"blender_version":bpy.app.version_string,"buildings":records,"unique_buildings":8,"residential_copies":0,
            "all_mesh_objects":mesh_count,"vertices":vertices,"faces":polygons,"image_textures":0,
            "generated_sources":lib.source_hashes(source_files),"authoring":str(AUTHOR.relative_to(ROOT)).replace("\\","/"),
            "status":"actual_blender_exports_ready_for_godot_visual_review",
            "known_limits":["Cartographic footprints and elevations are not surveyed dimensions.",
                            "Hidden facades and interiors are inferred; courtyard openings are retained.",
                            "Traced wing endpoints are preserved even where the reference needs later connector refinement."]}
    (OUT/"build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("BLENDER_HIGHTECH_ACADEMIC_COMPLETE buildings=8 parts=%d meshes=%d vertices=%d"%(len(runtime_parts),mesh_count,vertices))


if __name__=="__main__": run()
