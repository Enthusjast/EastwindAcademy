"""Independent Taihu Chem C, keeping the printed outline and only ONE photo end.

Run in Blender background. Source, building export, study plinth and derived
collision layout are protected against accidental overwrite after hand edits.
No photograph or map is used as a material or distributed in the model.
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as lib

ROOT = lib.ROOT
CFG = ROOT/"data/blender_models/taihu_chem_c.json"
OUT = ROOT/"assets/blender_campus/taihu_chem_c"
BLEND = ROOT/"art/blender/taihu_chem_c/taihu_chem_c.blend"
GLB = OUT/"taihu_chem_c.glb"
BASE = OUT/"taihu_chem_c_study_base.glb"
REPORT = OUT/"build_report.json"
LAYOUT = ROOT/"data/blender_models/taihu_chem_c_layout.json"
PALETTE = {"C_brick":"#ad6552","C_darkbrick":"#965344","C_sidebrick":"#a6604e",
           "C_sunk":"#643f38","C_soffit":"#71483d","C_foot":"#87594a",
           "C_mortar":"#b57961","C_coping":"#c4bba9","C_roof":"#a29480",
           "C_bearing":"#795746","C_stone":"#dbceb9","C_rim":"#b5a58d",
           "C_plaque":"#3c5b80","C_letter":"#efe7cc","C_study_ground":"#94a580"}


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def ring_area(poly):
    return .5*sum(a.x*b.y-b.x*a.y for a,b in zip(poly,poly[1:]+poly[:1]))


def run():
    cfg=read(CFG); t=read(ROOT/cfg["source_trace"])
    raw=next(r["polygon"] for r in t["silhouettes"] if r["id"]=="chem_c")
    origin=cfg["reference_projection"]["origin"]; scale=cfg["reference_projection"]["unit"]
    convert=lambda px:Vector(((px[0]-origin[0])*scale,(origin[1]-px[1])*scale))
    poly=[convert(p) for p in raw]
    if ring_area(poly)<0: poly.reverse()
    settings=cfg["design"]; h=settings["shell_height_m"]; cap=settings["coping_height_m"]
    a,b=[convert(p) for p in settings["photo_end_edge_px"]]
    assert any((a-u).length<.001 and (b-v).length<.001 for u,v in zip(poly,poly[1:]+poly[:1]))
    axis=(b-a).normalized(); length=(b-a).length; outward=Vector((axis.y,-axis.x))
    angle=math.atan2(axis.y,axis.x)

    lib.protect_hand_edits(REPORT,[BLEND,GLB,BASE,LAYOUT])
    BLEND.parent.mkdir(parents=True,exist_ok=True); OUT.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for k,v in PALETTE.items(): lib.material(k,v)
    mass=lib.collection("01_C_Traced_L_Wings")
    detail=lib.collection("02_C_Observed_End_Provisional_Orientation")
    display=lib.collection("03_Study_Base_Not_Part_Of_C")
    add=lambda name,col=mass:lib.Mesh(name,col,col!=display)
    solid=add("C_WestReturn_LongSouthWing")
    solid.face([(p.x,p.y,0) for p in reversed(poly)],"C_foot")
    # One continuous roof, not bounding rectangles bridging the open L corner.
    roof=add("C_Continuous_L_Roof_Unsurveyed")
    roof.face([(p.x,p.y,h+cap) for p in poly],"C_roof");roof.finish()
    trim=add("C_Pale_Roof_Coping")
    foot=add("C_Brick_Foot")

    def wall(mesh,p,q,low,high,color):
        mesh.face([(p.x,p.y,low),(q.x,q.y,low),(q.x,q.y,high),(p.x,p.y,high)],color)
    for i,(p,q) in enumerate(zip(poly,poly[1:]+poly[:1])):
        is_end=(p-a).length<.001 and (q-b).length<.001
        if not is_end:
            color="C_brick" if (q-p).length>25 else "C_sidebrick"
            wall(solid,p,q,0,h,color)
        # Seams expressed as geometry, not imagery or an invented window grid.
        wall(trim,p,q,h,h+cap,"C_coping")
        if not is_end:
            n=Vector(((q-p).y,-(q-p).x)).normalized()*.016
            wall(foot,p+n,q+n,0,.26,"C_foot")
    solid.finish();trim.finish();foot.finish()

    def at(u,offset,z):
        p=a+axis*(length*u)+outward*offset
        return (p.x,p.y,z)
    def facet(mesh,l,r,dl,dr,z0,z1,col):
        mesh.face([at(l,dl,z0),at(r,dr,z0),at(r,dr,z1),at(l,dl,z1)],col)
    def box(mesh,u,offset,z,width,depth,height,col):
        mesh.box(at(u,offset,z),(width,depth,height),col,angle)

    # The recessed red strip is cut INTO the end wall (it isn't painted black).
    # Include its own side reveals and sill, so changes to lighting reveal depth.
    end=add("C_PhotoEnd_RedWall_Recess_Returns",detail)
    l,r=settings["reveal_u"]; sill=.43; crown=h-.66; depth=-.54
    facet(end,0,1,0,0,0,sill,"C_foot")
    facet(end,0,l,0,0,sill,crown,"C_brick")
    facet(end,r,1,0,0,sill,crown,"C_brick")
    facet(end,l,r,depth,depth,sill,crown,"C_darkbrick")
    facet(end,l,l,0,depth,sill,crown,"C_sunk")
    facet(end,r,r,depth,0,sill,crown,"C_sidebrick")
    facet(end,0,1,0,0,crown,h,"C_brick")
    end.face([at(l,0,sill),at(r,0,sill),at(r,depth,sill),at(l,depth,sill)],"C_sidebrick")
    end.face([at(l,depth,crown),at(r,depth,crown),at(r,0,crown),at(l,0,crown)],"C_sunk")
    end.finish()
    # Sparse low-contrast courses on the large red pier, not a checkerboard.
    bricks=add("C_PhotoEnd_BrickCourses",detail)
    for j in range(1,74):
        z=.42+j*.199
        if z>h-.16:break
        box(bricks,.50,.004,z,length*(l-.225),.009,.014,"C_mortar")
    bricks.finish()
    columns=add("C_PhotoEnd_Two_Segmented_Stone_Risers",detail)
    for u in settings["projection_columns_u"]:
        box(columns,u,.125,8.9,.62,.30,12.7,"C_bearing")
        for j in range(7):
            lo=2.78+j*1.79; hi=min(h+.08,lo+1.72)
            if hi>lo: box(columns,u,.235,(lo+hi)/2,.59,.47,hi-lo,"C_stone")
        box(columns,u,.240,h+.07,.66,.51,.20,"C_rim")
    columns.finish()
    blades=add("C_PhotoEnd_Reveal_SlopedReturns",detail)
    # Four triangular profiles visible in the original image; the spacing is
    # artistic, not a claimed storey count. Each is a closed independent wedge.
    for n in range(4):
        top=h-1.14-n*2.82; x0=l+.015; x1=r-.012
        v=[at(x0,depth+.025,top),at(x1,depth+.025,top),at(x1,depth+.025,top-1.44)]
        w=[at(x0,-.06,top),at(x1,-.06,top),at(x1,-.06,top-1.44)]
        blades.face(w[::-1],"C_soffit");blades.face(v,"C_sunk")
        for i in range(3): blades.face([w[i],v[i],v[(i+1)%3],w[(i+1)%3]],"C_sunk" if i==2 else "C_sidebrick")
    blades.finish()
    sign=add("C_Blue_Identification_Plaque",detail)
    box(sign,.718,.045,6.12,.80,.092,.96,"C_plaque")
    # Model the letter out of strokes; no raster or font file travels with it.
    for dx,dz,w,th in [(0,.215,.34,.070),(-.176,0,.070,.432),(0,-.215,.34,.070),
                        (.159,.160,.066,.085),(.159,-.160,.066,.085)]:
        box(sign,.718+dx/length,.099,6.12+dz,w,.018,th,"C_letter")
    sign.finish()

    for obj in lib.BUILDING_OBJECTS:
        obj["building_id"]="chem_c"
        obj["evidence"]="bounded face study; alignment tentative" if obj.users_collection[0]==detail else "registered plan; elevations illustrative"
    left,top,right,bottom=cfg["source_crop_px"]
    sq=[convert(p) for p in [(left,bottom),(right,bottom),(right,top),(left,top)]]
    base=add("Study_Platform_NotCampusTerrain",display)
    base.prism(sq,-.21,-.018,"C_study_ground"); board=base.finish()
    def rawxy(v):return [round(v.x,5),round(v.y,5)]
    spawn=rawxy(convert(settings["spawn_px"]))
    layout={"parts":[{"id":"chem_c","building_id":"chem_c","polygon":[rawxy(p) for p in poly],
                      "height":h+cap,"floors":0,"floors_evidence":"Unknown; the explicit height is the artistic placeholder."}],
            "bounds":[*rawxy(sq[0]),*rawxy(sq[2])],"spawn":spawn,"entrance":spawn,
            "review_stops":[{"label":s["label"],"ground":rawxy(convert(s["point"]))} for s in settings["review_stops_px"]]}
    for point in [spawn]+[s["ground"] for s in layout["review_stops"]]:
        assert not lib.inside(point,poly),"review stop inside the L shell"
    bpy.context.scene.unit_settings.system="METRIC"
    bpy.context.scene["accuracy"]=cfg["accuracy"]["photo_end"]
    bpy.context.scene["source"]="C footprint from official figure 2, 2026-08-24. End only: USTC News article 96346, photo 2."
    lib.export(lib.BUILDING_OBJECTS,GLB);lib.export([board],BASE)
    bpy.ops.object.select_all(action="DESELECT")
    for o in lib.BUILDING_OBJECTS:o.select_set(True)
    bpy.context.view_layer.objects.active=bpy.data.objects["C_WestReturn_LongSouthWing"]
    # Open the editable document aimed at this building, not world (0,0).
    for area in bpy.context.screen.areas:
        if area.type=="VIEW_3D":
            region=area.spaces.active.region_3d;region.view_perspective="ORTHO"
            region.view_distance=109;region.view_location=(-250,-114,7.5)
            region.view_rotation=Vector((-.67,-.73,-.73)).to_track_quat("-Z","Y")
            area.spaces.active.shading.color_type="MATERIAL"
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND))
    LAYOUT.write_text(json.dumps(layout,ensure_ascii=False,indent=2),encoding="utf-8",newline="\n")
    report={"unique_building":"chem_c","source_vertices":len(poly),"source_area_square_m":round(ring_area(poly),3),
            "building_meshes":len(lib.BUILDING_OBJECTS),"study_base_meshes":1,"image_textures":0,
            "photo_wall_edge_px":settings["photo_end_edge_px"],"height_is_measured":False,
            "generated_sources":lib.source_hashes([BLEND,GLB,BASE,LAYOUT])}
    REPORT.write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("TAIHU_CHEM_C_BUILD",report["building_meshes"],"independent meshes;",report["source_vertices"],"trace points")

if __name__=="__main__":
    run()
