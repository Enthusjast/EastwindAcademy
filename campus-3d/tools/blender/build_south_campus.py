"""South-campus authored architecture; 22 independent sources, six explicit copies.

Run with Blender --background --factory-startup --python-exit-code 1 --python.
The parameter file names every wing and architectural feature. Boolean cutouts
are real holes in wall/roof meshes, not dark rectangles painted on a flat map.
"""
import copy
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0,str(Path(__file__).resolve().parent))
import build_d201 as meshlib
import build_middle_academic as geo
from build_middle_sports import VIEW, RIGHT, UP, beam

ROOT = Path(__file__).resolve().parents[2]
AUTHORED = ROOT/"data/blender_models/south_buildings_authored.json"
RUNTIME = ROOT/"data/blender_models/south_buildings.json"
OUT = ROOT/"assets/blender_campus/south_buildings"
SOURCE = ROOT/"art/blender/south_buildings"
ORIGIN = Vector((540,380))
INVENTORY=json.loads((ROOT/"data/reconstruction/campus_inventory.json").read_text(encoding="utf-8"))
CAMPUS=next(c for c in INVENTORY["regions"] if c["id"]=="south")
HEIGHT_FACTOR=CAMPUS["units_per_pixel"]/min(1280/CAMPUS["width"],760/CAMPUS["height"])
UNIT = UP.z*3.2*HEIGHT_FACTOR/31
Mesh = meshlib.Mesh
PALETTE = dict(geo.PALETTE,**{
    "orange":"#c88955", "peach":"#cba48b", "cream":"#d0cfb7",
    "red":"#aa543d", "white":"#e2e3d6", "blue_glass":"#729da8",
    "green_glass":"#547b68", "roof_orange":"#e1a15f", "roof_dark":"#555f64",
    "roof_dark_highlight":"#737c7c", "roof_blue":"#385e7b", "roof_blue_light":"#567a93",
    "roof_blue_dark":"#304f65", "basin":"#a8bac2", "basin_dark":"#7f929a"
})


def ground(raw):
    p = (Vector(raw)-ORIGIN)*UNIT
    a,b,c,d = RIGHT.x,RIGHT.y,-UP.x,-UP.y
    det = a*d-b*c
    return Vector(((d*p.x-b*p.y)/det,(-c*p.x+a*p.y)/det))


def rel(path):
    return str(path.relative_to(ROOT)).replace("\\","/")


def write_json(path,data):
    path.write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding="utf-8")


def frame(part):
    assert len(part["source_footprint"])==4,part["id"]
    return [ground(p) for p in part["source_footprint"]]


def front_edge(part,edge=None):
    poly = part["polygon"]
    if edge is None:
        # Authored quadrilaterals use raw[0]..raw[3] for the long south face.
        if len(part["source_footprint"])==4:
            a,b = ground(part["source_footprint"][0]),ground(part["source_footprint"][3])
            return a,b
        edge = max(range(len(poly)),key=lambda i:(Vector(poly[(i+1)%len(poly)])-Vector(poly[i])).length)
    return Vector(poly[edge]),Vector(poly[(edge+1)%len(poly)])


def roof(mesh,poly,h,rise,kind):
    mapped = {"shallow_gray":"gable_gray","gable_dark":"gable_blue"}.get(kind,kind)
    start = len(mesh.colors)
    geo.pitched_roof(mesh,poly,h,rise,mapped)
    if kind=="gable_dark":
        lookup = {"roof_blue":"roof_dark","roof_blue_light":"roof_dark_highlight","roof_blue_dark":"roof_dark"}
        mesh.colors[start:] = [lookup.get(c,c) for c in mesh.colors[start:]]


def facade(col,part,parts,spec):
    style = part["facade"]
    if style=="none":
        return
    mesh = Mesh(part["id"]+"_Authored_Facade",col,True)
    h,floors,poly = part["height"],part["floors"],part["polygon"]
    fh = h/floors
    long_length = max((Vector(poly[(i+1)%len(poly)])-Vector(a)).length for i,a in enumerate(poly))
    for index,a in enumerate(poly):
        b = poly[(index+1)%len(poly)]
        length = (Vector(b)-Vector(a)).length
        if length<.2:
            continue
        if style=="sports_clerestory":
            count = max(3,round(length/2.5))
            for j in range(count):
                meshlib.wall_box(mesh,a,b,(j+.5)/count,h*.78,length/count*.73,h*.22,.16,"glass_shadow",.14)
            meshlib.wall_box(mesh,a,b,.5,h*.65,length,.23,.25,"white",.12)
            continue
        if style=="hall_ribbon":
            for level in range(2):
                z = h*(.28+.36*level)
                meshlib.wall_box(mesh,a,b,.5,z,length*.97,h*.17,.17,"glass_shadow",.16)
                meshlib.wall_box(mesh,a,b,.5,z-h*.12,length,.22,.35,"white",.12)
            for j in range(max(2,round(length/4))):
                meshlib.wall_box(mesh,a,b,(j+.5)/max(2,round(length/4)),h*.47,.16,h*.75,.25,"white",.25)
            continue
        if style=="colonnade":
            # Upper enclosure, visibly open low arcade, no opaque ground box.
            count = max(3,round(length/4.0))
            for j in range(count+1):
                meshlib.wall_box(mesh,a,b,j/count,h*.28,.55,h*.56,.75,"white",.25)
            meshlib.wall_box(mesh,a,b,.5,h*.57,length,.55,.9,"white",.18)
            continue
        if "balcony_bays" in spec and length>long_length*.7:
            bays = spec["balcony_bays"]["count"]
        else:
            reference_bays = part.get("window_bays",max(4,round(long_length/3.3)))
            bays = max(2,round(reference_bays*length/long_length))
        corridor = style=="school_corridor"
        banded = style in ("long_glazed_bands","peach_bands","school_corridor")
        grid = style in ("library_grid","teaching_grid","management_grid","lab_piers")
        glass = "green_glass" if style=="green_window_piers" else "glass"
        for level in range(floors):
            z = fh*(level+.56)
            for j in range(bays):
                u = (j+.5)/bays
                if not geo.exposed_at_height(a,b,part,parts,u,z):
                    continue
                width = length/bays*(.86 if banded else .66)
                wh = fh*(.57 if not corridor else .65)
                if index==len(poly)-1 and level==0 and abs(u-.5)<.7/bays:
                    continue
                meshlib.wall_box(mesh,a,b,u,z,width+.20,wh+.20,.13,"white",.07)
                meshlib.wall_box(mesh,a,b,u,z,width,wh,.16,glass,.16)
                meshlib.wall_box(mesh,a,b,u,z,.09,wh,.18,"white",.27)
                if grid or style=="white_vertical_windows":
                    meshlib.wall_box(mesh,a,b,u,z,width,.085,.18,"white",.26)
                if corridor:
                    meshlib.wall_box(mesh,a,b,u,level*fh+.50,length/bays,.43,.6,"white",.30)
                    meshlib.wall_box(mesh,a,b,j/bays,z,.32,fh,.6,part["wall"],.3)
                elif style=="residential_cream":
                    meshlib.wall_box(mesh,a,b,u,z-wh*.45,width+.25,.28,.75,"white",.3)
                elif style=="peach_bands":
                    meshlib.wall_box(mesh,a,b,u,level*fh+.32,length/bays,.65,.20,"white",.13)
                elif style=="long_glazed_bands":
                    meshlib.wall_box(mesh,a,b,u,level*fh+.25,length/bays,.42,.30,"white",.17)
                else:
                    meshlib.wall_box(mesh,a,b,u,z-wh*.5-.1,width+.25,.15,.35,"trim",.15)
            if style in ("lab_piers","management_grid","green_window_piers","humanities_piers"):
                for j in range(bays+1):
                    if geo.exposed_at_height(a,b,part,parts,j/bays,z):
                        meshlib.wall_box(mesh,a,b,j/bays,z,.50,fh,.27,"white",.18)
        if geo.exposed_at_height(a,b,part,parts,.5,.25):
            meshlib.wall_box(mesh,a,b,.5,.24,length,.48,.25,"roof_dark",.08)
        if geo.exposed_at_height(a,b,part,parts,.5,h-.15):
            meshlib.wall_box(mesh,a,b,.5,h-.18,length,.36,.30,"white",.12)
    # Standard 2.4-unit human-scaled doors; facade portals may be taller but
    # they surround these doors instead of implying giant inhabitants.
    a,b = front_edge(part)
    meshlib.wall_box(mesh,a,b,.5,1.2,2.4,2.4,.18,"glass_shadow",.20)
    meshlib.wall_box(mesh,a,b,.5,1.2,.10,2.4,.23,"white",.26)
    mesh.finish()


def gym_roof(mesh,part,cfg):
    f = frame(part)
    h,peak,rise = part["height"],cfg["ridge_u"],cfg["rise"]
    def p(u,v):
        return geo.q4(f,u,v,h+rise*(u/peak if u<=peak else (1-u)/(1-peak)))
    for left,right,color in [(0,peak,cfg["orange_side"]),(peak,1,cfg["gray_side"])]:
        mesh.face([p(left,0),p(right,0),p(right,1),p(left,1)],color)
        n = max(6,round((Vector(f[3])-Vector(f[0])).length*(right-left)/1.3))
        for j in range(1,n):
            u = left+(right-left)*j/n
            beam(mesh,p(u,0),p(u,1),.06,"roof_orange" if color=="roof_orange" else "roof")
    for v in (0,1):
        mesh.face([p(0,v),p(peak,v),p(1,v)],"roof_orange")
        beam(mesh,p(0,v),p(peak,v),.22,"roof_orange")
        beam(mesh,p(peak,v),p(1,v),.22,"roof_orange")
    for u in (0,1):
        beam(mesh,p(u,0),p(u,1),.22,"roof_orange")


def make_shells(col,parts,spec):
    objects = {}
    for part in parts:
        poly,h = part["polygon"],part["height"]
        if part["roof"] in ("open_basin","terraced_canopy"):
            continue
        body = Mesh(part["id"]+"_Wall_Shell",col,True)
        bottom = h*.58 if part["facade"]=="colonnade" else 0
        body.prism(poly,bottom,h,part["wall"],"roof_light")
        shell = body.finish()
        r = Mesh(part["id"]+"_Roof_And_Parapet",col,True)
        if part["roof"]=="flat":
            r.prism(poly,h,h+.15,"roof_light")
            for j,a in enumerate(poly):
                b = poly[(j+1)%len(poly)]
                if geo.exposed_at_height(a,b,part,parts,.5,h+.2):
                    meshlib.wall_box(r,a,b,.5,h+.30,(Vector(b)-Vector(a)).length+.1,.45,.38,"white",.03)
        elif part["roof"]=="gym_asymmetric":
            gym_roof(r,part,spec["gym_roof"])
        else:
            roof(r,poly,h,part["roof_rise"],part["roof"])
        roof_obj = r.finish()
        facade(col,part,parts,spec)
        objects[part["id"]] = [shell,roof_obj]
    return objects


def void_polygon(cfg,part):
    if cfg["shape"]=="raw":
        return geo.ccw([ground(p) for p in cfg["raw_polygon"]])
    f = frame(part)
    if cfg["shape"]=="rect":
        return geo.rect_on_frame(f,cfg["uv_rect"])
    u0,v0,u1,v1 = cfg["uv_rect"]
    # Capsule's cap radius is expressed in the same roof frame as its plan.
    du = min((u1-u0)*.24,(v1-v0)*.30)
    mid = (v0+v1)/2
    uv = []
    for side,center,start in [(0,u1-du,-math.pi/2),(1,u0+du,math.pi/2)]:
        for j in range(13):
            angle = start+j*math.pi/12
            uv.append((center+du*math.cos(angle),mid+(v1-v0)/2*math.sin(angle)))
    return geo.ccw([geo.q4(f,u,v,0) for u,v in uv])


def cut_voids(col,parts,spec,objects):
    if not spec.get("voids"):
        return
    detail = Mesh(spec["id"]+"_Lightwell_InnerWalls_Ledges",col,True)
    for index,cfg in enumerate(spec["voids"]):
        part = parts[cfg["part"]]
        poly = void_polygon(cfg,part)
        h = part["height"]
        bottom = max(.35,h-cfg["depth_floors"]*h/part["floors"])
        cutter_mesh = Mesh(spec["id"]+"_Temporary_Courtyard_Cutter_"+str(index),col)
        cutter_mesh.prism(poly,bottom,h+20,"roof_dark")
        cutter = cutter_mesh.finish()
        meshlib.ASSET_OBJECTS.remove(cutter)
        for obj in objects[part["id"]]:
            bpy.context.view_layer.objects.active = obj
            modifier = obj.modifiers.new("Authored_Real_Lightwell","BOOLEAN")
            modifier.operation = "DIFFERENCE"
            modifier.solver = "EXACT"
            modifier.object = cutter
            bpy.ops.object.modifier_apply(modifier=modifier.name)
        bpy.data.objects.remove(cutter,do_unlink=True)
        detail.face([(x,y,bottom+.025) for x,y in poly],"roof_dark")
        inner = list(reversed(poly))
        for j,a in enumerate(inner):
            b = inner[(j+1)%len(inner)]
            length = (Vector(b)-Vector(a)).length
            meshlib.wall_box(detail,a,b,.5,h+.2,length+.02,.3,.30,"white",.02)
            for floor in range(1,max(2,math.ceil(cfg["depth_floors"]))):
                z = bottom+(h-bottom)*floor/max(2,math.ceil(cfg["depth_floors"]))
                meshlib.wall_box(detail,a,b,.5,z,length*.93,.8,.10,"glass_shadow",.055)
                meshlib.wall_box(detail,a,b,.5,z-.55,length,.15,.18,"white",.08)
        part.setdefault("roof_voids",[]).append({"polygon":poly,"bottom":bottom,"open_to_roof":True})
    detail.finish()


def add_room(mesh,part,cfg):
    f = frame(part)
    poly = geo.rect_on_frame(f,cfg["uv_rect"])
    base = part["height"]+part["roof_rise"]*.8+.15
    top = base+cfg["height"]
    mesh.prism(poly,base,top,cfg.get("color","orange"),"roof_light")
    if "roof" in cfg:
        roof(mesh,poly,top,cfg.get("rise",.9),cfg["roof"])
    else:
        for j,a in enumerate(poly):
            b = poly[(j+1)%len(poly)]
            meshlib.wall_box(mesh,a,b,.5,top+.07,(Vector(b)-Vector(a)).length+.2,.2,.3,"white",.02)
    for j,a in enumerate(poly):
        b = poly[(j+1)%len(poly)]
        if (Vector(b)-Vector(a)).length>3.5:
            meshlib.wall_box(mesh,a,b,.5,base+cfg["height"]*.55,1.0,min(1.2,cfg["height"]*.5),.13,"glass",.12)


def dome(mesh,center,radius,rise,base,rings=6,segments=18,geodesic=False):
    cx,cy = center
    ring_points = []
    for j in range(rings):
        theta = (j/rings)*math.pi/2
        phase = (j%2)*math.pi/segments
        ring_points.append([Vector((cx+radius*math.cos(theta)*math.cos(i*math.tau/segments+phase),
                                    cy+radius*math.cos(theta)*math.sin(i*math.tau/segments+phase),
                                    base+rise*math.sin(theta))) for i in range(segments)])
    for j in range(rings-1):
        for i in range(segments):
            n = (i+1)%segments
            a,b,c,d = ring_points[j][i],ring_points[j][n],ring_points[j+1][n],ring_points[j+1][i]
            mesh.face([a,b,d],"glass_shadow" if geodesic else "white")
            mesh.face([b,c,d],"glass" if geodesic else "roof_light")
            if geodesic:
                for first,second in ((a,b),(a,d),(b,d)):
                    beam(mesh,first,second,.085,"white")
    top = Vector((cx,cy,base+rise))
    for i,a in enumerate(ring_points[-1]):
        b = ring_points[-1][(i+1)%segments]
        mesh.face([a,b,top],"glass_shadow" if geodesic else "white")
        if geodesic:
            beam(mesh,a,b,.085,"white")
            beam(mesh,a,top,.085,"white")
    for i,a in enumerate(ring_points[0]):
        b = ring_points[0][(i+1)%segments]
        beam(mesh,a,b,.23,"white")


def balcony_bays(mesh,part,cfg,peach=False):
    a,b = front_edge(part)
    h,fh = part["height"],part["height"]/part["floors"]
    n = cfg["count"]
    length = (b-a).length
    for j in range(n):
        u = (j+.5)/n
        width = length/n*cfg["width_fraction"]
        for level in range(part["floors"]):
            z = (level+.53)*fh
            meshlib.wall_box(mesh,a,b,u,z,width,fh*.65,cfg["depth"],"white",cfg["depth"]*.45)
            meshlib.wall_box(mesh,a,b,u,z+.15,width*.78,fh*.39,.12,"glass_light",cfg["depth"]+.04)
            meshlib.wall_box(mesh,a,b,u,z+.15,.11,fh*.43,.2,"white",cfg["depth"]+.1)
            if peach:
                meshlib.wall_box(mesh,a,b,u,z-fh*.29,width,fh*.25,.2,"peach",cfg["depth"]+.06)
        if j in cfg.get("stair_bays",[]):
            meshlib.wall_box(mesh,a,b,u,h/2,width*.26,h+.4,.3,"cream",cfg["depth"]+.15)


def add_details(col,parts,spec):
    mesh = Mesh(spec["id"]+"_Distinct_Roof_Entrance_And_Facade_Details",col,True)
    for cfg in spec.get("roof_rooms",[]):
        add_room(mesh,parts[cfg["part"]],cfg)
    for cfg in spec.get("roof_bridges",[]):
        add_room(mesh,parts[cfg["part"]],cfg)
    if "dome" in spec:
        cfg = spec["dome"]
        part = parts[cfg["part"]]
        center = geo.q4(frame(part),*cfg["uv_center"],0)
        dome(mesh,(center.x,center.y),cfg["radius"],cfg["rise"],part["height"]+.2,cfg["rings"],cfg["segments"],True)
    if "entrance" in spec:
        cfg = spec["entrance"]
        part = parts[cfg["part"]]
        a,b = front_edge(part)
        u,w,h = cfg["u"],cfg["width"],cfg["height"]
        meshlib.wall_box(mesh,a,b,u,h/2,w,h,.35,cfg["color"],.27)
        meshlib.wall_box(mesh,a,b,u,1.2,min(w*.65,4.2),2.4,.15,"glass_shadow",.54)
        for side in (-1,1):
            meshlib.wall_box(mesh,a,b,u+side*w*.5/(b-a).length,h/2,.48,h,.7,"white",.40)
        meshlib.wall_box(mesh,a,b,u,h+.1,w+.7,.30,1.2,"white",.43)
        if "porch_columns" in spec:
            for j in range(spec["porch_columns"]):
                meshlib.wall_box(mesh,a,b,u+(j/(spec["porch_columns"]-1)-.5)*w/(b-a).length,h/2,.55,h,.55,"white",2.2)
            meshlib.wall_box(mesh,a,b,u,h+.3,w+1,.40,3.3,"white",1.3)
    if "piers" in spec:
        cfg = spec["piers"]
        for part in parts:
            a,b = front_edge(part)
            for j in range(cfg["count"]+1):
                if geo.exposed_at_height(a,b,part,parts,j/cfg["count"],part["height"]*.5):
                    meshlib.wall_box(mesh,a,b,j/cfg["count"],part["height"]*.5,cfg["width"],part["height"],.3,cfg["color"],.30)
    if "balcony_bays" in spec:
        balcony_bays(mesh,parts[0],spec["balcony_bays"])
    if "bay_oriels" in spec:
        balcony_bays(mesh,parts[0],spec["bay_oriels"],True)
    if "roof_steps" in spec:
        cfg = spec["roof_steps"]
        part = parts[cfg["part"]]
        for u in cfg["positions"]:
            room_cfg = {"uv_rect":[u-cfg["width"]/2,.71,u+cfg["width"]/2,.99],"height":cfg["height"],"color":"white"}
            add_room(mesh,part,room_cfg)
    if "facade_panel" in spec:
        cfg = spec["facade_panel"]
        part = parts[cfg["part"]]
        a,b = front_edge(part)
        h = part["height"]*cfg["height_fraction"]
        meshlib.wall_box(mesh,a,b,cfg["u"],h/2,cfg["width"],h,.30,cfg["color"],.38)
        if spec["family"]=="software_glazed_stair":
            for floor in range(part["floors"]):
                for offset in (-.22,.22):
                    meshlib.wall_box(mesh,a,b,cfg["u"]+offset*cfg["width"]/(b-a).length,(floor+.6)*h/part["floors"],.85,1.2,.15,"glass_light",.60)
    if "stair_glazing" in spec:
        cfg = spec["stair_glazing"]
        part = parts[cfg["part"]]
        a,b = front_edge(part,cfg["edge"])
        h = part["height"]*cfg["height_fraction"]
        meshlib.wall_box(mesh,a,b,.5,h/2,cfg["width"],h,.30,"glass_shadow",.34)
        for floor in range(part["floors"]):
            meshlib.wall_box(mesh,a,b,.5,(floor+.9)*h/part["floors"],cfg["width"],.14,.4,"white",.52)
    if "canopy" in spec:
        cfg = spec["canopy"]
        a,b = front_edge(parts[cfg["part"]])
        meshlib.wall_box(mesh,a,b,cfg["u"],cfg["height"],cfg["width"],.22,cfg["depth"],cfg["color"],cfg["depth"]*.5)
        for side in (-1,1):
            meshlib.wall_box(mesh,a,b,cfg["u"]+side*cfg["width"]*.45/(b-a).length,cfg["height"]/2,.25,cfg["height"],.25,"white",cfg["depth"]*.85)
    if "skylight" in spec:
        cfg = spec["skylight"]
        part = parts[cfg["part"]]
        poly = geo.ccw([ground(p) for p in cfg["raw_polygon"]])
        mesh.prism(poly,part["height"]+.16,part["height"]+.65,"white","glass_shadow")
        roof(mesh,poly,part["height"]+.65,cfg["rise"],"gable_dark")
    for cfg in spec.get("roof_equipment",[]):
        p = ground(cfg["raw_center"])
        h = parts[0]["height"]+.16
        mesh.box((p.x,p.y,h+cfg["size"][2]/2),cfg["size"],cfg["color"])
    if "end_balconies" in spec:
        cfg = spec["end_balconies"]
        part = parts[cfg["part"]]
        a,b = front_edge(part,cfg["edge"])
        for floor in range(part["floors"]):
            z = part["height"]*(floor+.15)/part["floors"]
            meshlib.wall_box(mesh,a,b,.5,z,cfg["width"],.35,cfg["depth"]+1,"white",cfg["depth"]*.5)
            meshlib.wall_box(mesh,a,b,.5,z+.6,cfg["width"],.14,.15,"white",cfg["depth"]+1)
    if "observatory" in spec:
        cfg = spec["observatory"]
        part = parts[cfg["part"]]
        add_room(mesh,part,dict(cfg,color="orange"))
        rect = cfg["uv_rect"]
        p = geo.q4(frame(part),(rect[0]+rect[2])/2,(rect[1]+rect[3])/2,0)
        dome(mesh,(p.x,p.y),cfg["dome_radius"],cfg["dome_rise"],part["height"]+.15+cfg["height"],7,24,False)
    mesh.finish()


def sports_facility(col,parts,spec):
    basin,stand = parts
    first,second = frame(basin),frame(stand)
    mesh = Mesh(spec["id"]+"_Recessed_Basin_Ledges_And_Terraces",col,True)
    # The oblique reference has a recessed gray rectangle, not occupied boxes.
    inner = geo.rect_on_frame(first,[.12,.08,.90,.92])
    mesh.prism(basin["polygon"],0,.30,"white","basin_dark")
    mesh.prism(inner,.30,.40,"basin")
    for rect in ([0,0,.12,1],[.90,0,1,1],[.12,0,.90,.08],[.12,.92,.90,1]):
        mesh.prism(geo.rect_on_frame(first,rect),.30,basin["height"],"white","roof_light")
    for j in range(4):
        u = .11-j*.022
        mesh.prism(geo.rect_on_frame(first,[u,.06,u+.018,.94]),basin["height"],basin["height"]+(j+1)*.30,"white","roof_light")
    steps = spec["terrace_steps"]
    for j in range(steps):
        u0,u1 = j/steps,(j+1)/steps
        mesh.prism(geo.rect_on_frame(second,[u0,0,u1,1]),0,stand["height"]*(j+1)/steps,"white","roof_light")
    mesh.finish()
    roof_mesh = Mesh(spec["id"]+"_White_Tensile_Canopy_And_Frame",col,True)
    bays = spec["canopy_bays"]
    height = stand["height"]+3.7
    for j in range(bays):
        v0,v1 = j/bays,(j+1)/bays
        a = geo.q4(second,.25,v0,height)
        b = geo.q4(second,.95,v0,height-.3)
        c = geo.q4(second,.95,v1,height-.3)
        d = geo.q4(second,.25,v1,height)
        peak = geo.q4(second,.65,(v0+v1)/2,height+1.0)
        for x,y in ((a,b),(b,c),(c,d),(d,a)):
            roof_mesh.face([x,y,peak],"white")
            beam(roof_mesh,x,y,.12,"steel")
        column = geo.q4(second,.88,v0,height-.3)
        bottom = Vector((column.x,column.y,stand["height"]*.88))
        beam(roof_mesh,bottom,column,.24,"white")
    roof_mesh.finish()


def resolve_parts(record,spec,factor):
    parts = []
    for cfg in spec["parts"]:
        raw = copy.deepcopy(record["parts"][cfg["source_part"]])
        raw.update(cfg)
        floors = raw["floors"]
        h = raw.get("height_overview",floors*31/factor)*UNIT/UP.z
        wallname = spec["id"]+"_wall_"+str(cfg["source_part"])
        color = raw.get("wall_color",record.get("wall_color","#c8a07f"))
        meshlib.material(wallname,color)
        parts.append({"id":spec["id"]+"__"+cfg["id"],"building_id":spec["id"],
                      "source_footprint":raw["footprint"],"polygon":geo.ccw([ground(p) for p in raw["footprint"]]),
                      "height":h,"floors":floors,"roof":cfg["roof"],
                      "roof_rise":cfg.get("roof_rise_overview",0)*UNIT/UP.z,
                      "facade":cfg.get("facade",spec["facade"]),"wall":wallname,
                      "window_bays":raw.get("windows",max(4,round((ground(raw["footprint"][-1])-ground(raw["footprint"][0])).length/3.6)))})
    return parts


def validate(expected_ids,count):
    return geo.validate_open_scene(expected_ids,count)


def reference_camera(scene,raw_bounds,pixels_per_unit=1):
    """Exact overview-coordinate camera; XY trace and reference crop coincide."""
    x0,y0,x1,y1 = raw_bounds
    width,height = x1-x0,y1-y0
    camera = scene.camera
    target = RIGHT*((x0+x1)/2-ORIGIN.x)*UNIT-UP*((y0+y1)/2-ORIGIN.y)*UNIT
    camera.location = target+VIEW*1000
    camera.rotation_euler = (-VIEW).to_track_quat("-Z","Y").to_euler()
    # Blender's AUTO sensor fit uses the longer image dimension for orthoscale.
    # Portrait tower crops otherwise lose the roof despite correct bounds.
    camera.data.ortho_scale = max(width,height)*UNIT
    scene.render.resolution_x = round(width*pixels_per_unit)
    scene.render.resolution_y = round(height*pixels_per_unit)


def review_sources():
    """Read-only .blend audit/render, usable after integration without rebuilding."""
    runtime = json.loads(RUNTIME.read_text(encoding="utf-8"))
    report = json.loads((OUT/"build_report.json").read_text(encoding="utf-8"))
    folder = OUT/"review"
    folder.mkdir(exist_ok=True)
    renders = []
    for record in runtime["buildings"]:
        if record["clone_of"]:
            continue
        bpy.ops.wm.open_mainfile(filepath=str(ROOT/record["blend"]),load_ui=False)
        validate([record["id"]],record["mesh_objects"])
        scene = bpy.context.scene
        path = folder/(record["id"]+".png")
        geo.setup_render(scene,path,(700,500))
        points = [obj.matrix_world@Vector(p) for obj in scene.objects if obj.type=="MESH" for p in obj.bound_box]
        xx = [p.dot(RIGHT)/UNIT+ORIGIN.x for p in points]
        yy = [-p.dot(UP)/UNIT+ORIGIN.y for p in points]
        raw_bounds = [math.floor(min(xx)-7),math.floor(min(yy)-7),math.ceil(max(xx)+7),math.ceil(max(yy)+7)]
        reference_camera(scene,raw_bounds,4)
        bpy.ops.render.render(write_still=True)
        renders.append({"id":record["id"],"image":rel(path),"reference_crop_overview":raw_bounds,"pixels_per_overview_pixel":4})
    bpy.ops.wm.open_mainfile(filepath=str(ROOT/runtime["group_blend"]),load_ui=False)
    scene = bpy.context.scene
    scene.render.filepath = str(folder/"south_same_reference_coordinates.png")
    reference_camera(scene,[0,0,1280,760],1)
    bpy.ops.render.render(write_still=True)
    report["same_coordinate_review"] = {"camera_view":list(VIEW),"origin":list(ORIGIN),"unit":UNIT,
                                          "group":rel(folder/"south_same_reference_coordinates.png"),"individual":renders,
                                          "note":"Blender renders, not Godot editor screenshots. Compare these model crops with the stored official oblique reference at the listed overview bounds."}
    report["status"] = "blender_source_audit_passed_same_coordinate_renders_available_godot_pending"
    write_json(OUT/"build_report.json",report)
    print("SOUTH_SAME_COORDINATE_REVIEWS",len(renders))


def run():
    data = json.loads(AUTHORED.read_text(encoding="utf-8"))
    specs = data["buildings"]
    original = json.loads((ROOT/data["source_geometry"]).read_text(encoding="utf-8"))
    originals = {b["id"]:b for b in original["buildings"]}
    unique = [b for b in specs if "clone_of" not in b]
    assert len(specs)==28 and len(unique)==22
    assert {b["id"] for b in specs}==set(originals)
    source_files = [SOURCE/(s["id"]+".blend") for s in unique]+[SOURCE/"south_buildings_group.blend"]
    meshlib.protect_hand_edits(OUT/"build_report.json",source_files)
    OUT.mkdir(parents=True,exist_ok=True)
    SOURCE.mkdir(parents=True,exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    meshlib.ASSET_OBJECTS.clear()
    meshlib.BUILDING_OBJECTS.clear()
    meshlib.MATERIALS.clear()
    for name,color in PALETTE.items():
        meshlib.material(name,color)
    inventory = json.loads((ROOT/"data/reconstruction/campus_inventory.json").read_text(encoding="utf-8"))
    campus = next(c for c in inventory["regions"] if c["id"]=="south")
    factor = campus["units_per_pixel"]/min(1280/campus["width"],760/campus["height"])
    collections,part_groups,records = {},{},[]
    for spec in specs:
        bid = spec["id"]
        old = originals[bid]
        col = meshlib.collection(bid+"_Independent_Editable_Architecture")
        collections[bid] = col
        if "clone_of" in spec:
            proto = spec["clone_of"]
            assert old["clone_of"]==proto and old["offset"]==spec["offset"]
            assert old["reuse_kind"]=="dormitory"
            delta = ground(ORIGIN+Vector(spec["offset"]))
            for original_obj in collections[proto].objects:
                obj = original_obj.copy()
                obj.data = original_obj.data
                obj.name = obj.name.replace(proto,bid)
                obj.location += Vector((delta.x,delta.y,0))
                obj["building_id"] = bid
                obj["clone_of"] = proto
                obj["reuse_kind"] = "dormitory"
                col.objects.link(obj)
                meshlib.ASSET_OBJECTS.append(obj)
            parts = copy.deepcopy(part_groups[proto])
            for p in parts:
                p["id"] = p["id"].replace(proto,bid)
                p["building_id"] = bid
                p["polygon"] = [[v[0]+delta.x,v[1]+delta.y] for v in p["polygon"]]
                p["source_footprint"] = [[v[0]+spec["offset"][0],v[1]+spec["offset"][1]] for v in p["source_footprint"]]
            sourcepath = SOURCE/(proto+".blend")
        else:
            parts = resolve_parts(old,spec,factor)
            objects = make_shells(col,parts,spec)
            cut_voids(col,parts,spec,objects)
            if spec["family"]=="recessed_sports_facility":
                sports_facility(col,parts,spec)
            else:
                add_details(col,parts,spec)
            for obj in col.objects:
                obj["building_id"] = bid
                obj["authored_family"] = spec["family"]
                obj["accuracy"] = "Official oblique drawing interpretation, not a survey"
                obj["reference"] = data["source_reference"]
            sourcepath = SOURCE/(bid+".blend")
            independent = bpy.data.scenes.new(bid+"_EditableScene")
            independent.collection.children.link(col)
            independent["building_id"] = bid
            independent["source_reference"] = data["source_reference"]
            bpy.data.libraries.write(str(sourcepath),{independent},fake_user=True)
            bpy.data.scenes.remove(independent)
        part_groups[bid] = parts
        meshlib.export(list(col.objects),OUT/(bid+".glb"))
        records.append({"id":bid,"label":old["label"],"blend":rel(sourcepath),"glb":rel(OUT/(bid+".glb")),
                        "mesh_objects":len(col.objects),"clone_of":spec.get("clone_of"),
                        "reuse_kind":spec.get("reuse_kind","none"),
                        "reuse_evidence":old.get("reuse_evidence","independent design; no prototype reuse"),
                        "offset_overview":spec.get("offset",[0,0]),
                        "reference_status":"visible architecture interpreted; back facades and dimensions unverified"})
    all_parts = [p for spec in specs for p in part_groups[spec["id"]]]
    meshcount = len(meshlib.ASSET_OBJECTS)
    meshlib.export(meshlib.ASSET_OBJECTS,OUT/"south_buildings_group.glb")
    scene = bpy.context.scene
    scene["accuracy"] = "Not surveyed; see authored fidelity notes"
    scene["authored_parameters"] = rel(AUTHORED)
    geo.setup_render(scene,OUT/"south_buildings_review.png",(1600,1000))
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/"south_buildings_group.blend"))
    bpy.ops.render.render(write_still=True)
    checks = {}
    for record in records:
        if record["clone_of"]:
            continue
        path = ROOT/record["blend"]
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        geo.frame_view(bpy.context.scene)
        bpy.ops.wm.save_as_mainfile(filepath=str(path))
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        checks[record["id"]] = validate([record["id"]],record["mesh_objects"])
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE/"south_buildings_group.blend"),load_ui=False)
    checks["south_buildings_group"] = validate([s["id"] for s in specs],meshcount)
    for spec in specs:
        if "clone_of" not in spec:
            continue
        proto = {obj.data.name:obj for obj in bpy.context.scene.objects if obj.type=="MESH" and obj.get("building_id")==spec["clone_of"]}
        instances = [obj for obj in bpy.context.scene.objects if obj.type=="MESH" and obj.get("building_id")==spec["id"]]
        delta = ground(ORIGIN+Vector(spec["offset"]))
        assert len(instances)==len(proto)
        for obj in instances:
            original_obj = proto[obj.data.name]
            assert obj.data is original_obj.data
            assert (obj.location-original_obj.location-Vector((delta.x,delta.y,0))).length<1e-4
        checks[spec["id"]] = {"shared_mesh_prototype":spec["clone_of"],"translation_only":True,"mesh_objects":len(instances)}
    points = [p for part in all_parts for p in part["polygon"]]
    bounds = [min(p[0] for p in points),min(p[1] for p in points),max(p[0] for p in points),max(p[1] for p in points)]
    runtime = {"schema_version":1,"id":"south_buildings","label":data["label"],
               "source_reference":data["source_reference"],"accuracy":data["fidelity_gaps"],
               "projection":{"origin":list(ORIGIN),"unit":UNIT,"view":list(VIEW),"right":list(RIGHT),"up":list(UP)},
               "floor_height":31/factor*UNIT/UP.z,"legacy_height_factor":factor,
               "buildings":records,"parts":all_parts,"trees":[],"bounds":bounds,
               "group_glb":rel(OUT/"south_buildings_group.glb"),"group_blend":rel(SOURCE/"south_buildings_group.blend"),
               "spawn":[0,0],"entrance":[0,0],"entrance_label":"南区独立建筑"}
    write_json(RUNTIME,runtime)
    report = {"blender_version":bpy.app.version_string,"building_instances":len(specs),"unique_buildings":len(unique),
              "residential_copies":len(specs)-len(unique),"buildings":records,"all_mesh_objects":meshcount,
              "collision_parts":len(all_parts),"actual_roof_voids":sum(len(p.get("roof_voids",[])) for p in all_parts),
              "image_textures":0,"source_validation":checks,"generated_sources":meshlib.source_hashes(source_files),
              "review_image":rel(OUT/"south_buildings_review.png"),"source_reference":data["source_reference"],
              "fidelity_gaps":data["fidelity_gaps"],"status":"blender_sources_verified_pending_visual_review_and_godot_integration"}
    write_json(OUT/"build_report.json",report)
    print("SOUTH_BUILDINGS_COMPLETE",json.dumps({"instances":len(specs),"unique":len(unique),"clones":len(specs)-len(unique),"meshes":meshcount,"parts":len(all_parts),"normal_source_audit":"passed"}))


if __name__=="__main__":
    if "--review-only" in sys.argv:
        review_sources()
    else:
        run()
