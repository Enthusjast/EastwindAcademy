"""Editable metre-scale campus walker. Modelled from cross sections rather than sprites.

Coordinates below: right, FORWARD, height (metres). Forward becomes +Z in Godot.
Pivot nodes are a lightweight rigid rig; the same joint names drive in-game gait.
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).parent))
import build_d201 as lib

ROOT = lib.ROOT
BLEND = ROOT / "art/blender/campus_student/campus_student.blend"
GLB = ROOT / "assets/student/campus_student.glb"
REPORT = GLB.parent / "build_report.json"
COLORS = {
    "JacketCloth":"#348b84","JacketShade":"#255866","JacketLight":"#66a99a",
    "CottonIvory":"#f3dfb2","CottonShadow":"#c6b999","Canvas":"#c77744","Leather":"#804b34",
    "Buckle":"#f3c16d","Jeans":"#344c61","JeansLight":"#496478","JeanCuff":"#63747b",
    "Skin":"#e6a175","SkinWarm":"#bf7758","SkinLight":"#f1b58c",
    "Hair":"#3c302e","HairLight":"#654837","ShoeDark":"#38474d","Rubber":"#e7ddbd",
}

def xyz(pos):
    return Vector((pos[0], -pos[1], pos[2]))

def run():
    lib.protect_hand_edits(REPORT, [BLEND, GLB])
    BLEND.parent.mkdir(exist_ok=True, parents=True); GLB.parent.mkdir(exist_ok=True, parents=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = 'METRIC'
    col = lib.collection("CampusWalker_Editable")
    for key, color in COLORS.items(): lib.material(key,color)
    nodes={}; origins={}
    def joint(name, p, parent):
        n = bpy.data.objects.new(name,None)
        n.empty_display_type='PLAIN_AXES'; n.empty_display_size=.055
        col.objects.link(n); nodes[name]=n; origins[name]=xyz(p)
        if parent: n.parent=nodes[parent]
        n.location=origins[name]-(origins[parent] if parent else Vector((0,0,0)))
        return n
    meshes=[]
    def part(name, rig, faces):
        m=lib.Mesh(name,col)
        for points,mat in faces:
            # Author from front; reverse the horizontal handedness when storing Blender XYZ.
            m.face([xyz(p)-origins[rig] for p in reversed(points)],mat)
        obj=m.finish();obj.parent=nodes[rig];meshes.append(obj)
        return obj
    def shell(name, rig, rows, mat, count=10, phase=0):
        # row: centre right, centre forward, elevation, x-radius, depth-radius
        rings=[]
        for x,f,z,w,d in rows:
            rings.append([(x+w*math.cos(2*math.pi*(i+.5)/count+phase),
                           f+d*math.sin(2*math.pi*(i+.5)/count+phase),z) for i in range(count)])
        faces=[(list(reversed(rings[0])),mat),(rings[-1],mat)]
        for a,b in zip(rings,rings[1:]):
            for i in range(count):
                j=(i+1)%count
                faces.append(([a[i],a[j],b[j],b[i]],mat))
        return part(name,rig,faces)
    def front(name,rig,outline,thick,mat):
        # outline viewed from the front: left-bottom -> right-bottom -> top.
        # Mirroring a left eye, lapel or pocket also mirrors its winding.
        # Restore the outward face so the game does not cull one side.
        winding=sum(a[0]*b[2]-b[0]*a[2] for a,b in zip(outline,outline[1:]+outline[:1]))
        if winding<0: outline=list(reversed(outline))
        back=[(x,f-thick,z) for x,f,z in outline]
        faces=[(list(reversed(outline)),mat),(back,mat)]
        for i in range(len(back)):
            j=(i+1)%len(back);faces.append(([outline[i],outline[j],back[j],back[i]],mat))
        return part(name,rig,faces)

    joint("StudentRig",(0,0,0),None)
    joint("Pelvis",(0,0,.865),"StudentRig")
    joint("Spine",(0,0,.945),"Pelvis")
    joint("Neck",(0,.008,1.415),"Spine")
    shell("HipYoke","Pelvis",[(0,-.006,.79,.15,.096),(0,-.012,.865,.17,.11),(0,0,.94,.147,.09)],"Jeans")
    shell("ShapedFieldJacket","Spine",[(0,0,.853,.157,.102),(0,-.004,.895,.184,.126),(0,-.012,1.008,.17,.123),(0,-.008,1.19,.189,.127),(0,0,1.292,.221,.134),(0,-.004,1.35,.201,.107),(0,-.002,1.382,.097,.076)],"JacketCloth",12)
    shell("RibbedWaist","Spine",[(0,.001,.858,.163,.105),(0,0,.884,.18,.122),(0,-.003,.907,.181,.126)],"JacketShade",12)
    front("CreamCottonShirt","Spine",[(-.033,.12,.893),(.033,.12,.893),(.049,.132,1.267),(.076,.103,1.343),(0,.106,1.368),(-.074,.103,1.342),(-.049,.132,1.267)],.014,"CottonIvory")
    for s in (-1,1):
        front("Lapel"+str(s),"Spine",[(s*.041,.136,1.265),(s*.111,.114,1.327),(s*.083,.093,1.373),(s*.032,.119,1.34)],.015,"JacketLight")
        front("PatchPocket"+str(s),"Spine",[(s*.058,.124,.974),(s*.133,.097,1.017),(s*.137,.094,1.058),(s*.063,.124,1.017)],.007,"JacketShade")
    shell("WarmNeck","Neck",[(0,.008,1.343,.061,.062),(0,.014,1.433,.064,.061)],"SkinWarm")
    shell("FaceJawAndCheeks","Neck",[(0,.034,1.407,.054,.054),(0,.03,1.430,.089,.084),(0,.020,1.477,.116,.113),(0,.019,1.546,.128,.12),(0,.008,1.610,.12,.105),(0,0,1.645,.09,.09)],"Skin",12)
    for s in (-1,1):
        shell("Ear"+str(s),"Neck",[(s*.116,.004,1.472,.014,.024),(s*.124,.007,1.500,.02,.025),(s*.119,.002,1.530,.015,.018)],"SkinWarm",8)
        front("Eye"+str(s),"Neck",[(s*.032,.141,1.524),(s*.064,.132,1.525),(s*.064,.131,1.543),(s*.032,.139,1.541)],.01,"Hair")
    front("NoseBridge","Neck",[(-.014,.141,1.490),(.015,.141,1.490),(.009,.146,1.503),(0,.137,1.523),(-.007,.138,1.519)],.014,"Skin")
    front("Mouth","Neck",[(-.019,.128,1.469),(.019,.128,1.469),(.014,.129,1.477),(-.019,.129,1.476)],.009,"SkinWarm")
    # Irregular fringe contour sweeps diagonally; nape and sides extend much
    # lower than the fringe. Not a uniform cap or a floating detached hat.
    n=14; rims=[]
    for ring in range(5):
        rim=[]
        for i in range(n):
            a=2*math.pi*(i+.25)/n
            side=math.cos(a);fw=math.sin(a)
            if ring==0: w,d,z=.127,.127,1.485+.079*max(fw,0)-.023*max(-fw,0)+.017*side
            elif ring==1:w,d,z=.141,.14,1.588+.014*side
            elif ring==2:w,d,z=.142,.132,1.631+.012*side
            elif ring==3:w,d,z=.112,.107,1.671+.009*side
            else:w,d,z=.057,.063,1.7-.004*(1-side)
            rim.append((-.009*ring/4+w*side,-.009+d*fw,z))
        rims.append(rim)
    faces=[(list(reversed(rims[0])),"Hair"),(rims[-1],"HairLight")]
    for k,(a,b) in enumerate(zip(rims,rims[1:])):
        for i in range(n):
            j=(i+1)%n;faces.append(([a[i],a[j],b[j],b[i]],"HairLight" if k>=2 and 3<=i<=6 else "Hair"))
    part("SideSweptHair","Neck",faces)
    front("SweptFringe","Neck",[(-.108,.079,1.547),(-.063,.132,1.57),(-.059,.137,1.551),(.027,.137,1.582),(.025,.14,1.568),(.107,.094,1.594),(.083,.102,1.629),(-.038,.129,1.621),(-.114,.063,1.595)],.013,"Hair")
    # Campus backpack: softly tapered canvas and raised rolled flap; straps
    # follow the shoulders around to the front of the actual jacket.
    shell("Bookbag","Spine",[(0,-.134,.941,.104,.05),(0,-.155,.976,.147,.073),(0,-.159,1.125,.153,.089),(0,-.145,1.255,.126,.068),(0,-.129,1.297,.093,.048)],"Canvas",10)
    shell("FoldoverFlap","Spine",[(0,-.19,1.15,.124,.054),(0,-.187,1.196,.14,.061),(0,-.164,1.26,.13,.056)],"Leather",10)
    for s in (-1,1):
        for i,(p,q) in enumerate(zip([(.12,-.17,1.23),(.143,-.058,1.355),(.135,.034,1.366),(.118,.101,1.321),(.11,.132,1.205)],[(.143,-.058,1.355),(.135,.034,1.366),(.118,.101,1.321),(.11,.132,1.205),(.118,.11,1.092)])):
            front("WovenStrap%d_%d"%(s,i),"Spine",[(s*p[0]-.016,p[1],p[2]),(s*p[0]+.016,p[1],p[2]),(s*q[0]+.016,q[1],q[2]),(s*q[0]-.016,q[1],q[2])],.009,"Leather")
        shell("Buckle%d"%s,"Spine",[(s*.111,.131,1.196,.019,.011),(s*.111,.131,1.218,.019,.011)],"Buckle",6)

    for suffix,s in [("L",-1),("R",1)]:
        hip=.10*s; knee=.111*s; ankle=.12*s
        up="Hip"+suffix; lo="Knee"+suffix; foot="Ankle"+suffix
        joint(up,(hip,0,.852),"Pelvis");joint(lo,(knee,.016,.476),up);joint(foot,(ankle,-.007,.109),lo)
        shell("DenimThigh"+suffix,up,[(knee,.012,.445,.076,.079),(knee,.012,.51,.081,.083),(s*.11,-.004,.673,.093,.097),(hip,-.009,.817,.103,.108),(hip,0,.856,.086,.094)],"Jeans",10)
        shell("TaperedCalf"+suffix,lo,[(ankle,-.007,.127,.059,.065),(ankle,-.016,.215,.067,.074),(s*.114,-.017,.351,.079,.088),(knee,.015,.458,.074,.075),(knee,.016,.49,.068,.074)],"JeansLight",10)
        shell("RolledCuff"+suffix,lo,[(ankle,-.005,.125,.064,.071),(ankle,-.01,.163,.068,.075)],"JeanCuff",10)
        shell("Sole"+suffix,foot,[(ankle,.045,.003,.071,.147),(ankle,.047,.033,.08,.151),(ankle,.043,.046,.077,.148)],"Rubber",10)
        shell("Sneaker"+suffix,foot,[(ankle,.045,.037,.077,.148),(ankle,.043,.067,.077,.14),(ankle,.018,.102,.069,.118),(ankle,-.004,.134,.063,.074)],"ShoeDark",10)
        front("Laces"+suffix,foot,[(ankle-.040,.128,.077),(ankle+.04,.128,.077),(ankle+.037,.099,.099),(ankle-.037,.099,.099)],.005,"CottonIvory")
        upper="Shoulder"+suffix; fore="Elbow"+suffix; hand="Wrist"+suffix
        joint(upper,(s*.194,.001,1.301),"Spine");joint(fore,(s*.243,-.013,1.084),upper);joint(hand,(s*.247,.022,.886),fore)
        shell("RaglanSleeve"+suffix,upper,[(s*.242,-.012,1.052,.057,.061),(s*.24,-.014,1.126,.069,.071),(s*.226,-.01,1.225,.077,.079),(s*.20,-.002,1.294,.084,.092),(s*.19,-.003,1.33,.065,.068)],"JacketCloth",10)
        shell("LowerSleeve"+suffix,fore,[(s*.247,.020,.888,.047,.048),(s*.249,.012,.959,.054,.061),(s*.243,-.013,1.057,.061,.063),(s*.243,-.012,1.098,.056,.060)],"JacketCloth",10)
        shell("KnitCuff"+suffix,fore,[(s*.247,.023,.878,.043,.047),(s*.247,.016,.919,.052,.054)],"CottonIvory",10)
        shell("HandAndFingers"+suffix,hand,[(s*.247,.027,.786,.031,.039),(s*.252,.031,.803,.04,.046),(s*.25,.032,.846,.043,.055),(s*.247,.023,.886,.039,.043)],"Skin",8)

    bpy.context.scene["note"]="Original playable student, metres. +Z up, front towards -Y. External self-owned sheets override in Godot."
    bpy.context.view_layer.update()
    bounds=[(m.matrix_world @ v.co).z for m in meshes for v in m.data.vertices]
    assert abs(max(bounds)-1.70)<.002 and abs(min(bounds))<.005, (min(bounds),max(bounds))
    for area in bpy.context.screen.areas:
        if area.type=="VIEW_3D":
            space=area.spaces.active; region=space.region_3d
            region.view_perspective="ORTHO"; region.view_distance=2.8; region.view_location=(0,0,.86)
            region.view_rotation=Vector((-.5,.94,-.34)).to_track_quat("-Z","Y")
            space.shading.color_type="MATERIAL"
    bpy.context.preferences.filepaths.save_version=0
    lib.export([*nodes.values(),*meshes],GLB)
    bpy.ops.object.select_all(action="DESELECT"); bpy.context.view_layer.objects.active=nodes["StudentRig"]
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND))
    REPORT.write_text(json.dumps({"source_height_m":round(max(bounds)-min(bounds),4),
        "floor_to_crown_m":round(max(bounds),4),"meshes":len(meshes),"joints":list(nodes),
        "generated_sources":lib.source_hashes([BLEND,GLB])},indent=2),encoding="utf-8")
    print("CAMPUS_STUDENT",len(meshes),"meshes",len(nodes),"pivots",min(bounds),max(bounds))
if __name__=="__main__": run()
