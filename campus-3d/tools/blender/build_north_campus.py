"""North campus: seventeen independent Blender designs and eight declared copies.

The official illustration is evidence, never a material. All roof forms, frames,
balcony slabs and window bays below are editable native geometry. Run with the
pinned Blender; -- --audit opens every saved source, -- --preview also renders it.
"""
import hashlib
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as lib
import build_west_campus as shared
from build_hightech_living import VIEW, RIGHT, UP, ccw
from build_middle_sports import beam

ROOT=Path(__file__).resolve().parents[2]
AUTHOR=ROOT/"data/blender_models/north_buildings_authored.json"
OUT=ROOT/"assets/blender_campus/north_buildings"
SOURCE=ROOT/"art/blender/north_buildings"
ORIGIN=Vector((540,380))
# Each official illustration has a different pixel scale. Calibrate the new
# north campus from its own inventory, keeping a 3.2-unit floor and 1.7 student.
INVENTORY=json.loads((ROOT/"data/reconstruction/campus_inventory.json").read_text(encoding="utf-8"))
CAMPUS=next(c for c in INVENTORY["regions"] if c["id"]=="north")
HEIGHT_FACTOR=CAMPUS["units_per_pixel"]/min(1280/CAMPUS["width"],760/CAMPUS["height"])
UNIT=UP.z*3.2*HEIGHT_FACTOR/31
COLORS=dict(shared.COLORS,cream="#d1c7a1",ochre="#bc9e6f",rose="#bd8685",
            red_frame="#bb5e49",roof_charcoal="#56636b",glass_blue="#405a70")
Mesh=lib.Mesh
def ground(raw):
    p=(Vector(raw)-ORIGIN)*UNIT
    a,b,c,d=RIGHT.x,RIGHT.y,-UP.x,-UP.y
    det=a*d-b*c
    return Vector(((d*p.x-b*p.y)/det,(-c*p.x+a*p.y)/det))

pane=shared.pane
wall=shared.wall
roofpoint=shared.roofpoint
exposed=shared.exposed


def build_facade(collection,part,parts):
    spec=part["spec"]; poly=part["polygon"]; h=part["height"]
    floors=part["floors"]; step=h/floors; profile=spec["profile"]
    body=Mesh(part["id"]+"_IndependentBody",collection)
    body.prism(poly,0,h,spec["wall"],spec.get("roof_color","roof_light")); body.finish()
    glazing=Mesh(part["id"]+"_NativeWindowPanes",collection)
    detail=Mesh(part["id"]+"_SpecificFramesAndBalconies",collection)
    for a,b in zip(poly,poly[1:]+poly[:1]):
        length=(b-a).length; edge=shared.raw_edge(a,b,part)
        count=max(1,round(length/spec.get("pitch",2.7))); pitch=length/count
        # Full facades are generated on every exposed face, including rear faces.
        for floor in range(floors):
            z0=floor*step
            for bay in range(count):
                u=(bay+.5)/count
                if not exposed(a,b,u,z0+step*.5,part,parts): continue
                if profile=="red_vertical_frames":
                    if floor==0:
                        pane(glazing,a,b,u,z0+step*.54,pitch*.93,step*.78,"glass_blue")
                        wall(detail,a,b,bay/count,z0+step*.5,.19,step,.3,"warm_white",.16)
                    else:
                        pane(glazing,a,b,u,z0+step*.53,pitch*.50,step*.60,"glass_blue")
                        wall(detail,a,b,bay/count,z0+step*.5,.24,step,.25,"red_frame",.14)
                        wall(detail,a,b,u,z0+.12,pitch,.20,.25,"red_frame",.14)
                        wall(detail,a,b,u,z0+step*.53,.065,step*.68,.15,"warm_white",.20)
                elif profile=="ochre_piers":
                    pane(glazing,a,b,u,z0+step*.53,pitch*.82,step*.73,"glass_shadow")
                    wall(detail,a,b,bay/count,z0+step*.5,.46,step,.65,"ochre",.30)
                    wall(detail,a,b,u,z0+.17,pitch,.28,.42,"warm_white",.20)
                    wall(detail,a,b,u,z0+step*.53,.09,step*.73,.20,"warm_white",.21)
                elif profile=="brick_white_frames":
                    width=pitch*.54; height=step*.53
                    wall(detail,a,b,u,z0+step*.55,width+.22,height+.22,.12,"warm_white",.10)
                    pane(glazing,a,b,u,z0+step*.55,width,height,"glass_blue",.19)
                    wall(detail,a,b,u,z0+.06,pitch,.09,.12,"cream",.10)
                elif profile in ("blue_horizontal_bands","white_residential_bands"):
                    pane(glazing,a,b,u,z0+step*.54,pitch*.92,step*.66,"glass_blue")
                    wall(detail,a,b,bay/count,z0+step*.54,.13,step*.71,.24,"warm_white",.16)
                    wall(detail,a,b,u,z0+.15,pitch,.24,.55,"warm_white",.26)
                    if profile=="white_residential_bands":
                        wall(detail,a,b,u,z0+step*.34,pitch,.09,.12,"metal",.60)
                        if bay%4==0:wall(detail,a,b,u,z0+step*.5,.55,step,.45,"warm_white",.22)
                elif profile=="pink_balconies":
                    pane(glazing,a,b,u,z0+step*.53,pitch*.95,step*.73,"glass_shadow")
                    wall(detail,a,b,u,z0+step*.15,pitch,.28,.55,"cream",.27)
                    wall(detail,a,b,u,z0+step*.32,pitch,.13,.45,"cream",.32)
                    if bay%5==0:
                        wall(detail,a,b,u,z0+step*.5,pitch*.56,step,.38,"rose",.26)
                    else:
                        wall(detail,a,b,bay/count,z0+step*.52,.17,step,.55,"cream",.28)
                elif profile=="stair_vertical":
                    pane(glazing,a,b,u,z0+step*.63,pitch*.50,step*.34,"glass_blue")
                elif profile in ("cream_grid","cream_tower_balconies"):
                    pane(glazing,a,b,u,z0+step*.55,pitch*.55,step*.53,"glass_blue")
                    wall(detail,a,b,u,z0+step*.20,pitch*.79,.13,.30,"warm_white",.18)
                    if profile=="cream_tower_balconies" and bay%3!=0:
                        wall(detail,a,b,u,z0+.14,pitch,.20,.54,"cream",.26)
                        wall(detail,a,b,bay/count,z0+step*.45,.17,step*.80,.53,"cream",.26)
                        wall(detail,a,b,u,z0+step*.32,pitch,.08,.10,"metal",.55)
                elif profile=="white_projecting_bays":
                    pane(glazing,a,b,u,z0+step*.55,pitch*.88,step*.65,"glass_blue",.26)
                    wall(detail,a,b,bay/count,z0+step*.5,.19,step,.65,"warm_white",.32)
                    wall(detail,a,b,u,z0+.17,pitch,.18,.65,"warm_white",.32)
                    wall(detail,a,b,u,z0+step*.55,.07,step*.65,.2,"warm_white",.40)
                elif profile=="ochre_stair_recesses":
                    pane(glazing,a,b,u,z0+step*.53,pitch*.60,step*.55,"glass_blue")
                    wall(detail,a,b,u,z0+step*.19,pitch*.69,.13,.22,"warm_white",.14)
                elif profile=="warehouse_low":
                    if floor==floors-1:
                        pane(glazing,a,b,u,z0+step*.68,pitch*.60,step*.27,"glass_shadow")
                    elif bay%2==0:
                        pane(glazing,a,b,u,z0+step*.48,pitch*.78,step*.75,"metal")
                elif profile=="hall_clerestory":
                    if floor==floors-1:
                        pane(glazing,a,b,u,z0+step*.68,pitch*.87,step*.28,"glass_blue")
                        wall(detail,a,b,u,z0+step*.49,pitch,.14,.20,"warm_white",.14)
                else:  # Specifically authored small service halls.
                    pane(glazing,a,b,u,z0+step*.60,pitch*.79,step*.49,"glass_shadow")
                    wall(detail,a,b,u,z0+step*.31,pitch,.20,.20,"warm_white",.14)
        if profile=="red_vertical_frames":
            wall(detail,a,b,.5,step+.13,length,.38,.25,"red_frame",.14)
            wall(detail,a,b,.5,.95,length,.35,.25,"glass_light",.18)
        if profile=="ochre_stair_recesses" and len(poly)==4:
            # Narrow projecting staircase towers create real facade depth and
            # a stepped roof silhouette. Width differs for each independent house.
            if length>max((q-p).length for p,q in zip(poly,poly[1:]+poly[:1]))*.8:
                for u in spec["stair_bays"]:
                    wall(detail,a,b,u,h*.5,spec["stair_width"]*1.8,h,.85,"peach",.44)
                    for floor in range(floors):
                        pane(glazing,a,b,u,(floor+.59)*step,spec["stair_width"]*.75,step*.57,"glass_shadow",.90)
                    wall(detail,a,b,u,h+.16,spec["stair_width"]*2.05,.32,1.05,"roof_white",.48)
        if edge in spec.get("doors",[]) and exposed(a,b,.5,1.2,part,parts):
            wall(detail,a,b,.5,1.2,2.5,2.4,.24,"glass_shadow",.30)
            wall(detail,a,b,.5,1.2,.12,2.4,.3,"warm_white",.46)
            wall(detail,a,b,.5,2.65,3.1,.20,1.4,"warm_white",.62)
    glazing.finish(); detail.finish()


def build_roof(collection,part,parts):
    kind=part["spec"]["roof"]
    special=kind in ("fusion_gable","warehouse_dual","blue_fold","curved_blue")
    if not special:
        shared.build_roof(collection,part,parts)
        return
    spec=part["spec"]; poly=part["polygon"]; h=part["height"]; rise=spec["rise"]
    roof=Mesh(part["id"]+"_IndividualStructuralRoof",collection)
    if kind in ("fusion_gable","warehouse_dual"):
        a,b,c,d=shared.rectpoints(poly,[0,0,1,1],h+.07)
        r0=roofpoint(poly,0,.50,h+rise); r1=roofpoint(poly,1,.50,h+rise)
        if kind=="warehouse_dual":
            colors=("roof_light","blue_roof")
            shared.face_up(roof,[a,b,r1,r0],colors[0]);shared.face_up(roof,[d,r0,r1,c],colors[1])
        else:
            # Dark central slate slopes and the pale end roof panels seen in
            # the official illustration are separate geometry/material regions.
            for lo,hi,color in ((0,.10,"roof_white"),(.10,.90,"roof_charcoal"),(.90,1,"roof_white")):
                q=shared.rectpoints(poly,[lo,0,hi,1],h+.07)
                s0=roofpoint(poly,lo,.5,h+rise);s1=roofpoint(poly,hi,.5,h+rise)
                shared.face_up(roof,[q[0],q[1],s1,s0],color)
                shared.face_up(roof,[q[3],s0,s1,q[2]],color)
        shared.face_up(roof,[a,r0,d],spec["wall"]);shared.face_up(roof,[b,c,r1],spec["wall"])
        beam(roof,r0,r1,.15,"roof_white")
        for i in range(1,20):
            u=i/20; peak=roofpoint(poly,u,.5,h+rise)
            for v in (0,1): beam(roof,roofpoint(poly,u,v,h+.08),peak,.04,"metal")
    else:
        def point(u,v):
            z=h+.08+rise*(math.sin(math.pi*v)**.8 if kind=="curved_blue" else (1-abs(v-.38)/.62))
            if kind=="blue_fold":z+=.24*math.sin(u*math.pi*3)
            return roofpoint(poly,u,v,z)
        nx,ny=14,14
        for x in range(nx):
            for y in range(ny):
                a,b,c,d=point(x/nx,y/ny),point((x+1)/nx,y/ny),point((x+1)/nx,(y+1)/ny),point(x/nx,(y+1)/ny)
                shared.face_up(roof,[a,b,c,d],"blue_roof")
                if x%2==0:beam(roof,a,d,.055,"blue_light")
        for u in (0,1):
            path=[point(u,j/ny) for j in range(ny+1)]
            for a,b in zip(path,path[1:]):
                shared.face_up(roof,[Vector((a.x,a.y,h)),Vector((b.x,b.y,h)),b,a],"ivory")
                beam(roof,a,b,.22,"warm_white")
        for v in (0,1):beam(roof,point(0,v),point(1,v),.23,"warm_white")
    roof.finish()


def write_subset(collection,bid):
    scene=bpy.data.scenes.new(bid+"_EditableScene");scene.collection.children.link(collection)
    bpy.data.libraries.write(str(SOURCE/(bid+".blend")),{scene},fake_user=True)
    bpy.data.scenes.remove(scene)


def build():
    author=json.loads(AUTHOR.read_text(encoding="utf-8"))
    original=json.loads((ROOT/author["footprint_source"]).read_text(encoding="utf-8"))
    originals={b["id"]:b for b in original["buildings"]}
    assert set(originals)=={b["id"] for b in author["buildings"]},"Missing explicitly authored building"
    unique=[b for b in author["buildings"] if not b.get("clone_of")]
    sources=[SOURCE/(b["id"]+".blend") for b in unique]+[SOURCE/"north_buildings_group.blend"]
    lib.protect_hand_edits(OUT/"build_report.json",sources)
    OUT.mkdir(parents=True,exist_ok=True);SOURCE.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT");bpy.ops.object.delete(use_global=False)
    lib.ASSET_OBJECTS.clear();lib.MATERIALS.clear()
    for key,color in COLORS.items():lib.material(key,color)
    collections={};parts_by_id={};records=[];runtime=[]
    for item in author["buildings"]:
        bid=item["id"];raw=originals[bid];clone=item.get("clone_of","")
        collection=lib.collection(bid+"_IndependentArchitecture");collections[bid]=collection
        if clone:
            assert raw.get("clone_of")==clone and raw.get("reuse_kind")=="dormitory" and raw.get("reuse_evidence"),"Unauthorized reuse"
            shift=ground(ORIGIN+Vector(raw["offset"]))
            for source_obj in collections[clone].objects:
                obj=source_obj.copy();obj.data=source_obj.data;collection.objects.link(obj)
                obj.name=source_obj.name.replace(clone,bid,1);obj.location+=Vector((shift.x,shift.y,0))
                obj["building_id"]=bid;obj["clone_of"]=clone;lib.ASSET_OBJECTS.append(obj)
            parts=[]
            for source_part in parts_by_id[clone]:
                part=dict(source_part);part["id"]=part["id"].replace(clone,bid,1);part["building_id"]=bid
                part["polygon"]=[p+shift for p in part["polygon"]];parts.append(part)
        else:
            assert sorted(p["source_part"] for p in item["parts"])==list(range(len(raw["parts"]))),"Lost a traced wing: "+bid
            parts=[]
            for spec in item["parts"]:
                src=raw["parts"][spec["source_part"]];outline=[Vector(p) for p in src["footprint"]]
                trace_envelope=[list(p) for p in outline]
                if "outline_uv" in spec:
                    assert item.get("trace_refinement"),"Unexplained shape refinement"
                    q0,q1,q2,q3=outline
                    outline=[q0.lerp(q3,u).lerp(q1.lerp(q2,u),v) for u,v in spec["outline_uv"]]
                points=[ground(p) for p in outline]
                height=float(spec.get("height_overview",src.get("height_overview",src["floors"]*31/HEIGHT_FACTOR)))*UNIT/UP.z
                part={"id":bid+"__"+spec["name"],"building_id":bid,"polygon":ccw(points),"raw_world":points,
                      "height":height,"floors":int(spec.get("floors",src["floors"])),"source_part":spec["source_part"],"spec":spec}
                if "outline_uv" in spec:part["trace_envelope"]=trace_envelope
                parts.append(part)
            for part in parts:
                before={o.name for o in collection.objects}
                build_facade(collection,part,parts);build_roof(collection,part,parts)
                for obj in collection.objects:
                    if obj.name not in before:
                        obj["building_id"]=bid;obj["part_id"]=part["id"]
                        obj["source_reference"]=author["source_reference"];obj["accuracy"]=author["accuracy"]
        parts_by_id[bid]=parts
        lib.export(list(collection.objects),OUT/(bid+".glb"))
        record={"id":bid,"label":raw["label"],"blend":"art/blender/north_buildings/"+(clone or bid)+".blend",
                "glb":"assets/blender_campus/north_buildings/"+bid+".glb","clone_of":clone,
                "reuse_kind":raw.get("reuse_kind",item.get("reuse_kind","")),"reuse_evidence":raw.get("reuse_evidence",""),
                "mesh_objects":len(collection.objects),"parts":len(parts),"features":item.get("features",[])}
        if item.get("trace_refinement"):
            record["trace_refinement"]=dict(item["trace_refinement"])
            record["trace_refinement"]["trace_envelopes"]=[p.get("trace_envelope") for p in parts if p.get("trace_envelope")]
        records.append(record)
        for part in parts:
            value={"id":part["id"],"building_id":bid,"polygon":[list(p) for p in part["polygon"]],
                   "height":part["height"],"floors":part["floors"],"source_part":part["source_part"]}
            if part.get("trace_envelope"):value["trace_envelope"]=part["trace_envelope"]
            runtime.append(value)
    for item in unique:write_subset(collections[item["id"]],item["id"])
    lib.export(lib.ASSET_OBJECTS,OUT/"north_buildings_group.glb")
    mesh_count=len(lib.ASSET_OBJECTS);vertices=sum(len(o.data.vertices) for o in lib.ASSET_OBJECTS)
    faces=sum(len(o.data.polygons) for o in lib.ASSET_OBJECTS)
    bpy.context.scene["accuracy"]=author["accuracy"];bpy.context.scene["no_image_textures"]=True
    shared.frame_document();bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/"north_buildings_group.blend"))
    for item in unique:
        path=SOURCE/(item["id"]+".blend")
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        shared.frame_document();bpy.ops.wm.save_as_mainfile(filepath=str(path))
    points=[p for part in runtime for p in part["polygon"]]
    bounds=[min(p[0] for p in points)-12,min(p[1] for p in points)-12,max(p[0] for p in points)+12,max(p[1] for p in points)+12]
    data={"schema_version":2,"id":author["id"],"label":author["label"],"buildings":records,"parts":runtime,
          "bounds":bounds,"floor_height":3.2,"trees":[],"water":[],"source_reference":author["source_reference"],
          "reference_projection":{"origin":list(ORIGIN),"unit":UNIT,"right":list(RIGHT),"up":list(UP)},
          "spawn":list(ground((497,578))),"entrance":list(ground((492,585))),"entrance_label":"北区建筑预览",
          "accuracy":author["accuracy"],"fidelity_gaps":author["fidelity_gaps"]}
    (ROOT/"data/blender_models/north_buildings.json").write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding="utf-8")
    report={"blender_version":bpy.app.version_string,"buildings":records,"unique_buildings":len(unique),
            "residential_copies":len(records)-len(unique),"all_mesh_objects":mesh_count,"vertices":vertices,"faces":faces,
            "parts":len(runtime),"image_textures":0,"generated_sources":lib.source_hashes(sources),
            "authoring":"data/blender_models/north_buildings_authored.json","known_limits":author["fidelity_gaps"],
            "status":"actual_blender_exports_pending_godot_visual_review"}
    (OUT/"build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("BLENDER_NORTH_COMPLETE buildings=%d unique=%d clones=%d parts=%d meshes=%d"%(len(records),len(unique),len(records)-len(unique),len(runtime),mesh_count))


def audit(preview=False):
    report=json.loads((OUT/"build_report.json").read_text(encoding="utf-8"))
    records=[r for r in report["buildings"] if not r["clone_of"]]
    records.append({"id":"north_buildings_group","blend":"art/blender/north_buildings/north_buildings_group.blend","mesh_objects":report["all_mesh_objects"]})
    checks=0
    for record in records:
        path=ROOT/record["blend"];before=hashlib.sha256(path.read_bytes()).hexdigest()
        assert before==report["generated_sources"][record["blend"]],"Preserve edited source"
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        meshes=[o for o in bpy.context.scene.objects if o.type=="MESH"]
        assert len(meshes)==record["mesh_objects"],"Wrong active saved scene: "+record["id"]
        for obj in meshes:
            assert obj.data.vertices and obj.data.polygons and obj.library is None and obj.data.library is None
            for slot in obj.material_slots:
                if slot.material and slot.material.use_nodes:assert not any(n.type=="TEX_IMAGE" for n in slot.material.node_tree.nodes)
            checks+=1
        if preview and record["id"]!="north_buildings_group":
            original_source=shared.SOURCE
            shared.SOURCE=SOURCE
            shared.render_preview(record["id"],meshes)
            shared.SOURCE=original_source
        assert hashlib.sha256(path.read_bytes()).hexdigest()==before,"Read-only audit changed source"
        print("NORTH_SOURCE_VALID",record["id"],len(meshes))
    # The group retains true mesh-data sharing and translation-only clone copies.
    byid={r["id"]:r for r in report["buildings"]}
    group=[o for o in bpy.context.scene.objects if o.type=="MESH"]
    for record in report["buildings"]:
        if not record["clone_of"]:continue
        clones=[o for o in group if o.get("building_id")==record["id"]]
        originals=[o for o in group if o.get("building_id")==record["clone_of"]]
        assert len(clones)==len(originals)
        for obj in clones:
            prototype=next(o for o in originals if o.data==obj.data)
            assert obj.rotation_euler==prototype.rotation_euler and obj.scale==prototype.scale
        assert record["blend"]==byid[record["clone_of"]]["blend"]
    print("NORTH_SOURCE_AUDIT_COMPLETE sources=%d mesh_checks=%d clones=8"%(len(records),checks))


if __name__=="__main__":
    args=sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    if "--audit" in args or "--preview" in args:audit("--preview" in args)
    else:build()
