"""Run with Blender --background --factory-startup --python this_file.

Creates original, editable 3D meshes from explicit D201 architecture data.
No map raster, procedural facade texture, external asset or game artwork is used.
The orthographic pixel-art treatment belongs to the Godot live render, not a PNG.
"""
import argparse
import hashlib
import json
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "data/blender_models/d201.json"
OUT = ROOT / "assets/blender_campus/d201"
AUTHORING = ROOT / "art/blender/d201"
MATERIALS = {}
ASSET_OBJECTS = []
BUILDING_OBJECTS = []


def source_hashes(paths):
    return {str(path.relative_to(ROOT)).replace("\\", "/"): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in paths if path.exists()}


def protect_hand_edits(report_path, paths):
    """Regeneration may replace only source files still matching our last build."""
    if not any(path.exists() for path in paths):
        return
    report = json.loads(report_path.read_text(encoding="utf-8")) if report_path.exists() else {}
    known = report.get("generated_sources", {})
    for path, digest in source_hashes(paths).items():
        if known.get(path) != digest:
            raise RuntimeError("Refusing to overwrite edited/unregistered Blender source: " + path
                               + ". Keep the hand-edited .blend; use export_open_scene.py instead.")


def linear(v):
    return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4


def material(name, hex_color):
    rgb = [linear(int(hex_color.lstrip("#")[i:i + 2], 16) / 255) for i in (0, 2, 4)]
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*rgb, 1)
    mat.use_nodes = True
    node = mat.node_tree.nodes.get("Principled BSDF")
    node.inputs["Base Color"].default_value = (*rgb, 1)
    node.inputs["Roughness"].default_value = 1
    node.inputs["Specular IOR Level"].default_value = 0.0
    MATERIALS[name] = mat
    return mat


class Mesh:
    def __init__(self, name, collection, building=False):
        self.name, self.collection, self.building = name, collection, building
        self.vertices, self.faces, self.colors = [], [], []

    def face(self, points, color):
        start = len(self.vertices)
        self.vertices.extend(tuple(p) for p in points)
        self.faces.append(tuple(range(start, start + len(points))))
        self.colors.append(color)

    def box(self, center, size, color, angle=0):
        cx, cy, cz = center
        sx, sy, sz = (v / 2 for v in size)
        c, s = math.cos(angle), math.sin(angle)
        p = [(cx + x*c-y*s, cy + x*s+y*c, cz+z) for z in (-sz, sz)
             for x, y in [(-sx, -sy), (sx, -sy), (sx, sy), (-sx, sy)]]
        for inds in [(0,3,2,1), (4,5,6,7), (0,1,5,4), (1,2,6,5), (2,3,7,6), (3,0,4,7)]:
            self.face([p[i] for i in inds], color)

    def prism(self, polygon, bottom, top, color, roof=None):
        self.face([(x,y,bottom) for x,y in reversed(polygon)], color)
        self.face([(x,y,top) for x,y in polygon], roof or color)
        for i, a in enumerate(polygon):
            b = polygon[(i+1) % len(polygon)]
            self.face([(a[0],a[1],bottom),(b[0],b[1],bottom),
                       (b[0],b[1],top),(a[0],a[1],top)], color)

    def finish(self):
        if not self.faces:
            return None
        mesh = bpy.data.meshes.new(self.name + "_Geometry")
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        names = list(dict.fromkeys(self.colors))
        for key in names:
            mesh.materials.append(MATERIALS[key])
        for polygon, key in zip(mesh.polygons, self.colors):
            polygon.material_index = names.index(key)
            polygon.use_smooth = False
        obj = bpy.data.objects.new(self.name, mesh)
        self.collection.objects.link(obj)
        ASSET_OBJECTS.append(obj)
        if self.building:
            BUILDING_OBJECTS.append(obj)
        return obj


def collection(name):
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    return col


def inside(point, poly):
    x, y = point
    result = False
    for i, a in enumerate(poly):
        b = poly[(i+1) % len(poly)]
        if (a[1] > y) != (b[1] > y) and x < (b[0]-a[0])*(y-a[1])/(b[1]-a[1])+a[0]:
            result = not result
    return result


def near_segment(point, a, b):
    p, va, vb = Vector(point), Vector(a), Vector(b)
    delta = vb - va
    t = max(0, min(1, (p-va).dot(delta)/max(delta.length_squared, 0.00001)))
    return (p - (va + delta*t)).length


def exposed(a, b, part, all_parts, at=0.5):
    a, b = Vector(a), Vector(b)
    direction = (b-a).normalized()
    outside = a.lerp(b, at) + Vector((direction.y, -direction.x))*0.08
    return not any(other is not part and inside(outside, other["polygon"]) for other in all_parts)


def wall_box(mesh, a, b, u, z, width, height, depth, color, offset=0.04):
    a, b = Vector(a), Vector(b)
    direction = (b-a).normalized()
    outward = Vector((direction.y, -direction.x))
    p = a.lerp(b, u) + outward*offset
    mesh.box((p.x,p.y,z), (width,depth,height), color, math.atan2(direction.y,direction.x))


def building(data):
    col = collection("D201_Architecture_EDITABLE")
    floor_h = data["floor_height"]
    for part in data["parts"]:
        pid, poly = part["id"], part["polygon"]
        h = part["floors"] * floor_h
        body = Mesh(pid + "_BrickShell", col, True)
        body.prism(poly, 0, h, "brick", "roof")
        body.finish()
        facade = Mesh(pid + "_Windows_Doors_Brickwork", col, True)
        roof = Mesh(pid + "_FlatRoof_Parapet_Coping", col, True)
        # Roof paving remains mesh geometry, not a tiled photograph.
        xmin, xmax = min(p[0] for p in poly), max(p[0] for p in poly)
        ymin, ymax = min(p[1] for p in poly), max(p[1] for p in poly)
        rng = random.Random(pid)
        for ix in range(math.ceil((xmax-xmin)/2.2)):
            for iy in range(math.ceil((ymax-ymin)/2.2)):
                x, y = xmin+ix*2.2, ymin+iy*2.2
                w, d = min(2.18,xmax-x-0.08), min(2.18,ymax-y-0.08)
                if w > 0 and d > 0:
                    roof.box((x+w/2,y+d/2,h+0.025),(w,d,0.035),rng.choice(["roof","roof","roof_light","roof_dark"]))
        for edge, a in enumerate(poly):
            b = poly[(edge+1) % len(poly)]
            length = (Vector(b)-Vector(a)).length
            # Partial shared walls are tested per window bay, not hidden wholesale.
            for floor in range(part["floors"]):
                bays = max(1, round(length/data["window_pitch"]))
                for bay in range(bays):
                    u = (bay+0.5)/bays
                    if not exposed(a,b,part,data["parts"],u):
                        continue
                    if floor == 0 and edge in part["door_edges"] and abs(u-0.5) < 1/bays:
                        continue
                    z = floor*floor_h+1.8
                    width = min(1.35,length/bays*0.54)
                    wall_box(facade,a,b,u,z,width+0.2,1.65,0.13,"brick_shadow")
                    wall_box(facade,a,b,u,z,width,1.4,0.15,"window",0.12)
                    wall_box(facade,a,b,u,z,width,0.065,0.18,"window_light",0.18)
                    wall_box(facade,a,b,u,z,0.065,1.42,0.18,"window_light",0.18)
                    wall_box(facade,a,b,u,z-0.78,width+0.24,0.12,0.3,"trim",0.12)
                    wall_box(facade,a,b,u,z+0.78,width+0.14,0.12,0.17,"brick_light",0.09)
            if exposed(a,b,part,data["parts"]):
                wall_box(facade,a,b,0.5,0.24,length,0.48,0.15,"brick_shadow")
                for level in range(1,part["floors"]):
                    wall_box(facade,a,b,0.5,level*floor_h,length,0.16,0.14,"brick_light")
                wall_box(roof,a,b,0.5,h+0.18,length+0.18,0.36,0.5,"trim",0.05)
                wall_box(roof,a,b,0.5,h-0.2,length+0.2,0.25,0.55,"roof_light",0.06)
                # Selective masonry highlights keep the coarse pixel image calm.
                for row in range(3):
                    for step in range(int(length/1.8)):
                        u = (step+0.5+(row%2)*0.25)/(length/1.8)
                        if u < 0.98 and rng.random() < 0.55:
                            wall_box(facade,a,b,u,0.6+row*0.22,0.75,0.16,0.04,"brick_light",0.105)
            if edge in part["door_edges"] and exposed(a,b,part,data["parts"]):
                wall_box(facade,a,b,0.5,1.2,2.5,2.4,0.2,"wood",0.1)
                wall_box(facade,a,b,0.5,1.65,2.15,1.0,0.22,"window",0.2)
                wall_box(facade,a,b,0.5,1.2,0.1,2.4,0.3,"trim",0.25)
                wall_box(facade,a,b,0.5,2.6,3.0,0.32,1.0,"trim",0.28)
                wall_box(facade,a,b,0.5,0.08,3.2,0.16,1.0,"roof_dark",0.5)
        facade.finish()
        roof.finish()
    # Entrance roof inset and small, individually positioned service caps.
    accents = Mesh("D201_Entrance_RoofAccents", col, True)
    accents.box((-0.5,0.2,9.82),(5.5,3.7,0.28),"roof_light")
    accents.box((-0.5,-3.18,3.05),(6.2,0.20,0.48),"brick_shadow")
    for x in (-53,53):
        accents.box((x,-31,9.95),(3,2,0.42),"roof_dark")
    accents.finish()


def leaf_blob(mesh, center, radius, color, phase=0):
    rings = []
    for latitude in range(1,6):
        a = math.pi * latitude/6
        rings.append([(center[0]+radius[0]*math.sin(a)*math.cos(phase+i*math.tau/10),
                       center[1]+radius[1]*math.sin(a)*math.sin(phase+i*math.tau/10),
                       center[2]+radius[2]*math.cos(a)) for i in range(10)])
    for ring in range(len(rings)-1):
        for i in range(10):
            mesh.face([rings[ring][i],rings[ring][(i+1)%10],rings[ring+1][(i+1)%10],rings[ring+1][i]],color)
    top, bottom = (center[0],center[1],center[2]+radius[2]), (center[0],center[1],center[2]-radius[2])
    for i in range(10):
        mesh.face([top,rings[0][i],rings[0][(i+1)%10]],color)
        mesh.face([bottom,rings[-1][(i+1)%10],rings[-1][i]],color)


def tree(col, x, y, h, index):
    mesh = Mesh("CourtyardTree_%02d_TrunkAndCanopy" % index, col)
    mesh.box((x,y,h*0.23),(0.45,0.43,h*0.46),"trunk")
    mesh.box((x-0.12,y,h*0.22),(0.12,0.46,h*0.39),"wood_light")
    leaf_blob(mesh,(x,y,h*0.64),(h*0.34,h*0.32,h*0.32),"leaf_dark")
    rng = random.Random(index+91)
    for i in range(7):
        angle = i*math.tau/7
        r = h*0.15
        leaf_blob(mesh,(x+math.cos(angle)*r,y+math.sin(angle)*r,h*(0.73+rng.random()*0.08)),
                  (h*0.23,h*0.22,h*0.22),"leaf" if i%3 else "leaf_light",i*0.18)
    leaf_blob(mesh,(x-h*0.06,y-h*0.02,h*0.89),(h*0.20,h*0.20,h*0.17),"leaf_light")
    leaf_blob(mesh,(x-h*0.12,y-h*0.08,h*0.96),(h*0.12,h*0.12,h*0.08),"leaf_tip")
    mesh.finish()


def environment(data):
    col = collection("D201_Courtyard_EDITABLE")
    ground = Mesh("Courtyard_Ground", col)
    ground.box((0,-16.5,-0.18),(152,89,0.3),"grass")
    ground.finish()
    paving = Mesh("Campus_Paths_Curbs_Paving", col)
    for road in data["roads"]:
        for a,b in zip(road["points"],road["points"][1:]):
            direction = Vector(b)-Vector(a)
            angle = math.atan2(direction.y,direction.x)
            mid = (Vector(a)+Vector(b))/2
            paving.box((mid.x,mid.y,0.02),(direction.length,road["width"]+0.32,0.16),"path_dark",angle)
            steps = math.ceil(direction.length/1.8)
            for n in range(steps):
                p = Vector(a).lerp(Vector(b),(n+0.5)/steps)
                paving.box((p.x,p.y,0.11),(direction.length/steps-0.045,road["width"],0.1),
                           "path_light" if n%5 == 0 else "path",angle)
    paving.finish()
    # Deterministic flecks, clipped away from architecture and all footpaths.
    grass = Mesh("Grass_Clusters_FlowerBeds", col)
    rng = random.Random(10620)
    for i in range(1200):
        p = (rng.uniform(-73,73),rng.uniform(-58,25))
        if any(inside(p,part["polygon"]) for part in data["parts"]):
            continue
        if any(near_segment(p,a,b)<road["width"]/2+0.6 for road in data["roads"]
               for a,b in zip(road["points"],road["points"][1:])):
            continue
        color = "grass_light" if i%3 else "grass_dark"
        grass.box((p[0],p[1],0.035),(rng.uniform(0.2,0.8),rng.uniform(0.2,0.6),0.045),color)
    for i,(x,y,h) in enumerate(data["trees"]):
        tree(col,x,y,h,i)
        for j in range(7):
            angle = j*math.tau/7
            grass.box((x+math.cos(angle)*2.1,y+math.sin(angle)*1.7,0.18),(0.28,0.28,0.26),"flower")
    grass.finish()
    furniture = Mesh("Benches_And_PathLights", col)
    for x,y in data["benches"]:
        for dx in (-0.9,0.9):
            furniture.box((x+dx,y,0.24),(0.12,0.52,0.48),"metal")
        for j in range(3):
            furniture.box((x,y-0.18+j*0.18,0.52),(2.3,0.14,0.12),"wood_light")
            furniture.box((x,y+0.29,0.74+j*0.17),(2.3,0.1,0.12),"wood")
    for x,y in [(-5,-36),(5,-36),(-37,-38),(36,-38)]:
        furniture.box((x,y,1.3),(0.13,0.13,2.6),"metal")
        furniture.box((x,y,2.7),(0.38,0.38,0.4),"trim")
        furniture.box((x,y,2.94),(0.5,0.5,0.12),"metal")
    furniture.finish()


def export(objects, path):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.export_scene.gltf(filepath=str(path),export_format="GLB",use_selection=True,
                              export_cameras=False,export_lights=False,export_extras=True,
                              export_yup=True)


def run():
    data = json.loads(SOURCE.read_text(encoding="utf-8"))
    protect_hand_edits(OUT / "build_report.json", [AUTHORING / "d201_pixel_courtyard.blend"])
    OUT.mkdir(parents=True, exist_ok=True)
    AUTHORING.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for name, color in data["palette"].items():
        material(name,color)
    building(data)
    environment(data)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene["accuracy"] = data["accuracy"]
    scene["reference"] = data["source_reference"]
    scene["no_raster_map"] = True
    scene["avatar_height"] = 1.7
    for obj in BUILDING_OBJECTS:
        obj["building_id"] = "p10620"
        obj["source"] = data["source_reference"]
    export(BUILDING_OBJECTS,OUT / "d201_building.glb")
    export(ASSET_OBJECTS,OUT / "d201_courtyard.glb")
    camera_data = bpy.data.cameras.new("PixelOrthographicCamera")
    camera = bpy.data.objects.new("PixelOrthographicCamera",camera_data)
    scene.collection.objects.link(camera)
    camera.location = (90,-250,260)
    camera.rotation_euler = (Vector((0,-9,0))-camera.location).to_track_quat("-Z","Y").to_euler()
    camera_data.type = "ORTHO"
    camera_data.ortho_scale = 150
    scene.camera = camera
    sun_data = bpy.data.lights.new("WarmSun","SUN")
    sun_data.energy = 2.0
    sun = bpy.data.objects.new("WarmSun",sun_data)
    scene.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(27),math.radians(-24),math.radians(-28))
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x = 640
    scene.render.resolution_y = 400
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "Standard"
    scene.world.color = (0.55,0.55,0.55)
    bpy.ops.wm.save_as_mainfile(filepath=str(AUTHORING / "d201_pixel_courtyard.blend"))
    report = {"asset":"d201","blender_version":bpy.app.version_string,
              "source":str(SOURCE.relative_to(ROOT)),"editable_blend":str((AUTHORING/"d201_pixel_courtyard.blend").relative_to(ROOT)),
              "building_mesh_objects":len(BUILDING_OBJECTS),"all_mesh_objects":len(ASSET_OBJECTS),
              "vertices":sum(len(o.data.vertices) for o in ASSET_OBJECTS),
              "faces":sum(len(o.data.polygons) for o in ASSET_OBJECTS),
              "image_textures":sum(n.type == "TEX_IMAGE" for m in MATERIALS.values() for n in m.node_tree.nodes),
              "accuracy":data["accuracy"],"status":"model_exported_pending_godot_render_review",
              "generated_sources":source_hashes([AUTHORING / "d201_pixel_courtyard.blend"])}
    (OUT / "build_report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    print("BLENDER_D201_COMPLETE",json.dumps(report,ensure_ascii=False))


if __name__ == "__main__":
    run()
