"""Original block student and campus trees. Run in Blender with --background --factory-startup."""
from pathlib import Path
import json
import math
import random
import sys

import bpy
from mathutils import Vector
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as lib

OUT = lib.ROOT / "assets/voxel_campus"
SRC = lib.ROOT / "art/blender/voxel_campus"
REPORT = OUT / "build_report.json"
SOURCES = [SRC / "student.blend", SRC / "trees.blend"]


def start(name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    lib.ASSET_OBJECTS.clear()
    lib.MATERIALS.clear()
    return lib.collection(name)


def export(index, objects):
    source = SOURCES[index]
    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=str(source), compress=True)
    lib.export(objects, OUT / (source.stem + ".glb"))


def student():
    col = start("01 | Campus post · articulated block student")
    for key, color in dict(
        Hair="30263c", Lock="443248", Chestnut="5b4050", Cocoa="745056",
        Skin="ffca95", Ear="ea936e", Blush="fa9176", Smile="a94d43", Ink="251f34",
        Iris="824437", White="fffbdf", Trim="ffca54", Paper="fff2cc", Seam="c3c5b4",
        JacketCloth="21827e", JacketShade="1a5360", JacketLight="5cb6a4",
        Jeans="303957", JeanCuff="4c5872", Sole="ffefd3", Sneakers="1f3048",
        Leather="633543", Buckle="ffe084", Canvas="bc542e", Flap="ef8739",
        Pocket="e47432", Moss="5f9489", Cap="f5ae45"
    ).items():
        lib.material(key, color)
    joints, origins = {}, {}

    # Author in metres in a front-facing X, forward, up convention. Blender -Y is Godot +Z.
    def xyz(x, front, height):
        return Vector((x, -front, height))

    def pivot(name, parent, x, front, height):
        node = bpy.data.objects.new(name, None)
        col.objects.link(node)
        node.empty_display_type = 'CUBE'
        node.empty_display_size = .018
        node.parent = joints.get(parent)
        joints[name] = node
        origins[name] = xyz(x, front, height)
        node.location = origins[name] - origins.get(parent, Vector())

    def part(name, parent, boxes):
        mesh = lib.Mesh(name, col)
        for key, x, front, up, w, d, h in boxes:
            mesh.box(xyz(x, front, up) - origins[parent], (w, d, h), key)
        mesh.finish().parent = joints[parent]

    pivot("StudentRig", None, 0, 0, 0)
    pivot("Pelvis", "StudentRig", 0, 0, .865)
    pivot("Spine", "Pelvis", 0, 0, .945)
    pivot("Neck", "Spine", 0, 0, 1.26)
    part("BlockHead", "Neck", [
        ("Skin", 0, .009, 1.464, .427, .397, .375),
        ("Ear", 0, 0, 1.277, .184, .165, .090),
        ("Smile", 0, .210, 1.330, .053, .008, .016),
        ("Smile", -.034, .210, 1.343, .016, .008, .015),
        ("Smile", .034, .210, 1.343, .016, .008, .015)])
    eyes, shut = [], []
    hair = [
        ("Hair", 0, -.184, 1.491, .452, .100, .351),
        ("Lock", 0, .003, 1.619, .462, .473, .115),
        ("Hair", 0, -.051, 1.685, .360, .318, .026),
        ("Lock", -.113, .062, 1.684, .17, .244, .026),
        ("Hair", .077, .243, 1.567, .174, .033, .096),
        ("Chestnut", .132, .263, 1.577, .063, .012, .055),
        ("Lock", -.055, .231, 1.527, .093, .059, .097),
        ("Lock", .036, .233, 1.529, .074, .047, .053),
        ("Chestnut", -.115, .249, 1.584, .098, .030, .037),
        ("Cocoa", -.151, .261, 1.577, .034, .015, .026),
        ("Lock", -.047, -.237, 1.565, .186, .018, .103),
        ("Lock", -.121, -.237, 1.503, .049, .019, .055),
        ("Chestnut", .113, -.241, 1.598, .092, .016, .043),
        ("Lock", .068, -.237, 1.473, .056, .017, .068),
        ("Hair", -.072, -.185, 1.316, .139, .105, .053)]
    for s in [-1, 1]:
        x = .105*s
        eyes.extend([("Ink", x, .211, 1.415, .053, .013, .082),
                     ("Iris", x, .219, 1.393, .038, .006, .026),
                     ("White", x-.009, .220, 1.439, .021, .007, .021)])
        shut.append(("Ink", x, .212, 1.397, .062, .013, .015))
        hair.extend([("Hair", s*.201, -.019, 1.538, .064, .38, .206),
                     ("Lock", s*.191, .193, 1.512+s*.020, .079, .102, .155),
                     ("Hair", s*.214, .105, 1.456, .042, .081, .116),
                     ("Lock", s*.202, -.122, 1.426, .06, .153, .152),
                     ("Chestnut", s*.234, .041, 1.573, .014, .100, .051),
                     ("Lock", s*.234, -.084, 1.508, .012, .126, .054)])
        part("Expression"+("L" if s<0 else "R"), "Neck", [
            ("Skin", s*.22, .005, 1.414, .051, .091, .085),
            ("Ear", s*.246, .005, 1.414, .009, .05, .046),
            ("Blush", s*.156, .210, 1.365, .064, .008, .028),
            ("Chestnut", x, .210, 1.484, .066, .008, .013)])
    part("PixelHair", "Neck", hair)
    part("PixelEyes", "Neck", eyes)
    part("ClosedEyes", "Neck", shut)
    part("ShapedFieldJacket", "Spine", [
        ("JacketCloth", 0, 0, 1.033, .422, .247, .431),
        ("JacketShade", 0, .001, .828, .428, .256, .06),
        ("JacketLight", 0, .000, .862, .429, .257, .021),
        ("Paper", 0, .127, 1.055, .087, .013, .375),
        ("Paper", 0, .127, 1.194, .155, .016, .097),
        ("Trim", 0, .136, 1.181, .052, .014, .064),
        ("JacketShade", 0, -.054, 1.215, .369, .253, .104),
        ("JacketLight", 0, -.076, 1.239, .376, .22, .064),
        ("Trim", -.101, .137, 1.063, .069, .014, .053),
        ("White", -.101, .145, 1.069, .024, .01, .043)])
    # The bag and sewn four-point star are recognisable from the follow camera.
    bag = [("Leather", 0, -.177, 1.014, .354, .127, .397),
           ("Canvas", 0, -.217, 1.021, .326, .114, .359),
           ("Leather", 0, -.188, 1.216, .139, .046, .083),
           ("Flap", 0, -.257, 1.135, .335, .073, .127),
           ("Leather", 0, -.286, 1.057, .059, .027, .054),
           ("Buckle", 0, -.308, 1.054, .041, .022, .031),
           ("Pocket", 0, -.274, .942, .267, .064, .130),
           ("Cap", 0, -.306, .995, .267, .014, .024),
           ("Paper", 0, -.298, 1.147, .108, .014, .035),
           ("Paper", 0, -.298, 1.147, .035, .014, .099),
           ("Buckle", 0, -.307, 1.147, .035, .009, .035),
           ("Moss", .175, -.202, 1.002, .067, .086, .188),
           ("Paper", .175, -.202, 1.109, .051, .059, .036)]
    part("CampusSatchel", "Spine", bag)
    part("Waist", "Pelvis", [("Jeans", 0, 0, .815, .399, .214, .130)])
    for s, side in [(-1, "L"), (1, "R")]:
        x = s*.102
        pivot("Hip"+side, "Pelvis", x, 0, .852)
        pivot("Knee"+side, "Hip"+side, x, .016, .476)
        pivot("Ankle"+side, "Knee"+side, x, -.007, .109)
        part("Trouser"+side, "Hip"+side, [
            ("Jeans", x, .002, .657, .193, .21, .407),
            ("JeanCuff", x+s*.097, .044, .712, .008, .074, .084)])
        part("Shin"+side, "Knee"+side, [
            ("Jeans", x, 0, .312, .174, .18, .389),
            ("JeanCuff", x, 0, .198, .186, .19, .061),
            ("Paper", x, 0, .142, .159, .173, .069)])
        part("Sole"+side, "Ankle"+side, [
            ("Sole", x, .042, .025, .190, .288, .044),
            ("Sneakers", x, .015, .088, .183, .231, .091),
            ("Paper", x, .152, .067, .184, .069, .052),
            ("Trim", x+s*.091, .003, .089, .011, .114, .029),
            ("Paper", x, .119, .123, .107, .049, .024)])
        x = s*.307
        pivot("Shoulder"+side, "Spine", x, 0, 1.177)
        pivot("Elbow"+side, "Shoulder"+side, x, .003, .940)
        pivot("Wrist"+side, "Elbow"+side, x, 0, .737)
        part("Strap"+side, "Spine", [
            ("Leather", s*.165, .127, 1.125, .048, .023, .246),
            ("Canvas", s*.165, .141, 1.173, .044, .015, .144),
            ("Leather", s*.165, 0, 1.249, .048, .249, .027),
            ("Buckle", s*.165, .145, 1.079, .048, .017, .034),
            ("JacketShade", s*.134, .128, .939, .101, .019, .026)])
        part("Sleeve"+side, "Shoulder"+side, [
            ("Paper", x, 0, 1.081, .177, .225, .316),
            ("JacketCloth", x, 0, 1.143, .184, .231, .065),
            ("Trim", x, 0, 1.087, .181, .228, .029)])
        part("Cuff"+side, "Elbow"+side, [
            ("Paper", x, .002, .853, .164, .192, .222),
            ("JacketShade", x, .002, .752, .168, .195, .067),
            ("JacketLight", x, .002, .788, .171, .196, .026)])
        part("Hand"+side, "Wrist"+side, [
            ("Skin", x, .005, .669, .131, .148, .134),
            ("Skin", x-s*.047, .076, .682, .055, .039, .070)])
    export(0, list(joints.values())+lib.ASSET_OBJECTS)
    return len(lib.ASSET_OBJECTS)


PAINT = {
    "cherry": "af5277 d97191 f693ac ffaec0 ffccd0 ffe5d7",
    "cherry_green": "265c54 397a58 579451 86bb60 9ece68 c0de7f",
    "plane": "22554a 2f7650 478d48 69a74f 91c457 b6d967",
    "broadleaf": "1f5451 2c7257 448e56 61a94f 85be58 add768",
    "conifer": "183e45 245652 2f705b 40865f 569c6a 82b765",
    "columnar": "235550 397656 55985a 70ac53 98c963 b5df75",
    "flowering": "984a65 c85c74 e47689 f99596 ffaca1 ffd3b8",
    "palm": "17554f 287358 378f57 57a855 8cbe54 b1d766",
    "golden": "995126 b9722e e19b31 eeb634 ffd859 ffe985",
}


def rgb(code):
    return tuple(lib.linear(int(code[i:i+2],16)/255) for i in (0,2,4)) + (1,)


def tree(col, kind, level, n, seed):
    rng = random.Random(seed)
    pink = kind in ("cherry", "flowering", "cherry_green")
    slim = kind in ("columnar", "conifer")
    wood = ("6b5141 886245 aa865b c2a772" if kind=="plane" else
            "452c39 5c3940 744949 935f50" if pink else "413039 583d39 72513e 916344")
    palette = list(map(rgb,(wood+" "+PAINT[kind]).split()))
    vox = {}

    def trunk(a, b, r):
        for i in range(n*2+1):
            p = a.lerp(b, i/(n*2))
            for x in range(round(p.x*n-r*n), round(p.x*n+r*n)+1):
                for y in range(round(p.y*n-r*n), round(p.y*n+r*n)+1):
                    vox[x,y,round(p.z*n)] = 0

    def tuft(x, y, z, w, d, h):
        for i in range(round((x-w)*n),round((x+w)*n)+1):
            for j in range(round((y-d)*n),round((y+d)*n)+1):
                for k in range(round((z-h)*n),min(n,round((z+h)*n)+1)):
                    power = abs((i/n-x)/w)**3+abs((j/n-y)/d)**3+abs((k/n-z)/h)**3
                    if power < 1+.16*math.sin(i*3+j*4-k*7):
                        vox[i,j,k] = 1

    # Tall plane trees have smaller trunks relative to their crowns.
    trunk(Vector(),Vector((0,0,.85 if kind=="palm" else .74)),.016 if slim or kind=="plane" else .025)
    if kind == "conifer":
        for k in range(5):
            r = .247-.037*k
            tuft(0,0,.335+.142*k,r,r,.112)
        tuft(0,0,.957,.055,.055,.062)
    elif kind == "palm":
        for k in range(9):
            a = 2*math.pi*k/9
            for j in range(8):
                t=j/7
                r=.345*t
                tuft(r*math.cos(a),r*math.sin(a),.85+.43*t-.53*t*t+.058*(k%2),.064,.064,.045)
    else:
        width = .168 if slim else .53 if pink else .47 if kind=="plane" else .39
        for i in range(7):
            a = i*2.4
            r = width*(.55+.1*rng.random())
            x, y = math.cos(a)*r,math.sin(a)*r
            z = (.335 if slim else .52 if pink else .55) + (.077 if slim else .037)*i
            trunk(Vector((0,0,z-.225)),Vector((x,y,z)),.006)
            tuft(x,y,z+.042,width*.44,width*.445,.153)
            if not slim:
                tuft(x*1.33,y*1.31,z-.034,width*.19,width*.21,.086)
        tuft(-.04,.02,.838,width*.58,width*.56,.161)
        tuft(.04,-.03,.721,width*.62,width*.61,.138)
    vox[0,0,n-1] = 1
    # Only exposed faces. Colour by neighbourhood, height and light access.
    mesh = lib.Mesh(kind+"_"+level,col)
    colors = []
    rng = random.Random(seed*37+n)
    for (x,y,z), leaf in vox.items():
        lit = not any((x,y,z+h) in vox for h in range(1, 1+n//4))
        if leaf:
            patch = math.sin(x//2*3+y//2*5+z//2*1.5)
            shade = round((z/n-.5)*3+.8+patch*.65+rng.uniform(-.64,.64)+1.75*lit)
            color = 4+max(0,min(5,shade))
        else:
            color = max(0,min(3,round(1.35+math.sin(x*5+y*3+z//3)*.7+rng.uniform(-.73,.73))))
        # Tangent ordering keeps outward normals on all six sides.
        for axis in range(3):
            for sign in (-1,1):
                adj = [x,y,z]
                adj[axis]+=sign
                if tuple(adj) in vox: continue
                origin = Vector((x,y,z+.5))
                origin[axis]+=sign*.5
                u,v = Vector(),Vector()
                u[(axis+1)%3]=sign*.5
                v[(axis+2)%3]=.5
                quad = [(origin+p)/n for p in (-u-v,u-v,u+v,-u+v)]
                if not leaf and not x and not y and kind=="plane":
                    # Keep the lower trunk close to a 0.55 m section across LODs.
                    # Top branches above the joint may have another width.
                    for p in quad:
                        if p.z < .34:
                            p.x *= n*.05
                            p.y *= n*.05
                mesh.face(quad, "Leaves")
                colors.extend([palette[color]]*4)
    obj=mesh.finish()
    layer=obj.data.color_attributes.new(name="Paint",type='FLOAT_COLOR',domain='POINT')
    layer.data.foreach_set("color",[f for c in colors for f in c])
    obj.data.color_attributes.active_color=layer
    return len(mesh.faces)


def grove():
    col=start("02 | Nine campus tree species · three resolutions")
    mat=lib.material("Leaves","ffffff")
    vc=mat.node_tree.nodes.new("ShaderNodeVertexColor")
    vc.layer_name="Paint"
    mat.node_tree.links.new(vc.outputs["Color"],mat.node_tree.nodes.get("Principled BSDF").inputs["Base Color"])
    counts={}
    for i,kind in enumerate(PAINT):
        for j,(level,n) in enumerate([("near",26),("mid",16),("far",9)]):
            counts[kind+"_"+level]=tree(col,kind,level,n,131+i)
            # Separate the models for editing in Blender. Godot instances the mesh only.
            lib.ASSET_OBJECTS[-1].location=((i%3)*1.6+j*5,(i//3)*1.6,0)
    export(1,lib.ASSET_OBJECTS)
    return counts


if __name__=="__main__":
    lib.protect_hand_edits(REPORT,SOURCES)
    OUT.mkdir(parents=True, exist_ok=True)
    SRC.mkdir(parents=True, exist_ok=True)
    report={"meshes":student(),"tree_quads":grove(),"generated_sources":lib.source_hashes(SOURCES)}
    REPORT.write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
    print("VOXEL CAMPUS",report)
