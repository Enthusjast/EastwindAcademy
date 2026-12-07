"""Editable middle-campus architecture, using the sports halls' exact projection.

Run in Blender background. Authored parameters are separate from this assembler.
No map image is used as a texture. Eight distinct sources and three explicitly
approved residential translations make eleven building instances. Existing live
map data and the three sports sources are deliberately not touched.
"""
import copy
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.geometry import tessellate_polygon

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as meshlib
from build_middle_sports import ground, VIEW, RIGHT, UP, UNIT, ORIGIN, beam

ROOT = Path(__file__).resolve().parents[2]
AUTHORED = ROOT / "data/blender_models/middle_academic_authored.json"
OUT = ROOT / "assets/blender_campus/middle_academic"
SOURCE = ROOT / "art/blender/middle_academic"
RUNTIME = ROOT / "data/blender_models/middle_academic.json"
Mesh = meshlib.Mesh
PALETTE = {
    "cream": "#d3bb86", "office_wall": "#d5d4bc", "white_wall": "#c3d2cf",
    "white": "#e0dfca", "trim": "#e7dcc0", "orange_brick": "#c27e50",
    "orange_band": "#ba754b", "red_brick": "#b65d43", "red_light": "#be664c",
    "red_mid": "#b9644a", "red_dark": "#914b3a", "brick_highlight": "#ca8662",
    "roof": "#b5bfb8", "roof_light": "#d8d9c5", "roof_dark": "#8c9891",
    "roof_red": "#b96849", "roof_red_light": "#c98156", "roof_red_dark": "#975740",
    "roof_blue": "#607b86", "roof_blue_light": "#81939a", "roof_blue_dark": "#476273",
    "glass": "#426370", "glass_light": "#6e9296", "glass_shadow": "#314d5a",
    "glass_blue": "#416578", "steel": "#858f84", "solar": "#507c82",
    "solar_light": "#87a9a1", "wood": "#77553d"
}


def ccw(poly):
    points = [list(p)[:2] for p in poly]
    area = sum(a[0]*points[(i+1)%len(points)][1]-points[(i+1)%len(points)][0]*a[1]
               for i,a in enumerate(points))
    if area < 0:
        points.reverse()
    return points


def q4(poly, u, v, z):
    """Bilinear frame of the original four corners, independent of CCW reversal."""
    a = Vector(poly[0]).lerp(Vector(poly[3]), u)
    b = Vector(poly[1]).lerp(Vector(poly[2]), u)
    p = a.lerp(b, v)
    return Vector((p.x, p.y, z))


def rect_on_frame(poly, rect):
    u0,v0,u1,v1 = rect
    return ccw([q4(poly,u,v,0) for u,v in [(u0,v0),(u1,v0),(u1,v1),(u0,v1)]])


def roof_frame(poly):
    vertices = [Vector(p) for p in poly]
    k = max(range(len(vertices)), key=lambda i:(vertices[(i+1)%len(vertices)]-vertices[i]).length)
    u = (vertices[(k+1)%len(vertices)]-vertices[k]).normalized()
    v = Vector((-u.y,u.x))
    center = sum(vertices,Vector((0,0)))/len(vertices)
    vv = [(p-center).dot(v) for p in vertices]
    return center,u,v,min(vv),max(vv)


def clip_half(poly, center, axis, split, less):
    """Clip a roof into two genuine planar slopes; retain concave wing outline."""
    output = []
    for index,a in enumerate(poly):
        b = poly[(index+1)%len(poly)]
        va = (Vector(a)-center).dot(axis)-split
        vb = (Vector(b)-center).dot(axis)-split
        ain,bin = (va <= 1e-7, vb <= 1e-7) if less else (va >= -1e-7, vb >= -1e-7)
        if ain:
            output.append(Vector(a))
        if ain != bin:
            output.append(Vector(a).lerp(Vector(b), va/(va-vb)))
    return output


def triangle_face(mesh, points, color):
    if len(points) < 3:
        return
    for triangle in tessellate_polygon([points]):
        mesh.face([points[i] if isinstance(i,int) else i for i in triangle], color)


def pitched_roof(mesh, poly, height, rise, kind):
    center,u,v,vmin,vmax = roof_frame(poly)
    mid = (vmin+vmax)/2
    half = max((vmax-vmin)/2, .01)
    colors = {"gable_red": ("roof_red","roof_red_light","roof_red_dark"),
              "gable_blue": ("roof_blue","roof_blue_light","roof_blue_dark"),
              "gable_gray": ("roof","roof_light","roof_dark")}[kind]
    def top(p):
        coordinate = (Vector(p)-center).dot(v)
        return Vector((p[0],p[1],height+rise*(1-abs(coordinate-mid)/half)))
    ridges = []
    for side in (True,False):
        clipped = clip_half(poly,center,v,mid,side)
        triangle_face(mesh,[top(p) for p in clipped],colors[int(side)])
        for p in clipped:
            if abs((p-center).dot(v)-mid) < 1e-4:
                ridges.append(top(p))
    for index,a in enumerate(poly):
        b = poly[(index+1)%len(poly)]
        # Split gable edges at the ridge as well; no floating roof triangle.
        va,vb = (Vector(a)-center).dot(v)-mid,(Vector(b)-center).dot(v)-mid
        edge = [Vector(a)]
        if va*vb < -1e-7:
            edge.append(Vector(a).lerp(Vector(b),va/(va-vb)))
        edge.append(Vector(b))
        for first,second in zip(edge[:-1],edge[1:]):
            mesh.face([(first.x,first.y,height),(second.x,second.y,height),top(second),top(first)],colors[2])
            beam(mesh,top(first),top(second),.22,colors[2])
    if len(ridges) >= 2:
        ridges.sort(key=lambda p:Vector((p.x,p.y)).dot(u))
        beam(mesh,ridges[0],ridges[-1],.25,colors[1])
    # Subtle pitched standing seams / clay ridge strips, all actual mesh rods.
    coords = [(Vector(p)-center).dot(u) for p in poly]
    low,high = min(coords),max(coords)
    count = max(3,round((high-low)/2.1))
    for i in range(1,count):
        x = low+(high-low)*i/count
        endpoints = []
        for j,a in enumerate(poly):
            b = poly[(j+1)%len(poly)]
            aa,bb = (Vector(a)-center).dot(u),(Vector(b)-center).dot(u)
            if min(aa,bb)-1e-7 <= x <= max(aa,bb)+1e-7 and abs(bb-aa) > 1e-7:
                endpoints.append(Vector(a).lerp(Vector(b),(x-aa)/(bb-aa)))
        endpoints.sort(key=lambda p:(p-center).dot(v))
        if len(endpoints) >= 2:
            a,b = endpoints[0],endpoints[-1]
            ridge = center+u*x+v*mid
            beam(mesh,top(a)+Vector((0,0,.04)),top(ridge)+Vector((0,0,.04)),.065,colors[1])
            beam(mesh,top(ridge)+Vector((0,0,.04)),top(b)+Vector((0,0,.04)),.065,colors[1])


def exposed_at_height(a,b,part,parts,u,z):
    a,b = Vector(a),Vector(b)
    d = (b-a).normalized()
    sample = a.lerp(b,u)+Vector((d.y,-d.x))*.09
    return not any(other is not part and other["height"] > z+.02 and
                   meshlib.inside(sample,other["polygon"]) for other in parts)


def facade_mesh(col, part, parts, style, wall):
    pid,poly,h,floors = part["id"],part["polygon"],part["height"],part["floors"]
    mesh = Mesh(pid+"_Windows_Mullions_Sills",col,True)
    floor_h = h/floors
    pitch = {"laboratory":2.65,"residential":3.45,"white_court":2.75,"office":3.8,"hall":3.5,"stair":2.3}.get(style,3.0)
    for edge,a in enumerate(poly):
        b = poly[(edge+1)%len(poly)]
        length = (Vector(b)-Vector(a)).length
        if length < .4:
            continue
        if style == "curtain":
            bays = max(1,round(length/1.55))
            for j in range(bays):
                t = (j+.5)/bays
                meshlib.wall_box(mesh,a,b,t,h*.48,length/bays-.14,h*.78,.13,"glass_light" if j%4==0 else "glass_blue",.08)
                meshlib.wall_box(mesh,a,b,j/bays,h*.52,.12,h*.87,.23,"white",.16)
            meshlib.wall_box(mesh,a,b,.5,.36,length,.72,.25,"roof_dark",.12)
            meshlib.wall_box(mesh,a,b,.5,h*.51,length,.13,.23,"white",.18)
            continue
        bays = max(1,round(length/pitch))
        # The narrow dorm endwalls are predominantly solid brick with a single
        # vertical stair-light stack, not the long balcony facade repeated.
        residential_end = style == "residential" and length < 22
        if residential_end:
            bays = 1 if length < 12 else 2
        for level in range(floors):
            z = level*floor_h+floor_h*.56
            for bay in range(bays):
                u = (bay+.5)/bays
                if not exposed_at_height(a,b,part,parts,u,z):
                    continue
                if level == 0 and edge == len(poly)-1 and abs(u-.5) < 1/bays:
                    continue
                width = min(length/bays*.64, 1.7 if style == "residential" else 2.0)
                wh = floor_h*(.54 if style == "residential" else .62)
                if residential_end:
                    width = min(width,1.3)
                meshlib.wall_box(mesh,a,b,u,z,width+.25,wh+.25,.13,"red_dark" if style == "residential" else "roof_dark",.05)
                meshlib.wall_box(mesh,a,b,u,z,width,wh,.15,"glass_light" if (bay+level)%5==0 else "glass",.14)
                meshlib.wall_box(mesh,a,b,u,z,.085,wh,.2,"white" if style == "white_court" else "trim",.24)
                meshlib.wall_box(mesh,a,b,u,z,width,.075,.2,"trim",.24)
                meshlib.wall_box(mesh,a,b,u,z-wh/2-.12,width+.34,.16,.38,"white" if style == "white_court" else "trim",.19)
                if style == "residential" and not residential_end and bay%3 != 0:
                    meshlib.wall_box(mesh,a,b,u,z-wh*.42,width+.2,.26,.6,"white",.35)
                    # Recessed balcony shade and a separate cooling unit.
                    if bay%3 == 1 and level > 0:
                        meshlib.wall_box(mesh,a,b,u+.19/bays,z-.2,.62,.45,.38,"roof_light",.28)
                if style in ("white_court","laboratory"):
                    meshlib.wall_box(mesh,a,b,bay/bays,z,.14,floor_h,.23,"white",.14)
            if style == "white_court":
                # Orange spandrels are segmented across exposed window bays so
                # an intersecting wing never acquires an outside interior wall.
                for bay in range(bays):
                    u = (bay+.5)/bays
                    if exposed_at_height(a,b,part,parts,u,z):
                        meshlib.wall_box(mesh,a,b,u,level*floor_h+.38,length/bays,.5,.16,"orange_band",.1)
        for bay in range(bays):
            u = (bay+.5)/bays
            if exposed_at_height(a,b,part,parts,u,.3):
                meshlib.wall_box(mesh,a,b,u,.25,length/bays,.5,.25,"roof_dark",.12)
        if exposed_at_height(a,b,part,parts,.5,h-.2):
            meshlib.wall_box(mesh,a,b,.5,h-.18,length,.3,.35,"trim",.08)
        if edge == len(poly)-1 and exposed_at_height(a,b,part,parts,.5,1.2):
            meshlib.wall_box(mesh,a,b,.5,1.2,2.2,2.4,.22,"glass_shadow",.21)
            meshlib.wall_box(mesh,a,b,.5,1.2,.12,2.4,.28,"trim",.28)
            meshlib.wall_box(mesh,a,b,.5,2.58,2.8,.22,.9,"trim",.35)
    mesh.finish()


def body_and_roof(col,parts,spec):
    for part in parts:
        poly,h = part["polygon"],part["height"]
        wall = part.get("wall",spec["wall"])
        body = Mesh(part["id"]+"_Editable_WallMass",col,True)
        body.prism(poly,0,h,wall,"roof")
        body.finish()
        facade_mesh(col,part,parts,part.get("facade",spec["facade"]),wall)
        roof = Mesh(part["id"]+"_Roof_Coping_Seams",col,True)
        if part["roof"] == "flat":
            roof.prism(poly,h,h+.13,"roof")
            for i,a in enumerate(poly):
                b = poly[(i+1)%len(poly)]
                if exposed_at_height(a,b,part,parts,.5,h+.2):
                    meshlib.wall_box(roof,a,b,.5,h+.38,(Vector(b)-Vector(a)).length+.1,.48,.42,"white" if spec["family"]=="blue_pavilion" else "trim",.02)
        else:
            pitched_roof(roof,poly,h,part["roof_rise"],part["roof"])
        roof.finish()


def room(mesh,frame,record,base):
    poly = rect_on_frame(frame,record["uv_rect"])
    h = record["height"]
    mesh.prism(poly,base,base+h,record.get("color","red_brick"),"roof_light")
    for i,a in enumerate(poly):
        b = poly[(i+1)%len(poly)]
        meshlib.wall_box(mesh,a,b,.5,base+h+.08,(Vector(b)-Vector(a)).length+.18,.2,.32,"white",.02)
    return poly


def greenhouse(mesh,frame,record,base):
    poly = rect_on_frame(frame,record["uv_rect"])
    top = base+record["height"]
    mesh.prism(poly,base,top,"solar","solar_light")
    pitched_roof(mesh,poly,top,record["rise"],"gable_blue")
    for i,a in enumerate(poly):
        b = poly[(i+1)%len(poly)]
        count = max(2,round((Vector(b)-Vector(a)).length/1.4))
        for j in range(count+1):
            meshlib.wall_box(mesh,a,b,j/count,(base+top)/2,.09,top-base,.16,"trim",.12)


def solar_array(mesh,frame,record,h):
    u0,v0,u1,v1 = record["uv_rect"]
    cols,rows = record["columns"],record["rows"]
    for row in range(rows):
        for col in range(cols):
            ua = u0+(u1-u0)*(col+.06)/cols
            ub = u0+(u1-u0)*(col+.9)/cols
            va = v0+(v1-v0)*(row+.08)/rows
            vb = v0+(v1-v0)*(row+.82)/rows
            points = [q4(frame,ua,va,h+.22),q4(frame,ub,va,h+.22),
                      q4(frame,ub,vb,h+.9),q4(frame,ua,vb,h+.9)]
            mesh.face(points,"solar")
            for i in range(4):
                beam(mesh,points[i],points[(i+1)%4],.075,"trim")
            beam(mesh,points[0].lerp(points[1],.5),points[3].lerp(points[2],.5),.035,"solar_light")
            for point in (points[2],points[3]):
                beam(mesh,Vector((point.x,point.y,h+.12)),point,.08,"steel")


def add_dorm_details(col,spec,parts,frame):
    h = parts[0]["height"]
    mesh = Mesh(spec["id"]+"_Authored_Roof_Rooms_Solar_Glazing",col,True)
    for record in spec["roof_rooms"]:
        room(mesh,frame,record,h+.14)
    greenhouse(mesh,frame,spec["roof_glazed_plant"],h+.15)
    solar_array(mesh,frame,spec["solar"],h+.15)
    mesh.finish()
    piers = Mesh(spec["id"]+"_Solid_Brick_Stair_Bands",col,True)
    # Explicit long front facade stair bands, not applied to different buildings.
    a,b = frame[0],frame[3]
    for u in spec["endwall_piers"]:
        meshlib.wall_box(piers,a,b,u,h/2,1.5,h,.3,spec["wall"],.12)
        meshlib.wall_box(piers,a,b,u,h-.35,1.8,.7,.45,"white",.2)
    piers.finish()


def annulus(mesh,center,outer,inner,z,height):
    cx,cy = center
    for i in range(32):
        a,b = i*math.tau/32,(i+1)*math.tau/32
        oa,ob = (cx+outer*math.cos(a),cy+outer*math.sin(a)),(cx+outer*math.cos(b),cy+outer*math.sin(b))
        ia,ib = (cx+inner*math.cos(a),cy+inner*math.sin(a)),(cx+inner*math.cos(b),cy+inner*math.sin(b))
        mesh.face([(*oa,z),(*ob,z),(*ob,z+height),(*oa,z+height)],"white")
        mesh.face([(*oa,z+height),(*ob,z+height),(*ib,z+height),(*ia,z+height)],"trim")
        mesh.face([(*ia,z),(*ia,z+height),(*ib,z+height),(*ib,z)],"roof_dark")
        mesh.face([(cx,cy,z+.03),(*ia,z+.03),(*ib,z+.03)],"glass_blue")
    beam(mesh,(cx-inner,cy,z+.1),(cx+inner,cy,z+.1),.1,"white")
    beam(mesh,(cx,cy-inner,z+.1),(cx,cy+inner,z+.1),.1,"white")


def add_unique_details(col,spec,parts,frame):
    family = spec["family"]
    mesh = Mesh(spec["id"]+"_Individually_Authored_Architectural_Features",col,True)
    if family == "laboratory_wings":
        part = parts[0]
        cfg = spec["portal"]
        edge = cfg["edge"]
        a,b = part["polygon"][edge],part["polygon"][(edge+1)%len(part["polygon"])]
        h,w,u = part["height"]*cfg["height_fraction"],cfg["width"],cfg["u"]
        meshlib.wall_box(mesh,a,b,u,h/2,w,h,.32,"glass_shadow",.24)
        for off in (-.5,.5):
            meshlib.wall_box(mesh,a,b,u+off*w/(Vector(b)-Vector(a)).length,h/2,.5,h,.6,"white",.4)
        meshlib.wall_box(mesh,a,b,u,h-.2,w+.45,.45,.6,"white",.4)
        for i in range(1,4):
            meshlib.wall_box(mesh,a,b,u,h*i/4,w,.13,.5,"white",.43)
        for record in spec["ridge_vents"]:
            p = parts[record["part"]]
            rawframe = [ground(v) for v in p["source_footprint"]]
            position = q4(rawframe,*record["uv"],p["height"]+p["roof_rise"]+.4)
            mesh.box(position,(1.1,1.1,.9),"roof_dark")
            mesh.box(position+Vector((0,0,.53)),(1.35,1.35,.18),"trim")
    elif family == "stepped_hall":
        room(mesh,frame,spec["service_room"],parts[0]["height"]+.13)
        cfg = spec["entrance"]
        part = parts[cfg["part"]]
        a,b = part["polygon"][cfg["edge"]],part["polygon"][(cfg["edge"]+1)%len(part["polygon"])]
        u,w = cfg["u"],cfg["width"]
        meshlib.wall_box(mesh,a,b,u,2.0,w,4.0,.16,"glass_shadow",.3)
        meshlib.wall_box(mesh,a,b,u,4.2,w+.7,.35,1.9,"white",.7)
        for j in range(5):
            meshlib.wall_box(mesh,a,b,u+(j-2)*w/5/(Vector(b)-Vector(a)).length,2,.13,4,.35,"white",.45)
        # White stair shaft has its own actual landings and narrow windows.
        shaft = parts[2]
        a,b = shaft["polygon"][0],shaft["polygon"][1]
        for floor in range(3):
            meshlib.wall_box(mesh,a,b,.5,shaft["height"]*(floor+.5)/3,1.1,2.2,.16,"glass_shadow",.18)
    elif family == "white_angled_court":
        cfg = spec["red_entrance"]
        part = parts[cfg["part"]]
        a,b = part["polygon"][cfg["edge"]],part["polygon"][(cfg["edge"]+1)%len(part["polygon"])]
        # A red portico sits on the original wing boundary; no occupied wing
        # is moved to invent room, and its modest projection is a facade detail.
        meshlib.wall_box(mesh,a,b,cfg["u"],cfg["height"]/2,cfg["width"],cfg["height"],.65,"red_brick",.34)
        meshlib.wall_box(mesh,a,b,cfg["u"],1.5,cfg["width"]*.65,2.7,.2,"glass_shadow",.73)
        meshlib.wall_box(mesh,a,b,cfg["u"],cfg["height"]+.12,cfg["width"]+.5,.3,1.1,"white",.35)
        room(mesh,frame,spec["roof_stair_room"],parts[0]["height"]+parts[0]["roof_rise"]*.8)
    elif family == "cream_office":
        part = parts[0]
        room(mesh,frame,spec["roof_stair_room"],part["height"]+part["roof_rise"]*.65)
        edge = spec["rear_parapet_edge"]
        a,b = part["polygon"][edge],part["polygon"][(edge+1)%len(part["polygon"])]
        meshlib.wall_box(mesh,a,b,.5,part["height"]+.38,(Vector(b)-Vector(a)).length,.8,.42,"red_brick",.08)
    elif family == "blue_pavilion":
        h = parts[0]["height"]+.14
        for cfg in spec["roof_oculi"]:
            annulus(mesh,ground(cfg["raw_center"]),cfg["radius"],cfg["radius"]*.72,h,.42)
        for cfg in spec["roof_vents"]:
            p = ground(cfg["raw_center"])
            mesh.box((p.x,p.y,h+cfg["size"][2]/2),cfg["size"],"glass_blue")
    mesh.finish()


def resolve_parts(record,spec,factor):
    result = []
    for entry in spec["parts"]:
        original = copy.deepcopy(record["parts"][entry["source_part"]]) if "source_part" in entry else {}
        original.update(entry)
        footprint = original["footprint"]
        height_px = original.get("height_overview",original["floors"]*31/factor)
        result.append({
            "id":spec["id"]+"__"+entry["id"],"building_id":spec["id"],
            "source_footprint":footprint,"polygon":ccw([ground(p) for p in footprint]),
            "floors":original["floors"],"height":height_px*UNIT/UP.z,
            "roof":entry["roof"],"roof_rise":entry.get("roof_rise_overview",0)*UNIT/UP.z,
            "wall":entry.get("wall",spec["wall"]),"facade":entry.get("facade",spec["facade"])
        })
    return result


def rel(path):
    return str(path.relative_to(ROOT)).replace("\\","/")


def write_json(path,data):
    path.write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding="utf-8")


def frame_view(scene):
    points = [obj.matrix_world @ Vector(corner) for obj in scene.objects
              if obj.type == "MESH" for corner in obj.bound_box]
    lo = Vector(tuple(min(p[k] for p in points) for k in range(3)))
    hi = Vector(tuple(max(p[k] for p in points) for k in range(3)))
    center = (lo+hi)*.5
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                area.spaces.active.region_3d.view_location = center
                area.spaces.active.region_3d.view_distance = max(hi-lo)*1.15
                area.spaces.active.region_3d.view_perspective = "ORTHO"
                area.spaces.active.region_3d.view_rotation = (-VIEW).to_track_quat("-Z","Y")
                area.spaces.active.shading.color_type = "MATERIAL"
    return points,center


def setup_render(scene,filepath,resolution=(1280,760)):
    points,center = frame_view(scene)
    camera_data = bpy.data.cameras.new("Middle_Reference_Orthographic_Camera")
    camera = bpy.data.objects.new("Middle_Reference_Orthographic_Camera",camera_data)
    scene.collection.objects.link(camera)
    camera_data.type = "ORTHO"
    # Project all geometry including roof height; use exactly the sports view.
    projected_x = [p.dot(RIGHT) for p in points]
    projected_y = [p.dot(UP) for p in points]
    camera_data.ortho_scale = max((max(projected_x)-min(projected_x))*1.1,
                                  (max(projected_y)-min(projected_y))*resolution[0]/resolution[1]*1.1)
    target = RIGHT*((min(projected_x)+max(projected_x))/2)+UP*((min(projected_y)+max(projected_y))/2)
    target += VIEW*center.dot(VIEW)
    camera.location = target+VIEW*600
    camera.rotation_euler = (-VIEW).to_track_quat("-Z","Y").to_euler()
    camera_data.clip_end = 2000
    scene.camera = camera
    sun_data = bpy.data.lights.new("Middle_Warm_Directional_Light","SUN")
    sun_data.energy = 2.1
    sun_data.angle = .1
    sun = bpy.data.objects.new("Middle_Warm_Directional_Light",sun_data)
    scene.collection.objects.link(sun)
    sun.rotation_euler = (.45,-.35,-.5)
    scene.world = bpy.data.worlds.new("Middle_Preview_Background")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (.48,.54,.44,1)
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = .6
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x,scene.render.resolution_y = resolution
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = str(filepath)
    scene.view_settings.view_transform = "Standard"
    scene.render.film_transparent = False


def validate_open_scene(expected_ids,expected_meshes):
    meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    ids = {obj.get("building_id") for obj in meshes}
    textures = [node for mat in bpy.data.materials if mat.use_nodes
                for node in mat.node_tree.nodes if node.type == "TEX_IMAGE"]
    assert ids == set(expected_ids), (ids,expected_ids)
    assert len(meshes) == expected_meshes,(len(meshes),expected_meshes)
    assert all(obj.data.vertices and obj.data.polygons for obj in meshes)
    assert not textures,"No image textures are allowed in this architecture batch"
    assert all(all(math.isfinite(value) for vertex in obj.data.vertices for value in vertex.co) for obj in meshes)
    return {"mesh_objects":len(meshes),"building_ids":sorted(ids),"image_textures":len(textures),"normal_scene_open":True}


def run():
    authored = json.loads(AUTHORED.read_text(encoding="utf-8"))
    specs = authored["buildings"]
    unique = [entry for entry in specs if "clone_of" not in entry]
    authored_files = [SOURCE/(entry["id"]+".blend") for entry in unique]+[SOURCE/"middle_academic_group.blend"]
    meshlib.protect_hand_edits(OUT/"build_report.json",authored_files)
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
    source = json.loads((ROOT/authored["source_geometry"]).read_text(encoding="utf-8"))
    records_by_id = {entry["id"]:entry for entry in source["buildings"]}
    inventory = json.loads((ROOT/"data/reconstruction/campus_inventory.json").read_text(encoding="utf-8"))
    campus = next(entry for entry in inventory["regions"] if entry["id"]=="middle")
    factor = campus["units_per_pixel"]/min(1280/campus["width"],760/campus["height"])
    assert len(specs)==11 and len(unique)==8
    assert {s["id"] for s in specs} == set(records_by_id)-{"p10777","p10776","p10778"}
    collections,by_parts,registrations = {},{},[]
    for spec in specs:
        bid = spec["id"]
        record = records_by_id[bid]
        col = meshlib.collection(bid+"_IndependentArchitecture")
        collections[bid] = col
        if "clone_of" in spec:
            proto = spec["clone_of"]
            assert record["clone_of"]==proto and record["offset"]==spec["offset"]
            assert record["reuse_kind"]=="dormitory"
            delta = ground(ORIGIN+Vector(spec["offset"]))
            for original in collections[proto].objects:
                instance = original.copy()
                instance.data = original.data
                instance.name = original.name.replace(proto,bid)
                instance.location += Vector((delta.x,delta.y,0))
                instance["building_id"] = bid
                instance["clone_of"] = proto
                instance["reuse_kind"] = "dormitory"
                col.objects.link(instance)
                meshlib.ASSET_OBJECTS.append(instance)
            parts = copy.deepcopy(by_parts[proto])
            for part in parts:
                part["id"] = part["id"].replace(proto,bid)
                part["building_id"] = bid
                part["polygon"] = [[p[0]+delta.x,p[1]+delta.y] for p in part["polygon"]]
                part["source_footprint"] = [[p[0]+spec["offset"][0],p[1]+spec["offset"][1]] for p in part["source_footprint"]]
            blend = SOURCE/(proto+".blend")
        else:
            parts = resolve_parts(record,spec,factor)
            geometry_parts = parts
            if "shell_union" in spec:
                union = copy.deepcopy(parts[0])
                union["id"] = bid+"__main_and_east_step_union"
                union["polygon"] = ccw([ground(p) for p in spec["shell_union"]])
                geometry_parts = [union]
            body_and_roof(col,geometry_parts,spec)
            frame = None
            if "roof_frame_part" in spec:
                frame = [ground(p) for p in record["parts"][spec["roof_frame_part"]]["footprint"]]
            if spec["family"].startswith("red_dorm"):
                add_dorm_details(col,spec,parts,frame)
            else:
                add_unique_details(col,spec,parts,frame)
            for obj in col.objects:
                obj["building_id"] = bid
                obj["family"] = spec["family"]
                obj["source_reference"] = authored["source_reference"]
                obj["accuracy"] = "oblique_reference_interpretation_not_surveyed"
            blend = SOURCE/(bid+".blend")
            independent = bpy.data.scenes.new(bid+"_EditableScene")
            independent.collection.children.link(col)
            independent["building_id"] = bid
            independent["accuracy"] = "Reference interpretation; not measured architecture"
            bpy.data.libraries.write(str(blend),{independent},fake_user=True)
            bpy.data.scenes.remove(independent)
        by_parts[bid] = parts
        meshlib.export(list(col.objects),OUT/(bid+".glb"))
        registrations.append({"id":bid,"label":record["label"],"blend":rel(blend),
                              "glb":rel(OUT/(bid+".glb")),"mesh_objects":len(col.objects),
                              "clone_of":spec.get("clone_of"),"reuse_kind":spec.get("reuse_kind","none"),
                              "reuse_evidence":record.get("reuse_evidence","individually authored; no prototype reuse"),
                              "offset_overview":spec.get("offset",[0,0]),
                              "reference_status":"silhouette_and_roof_interpreted_hidden_facades_unverified"})
    parts = [part for spec in specs for part in by_parts[spec["id"]]]
    all_points = [p for part in parts for p in part["polygon"]]
    bounds = [min(p[0] for p in all_points),min(p[1] for p in all_points),
              max(p[0] for p in all_points),max(p[1] for p in all_points)]
    count = len(meshlib.ASSET_OBJECTS)
    meshlib.export(meshlib.ASSET_OBJECTS,OUT/"middle_academic_group.glb")
    scene = bpy.context.scene
    scene["accuracy"] = "not_surveyed"
    scene["authored_parameters"] = rel(AUTHORED)
    setup_render(scene,OUT/"middle_academic_review.png")
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/"middle_academic_group.blend"))
    bpy.ops.render.render(write_still=True)
    validation = {}
    # A library subset is not a normal editable document until it has been
    # opened and saved. Perform that conversion, then reopen for the audit.
    for record in registrations:
        if record["clone_of"]:
            continue
        path = ROOT/record["blend"]
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        frame_view(bpy.context.scene)
        bpy.ops.wm.save_as_mainfile(filepath=str(path))
        bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False)
        validation[record["id"]] = validate_open_scene([record["id"]],record["mesh_objects"])
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE/"middle_academic_group.blend"),load_ui=False)
    validation["middle_academic_group"] = validate_open_scene([s["id"] for s in specs],count)
    for spec in specs:
        if "clone_of" not in spec:
            continue
        proto,sid = spec["clone_of"],spec["id"]
        prototypes = {obj.data.name:obj for obj in bpy.context.scene.objects if obj.type=="MESH" and obj.get("building_id")==proto}
        copies = [obj for obj in bpy.context.scene.objects if obj.type=="MESH" and obj.get("building_id")==sid]
        delta = ground(ORIGIN+Vector(spec["offset"]))
        assert len(copies)==len(prototypes)
        for obj in copies:
            original = prototypes[obj.data.name]
            assert obj.data is original.data
            assert (obj.location-original.location-Vector((delta.x,delta.y,0))).length < 1e-4
        validation[sid] = {"shared_mesh_prototype":proto,"translation_only":True,"mesh_objects":len(copies)}
    runtime = {"schema_version":1,"id":"middle_academic","label":authored["label"],
               "source_reference":authored["source_reference"],"accuracy":authored["accuracy_notes"],
               "projection":{"origin":list(ORIGIN),"unit":UNIT,"view":list(VIEW),"right":list(RIGHT),"up":list(UP)},
               "legacy_height_factor":factor,"floor_height":31/factor*UNIT/UP.z,
               "buildings":registrations,"parts":parts,"trees":[],"bounds":bounds,
               "group_glb":rel(OUT/"middle_academic_group.glb"),"group_blend":rel(SOURCE/"middle_academic_group.blend"),
               "spawn":[0,0],"entrance":[0,0],"entrance_label":"中区独立建筑预览"}
    write_json(RUNTIME,runtime)
    report = {"blender_version":bpy.app.version_string,"unique_buildings":len(unique),
              "residential_copies":len(specs)-len(unique),"building_instances":len(specs),
              "buildings":registrations,"all_mesh_objects":count,"collision_parts":len(parts),
              "image_textures":0,"generated_sources":meshlib.source_hashes(authored_files),
              "source_validation":validation,"source_reference":authored["source_reference"],
              "review_image":rel(OUT/"middle_academic_review.png"),
              "fidelity_gaps":authored["accuracy_notes"],
              "status":"blender_source_and_render_verified_pending_combined_godot_review"}
    write_json(OUT/"build_report.json",report)
    print("MIDDLE_ACADEMIC_COMPLETE",json.dumps({"instances":11,"unique":8,"clones":3,"meshes":count,"parts":len(parts),"source_validation":"passed"}))


if __name__ == "__main__":
    run()
