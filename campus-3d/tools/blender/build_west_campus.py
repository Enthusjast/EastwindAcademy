"""Independently editable west-campus architecture, interpreted from map.ustc.

The explicit authored inventory selects every wing, facade and roof separately.
Only the five source-declared dormitory copies share geometry. No maps, texture
atlases, collision-driven displacement, POI boxes, or imported game art are used.
Blender --background --factory-startup --python-exit-code 1 --python this_file
Pass -- --audit for a read-only actual-source audit, -- --preview for shape PNGs.
"""
import hashlib
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0,str(Path(__file__).resolve().parent))
import build_d201 as lib
from build_hightech_living import VIEW, RIGHT, UP, PALETTE, ccw, surface
from build_middle_sports import beam

ROOT=Path(__file__).resolve().parents[2]
AUTHOR=ROOT/"data/blender_models/west_buildings_authored.json"
OUT=ROOT/"assets/blender_campus/west_buildings"
SOURCE=ROOT/"art/blender/west_buildings"
ORIGIN=Vector((540,380))
INVENTORY=json.loads((ROOT/"data/reconstruction/campus_inventory.json").read_text(encoding="utf-8"))
CAMPUS=next(c for c in INVENTORY["regions"] if c["id"]=="west")
HEIGHT_FACTOR=CAMPUS["units_per_pixel"]/min(1280/CAMPUS["width"],760/CAMPUS["height"])
UNIT=UP.z*3.2*HEIGHT_FACTOR/31
Mesh=lib.Mesh
COLORS=dict(PALETTE,stone="#b5aa85",brown_stone="#a68b77",brick_ochre="#b87b53",
            brick_red="#ad5f45",peach="#c59470",ivory="#d2cdb7",warm_white="#d6d9ce",
            concrete="#bbc2ba",grey_wall="#9baaa3",blue_roof="#417f9a",blue_light="#789daa",
            roof_white="#dce0d8",pink="#b7837d",metal="#8e9e9b",clay_dark="#835846")


def ground(raw):
    p=(Vector(raw)-ORIGIN)*UNIT
    a,b,c,d=RIGHT.x,RIGHT.y,-UP.x,-UP.y
    det=a*d-b*c
    return Vector(((d*p.x-b*p.y)/det,(-c*p.x+a*p.y)/det))


def roofpoint(poly,u,v,z):
    """Stable roof UV: U follows the longer quad edge, V crosses the wing."""
    if len(poly)!=4: raise ValueError("Explicit roof equipment requires a quadrilateral wing")
    if (poly[1]-poly[0]).length<(poly[3]-poly[0]).length: u,v=v,u
    p=poly[0].lerp(poly[1],u).lerp(poly[3].lerp(poly[2],u),v)
    return Vector((p.x,p.y,z))


def rectpoints(poly,rect,z):
    u0,v0,u1,v1=rect[:4]
    if not (0<=u0<u1<=1 and 0<=v0<v1<=1): raise ValueError("Invalid authored roof rectangle")
    return [roofpoint(poly,u,v,z) for u,v in ((u0,v0),(u1,v0),(u1,v1),(u0,v1))]


def face_up(mesh,points,color):
    points=[Vector(p) for p in points]
    if (points[1]-points[0]).cross(points[2]-points[0]).z<0: points.reverse()
    mesh.face(points,color)


def wall(mesh,a,b,u,z,width,height,depth,color,offset=.1):
    lib.wall_box(mesh,a,b,u,z,width,height,depth,color,offset)


def pane(mesh,a,b,u,z,width,height,color,offset=.10):
    direction=(b-a).normalized(); normal=Vector((direction.y,-direction.x))
    center=a.lerp(b,u)+normal*offset
    left=center-direction*width/2; right=center+direction*width/2
    mesh.face([(left.x,left.y,z-height/2),(right.x,right.y,z-height/2),
               (right.x,right.y,z+height/2),(left.x,left.y,z+height/2)],color)


def exposed(a,b,u,z,part,parts):
    direction=(b-a).normalized()
    test=a.lerp(b,u)+Vector((direction.y,-direction.x))*.08
    return not any(other is not part and other["height"]>z+.05 and lib.inside(test,other["polygon"])
                   for other in parts)


def raw_edge(a,b,part):
    for i,p in enumerate(part["raw_world"]):
        q=part["raw_world"][(i+1)%len(part["raw_world"])]
        if ((p-a).length<.001 and (q-b).length<.001) or ((q-a).length<.001 and (p-b).length<.001): return i
    return -1


def build_facade(collection,part,parts):
    spec=part["spec"]; poly=part["polygon"]; height=part["height"]
    body_height=spec.get("base_height",height)
    shell=Mesh(part["id"]+"_IndependentTracedBody",collection)
    shell.prism(poly,0,body_height,spec["wall"],spec.get("roof_color","roof")); shell.finish()
    glass=Mesh(part["id"]+"_AuthoredGlazing",collection)
    detail=Mesh(part["id"]+"_PiersBalconiesAndEntrances",collection)
    profile=spec["profile"]; floors=part["floors"]; step=height/floors
    if profile=="pale_pavilion": floors=1; step=body_height
    for a,b in zip(poly,poly[1:]+poly[:1]):
        length=(b-a).length; count=max(1,round(length/spec.get("pitch",2.5))); pitch=length/count
        edge=raw_edge(a,b,part)
        profile=spec.get("edge_profiles",{}).get(str(edge),spec["profile"])
        for floor in range(floors):
            z0=floor*step
            for bay in range(count):
                u=(bay+.5)/count
                if not exposed(a,b,u,z0+step*.5,part,parts): continue
                if floor==0 and edge in spec.get("doors",[]) and abs(u-.5)<1/count: continue
                if profile=="solid_end":
                    continue
                elif profile=="curtain_vertical":
                    pane(glass,a,b,u,z0+step*.50,pitch*.74,step*.92,"glass_light")
                    wall(detail,a,b,bay/count,z0+step*.5,.28,step,.46,spec["wall"],.2)
                    wall(detail,a,b,u,z0+.12,pitch,.12,.20,"metal",.20)
                elif profile=="orange_tower":
                    pane(glass,a,b,u,z0+step*.54,pitch*.89,step*.58,"glass")
                    pane(glass,a,b,u,z0+step*.54,.055,step*.58,"blue_light",.13)
                    wall(detail,a,b,u,z0+.13,pitch,.16,.25,"brick_red",.16)
                    if bay%7==0: wall(detail,a,b,u,z0+step*.5,pitch*.7,step,.55,spec["wall"],.26)
                elif profile=="brown_frame":
                    if bay in (0,count-1): continue
                    pane(glass,a,b,u,z0+step*.53,pitch*.88,step*.72,"glass_shadow")
                    wall(detail,a,b,u,z0+step*.53,.075,step*.72,.18,"metal",.12)
                    wall(detail,a,b,u,z0+.12,pitch,.14,.21,"brown_stone",.15)
                elif profile in ("stepped_dorm","balcony_white"):
                    pane(glass,a,b,u,z0+step*.53,pitch*.91,step*.91,"glass_shadow",.07)
                    wall(detail,a,b,u,z0+.10,pitch+.02,.18,.85,"warm_white",.42)
                    wall(detail,a,b,bay/count,z0+step*.52,.19,step,.8,"warm_white",.4)
                    wall(detail,a,b,u,z0+step*.34,pitch,.10,.10,"metal",.88)
                    wall(detail,a,b,u,z0+step*.20,pitch,.08,.10,"metal",.88)
                elif profile=="white_residential":
                    pane(glass,a,b,u,z0+step*.54,pitch*.68,step*.65,"glass")
                    wall(detail,a,b,u,z0+step*.18,pitch*.78,.12,.35,"warm_white",.2)
                    if bay%4==0: wall(detail,a,b,bay/count,z0+step*.5,.42,step,.42,"concrete",.24)
                elif profile in ("institutional_white","stone_horizontal"):
                    pane(glass,a,b,u,z0+step*.55,pitch*.83,step*.62,"glass")
                    wall(detail,a,b,u,z0+step*.16,pitch+.02,.25 if profile=="stone_horizontal" else .16,.34,"warm_white",.18)
                    pane(glass,a,b,u,z0+step*.55,.07,step*.62,"blue_light",.14)
                elif profile=="peach_industrial":
                    if floor==floors-1 or floor==0:
                        pane(glass,a,b,u,z0+step*.65,pitch*.87,step*.30,"glass_shadow")
                        wall(detail,a,b,u,z0+step*.44,pitch,.10,.18,"warm_white",.14)
                elif profile=="orange_hall":
                    if bay%2==0: pane(glass,a,b,u,z0+step*.55,pitch*.41,step*.43,"glass_shadow")
                elif profile=="grey_warehouse":
                    if floor==floors-1: pane(glass,a,b,u,z0+step*.70,pitch*.62,step*.23,"glass_shadow")
                    elif bay%2==0: pane(glass,a,b,u,z0+step*.47,pitch*.65,step*.70,"metal")
                elif profile=="red_ribbon":
                    pane(glass,a,b,u,z0+step*.57,pitch*.81,step*.58,"glass_light")
                    if bay%6==0: wall(detail,a,b,u,z0+step*.5,pitch*.48,step,.22,"grey_wall",.15)
                    wall(detail,a,b,u,z0+.08,pitch,.10,.22,spec["wall"],.12)
                elif profile=="pale_pavilion":
                    pane(glass,a,b,u,z0+step*.55,pitch*.88,step*.75,"glass")
                else:  # individually configured ochre laboratories and library tower
                    w=.67 if profile=="library_grid" else .72
                    pane(glass,a,b,u,z0+step*.55,pitch*w,step*.65,"glass")
                    wall(detail,a,b,u,z0+step*.18,pitch*.80,.10,.19,"warm_white",.13)
                    pane(glass,a,b,u,z0+step*.55,.055,step*.65,"blue_light",.14)
        if profile=="brown_frame":
            wall(detail,a,b,0,body_height*.5,min(2.5,pitch*.8),body_height,.65,"brown_stone",.25)
            wall(detail,a,b,1,body_height*.5,min(2.5,pitch*.8),body_height,.65,"brown_stone",.25)
            wall(detail,a,b,.5,body_height-.4,length,.8,.65,"brown_stone",.25)
        if spec.get("white_piers"):
            for u in (.12,.48,.84):
                if exposed(a,b,u,height*.5,part,parts): wall(detail,a,b,u,height*.5,.85,height,.72,"warm_white",.34)
        if edge in spec.get("doors",[]) and body_height>2.3 and exposed(a,b,.5,1.2,part,parts):
            wall(detail,a,b,.5,1.2,2.5,2.4,.22,"glass_shadow",.38)
            wall(detail,a,b,.5,1.2,.10,2.4,.25,"warm_white",.5)
            wall(detail,a,b,.5,2.65,3.2,.24,1.3,"warm_white",.6)
        if spec.get("pink_entry") and edge in spec.get("doors",[]):
            wall(detail,a,b,.5,height*.45,3.6,height*.80,.25,"pink",.15)
            for dz in (height*.23,height*.49,height*.75): pane(glass,a,b,.5,dz,2.3,step*.65,"glass_shadow",.32)
    glass.finish(); detail.finish()


def smooth_loop(poly,steps=6):
    """Cyclic Catmull-Rom inner roof ring; outer trace is never replaced."""
    result=[]
    n=len(poly)
    for i in range(n):
        a,b,c,d=poly[(i-1)%n],poly[i],poly[(i+1)%n],poly[(i+2)%n]
        for j in range(steps):
            t=j/steps
            result.append(.5*((2*b)+(-a+c)*t+(2*a-5*b+4*c-d)*t*t+(-a+3*b-3*c+d)*t*t*t))
    return result


def pitched_roof(mesh,poly,z,rise,color,hip=False,uv=(0,0,1,1)):
    u0,v0,u1,v1=uv
    corners=rectpoints(poly,[u0,v0,u1,v1],z)
    r0=roofpoint(poly,u0+(u1-u0)*(.18 if hip else 0),(v0+v1)/2,z+rise)
    r1=roofpoint(poly,u1-(u1-u0)*(.18 if hip else 0),(v0+v1)/2,z+rise)
    face_up(mesh,[corners[0],corners[1],r1,r0],color)
    face_up(mesh,[corners[3],r0,r1,corners[2]],color)
    face_up(mesh,[corners[0],r0,corners[3]],color)
    face_up(mesh,[corners[1],corners[2],r1],color)
    beam(mesh,r0,r1,.13,"roof_light")
    for i in range(1,16):
        t=i/16
        a=corners[0].lerp(corners[1],t); b=corners[3].lerp(corners[2],t)
        peak=roofpoint(poly,u0+(u1-u0)*t,(v0+v1)/2,z+rise)
        if hip and (t<.18 or t>.82): continue
        beam(mesh,a,peak,.055,"roof_light"); beam(mesh,b,peak,.055,"roof_light")


def build_roof(collection,part,parts):
    spec=part["spec"]; poly=part["polygon"]; height=part["height"]
    kind=spec["roof"]; color=spec.get("roof_color","roof")
    roof=Mesh(part["id"]+"_UniqueRoofStructure",collection)
    if kind=="membrane":
        nx,ny=20,16; low=spec["base_height"]; rise=spec["rise"]
        def p(u,v):
            z=low+rise*(math.sin(math.pi*u)**.65*.36+math.sin(math.pi*v)**.75*.64)
            return roofpoint(poly,u,v,z)
        for x in range(nx):
            for y in range(ny):
                a,b,c,d=p(x/nx,y/ny),p((x+1)/nx,y/ny),p((x+1)/nx,(y+1)/ny),p(x/nx,(y+1)/ny)
                face_up(roof,[a,b,c],"roof_white" if (x+y)%3 else "warm_white")
                face_up(roof,[a,c,d],"roof_white")
                beam(roof,a,c,.035,"concrete")
                beam(roof,a,b,.025,"concrete"); beam(roof,a,d,.025,"concrete")
        for edge in range(4):
            path=[p(t/20,0) for t in range(21)] if edge==0 else [p(t/20,1) for t in range(21)] if edge==1 else [p(0,t/20) for t in range(21)] if edge==2 else [p(1,t/20) for t in range(21)]
            for a,b in zip(path,path[1:]): beam(roof,a,b,.16,"warm_white")
    elif kind=="ring_disk":
        center=sum(poly,Vector((0,0)))/len(poly)
        loop=[center+(p-center)*.86 for p in smooth_loop(poly)]
        top=height+spec.get("rise",.85)
        previous=[Vector((p.x,p.y,height+.10)) for p in loop]
        for scale,z in ((.98,height+.45),(.95,top),(.35,top+.12)):
            current=[Vector((center.x+(p.x-center.x)*scale,center.y+(p.y-center.y)*scale,z)) for p in loop]
            for i in range(len(loop)): face_up(roof,[previous[i],previous[(i+1)%len(loop)],current[(i+1)%len(loop)],current[i]],"roof_light")
            previous=current
        for i in range(len(loop)): face_up(roof,[previous[i],previous[(i+1)%len(loop)],Vector((center.x,center.y,top+.12))],"roof_light")
        for i in range(len(loop)):
            a=Vector((loop[i].x,loop[i].y,height+.42)); b=Vector((loop[(i+1)%len(loop)].x,loop[(i+1)%len(loop)].y,height+.42))
            if i%2==0: beam(roof,a,b,.42,"roof_white")
    elif kind=="polygon_fold":
        center=sum(poly,Vector((0,0)))/len(poly)
        peak=Vector((center.x,center.y,height+spec.get("rise",.8)))
        for a,b in zip(poly,poly[1:]+poly[:1]):
            face_up(roof,[Vector((a.x,a.y,height+.1)),Vector((b.x,b.y,height+.1)),peak],"roof")
    elif kind in ("gable","hip"):
        pitched_roof(roof,poly,height+.12,spec.get("rise",1.0),color,kind=="hip")
    elif kind=="triple_hip":
        for i in range(3): pitched_roof(roof,poly,height+.08,spec.get("rise",1.8),color,True,(i/3,0,(i+1)/3,1))
    elif kind=="monitor":
        pitched_roof(roof,poly,height+.08,.45,color)
        outline=ccw([p.xy for p in rectpoints(poly,[.10,.30,.92,.70],height)])
        roof.prism(outline,height+.2,height+spec["rise"],"warm_white","roof_light")
        for a,b in zip(outline,outline[1:]+outline[:1]):
            pane(roof,a,b,.5,height+spec["rise"]*.65,(b-a).length*.94,.40,"glass_shadow")
    else:
        for a,b in zip(poly,poly[1:]+poly[:1]):
            if exposed(a,b,.5,height-.05,part,parts):
                wall(roof,a,b,.5,height+.15,(b-a).length+.08,spec.get("roof_rim",.30),.33,"roof_light",.02)
                wall(roof,a,b,.5,height-.10,(b-a).length+.10,.18,.4,"warm_white",.06)
        if len(poly)==4:
            count=14 if spec.get("roof_grid") else 5
            for i in range(1,count): beam(roof,roofpoint(poly,i/count,.04,height+.02),roofpoint(poly,i/count,.96,height+.02),.038,"metal")
            for v in (.25,.5,.75): beam(roof,roofpoint(poly,.04,v,height+.02),roofpoint(poly,.96,v,height+.02),.035,"metal")
    roof.finish()
    equipment=Mesh(part["id"]+"_AuthoredRoofEquipment",collection)
    plant=list(spec.get("plant",[]))
    count=spec.get("stair_boxes",0)
    for i in range(count):
        u=(i+.5)/count
        plant.append([max(.02,u-.045),.59,min(.98,u+.045),.88,1.1])
    for rect in plant:
        outline=ccw([p.xy for p in rectpoints(poly,rect,height)])
        rise=rect[4]
        equipment.prism(outline,height,height+rise,spec["wall"],spec.get("end_roof_color","roof_light"))
        for a,b in zip(outline,outline[1:]+outline[:1]):
            pane(equipment,a,b,.5,height+rise*.55,(b-a).length*.40,max(.20,rise*.24),"glass_shadow")
            wall(equipment,a,b,.5,height+rise-.04,(b-a).length+.08,.12,.22,"warm_white",.08)
    if spec.get("blue_hut"):
        outline=ccw([p.xy for p in rectpoints(poly,[.11,.15,.29,.52],height)])
        equipment.prism(outline,height,height+1.4,"warm_white","blue_roof")
    if spec.get("crown"):
        outline=ccw([p.xy for p in rectpoints(poly,[.16,.16,.84,.84],height)])
        equipment.prism(outline,height,height+2.6,"stone","roof_light")
        for a,b in zip(outline,outline[1:]+outline[:1]): pane(equipment,a,b,.5,height+1.5,(b-a).length*.7,1.3,"warm_white")
        center=sum(outline,Vector((0,0)))/len(outline)
        peak=Vector((center.x,center.y,height+7.0))
        for i,(a,b) in enumerate(zip(outline,outline[1:]+outline[:1])):
            face_up(equipment,[Vector((a.x,a.y,height+2.6)),Vector((b.x,b.y,height+2.6)),peak],"roof_white" if i%2 else "glass_light")
        beam(equipment,peak,peak+Vector((0,0,2.5)),.13,"metal")
    if spec.get("folded_lantern"):
        points=rectpoints(poly,[.25,.22,.73,.73],height+.2)
        ridge0=roofpoint(poly,.33,.47,height+2.7); ridge1=roofpoint(poly,.68,.47,height+1.8)
        face_up(equipment,[points[0],points[1],ridge1,ridge0],"blue_roof")
        face_up(equipment,[points[3],ridge0,ridge1,points[2]],"glass_shadow")
        for a,b in zip(points,points[1:]+points[:1]): beam(equipment,a,b,.16,"warm_white")
    if spec.get("pergola"):
        u0,v0,u1,v1=spec["pergola"]
        for i in range(14):
            u=u0+(u1-u0)*i/13
            beam(equipment,roofpoint(poly,u,v0,height+1.5),roofpoint(poly,u,v1,height+1.5),.18,"warm_white")
        for i in range(5):
            v=v0+(v1-v0)*i/4
            beam(equipment,roofpoint(poly,u0,v,height+1.5),roofpoint(poly,u1,v,height+1.5),.17,"warm_white")
        for u in (u0,u1):
            for v in (v0,v1): beam(equipment,roofpoint(poly,u,v,height),roofpoint(poly,u,v,height+1.5),.20,"warm_white")
    equipment.finish()
    solar=Mesh(part["id"]+"_SolarPanels",collection)
    for rect in spec.get("solar",[]):
        a,b,c,d=rectpoints(poly,rect,height+.24)
        nx,ny=max(2,round((b-a).length/1.6)),max(1,round((d-a).length/1.2))
        def point(u,v):
            p=a.lerp(b,u).lerp(d.lerp(c,u),v); p.z+=v*.40; return p
        for x in range(nx):
            for y in range(ny):
                points=[point((x+dx)/nx,(y+dy)/ny) for dx,dy in ((.04,.05),(.96,.05),(.96,.95),(.04,.95))]
                face_up(solar,points,"solar")
                for p,q in zip(points,points[1:]+points[:1]): beam(solar,p,q,.045,"solar_grid")
    solar.finish()


def frame_document():
    meshes=[o for o in bpy.context.scene.objects if o.type=="MESH"]
    points=[o.matrix_world@Vector(p) for o in meshes for p in o.bound_box]
    center=sum(points,Vector((0,0,0)))/len(points)
    radius=max((p-center).length for p in points)
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type=="VIEW_3D":
                r=area.spaces.active.region_3d
                r.view_location=center; r.view_distance=max(40,radius*2.2)
                r.view_rotation=(-VIEW).to_track_quat("-Z","Y"); r.view_perspective="ORTHO"


def write_subset(collection,bid):
    scene=bpy.data.scenes.new(bid+"_EditableScene"); scene.collection.children.link(collection)
    bpy.data.libraries.write(str(SOURCE/(bid+".blend")),{scene},fake_user=True)
    bpy.data.scenes.remove(scene)


def build():
    author=json.loads(AUTHOR.read_text(encoding="utf-8"))
    old=json.loads((ROOT/author["footprint_source"]).read_text(encoding="utf-8"))
    originals={b["id"]:b for b in old["buildings"]}
    assert set(originals)=={b["id"] for b in author["buildings"]},"Every source building must be explicitly authored"
    unique=[b for b in author["buildings"] if not b.get("clone_of")]
    source_files=[SOURCE/(b["id"]+".blend") for b in unique]+[SOURCE/"west_buildings_group.blend"]
    lib.protect_hand_edits(OUT/"build_report.json",source_files)
    OUT.mkdir(parents=True,exist_ok=True); SOURCE.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT"); bpy.ops.object.delete(use_global=False)
    lib.ASSET_OBJECTS.clear(); lib.MATERIALS.clear()
    for key,color in COLORS.items(): lib.material(key,color)
    collections={}; parts_by_id={}; records=[]; runtime=[]
    for item in author["buildings"]:
        bid=item["id"]; raw=originals[bid]; clone=item.get("clone_of","")
        col=lib.collection(bid+"_IndependentArchitecture"); collections[bid]=col
        if clone:
            assert raw.get("clone_of")==clone and raw.get("reuse_kind")=="dormitory" and raw.get("reuse_evidence"),"Unapproved geometry reuse"
            shift=ground(ORIGIN+Vector(raw["offset"]))
            for original in collections[clone].objects:
                obj=original.copy(); obj.data=original.data; col.objects.link(obj)
                obj.name=original.name.replace(clone,bid,1); obj.location+=Vector((shift.x,shift.y,0))
                obj["building_id"]=bid; obj["clone_of"]=clone; lib.ASSET_OBJECTS.append(obj)
            parts=[]
            for original in parts_by_id[clone]:
                part=dict(original); part["id"]=original["id"].replace(clone,bid,1); part["building_id"]=bid
                part["polygon"]=[p+shift for p in original["polygon"]]; parts.append(part)
        else:
            indices=[p["source_part"] for p in item["parts"]]
            assert sorted(set(indices))==list(range(len(raw["parts"]))),bid+" lost a traced wing"
            if len(indices)!=len(set(indices)):
                assert item.get("trace_refinement") and all("outline_uv" in p for p in item["parts"]),bid+" has an unexplained duplicate source part"
            parts=[]
            for spec in item["parts"]:
                src=raw["parts"][spec["source_part"]]
                raw_outline=[Vector(p) for p in src["footprint"]]
                if "outline_uv" in spec:
                    # Preserve the source envelope as provenance, not solid
                    # geometry. The explicitly reviewed Y wings create the
                    # actual mesh and collision footprint, with no hidden base.
                    assert item.get("trace_refinement"),"Unreviewed outline correction"
                    q0,q1,q2,q3=raw_outline
                    raw_outline=[q0.lerp(q3,u).lerp(q1.lerp(q2,u),v) for u,v in spec["outline_uv"]]
                points=[ground(p) for p in raw_outline]
                height=float(spec.get("height_overview",src.get("height_overview",src["floors"]*31/HEIGHT_FACTOR)))*UNIT/UP.z
                part={"id":bid+"_"+spec["name"],"building_id":bid,"spec":spec,"polygon":ccw(points),
                      "raw_world":points,"height":height,"floors":int(spec.get("floors",src["floors"])),"source_part":spec["source_part"]}
                parts.append(part)
            for part in parts:
                before={o.name for o in col.objects}
                build_facade(col,part,parts); build_roof(col,part,parts)
                for obj in col.objects:
                    if obj.name not in before:
                        obj["building_id"]=bid; obj["part_id"]=part["id"]
                        obj["source_reference"]=author["source_reference"]; obj["source_part"]=part["source_part"]
                        obj["accuracy"]="official_map_interpretation_not_surveyed"
        parts_by_id[bid]=parts
        lib.export(list(col.objects),OUT/(bid+".glb"))
        record={"id":bid,"label":raw["label"],"blend":"art/blender/west_buildings/"+(clone or bid)+".blend",
                        "glb":"assets/blender_campus/west_buildings/"+bid+".glb","clone_of":clone,
                        "reuse_kind":raw.get("reuse_kind",item.get("reuse_kind","")),"reuse_evidence":raw.get("reuse_evidence",""),
                        "mesh_objects":len(col.objects),"parts":len(parts),"features":item.get("features",[]),
                        "reference_status":"independent_visible_architecture_hidden_details_interpreted"}
        if item.get("trace_refinement"):
            evidence=dict(item["trace_refinement"])
            q0,q1,q2,q3=[Vector(p) for p in evidence["trace_envelope"]]
            evidence["trace_envelope_world"]=[list(ground(p)) for p in evidence["trace_envelope"]]
            evidence["passage_probes_world"]=[list(ground(q0.lerp(q3,u).lerp(q1.lerp(q2,u),v))) for u,v in evidence["passage_probes_uv"]]
            evidence["envelope_is_collider"]=False
            for probe in evidence["passage_probes_world"]:
                assert not any(lib.inside(Vector(probe),part["polygon"]) for part in parts),"Y recess was filled by an authored wing"
            record["trace_refinement"]=evidence
        records.append(record)
        for part in parts:
            runtime.append({"id":part["id"],"building_id":bid,"polygon":[list(p) for p in part["polygon"]],
                            "height":part["height"],"floors":part["floors"],"source_part":part["source_part"]})
    for item in unique: write_subset(collections[item["id"]],item["id"])
    lib.export(lib.ASSET_OBJECTS,OUT/"west_buildings_group.glb")
    mesh_count=len(lib.ASSET_OBJECTS); vertices=sum(len(o.data.vertices) for o in lib.ASSET_OBJECTS)
    faces=sum(len(o.data.polygons) for o in lib.ASSET_OBJECTS)
    bpy.context.scene["accuracy"]=author["accuracy"]; bpy.context.scene["no_image_textures"]=True
    frame_document(); bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/"west_buildings_group.blend"))
    for item in unique:
        path=SOURCE/(item["id"]+".blend")
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        frame_document(); bpy.ops.wm.save_as_mainfile(filepath=str(path))
    allpoints=[p for item in runtime for p in item["polygon"]]
    bounds=[min(p[0] for p in allpoints)-12,min(p[1] for p in allpoints)-12,max(p[0] for p in allpoints)+12,max(p[1] for p in allpoints)+12]
    data={"schema_version":2,"id":author["id"],"label":author["label"],"buildings":records,"parts":runtime,
          "bounds":bounds,"floor_height":3.2,"trees":[],"water":[],"source_reference":author["source_reference"],
          "reference_projection":{"origin":list(ORIGIN),"unit":UNIT,"right":list(RIGHT),"up":list(UP)},
          "spawn":list(ground((555,565))),"entrance":list(ground((550,570))),"entrance_label":"西区建筑预览",
          "accuracy":author["accuracy"]}
    (ROOT/"data/blender_models/west_buildings.json").write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding="utf-8")
    report={"blender_version":bpy.app.version_string,"buildings":records,"unique_buildings":len(unique),
            "residential_copies":len(records)-len(unique),"all_mesh_objects":mesh_count,"vertices":vertices,"faces":faces,
            "image_textures":0,"generated_sources":lib.source_hashes(source_files),"authoring":str(AUTHOR.relative_to(ROOT)).replace("\\","/"),
            "status":"actual_blender_exports_ready_for_godot_visual_review",
            "known_limits":["Oblique-map scale, elevations and hidden facades are not surveyed.",
                            "Untraced connections at lake laboratories and the octagonal hall remain unresolved.",
                            "South gate office Y topology is corrected from the visible reference; precise wing widths, height and hidden junction are not surveyed.",
                            "No campus roads, water, collision adjustments or environmental assets are included in this architectural batch."]}
    (OUT/"build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("BLENDER_WEST_COMPLETE buildings=%d unique=%d clones=%d parts=%d meshes=%d"%(len(records),len(unique),len(records)-len(unique),len(runtime),mesh_count))


def audit(preview=False):
    report=json.loads((OUT/"build_report.json").read_text(encoding="utf-8"))
    records=[r for r in report["buildings"] if not r["clone_of"]]
    records.append({"id":"west_buildings_group","blend":"art/blender/west_buildings/west_buildings_group.blend","mesh_objects":report["all_mesh_objects"]})
    checks=0
    for record in records:
        path=ROOT/record["blend"]
        digest=hashlib.sha256(path.read_bytes()).hexdigest()
        assert digest==report["generated_sources"][record["blend"]],"Preserve modified source: "+str(path)
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        meshes=[o for o in bpy.context.scene.objects if o.type=="MESH"]
        assert len(meshes)==record["mesh_objects"],record["id"]+" source scene empty or incomplete"
        for obj in meshes:
            assert len(obj.data.vertices)>0 and len(obj.data.polygons)>0
            assert obj.library is None and obj.data.library is None
            for slot in obj.material_slots:
                if slot.material and slot.material.use_nodes: assert not any(n.type=="TEX_IMAGE" for n in slot.material.node_tree.nodes)
            checks+=1
        if preview and record["id"]!="west_buildings_group": render_preview(record["id"],meshes)
        assert hashlib.sha256(path.read_bytes()).hexdigest()==digest,"Read-only audit changed source"
        print("WEST_SOURCE_VALID",record["id"],len(meshes))
    print("WEST_SOURCE_AUDIT_COMPLETE sources=%d mesh_checks=%d"%(len(records),checks))


def render_preview(bid,meshes):
    scene=bpy.context.scene
    points=[o.matrix_world@Vector(p) for o in meshes for p in o.bound_box]
    horizontal=[p.dot(RIGHT) for p in points]; vertical=[p.dot(UP) for p in points]
    right=(min(horizontal)+max(horizontal))/2; up=(min(vertical)+max(vertical))/2
    depth=sum(p.dot(VIEW) for p in points)/len(points)
    focus=RIGHT*right+UP*up+VIEW*depth
    camera_data=bpy.data.cameras.new("AuditCamera"); camera=bpy.data.objects.new("AuditCamera",camera_data)
    scene.collection.objects.link(camera); camera.location=focus+VIEW*400; camera.rotation_euler=(-VIEW).to_track_quat("-Z","Y").to_euler()
    # Blender ortho_scale is the horizontal span for a landscape render.
    camera_data.type="ORTHO"; camera_data.ortho_scale=max((max(horizontal)-min(horizontal))*1.16,(max(vertical)-min(vertical))*1.16*1.5)
    camera_data.clip_end=2000; scene.camera=camera
    scene.render.engine="BLENDER_WORKBENCH"; scene.render.resolution_x=480; scene.render.resolution_y=320; scene.render.resolution_percentage=100
    scene.display.shading.light="STUDIO"; scene.display.shading.color_type="MATERIAL"; scene.display.shading.show_shadows=True
    scene.display.shading.show_cavity=True; scene.display.shading.cavity_type="BOTH"
    if scene.world is None:scene.world=bpy.data.worlds.new("AuditBackground")
    scene.display.shading.background_type="WORLD"; scene.world.color=(.035,.045,.055)
    scene.view_settings.view_transform="Standard"; scene.render.image_settings.file_format="PNG"
    scene.render.filepath=str(SOURCE/("review_"+bid+".png")); bpy.ops.render.render(write_still=True)


if __name__=="__main__":
    args=sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    if "--audit" in args or "--preview" in args: audit("--preview" in args)
    else: build()
