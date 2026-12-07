"""Independently authored hightech gym, library and athletics stand.

Same inverse camera as the accepted living quarter. All visible detail is mesh
geometry; no image materials. Regeneration protects later hand-edited sources.
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as lib
from build_hightech_living import ground, ccw, surface, ribbon, PALETTE, VIEW, UP, UNIT, ORIGIN, RIGHT
from build_middle_sports import beam

ROOT = Path(__file__).resolve().parents[2]
AUTHOR = ROOT / "data/blender_models/hightech_landmarks_authored.json"
OUT = ROOT / "assets/blender_campus/hightech_landmarks"
SOURCE = ROOT / "art/blender/hightech_landmarks"
Mesh = lib.Mesh


def qpoint(poly, u, v, z=0):
    p = Vector(poly[0]).lerp(Vector(poly[1]), u).lerp(Vector(poly[3]).lerp(Vector(poly[2]), u), v)
    return Vector((p.x, p.y, z))


def upward(mesh, points, color):
    if (points[1]-points[0]).cross(points[2]-points[0]).z < 0:
        points = list(reversed(points))
    mesh.face(points,color)


def gym(col, parts):
    podium, main = parts
    shell = Mesh("p18006_RedPodium_And_SilverClerestory", col)
    facade = Mesh("p18006_GlazedPilasters_And_Entry", col)
    for part in parts:
        p, h = part["polygon"], part["height"]
        lower = 9.2 if part is main else h
        shell.prism(p, 0, lower, "brick", "roof_light")
        if part is main: shell.prism(p, lower, h, "roof_light", "roof")
        for a, b in zip(p, p[1:]+p[:1]):
            n = max(2, round((b-a).length/2.1))
            for i in range(n):
                u = (i+.5)/n
                if not lib.exposed(a,b,part,parts,u): continue
                lib.wall_box(facade,a,b,u,lower*.5,(b-a).length/n*.56,lower*.87,.17,"glass",.15)
                for z in (lower*.32,lower*.64):
                    lib.wall_box(facade,a,b,u,z,(b-a).length/n*.6,.12,.21,"trim",.25)
                if part is main:
                    lib.wall_box(facade,a,b,u,(h+lower)/2,(b-a).length/n*.74,h-lower-.75,.2,"glass_shadow",.15)
                    lib.wall_box(facade,a,b,u,h-.25,.25,h-lower,.5,"trim",.28)
                else:
                    lib.wall_box(facade,a,b,u,lower*.5,.22,lower,.42,"brick_dark",.32)
            if part is podium:
                lib.wall_box(facade,a,b,.5,h+.14,(b-a).length+.15,.26,.35,"trim")
                # Actual standing-seam metal roof, rather than a flat orange slab.
                for i in range(n):
                    u = (i+.5)/n
                    v = Vector(a).lerp(Vector(b),u)
                    c = sum(p,Vector((0,0)))/len(p)
                    beam(facade,(v.x,v.y,h+.06),(c.x,c.y,h+.06),.055,"rail")
    shell.finish(); facade.finish()
    roof = Mesh("p18006_CurvedOrange_DiamondLattice_Roof", col)
    p, h, rise = main["quad"],main["height"],main["roof_rise"]
    def pos(u,v): return qpoint(p,u,v,h+rise*math.sin(math.pi*u)*math.sin(math.pi*v))
    n = 18
    for i in range(n):
        for j in range(n):
            u,v = i/n,j/n
            points = [pos(u,v),pos((i+1)/n,v),pos((i+1)/n,(j+1)/n),pos(u,(j+1)/n)]
            blue = 5<=i<=12 and 5<=j<=12 and ((i+j)%4==0 or (i-j)%5==0)
            upward(roof,points,"glass_light" if blue else ("vault_light" if (i+j)%3 else "vault"))
    # Diagonal lattice curves follow the real vault; no texture grid.
    for offset in range(-n,n+1,2):
        for flip in (False,True):
            previous = None
            for step in range(n*2+1):
                u = step/(n*2); v = u+offset/n
                if flip: v = 1-v
                if not 0<=v<=1: previous=None; continue
                p1 = pos(u,v)+Vector((0,0,.04))
                if previous is not None: beam(roof,previous,p1,.065,"trim")
                previous = p1
    for i in range(n):
        for v in (0,1): beam(roof,pos(i/n,v),pos((i+1)/n,v),.28,"trim")
        for u in (0,1): beam(roof,pos(u,i/n),pos(u,(i+1)/n),.28,"trim")
    roof.finish()


def library(col, parts):
    shell = Mesh("p17996_ThirteenStorey_Ring_And_FourPodiumWings",col)
    louvers = Mesh("p17996_HorizontalLouvers_And_RedCourtyard",col)
    truss = Mesh("p17996_WhiteRoof_PerimeterTrusses_OpenCourtyard",col)
    garden = Mesh("p17996_PlantedPodium_Parapets_And_SolarCells",col)
    courtyard_center=ground((491,355))
    for part in parts:
        p,h = part["polygon"],part["height"]
        tower = part.get("tower",False)
        shell.prism(p,0,min(9.2,h),"brick","grass" if not tower else "roof_dark")
        if tower: shell.prism(p,9.2,h,"glass_shadow","roof_light")
        for a,b in zip(p,p[1:]+p[:1]):
            length=(b-a).length
            bays=max(1,round(length/2.5))
            for i in range(bays):
                u=(i+.5)/bays
                if not tower and not lib.exposed(a,b,part,parts,u): continue
                width=length/bays*.92
                outward=Vector(((b-a).y,-(b-a).x)).normalized()
                inward=outward.dot((courtyard_center-a.lerp(b,u)).normalized())>.55
                # Continuous horizontal louvers, red base, narrow grey seams.
                for floor in range(part["floors"]):
                    z=(floor+.5)*h/part["floors"]
                    lib.wall_box(louvers,a,b,u,z,width,h/part["floors"]*.7,.15,"glass",.12)
                    if tower and floor>=2 and not inward:
                        for stripe in (-.31,0,.31):
                            lib.wall_box(louvers,a,b,u,z+stripe*h/part["floors"],length/bays+.05,.15,.32,"louver",.25)
                    else:
                        lib.wall_box(louvers,a,b,u,z,.20,h/part["floors"],.32,"brick",.25)
                if tower:
                    lib.wall_box(louvers,a,b,u,30,.10,h-9.2,.35,"rail",.29)
                    v=a.lerp(b,u)
                    beam(truss,(v.x,v.y,h),(v.x,v.y,h+2.6),.18,"trim")
                lib.wall_box(garden,a,b,u,h+.22,length/bays,.44,.30,"trim")
            if tower:
                # White frame on every exposed perimeter; courtyard stays hollow.
                for i in range(bays):
                    u0,u1=i/bays,(i+1)/bays
                    if not lib.exposed(a,b,part,parts,(u0+u1)/2): continue
                    v0,v1=a.lerp(b,u0),a.lerp(b,u1)
                    beam(truss,(*v0,h+2.6),(*v1,h+2.6),.20,"trim")
                    beam(truss,(*v0,h+.2),(*v1,h+2.6),.12,"trim")
            else:
                # Real planted roof pieces, clipped to the wing perimeter.
                center=sum(p,Vector((0,0)))/len(p)
                inner=[center+(v-center)*.70 for v in p]
                if all(lib.inside(v,p) for v in inner):
                    surface(garden,inner,h+.04,"grass_light")
                    ribbon(garden,inner,.48,h+.08,"path",closed=True)
        if part["id"]=="podium_front":
            # South wing solar array occupies its own roof only.
            for i in range(24):
                u0,u1=.04+i*.92/24,.04+(i+.82)*.92/24
                for j in range(3):
                    v0,v1=.15+j*.7/3,.15+(j+.8)*.7/3
                    q=[qpoint(part["quad"],u0,v0,h+.30),qpoint(part["quad"],u1,v0,h+.30),qpoint(part["quad"],u1,v1,h+.62),qpoint(part["quad"],u0,v1,h+.62)]
                    upward(garden,q,"solar")
                    for k in range(4): beam(garden,q[k],q[(k+1)%4],.045,"solar_grid")
        if tower:
            # Open steel pergola spans the roof strips, including their interior
            # edges. No surface bridges across the courtyard opening.
            axis=max((b-a for a,b in zip(p,p[1:]+p[:1])),key=lambda d:d.length).normalized()
            side=Vector((-axis.y,axis.x))
            lo,hi=min(v.dot(axis) for v in p),max(v.dot(axis) for v in p)
            vmin,vmax=min(v.dot(side) for v in p),max(v.dot(side) for v in p)
            for i in range(int((hi-lo)/3)+1):
                x=lo+.3+i*3
                previous=None
                for j in range(int((vmax-vmin)/.4)+1):
                    v=axis*x+side*(vmin+j*.4)
                    if not lib.inside(v,p):previous=None;continue
                    now=Vector((v.x,v.y,h+2.6))
                    if previous is not None:beam(truss,previous,now,.20,"trim")
                    previous=now
    shell.finish();louvers.finish();truss.finish();garden.finish()


def stand(col,parts):
    p,h=parts[0]["quad"],parts[0]["height"]
    seating=Mesh("hightech_stadium_stand_SixTiers_And_Aisles",col)
    canopy=Mesh("hightech_stadium_stand_SegmentedSilverCanopy",col)
    for j in range(6):
        lo,hi=j/6,(j+1)/6
        poly=[qpoint(p,0,lo).xy,qpoint(p,1,lo).xy,qpoint(p,1,hi).xy,qpoint(p,0,hi).xy]
        top=.3+(6-j)*.4
        seating.prism(ccw(poly),0,top,"roof","path")
        for i in range(50):
            if i%10==0: continue
            a=qpoint(p,(i+.15)/50,(lo+hi)/2,top+.15)
            b=qpoint(p,(i+.85)/50,(lo+hi)/2,top+.15)
            beam(seating,a,b,.24,"brick")
    for i in range(12):
        u0,u1=i/12,(i+1)/12
        q=[qpoint(p,u0,0,h),qpoint(p,u1,0,h),qpoint(p,u1,.75,h-.3),qpoint(p,u0,.75,h-.3)]
        upward(canopy,q,"roof_light")
        for k in range(4):beam(canopy,q[k],q[(k+1)%4],.12,"trim")
        v=qpoint(p,u0,.08)
        beam(canopy,(*v.xy,0),(*v.xy,h),.15,"rail")
    seating.finish();canopy.finish()


def run():
    authored=json.loads(AUTHOR.read_text(encoding="utf-8"))
    source_files=[SOURCE/(b["id"]+".blend") for b in authored["buildings"]]+[SOURCE/"hightech_landmarks_group.blend"]
    lib.protect_hand_edits(OUT/"build_report.json",source_files)
    OUT.mkdir(parents=True,exist_ok=True);SOURCE.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT");bpy.ops.object.delete(use_global=False)
    for key,color in (PALETTE|{"vault":"#d79553","vault_light":"#e7af6c","louver":"#aebbc0"}).items():lib.material(key,color)
    records,allparts=[],[]
    for spec in authored["buildings"]:
        col=lib.collection(spec["id"]+"_IndependentArchitecture")
        parts=[]
        for raw in spec["parts"]:
            p=dict(raw)
            p["quad"]=[ground(v) for v in raw["footprint"]]
            p["polygon"]=ccw(p["quad"])
            parts.append(p)
            allparts.append({"id":spec["id"]+"_"+p["id"],"building_id":spec["id"],"polygon":[list(v) for v in p["polygon"]],"height":p["height"],"floors":p["floors"]})
        {"vaulted_gym":gym,"ring_library":library,"tiered_stand":stand}[spec["kind"]](col,parts)
        for obj in col.objects:
            obj["building_id"]=spec["id"];obj["reference_status"]=spec["reference_status"]
        lib.export(list(col.objects),OUT/(spec["id"]+".glb"))
        sub=bpy.data.scenes.new(spec["id"]+"_EditableScene");sub.collection.children.link(col)
        bpy.data.libraries.write(str(SOURCE/(spec["id"]+".blend")),{sub},fake_user=True);bpy.data.scenes.remove(sub)
        records.append({"id":spec["id"],"label":spec["label"],"blend":"art/blender/hightech_landmarks/"+spec["id"]+".blend","glb":"assets/blender_campus/hightech_landmarks/"+spec["id"]+".glb","mesh_objects":len(col.objects),"clone_of":"","reference_status":spec["reference_status"]})
    lib.export(lib.ASSET_OBJECTS,OUT/"hightech_landmarks_group.glb")
    bpy.context.scene["no_map_texture"]=True
    bpy.ops.wm.save_as_mainfile(filepath=str(source_files[-1]))
    count=len(lib.ASSET_OBJECTS)
    for rec in records:
        path=ROOT/rec["blend"]
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        points=[o.matrix_world@Vector(v) for o in bpy.context.scene.objects if o.type=="MESH" for v in o.bound_box]
        center=sum(points,Vector((0,0,0)))/len(points)
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type=="VIEW_3D":
                    region=area.spaces.active.region_3d;region.view_location=center;region.view_distance=180
                    region.view_perspective="ORTHO";region.view_rotation=(-VIEW).to_track_quat("-Z","Y")
        bpy.ops.wm.save_as_mainfile(filepath=str(path))
    runtime={"schema_version":2,"id":"hightech_landmarks","label":"高新体育馆、图书楼及看台","floor_height":3.2,"parts":allparts,"buildings":records,"reference_projection":{"origin":list(ORIGIN),"unit":UNIT,"right":list(RIGHT),"up":list(UP)},"source_reference":authored["source_reference"],"accuracy":authored["scale_policy"]}
    (ROOT/"data/blender_models/hightech_landmarks.json").write_text(json.dumps(runtime,ensure_ascii=False,indent=2),encoding="utf-8")
    report={"blender_version":bpy.app.version_string,"buildings":records,"unique_buildings":3,"all_mesh_objects":count,"image_textures":0,"generated_sources":lib.source_hashes(source_files),"authoring":str(AUTHOR.relative_to(ROOT)),"status":"pending_same_camera_review"}
    (OUT/"build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("HIGHTECH_LANDMARKS_COMPLETE",count)


if __name__=="__main__":run()
