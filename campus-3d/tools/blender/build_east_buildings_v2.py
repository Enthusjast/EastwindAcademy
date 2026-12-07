"""East V2: complete independently authored architecture, without legacy batch.

Every source-listed building is required. Only declared residential clones share
mesh data. D201 reuses the reviewed native mesh via a documented ground-plane
affine fit; its vertical scale remains unchanged. No campus terrain is built here.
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
import build_west_campus as shared
from build_hightech_living import VIEW,RIGHT,UP,ccw
from build_middle_sports import beam

ROOT=Path(__file__).resolve().parents[2]
AUTHOR=ROOT/"data/blender_models/east_buildings_authored.json"
OUT=ROOT/"assets/blender_campus/east_buildings"
SOURCE=ROOT/"art/blender/east_buildings"
ORIGIN=Vector((540,380))
INVENTORY=json.loads((ROOT/"data/reconstruction/campus_inventory.json").read_text(encoding="utf-8"))
CAMPUS=next(c for c in INVENTORY["regions"] if c["id"]=="east")
HEIGHT_FACTOR=CAMPUS["units_per_pixel"]/min(1280/CAMPUS["width"],760/CAMPUS["height"])
UNIT=UP.z*3.2*HEIGHT_FACTOR/31
Mesh=lib.Mesh
pane,wall,roofpoint=shared.pane,shared.wall,shared.roofpoint

def read(path):return json.loads((ROOT/path).read_text(encoding="utf-8"))

def ground(raw):
    p=(Vector(raw)-ORIGIN)*UNIT
    a,b,c,d=RIGHT.x,RIGHT.y,-UP.x,-UP.y; det=a*d-b*c
    return Vector(((d*p.x-b*p.y)/det,(-c*p.x+a*p.y)/det))

def color(value):
    if not value.startswith("#"):return value
    key="authored_"+value[1:]
    if key not in lib.MATERIALS:lib.material(key,value)
    return key

def exposed(a,b,u,z,part,parts):
    return shared.exposed(a,b,u,z,part,parts)

def facade(col,part,parts):
    s=part["spec"];poly=part["polygon"];h=part["height"];floors=part["floors"];step=h/floors
    body=Mesh(part["id"]+"_IndependentlyTracedShell",col)
    body.prism(poly,0,h,color(s["wall"]),color(s["roof_color"]))
    obj=body.finish()
    if s.get("roof_void"):
        cut=shared.rectpoints(poly,s["roof_void"],h)
        cutter=Mesh(part["id"]+"_TemporaryRoofVoid",col)
        cutter.prism(ccw([p.xy for p in cut]),h-step*1.4,h+2,"wall")
        tool=cutter.finish()
        modifier=obj.modifiers.new("Native_Open_Roof_Courtyard","BOOLEAN");modifier.operation="DIFFERENCE";modifier.solver="EXACT";modifier.object=tool
        bpy.context.view_layer.objects.active=obj;obj.select_set(True);bpy.ops.object.modifier_apply(modifier=modifier.name)
        lib.ASSET_OBJECTS.remove(tool);bpy.data.objects.remove(tool,do_unlink=True)
        part["roof_void"]={"polygon":[list(p.xy) for p in cut],"bottom":h-step*1.4,"open_to_roof":True}
    windows=Mesh(part["id"]+"_FourSideNativeGlazing",col)
    detail=Mesh(part["id"]+"_IndividualFramesColumnsBalconies",col)
    for a,b in zip(poly,poly[1:]+poly[:1]):
        length=(b-a).length;edge=shared.raw_edge(a,b,part)
        profile=s.get("edge_profiles",{}).get(str(edge),s["profile"])
        if str(edge) in s.get("edge_walls",{}):
            wall(detail,a,b,.5,h*.5,length,h,.12,color(s["edge_walls"][str(edge)]),.03)
        n=max(1,round(length/s.get("pitch",2.6)));pitch=length/n
        for f in range(floors):
            z0=f*step
            for j in range(n):
                u=(j+.5)/n
                source_a=part["raw_world"][edge]
                source_b=part["raw_world"][(edge+1)%len(poly)]
                delta=source_b-source_a
                raw_u=(a.lerp(b,u)-source_a).dot(delta)/delta.length_squared
                solid=next((r for r in s.get("solid_sections",[]) if r[0]==edge and r[1]<=raw_u<=r[2]),None)
                if solid:
                    if f==0:wall(detail,a,b,u,h*.5,pitch+.02,h,.24,color(solid[3]),.15)
                    continue
                grey_panel=any(r[0]==edge and r[1]<=raw_u<=r[2] for r in s.get("grey_sections",[]))
                if grey_panel:
                    wall(detail,a,b,u,z0+step*.5,pitch+.02,step,.12,"grey_wall",.03)
                if not exposed(a,b,u,z0+step*.5,part,parts):continue
                if f==0 and edge in s.get("doors",[]) and abs(u-.5)<.7/n:continue
                glass="glass_shadow" if profile in ("stair_bands","cream_balconies","pink_dorm","red_mansard") else "glass"
                if profile in ("admin_orange_grey","grey_fins"):
                    if profile=="admin_orange_grey" and f==floors-1:
                        wall(detail,a,b,u,z0+step*.5,pitch,step,.13,"warm_white",.04)
                    pane(windows,a,b,u,z0+step*.54,pitch*.49,step*.56,"glass_shadow")
                    wall(detail,a,b,u,z0+step*.54,pitch*.49+.15,step*.56+.15,.12,"concrete",.02)
                    pane(windows,a,b,u,z0+step*.54,pitch*.49,step*.56,"glass_shadow",.12)
                    if profile=="grey_fins":wall(detail,a,b,j/n,z0+step*.5,.12,step,.35,"metal",.20)
                elif profile in ("guest_piers","orange_library"):
                    pane(windows,a,b,u,z0+step*.54,pitch*.64,step*.67,"glass_light")
                    wall(detail,a,b,j/n,z0+step*.5,.20,step,.29,"warm_white",.15)
                    wall(detail,a,b,u,z0+.13,pitch,.18,.25,"warm_white",.17)
                    wall(detail,a,b,u,z0+step*.54,.07,step*.72,.15,"warm_white",.19)
                elif profile in ("white_ribbon","white_lab","blue_lab_ribbons"):
                    pane(windows,a,b,u,z0+step*.55,pitch*(.76 if profile!="white_lab" else .62),step*.54,"glass_light" if profile=="blue_lab_ribbons" else "glass")
                    wall(detail,a,b,u,z0+.18,pitch,.24,.22,"warm_white",.16)
                    wall(detail,a,b,j/n,z0+step*.5,.15,step,.26,"warm_white",.17)
                    if profile=="white_lab":wall(detail,a,b,u,z0+step*.55,.05,step*.58,.16,"metal",.19)
                elif profile=="d204_white_orange":
                    pane(windows,a,b,u,z0+step*.57,pitch*.78,step*.65,"glass_shadow")
                    wall(detail,a,b,j/n,z0+step*.5,.23,step,.60,"warm_white",.29)
                    wall(detail,a,b,u,z0+.12,pitch,.24,.48,"warm_white",.25)
                    if j in (0,n-1):wall(detail,a,b,u,z0+step*.5,pitch*.50,step,.34,"brick_red",.20)
                elif profile in ("curtain_blue","curtain_dark"):
                    pane(windows,a,b,u,z0+step*.50,pitch*.96,step*.95,"glass_light" if profile=="curtain_blue" else "glass_shadow")
                    wall(detail,a,b,j/n,z0+step*.5,.10,step,.18,"warm_white",.14)
                    wall(detail,a,b,u,z0+.09,pitch,.13,.20,"warm_white",.15)
                elif profile in ("historic_white","cream_windows","service_white"):
                    w=pitch*(.49 if profile=="historic_white" else .63)
                    pane(windows,a,b,u,z0+step*.55,w,step*.54,"glass_shadow")
                    wall(detail,a,b,u,z0+step*.26,w+.19,.12,.26,"warm_white",.15)
                    if profile=="historic_white":wall(detail,a,b,u,z0+step*.55,.075,step*.54,.12,"warm_white",.15)
                elif profile in ("stair_bands","cream_balconies","white_balcony_towers","red_mansard"):
                    bay=(j+int(s.get("bay_phase",0)))%4
                    pane(windows,a,b,u,z0+step*.55,pitch*.85,step*.69,glass)
                    wall(detail,a,b,u,z0+.12,pitch,.21,.60,"warm_white",.28)
                    if profile=="cream_balconies" or profile=="red_mansard" or (profile=="stair_bands" and bay<2):
                        wall(detail,a,b,j/n,z0+step*.5,.16,step,.61,"warm_white",.28)
                        wall(detail,a,b,u,z0+step*.31,pitch,.09,.10,"metal",.62)
                    elif profile=="white_balcony_towers" and bay<2:
                        wall(detail,a,b,j/n,z0+step*.5,.19,step,.8,"warm_white",.39)
                        wall(detail,a,b,u,z0+step*.29,pitch,.18,.80,"warm_white",.39)
                elif profile in ("pink_dorm","grey_dorm","brick_dorm"):
                    pane(windows,a,b,u,z0+step*.53,pitch*.65,step*.55,glass)
                    wall(detail,a,b,u,z0+step*.22,pitch*.75,.10,.20,"warm_white",.14)
                    if j%5 in (0,1) and profile=="pink_dorm":
                        wall(detail,a,b,j/n,z0+step*.5,.22,step,.40,"warm_white",.21)
                        wall(detail,a,b,u,z0+.11,pitch,.15,.35,"warm_white",.20)
                elif profile=="kindergarten_pastel":
                    pane(windows,a,b,u,z0+step*.56,pitch*.56,step*.44,"glass_light")
                    wall(detail,a,b,u,z0+step*.56,pitch*.56+.20,step*.44+.20,.10,"pink",.02)
                    pane(windows,a,b,u,z0+step*.56,pitch*.56,step*.44,"glass_light",.12)
                elif profile=="auditorium_clerestory":
                    if f==0:pane(windows,a,b,u,z0+step*.58,pitch*.73,step*.48,"glass_shadow")
                    elif f==floors-1:pane(windows,a,b,u,z0+step*.77,pitch*.85,step*.23,"glass_shadow")
                elif profile=="solid_orange":
                    if j%3==0:pane(windows,a,b,u,z0+step*.57,pitch*.37,step*.5,"glass_shadow")
                else:raise ValueError("Unknown explicitly authored facade: "+profile)
        if profile in ("admin_orange_grey","d204_white_orange"):
            wall(detail,a,b,.5,.7,length,.9,.2,"metal" if profile=="admin_orange_grey" else "brick_red",.16)
        if edge in s.get("doors",[]) and exposed(a,b,.5,1.2,part,parts):
            width=s.get("door_width",2.4)
            wall(detail,a,b,.5,1.2,width,2.4,.22,"glass_shadow",.28)
            wall(detail,a,b,.5,1.2,.10,2.4,.24,"warm_white",.43)
            wall(detail,a,b,.5,2.65,width+1.0,.22,1.3,"warm_white",.60)
        if s.get("white_lattice") and length>12:
            # The white geometric lattice is confined to the authored end panel.
            region=s["white_lattice"];u0,u1=region[0],region[1]
            count=max(3,int(length*(u1-u0)/1.8))
            for i in range(count+1):
                u=u0+(u1-u0)*i/count
                wall(detail,a,b,u,h*.53,.13,h*.88,.3,"warm_white",.25)
            for k in range(floors*2):
                z=.35+k*(h-.7)/(floors*2)
                wall(detail,a,b,(u0+u1)/2,z,length*(u1-u0),.12,.3,"warm_white",.25)
        if s.get("orange_end") and edge in s["orange_end"]:
            wall(detail,a,b,.5,h*.5,length+.12,h,.24,"brick_red",.05)
        if s.get("vertical_stair") and length>15:
            for u in s["vertical_stair"]:
                wall(detail,a,b,u,h*.5,.75,h,.65,"warm_white",.34)
                for f in range(floors):pane(windows,a,b,u,(f+.60)*step,.53,step*.54,"glass",.70)
    windows.finish();detail.finish()

def roof(col,part,parts):
    s=part["spec"];h=part["height"];poly=part["polygon"];kind=s["roof"]
    roofmesh=Mesh(part["id"]+"_IndividualRoofSilhouette",col)
    if kind in ("hip","gable","red_mansard"):
        shared.pitched_roof(roofmesh,poly,h+.10,s.get("rise",.85),color(s["roof_color"]),kind=="hip")
        if kind=="red_mansard":
            for a,b in zip(poly,poly[1:]+poly[:1]):
                if (b-a).length<15:continue
                n=max(2,round((b-a).length/8))
                for i in range(n):
                    u=(i+.5)/n;p=a.lerp(b,u);d=(b-a).normalized();out=Vector((d.y,-d.x))
                    p=p-out*.15
                    q=[p-d*1.25,p+d*1.25,p+d*1.25-out*1.5,p-d*1.25-out*1.5]
                    roofmesh.prism(ccw(q),h-.40,h+.65,"warm_white","roof_light")
                    peak=Vector((p.x-out.x*.75,p.y-out.y*.75,h+1.30))
                    shared.face_up(roofmesh,[(*q[0],h+.65),(*q[1],h+.65),peak],"roof_white")
    elif kind in ("flat","lightwell"):
        for a,b in zip(poly,poly[1:]+poly[:1]):
            if exposed(a,b,.5,h-.1,part,parts):
                wall(roofmesh,a,b,.5,h+.17,(b-a).length+.1,.34,.32,"roof_light",.02)
                wall(roofmesh,a,b,.5,h-.08,(b-a).length+.14,.16,.40,"warm_white",.05)
    else:raise ValueError("Unknown roof "+kind)
    roofmesh.finish()
    detail=Mesh(part["id"]+"_AuthoredPlantAndRoofFeatures",col)
    if len(poly)==4:
        for rect in s.get("plant",[]):
            footprint=ccw([p.xy for p in shared.rectpoints(poly,rect,h)])
            detail.prism(footprint,h,h+rect[4],color(s["wall"]),"roof_light")
            for a,b in zip(footprint,footprint[1:]+footprint[:1]):
                pane(detail,a,b,.5,h+rect[4]*.55,(b-a).length*.44,max(.22,rect[4]*.35),"glass_shadow")
        if s.get("stair_boxes"):
            n=s["stair_boxes"]
            for i in range(n):
                u=(i+.5)/n;r=[max(.02,u-.045),.25,min(.98,u+.045),.72]
                fp=ccw([p.xy for p in shared.rectpoints(poly,r,h)])
                detail.prism(fp,h,h+.85,"warm_white","roof_light")
        if s.get("pergola"):
            u0,v0,u1,v1=s["pergola"]
            for i in range(12):
                u=u0+(u1-u0)*i/11
                beam(detail,roofpoint(poly,u,v0,h+1.2),roofpoint(poly,u,v1,h+1.2),.16,"warm_white")
            for v in (v0,v1):
                beam(detail,roofpoint(poly,u0,v,h+1.2),roofpoint(poly,u1,v,h+1.2),.16,"warm_white")
                for i in range(6):
                    u=u0+(u1-u0)*i/5
                    beam(detail,roofpoint(poly,u,v,h),roofpoint(poly,u,v,h+1.2),.16,"warm_white")
        if s.get("steel_lantern"):
            u,v=s["steel_lantern"];center=roofpoint(poly,u,v,h)
            for z,radius in ((h+.4,1.7),(h+2.2,1.7),(h+3.7,1.0)):
                points=[center+Vector((x*radius,y*radius,z-h)) for x,y in ((-1,-1),(1,-1),(1,1),(-1,1))]
                for a,b in zip(points,points[1:]+points[:1]):beam(detail,a,b,.16,"warm_white")
            for x,y in ((-1,-1),(1,-1),(1,1),(-1,1)):
                beam(detail,center+Vector((x*1.7,y*1.7,.4)),center+Vector((x*1.0,y*1.0,3.7)),.16,"warm_white")
        for u,v in s.get("air_units",[]):
            p=roofpoint(poly,u,v,h)
            detail.box((p.x,p.y,h+.48),(.95,.8,.85),"concrete")
            detail.box((p.x,p.y,h+.92),(.74,.62,.08),"metal")
        for u,v,radius in s.get("round_stairs",[]):
            center=roofpoint(poly,u,v,0)
            ring=[Vector((center.x+math.cos(i*math.tau/24)*radius,center.y+math.sin(i*math.tau/24)*radius)) for i in range(24)]
            detail.prism(ccw(ring),0,h+.6,"glass_shadow","roof_white")
            for f in range(part["floors"]+1):
                z=min(h+.6,f*h/part["floors"]+.2)
                points=[Vector((p.x,p.y,z)) for p in ring]
                for a,b in zip(points,points[1:]+points[:1]):beam(detail,a,b,.18,"warm_white")
        for porch in s.get("column_porches",[]):
            edge,u0,u1,columns=porch
            a,b=part["raw_world"][edge],part["raw_world"][(edge+1)%len(poly)]
            d=(b-a).normalized();out=Vector((d.y,-d.x))
            # Find the true outward direction after any source polygon winding.
            center=(a+b)*.5
            if lib.inside(center+out*.2,poly):out=-out
            for i in range(columns):
                p=a.lerp(b,u0+(u1-u0)*(i+.5)/columns)+out*.55
                beam(detail,(*p,.05),(*p,6.1),.37,"warm_white")
            p0=a.lerp(b,u0)+out*.55;p1=a.lerp(b,u1)+out*.55
            beam(detail,(*p0,6.22),(*p1,6.22),.44,"warm_white")
        for patch in s.get("roof_color_panels",[]):
            rect=patch[:4];z=h+patch[4]
            shared.face_up(detail,shared.rectpoints(poly,rect,z),color(patch[5]))
        if s.get("roof_dish"):
            p=roofpoint(poly,*s["roof_dish"],h+1.4)
            beam(detail,p-Vector((0,0,1.4)),p,.35,"concrete")
            # Editable low-poly rounded radome, matching the visible roof sphere.
            for i in range(12):
                for j in range(8):
                    def sphere(a,b):
                        t=a*math.tau/12;ph=b*math.pi/8
                        return p+Vector((math.cos(t)*math.sin(ph)*1.05,math.sin(t)*math.sin(ph)*1.05,math.cos(ph)*1.05))
                    shared.face_up(detail,[sphere(i,j),sphere(i+1,j),sphere(i+1,j+1),sphere(i,j+1)],"warm_white")
    detail.finish()

def append_d201(col,item):
    source=ROOT/"art/blender/d201/d201_pixel_courtyard.blend"
    report=read("assets/blender_campus/d201/build_report.json")
    path=str(source.relative_to(ROOT)).replace("\\","/")
    assert hashlib.sha256(source.read_bytes()).hexdigest()==report["generated_sources"][path],"D201 edited; refuse stale model reuse"
    with bpy.data.libraries.load(str(source),link=False) as (available,loaded):loaded.objects=available.objects
    anchors=[ground(v) for v in item["affine_anchors_overview"]]
    # (-60,0),(60,0),(-60,11) match the reviewed front tangent and back edge.
    xaxis=(anchors[1]-anchors[0])/120; yaxis=(anchors[2]-anchors[0])/11
    def convert(p):return anchors[0]+xaxis*(p[0]+60)+yaxis*p[1]
    copied=[]
    for obj in loaded.objects:
        if obj and obj.type=="MESH" and obj.get("building_id")=="p10620":
            # The reviewed building carries local z unchanged: floors stay 3.2.
            obj.data=obj.data.copy();obj.matrix_world.identity()
            for vertex in obj.data.vertices:
                xy=convert(vertex.co);vertex.co.x=xy.x;vertex.co.y=xy.y
            col.objects.link(obj);lib.ASSET_OBJECTS.append(obj);copied.append(obj)
            obj["source_reference"]="assets/reconstruction/references/full_east/official_zoom2.png"
            obj["source_native_model"]="art/blender/d201/d201_pixel_courtyard.blend"
    assert len(copied)==report["building_mesh_objects"],"Incomplete D201 subset"
    local=read("data/blender_models/d201.json")
    parts=[]
    for p in local["parts"]:
        parts.append({"id":"p10620__"+p["id"],"building_id":"p10620","polygon":ccw([convert(v) for v in p["polygon"]]),"height":p["floors"]*3.2,"floors":p["floors"],"source_part":p["id"]})
    return parts

def build():
    author=read("data/blender_models/east_buildings_authored.json")
    originals={b["id"]:b for b in read(author["footprint_source"])["buildings"]}
    assert len(originals)==95 and set(originals)=={b["id"] for b in author["buildings"]},"Complete East inventory required"
    unique=[b for b in author["buildings"] if not b.get("clone_of")]
    files=[SOURCE/(b["id"]+".blend") for b in unique]+[SOURCE/"east_buildings_group.blend"]
    lib.protect_hand_edits(OUT/"build_report.json",files)
    OUT.mkdir(parents=True,exist_ok=True);SOURCE.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT");bpy.ops.object.delete(use_global=False)
    lib.ASSET_OBJECTS.clear();lib.MATERIALS.clear()
    for key,value in shared.COLORS.items():lib.material(key,value)
    collections={};parts_by_id={};records=[];runtime=[]
    for item in author["buildings"]:
        bid=item["id"];raw=originals[bid];clone=item.get("clone_of","")
        col=lib.collection(bid+"_IndependentArchitecture");collections[bid]=col
        if clone:
            assert raw.get("clone_of")==clone and raw.get("reuse_kind")=="dormitory" and raw.get("reuse_evidence"),"Unapproved reuse"
            shift=ground(ORIGIN+Vector(raw["offset"]))
            for prototype in collections[clone].objects:
                obj=prototype.copy();obj.data=prototype.data;col.objects.link(obj)
                obj.name=prototype.name.replace(clone,bid,1);obj.location+=Vector((shift.x,shift.y,0))
                obj["building_id"]=bid;obj["clone_of"]=clone;lib.ASSET_OBJECTS.append(obj)
            parts=[]
            for prototype in parts_by_id[clone]:
                part=dict(prototype);part["id"]=part["id"].replace(clone,bid,1);part["building_id"]=bid
                part["polygon"]=[p+shift for p in part["polygon"]];parts.append(part)
        elif item.get("reviewed_native_source"):
            parts=append_d201(col,item)
        else:
            assert [s["source_part"] for s in item["parts"]]==list(range(len(raw["parts"]))),"Lost traced wing "+bid
            parts=[]
            for spec in item["parts"]:
                src=raw["parts"][spec["source_part"]];points=[ground(p) for p in src["footprint"]]
                floors=int(spec.get("floors",src["floors"]))
                height=float(spec.get("height",floors*3.2))
                part={"id":bid+"__"+spec["name"],"building_id":bid,"polygon":ccw(points),"raw_world":points,
                      "height":height,"floors":floors,"source_part":spec["source_part"],"spec":spec}
                parts.append(part)
            for part in parts:
                before=set(col.objects)
                facade(col,part,parts);roof(col,part,parts)
                for obj in set(col.objects)-before:
                    obj["building_id"]=bid;obj["part_id"]=part["id"]
                    obj["source_reference"]=author["source_reference"];obj["accuracy"]=author["accuracy"]
            # Rounded stair bays seen in the reference protrude from the old
            # quadrilateral trace. Preserve that trace and add real collision
            # polygons for the new geometry rather than letting it be intangible.
            extensions=[]
            for part in parts:
                for i,(u,v,radius) in enumerate(part["spec"].get("round_stairs",[])):
                    center=roofpoint(part["polygon"],u,v,0)
                    poly=[Vector((center.x+math.cos(j*math.tau/24)*radius,center.y+math.sin(j*math.tau/24)*radius)) for j in range(24)]
                    extensions.append({"id":part["id"]+"_RoundedStair"+str(i),"building_id":bid,"polygon":ccw(poly),"height":part["height"],"floors":part["floors"],"source_part":part["source_part"],"reference_extension":"rounded blue-glazed stair bay visible on the official illustration"})
            parts.extend(extensions)
        parts_by_id[bid]=parts
        lib.export(list(col.objects),OUT/(bid+".glb"))
        records.append({"id":bid,"label":raw["label"],"blend":"art/blender/east_buildings/"+(clone or bid)+".blend",
                        "glb":"assets/blender_campus/east_buildings/"+bid+".glb","clone_of":clone,
                        "reuse_kind":raw.get("reuse_kind",""),"reuse_evidence":raw.get("reuse_evidence",""),
                        "mesh_objects":len(col.objects),"parts":len(parts),"features":item.get("features",[])})
        for part in parts:
            value={"id":part["id"],"building_id":bid,"polygon":[list(p) for p in part["polygon"]],
                   "height":part["height"],"floors":part["floors"],"source_part":part["source_part"]}
            if part.get("roof_void"):value["roof_void"]=part["roof_void"]
            if part.get("reference_extension"):value["reference_extension"]=part["reference_extension"]
            runtime.append(value)
    for item in unique:
        scene=bpy.data.scenes.new(item["id"]+"_EditableScene");scene.collection.children.link(collections[item["id"]])
        bpy.data.libraries.write(str(SOURCE/(item["id"]+".blend")),{scene},fake_user=True);bpy.data.scenes.remove(scene)
    lib.export(lib.ASSET_OBJECTS,OUT/"east_buildings_group.glb")
    counts=len(lib.ASSET_OBJECTS),sum(len(o.data.vertices) for o in lib.ASSET_OBJECTS),sum(len(o.data.polygons) for o in lib.ASSET_OBJECTS)
    bpy.context.scene["accuracy"]=author["accuracy"];bpy.context.scene["no_image_textures"]=True
    shared.frame_document();bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/"east_buildings_group.blend"))
    for item in unique:
        path=SOURCE/(item["id"]+".blend")
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        shared.frame_document();bpy.ops.wm.save_as_mainfile(filepath=str(path))
    points=[p for part in runtime for p in part["polygon"]]
    bounds=[min(p[0] for p in points)-12,min(p[1] for p in points)-12,max(p[0] for p in points)+12,max(p[1] for p in points)+12]
    data={"schema_version":3,"id":"east_buildings","label":"东区 · 九十五栋建筑建模稿","buildings":records,"parts":runtime,
          "bounds":bounds,"floor_height":3.2,"trees":[],"water":[],"source_reference":author["source_reference"],
          "reference_projection":{"origin":list(ORIGIN),"unit":UNIT,"right":list(RIGHT),"up":list(UP)},
          "spawn":list(ground((598,261))),"entrance":list(ground((604.6,221.7))),"entrance_label":"第一教学楼",
          "accuracy":author["accuracy"],"fidelity_gaps":author["fidelity_gaps"]}
    (ROOT/"data/blender_models/east_buildings.json").write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding="utf-8")
    report={"blender_version":bpy.app.version_string,"buildings":records,"unique_buildings":len(unique),"residential_copies":len(records)-len(unique),
            "all_mesh_objects":counts[0],"vertices":counts[1],"faces":counts[2],"parts":len(runtime),"image_textures":0,
            "generated_sources":lib.source_hashes(files),"authoring":"data/blender_models/east_buildings_authored.json",
            "dependencies":lib.source_hashes([ROOT/"art/blender/d201/d201_pixel_courtyard.blend"]),
            "known_limits":author["fidelity_gaps"],"status":"actual_blender_exports_pending_godot_visual_review"}
    (OUT/"build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("BLENDER_EAST_V2_COMPLETE buildings=%d unique=%d clones=%d parts=%d meshes=%d"%(len(records),len(unique),len(records)-len(unique),len(runtime),counts[0]))

def audit(render=False):
    report=read("assets/blender_campus/east_buildings/build_report.json")
    rows=[b for b in report["buildings"] if not b["clone_of"]]+[{"id":"east_buildings_group","blend":"art/blender/east_buildings/east_buildings_group.blend","mesh_objects":report["all_mesh_objects"]}]
    checks=0; crops=[]
    for record in rows:
        path=ROOT/record["blend"];before=hashlib.sha256(path.read_bytes()).hexdigest()
        assert before==report["generated_sources"][record["blend"]],"Source hash changed"
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        objects=[o for o in bpy.context.scene.objects if o.type=="MESH"]
        assert len(objects)==record["mesh_objects"],"Saved active source incomplete: "+record["id"]
        for obj in objects:
            assert obj.data.vertices and obj.data.polygons and obj.library is None and obj.data.library is None
            if record["id"]!="east_buildings_group":assert obj.get("building_id")==record["id"]
            for slot in obj.material_slots:
                if slot.material and slot.material.use_nodes:assert not any(n.type=="TEX_IMAGE" for n in slot.material.node_tree.nodes)
            checks+=1
        if render and record["id"]!="east_buildings_group":
            shared.SOURCE=SOURCE;shared.render_preview(record["id"],objects)
            camera=bpy.context.scene.camera
            width=camera.data.ortho_scale/UNIT
            height=width*320/480
            center=(ORIGIN.x+camera.location.dot(RIGHT)/UNIT,ORIGIN.y-camera.location.dot(UP)/UNIT)
            crops.append({"id":record["id"],"label":record["label"],"reference_rect":[center[0]-width/2,center[1]-height/2,center[0]+width/2,center[1]+height/2]})
        assert before==hashlib.sha256(path.read_bytes()).hexdigest(),"Read-only audit changed source"
        print("EAST_V2_SOURCE_VALID",record["id"],len(objects))
    group=[o for o in bpy.context.scene.objects if o.type=="MESH"]
    byid={b["id"]:b for b in report["buildings"]}
    for record in report["buildings"]:
        if not record["clone_of"]:continue
        clones=[o for o in group if o.get("building_id")==record["id"]]
        originals=[o for o in group if o.get("building_id")==record["clone_of"]]
        assert len(clones)==len(originals) and record["blend"]==byid[record["clone_of"]]["blend"]
        for obj in clones:
            prototype=next(o for o in originals if o.data==obj.data)
            assert obj.rotation_euler==prototype.rotation_euler and obj.scale==prototype.scale
    if render:(OUT/"review_crop_manifest.json").write_text(json.dumps(crops,ensure_ascii=False,indent=2),encoding="utf-8")
    print("EAST_V2_SOURCE_AUDIT_COMPLETE sources=%d meshes=%d clones=30"%(len(rows),checks))

if __name__=="__main__":
    args=sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    if "--audit" in args or "--preview" in args:audit("--preview" in args)
    else:build()
