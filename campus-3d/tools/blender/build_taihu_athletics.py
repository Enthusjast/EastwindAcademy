"""Build the editable, plan-registered Taihu outdoor athletics study (not a campus).

Run using Blender --background --factory-startup --python-exit-code 1 --python this_file.
All geometry, including court markings, is native and local to the metric ground
plane. Keep the official reference in the ignored authoring folder.
"""
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as lib
from build_hightech_living import ccw, surface
from build_middle_sports import beam
from assemble_hightech_campus import capsule

ROOT=lib.ROOT
DATA=ROOT/"data/blender_models/taihu_athletics.json"
OUT=ROOT/"assets/blender_campus/taihu_athletics"
BLEND=ROOT/"art/blender/taihu_athletics/taihu_athletics.blend"
GLB=OUT/"taihu_athletics.glb"
REPORT=OUT/"build_report.json"
COLORS={"grass":"#85a269","verge":"#789652","road":"#888878","road_edge":"#c8bba0",
        "track":"#a65f50","track_edge":"#795448","lane":"#e0c7a9","pitch":"#5b8152",
        "pitch_light":"#658c5c","line":"#eee3c9","basket":"#b17f61","basket_key":"#965e47",
        "surround":"#a48b71","tennis":"#4b8980","tennis_edge":"#759785",
        "post":"#465b59","steel":"#adb5a1","rim":"#b85838","net":"#ded6b7"}

def read(path):
    return json.loads(path.read_text(encoding="utf-8"))

def fit(points):
    p=np.asarray(points,dtype=float)
    # Solve common radius, two tangent lengths, centre and tilt, not an ellipse.
    def residual(s):
        axis=np.array([math.sin(s[2]),math.cos(s[2])])
        q=p-s[:2]
        return np.linalg.norm(q-np.outer(np.clip(q@axis,-s[3],s[3]),axis),axis=1)-s[4]
    v=np.array([*p.mean(axis=0),0.,float(np.ptp(p[:,1])-np.ptp(p[:,0]))/2,float(np.ptp(p[:,0]))/2])
    for _ in range(24):
        jac=np.column_stack([(residual(v+dv)-residual(v-dv))/.0002 for dv in np.eye(5)*.0001])
        step=np.linalg.lstsq(jac,-residual(v),rcond=None)[0]
        v+=step
        if np.linalg.norm(step)<1e-7: break
    return v,float(abs(residual(v)).max())

def stroke(mesh,pts,width,z,color,loop=False):
    """Mitered independent ribbon, one visible layer even at bends."""
    pts=[Vector(p) for p in pts]
    rows=[]
    for i,p in enumerate(pts):
        prev=pts[(i-1)%len(pts)] if loop or i else p
        tail=pts[(i+1)%len(pts)] if loop or i+1<len(pts) else p
        a,b=(p-prev).normalized(),(tail-p).normalized()
        d=(a+b).normalized()
        n=Vector((-d.y,d.x))*width*.5/max(.5,d.dot(b if b.length else a))
        rows.append([p-n,p+n])
    for i in range(len(rows) if loop else len(rows)-1):
        l,r=rows[i]; ll,rr=rows[(i+1)%len(rows)]
        surface(mesh,[l,ll,rr,r],z,color)

def arc(center,radius,n=48,start=0,angle=math.tau):
    return [center+Vector((math.cos(start+i*angle/n),math.sin(start+i*angle/n)))*radius for i in range(n+(0 if abs(angle)==math.tau else 1))]

def frame(quad):
    a,b,c,d=quad
    return lambda u,v:a.lerp(b,u).lerp(d.lerp(c,u),v)

def coords(p,z):
    return (p.x,p.y,z)

def run():
    cfg=read(DATA); trace=read(ROOT/cfg["source_trace"]); feat=cfg["ground_features"]
    pr=cfg["reference_projection"]; unit=pr["unit"]; ox,oy=pr["origin"]
    ground=lambda p:Vector(((p[0]-ox)*unit,(oy-p[1])*unit))
    rings={item["id"]:item["polygon"] for item in trace["surfaces"]}
    lib.protect_hand_edits(REPORT,[BLEND,GLB])
    BLEND.parent.mkdir(parents=True,exist_ok=True);OUT.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    col=lib.collection("Taihu_Outdoor_Sports_Editable")
    for k,v in COLORS.items():lib.material(k,v)
    mesh=lambda name:lib.Mesh(name,col)
    obs=[]
    def obstacle(name,a,b,width,h):
        d=b-a; p=(a+b)/2
        obs.append({"id":name,"center":[p.x,-p.y],"size":[max(.10,d.length),h,width],"yaw":math.atan2(d.y,d.x)})
    # Rectangular cut-out of this study, not a made-up campus perimeter.
    left,top,right,bottom=cfg["source_crop_px"]
    corners=[ground(p) for p in [(left,top),(right,top),(right,bottom),(left,bottom)]]
    base=mesh("StudyArea_Lawn")
    base.prism(ccw(corners),-.18,-.015,"grass");base.finish()
    # Clip the visible north-gate road to this exact source crop (Liang–Barsky).
    road=mesh("NorthGate_RoadFragment")
    r=next(s["line"] for s in trace["roads"] if s["id"]=="north_gate_to_athletics")
    clipped=[]
    for a,b in zip(r,r[1:]):
        dx,dy=b[0]-a[0],b[1]-a[1]; lo,hi=0.,1.
        for p,q in [(-dx,a[0]-left),(dx,right-a[0]),(-dy,a[1]-top),(dy,bottom-a[1])]:
            if p<0:lo=max(lo,q/p)
            elif p>0:hi=min(hi,q/p)
            elif q<0:lo=2.
        if lo>hi:continue
        for t in (lo,hi):
            pt=ground((a[0]+dx*t,a[1]+dy*t))
            if not clipped or (clipped[-1]-pt).length>.001:clipped.append(pt)
    for width,h,color in [(3.6,.001,"road_edge"),(3.05,.012,"road")]:
        stroke(road,clipped,width,h,color)
    road.finish()
    (cx,cy,tilt,half,radius),err=fit(rings["track"])
    center=ground((cx,cy));axis=Vector((math.sin(tilt),-math.cos(tilt)))
    cross=Vector((-axis.y,axis.x))
    half*=unit;radius*=unit
    lanes=feat["track"]["lane_count"]; lane=feat["track"]["lane_width_m"]
    def oval(r):return capsule(center,axis,cross,half,r)
    track=mesh("Track_Oval")
    surface(track,oval(radius+.21),.018,"track_edge")
    surface(track,oval(radius),.035,"track")
    surface(track,oval(radius-lanes*lane),.050,"pitch")
    track.finish()
    runup=mesh("Track_WestSprintChute")
    srect=[ground(p) for p in feat["west_sprint_straight"]["image_outline_px"]]
    surface(runup,srect,.022,"track")
    # Mark only the two extensions beyond the oval tangent region. Parts
    # beneath the oval are occluded by its separately modelled top surface.
    sprint=frame(srect)
    for i in range(lanes+1):
        stroke(runup,[sprint(i/lanes,0),sprint(i/lanes,1)],.14,.031,"lane")
    runup.finish()
    paint=mesh("Track_LanePaint")
    for i in range(lanes+1):stroke(paint,oval(radius-i*lane),.23,.065,"lane",True)
    for i in range(lanes):
        a=center+axis*(half-.6)-cross*(radius-i*lane)
        stroke(paint,[a,a+cross*lane],.16,.070,"line")
    paint.finish()
    pitch=mesh("Football_Pitch"); q=[ground(p) for p in feat["football"]["painted_corners_px"]]; fp=frame(q)
    for i in range(12):
        surface(pitch,[fp(0,i/12),fp(1,i/12),fp(1,(i+1)/12),fp(0,(i+1)/12)],.078,"pitch" if i%2 else "pitch_light")
    def mark(m,points,z=.095,loop=False,w=.24):stroke(m,points,w,z,"line",loop)
    mark(pitch,q,loop=True);mark(pitch,[fp(0,.5),fp(1,.5)])
    mark(pitch,arc(fp(.5,.5),9.15),loop=True)
    goal=mesh("Football_Goals")
    for j,end in enumerate((0,1)):
        sign=1 if end==0 else -1
        for wide,d in [(.61,.157),(.28,.052)]:
            u,v=(1-wide)/2,(1+wide)/2
            mark(pitch,[fp(u,end),fp(u,end+sign*d),fp(v,end+sign*d),fp(v,end)])
        mid=fp(.5,end); across=(fp(.9,end)-fp(.1,end)).normalized()
        inside=(fp(.5,.5)-mid).normalized()
        spot=mid+inside*11
        surface(pitch,arc(spot,.20,12),.10,"line")
        # Keep only the penalty arc outside the box, not a full second circle.
        angles=[math.radians(37+k*106/24) for k in range(25)]
        mark(pitch,[spot+across*(9.15*math.cos(t))+inside*(9.15*math.sin(t)) for t in angles])
        posts=[mid+across*s*3.66 for s in (-1,1)]
        for k,p in enumerate(posts):
            beam(goal,coords(p,.08),coords(p,2.50),.14,"line")
            obstacle(f"goal_{j}_{k}",p-across*.075,p+across*.075,.15,2.5)
            beam(goal,coords(p,2.5),coords(p-inside*1.45,.12),.08,"steel")
        beam(goal,coords(posts[0],2.5),coords(posts[1],2.5),.13,"line")
        for k in range(15):
            p=posts[0].lerp(posts[1],k/14)
            beam(goal,coords(p,2.45),coords(p-inside*1.45,.12),.042,"net")
        for k in range(1,6):
            h=k/6
            beam(goal,coords(posts[0]-inside*1.45*(1-h),.12+2.33*h),coords(posts[1]-inside*1.45*(1-h),.12+2.33*h),.042,"net")
        obstacle(f"goal_{j}_net",posts[0]-inside*1.3,posts[1]-inside*1.3,.15,2.35)
    pitch.finish();goal.finish()
    for kind,color in [("basketball","surround"),("tennis","tennis_edge")]:
        skirt=mesh(kind.title()+"_CourtPad")
        outlines=feat[kind].get("separate_pads_px",[rings[kind]])
        for poly in outlines:surface(skirt,[ground(p) for p in poly],.035,color)
        skirt.finish()
    for i,quad in enumerate(feat["basketball"]["painted_quads_px"]):
        key=f"Basketball_{i+1:02d}"; court=mesh(key+"_Surface"); stands=mesh(key+"_Hoops")
        q=[ground(p) for p in quad];pos=frame(q)
        surface(court,q,.048,"basket");mark(court,q,loop=True);mark(court,[pos(0,.5),pos(1,.5)])
        mark(court,arc(pos(.5,.5),1.8,32),loop=True,w=.12)
        for side in (0,1):
            sign=1 if side==0 else -1
            mid=pos(.5,side)
            u=(pos(1,side)-pos(0,side)).normalized()
            v=(pos(.5,1-side)-mid).normalized()
            p=mid-v*.56
            # Flat posts use the authoring frame, not an axis-aligned proxy.
            beam(stands,coords(p,.06),coords(p,3.00),.15,"post")
            obstacle(f"basket_{i+1}_{side}",p-u*.09,p+u*.09,.18,3)
            board=mid+v*.90
            beam(stands,coords(p,2.3),coords(board,3.16),.12,"steel")
            stands.box(coords(board,3.32),(1.65,.10,1.05),"line",math.atan2(u.y,u.x))
            stands.box(coords(board+v*.067,3.25),(.57,.035,.38),"steel",math.atan2(u.y,u.x))
            rim=board+v*.34
            ring=arc(rim,.23,16)
            for a,b in zip(ring,ring[1:]+ring[:1]):beam(stands,coords(a,3.05),coords(b,3.05),.075,"rim")
            paintkey=[pos(.33,side),pos(.67,side),pos(.67,side+sign*.195),pos(.33,side+sign*.195)]
            surface(court,paintkey,.059,"basket_key");mark(court,paintkey,loop=True,w=.14)
            for arc_radius,centre in [(1.8,pos(.5,side+sign*.195)),(6.1,rim)]:
                mark(court,[centre+u*arc_radius*math.cos(j*math.pi/32)+v*arc_radius*math.sin(j*math.pi/32) for j in range(33)],w=.14)
        court.finish();stands.finish()
    for i,k in enumerate(("complete_painted_quad_px","partial_painted_quad_px")):
        q=[ground(p) for p in feat["tennis"][k]];pos=frame(q);court=mesh("Tennis_FullCourt" if i==0 else "Tennis_VisibleHalf")
        surface(court,q,.048,"tennis")
        for u in (0,.125,.875,1):mark(court,[pos(u,0),pos(u,1)],w=.12)
        rows=(0,.23,.77,1) if i==0 else (.54,1)
        for t in rows:
            margin=.125 if t not in (0,1) else 0
            mark(court,[pos(margin,t),pos(1-margin,t)],w=.12)
        mark(court,[pos(.5,.23 if i==0 else 0),pos(.5,.77 if i==0 else .54)],w=.12)
        if i==0:
            net=mesh("Tennis_PostsAndNet");a,b=pos(-.045,.5),pos(1.045,.5)
            for p in (a,b):beam(net,coords(p,.06),coords(p,1.13),.12,"post")
            heights=lambda t:1.08-.15*math.sin(t*math.pi)
            for j in range(21):
                t=j/20;p=a.lerp(b,t)
                beam(net,coords(p,.15),coords(p,heights(t)),.04,"steel")
                if j==20:break
                n=a.lerp(b,(j+1)/20)
                for row in (0,.33,.66,1):
                    beam(net,coords(p,.15+(heights(t)-.15)*row),coords(n,.15+(heights((j+1)/20)-.15)*row),.06 if row==1 else .035,"line" if row==1 else "steel")
            beam(net,coords(b,.15),coords(b,1.08),.04,"steel")
            obstacle("tennis_net",a,b,.10,1.1);net.finish()
        court.finish()
    # Write derived physics to a sidecar: don't rewrite the hand-authored source file.
    sidecar=ROOT/"data/blender_models/taihu_athletics_layout.json"
    layout={"sports_obstacles":obs,"track_fit":{"center_px":[cx,cy],"half_straight_m":half,
            "radius_m":radius,"tilt_radians":tilt,"max_trace_error_px":err}}
    bpy.context.scene["accuracy"]=cfg["accuracy"];bpy.context.scene.unit_settings.system="METRIC"
    for o in lib.ASSET_OBJECTS:o["study"]="taihu_athletics"
    lib.export(lib.ASSET_OBJECTS,GLB)
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND))
    sidecar.write_text(json.dumps(layout,indent=2),encoding="utf-8")
    report={"mesh_objects":len(lib.ASSET_OBJECTS),"image_textures":0,"generated_sources":lib.source_hashes([BLEND,GLB]),**layout["track_fit"]}
    REPORT.write_text(json.dumps(report,indent=2),encoding="utf-8")
    print("TAIHU_ATHLETICS_BUILD",len(lib.ASSET_OBJECTS),"meshes",len(obs),"collision fixtures; max trace residual (px)",err)
if __name__=="__main__":run()
