"""Native metre-scale trees keyed to individual visible trees on the source map.

The category describes the illustrated crown, not a botanical identification.
Source points are ground positions in the same projection as the buildings.
"""
import hashlib
import json
import math
import random
from pathlib import Path
from mathutils import Vector
import build_d201 as lib
from build_middle_sports import beam

ROOT = Path(__file__).resolve().parents[2]
COLORS = {"fir_dark":"#415c47","fir_light":"#668361","gold_dark":"#92804b","gold_light":"#d8ad57",
          "flower_dark":"#a26b83","flower_light":"#dc9eb2","palm_frond":"#668957","palm_leaf":"#87a153"}
HEIGHT = {"broadleaf":5.1,"conifer":6.0,"columnar":5.5,"flowering":4.1,"palm":5.7,"golden":4.7}

def one(col,label,kind,p,h,seed):
    """Each record has an independently selectable trunk and canopy mesh."""
    rng=random.Random(seed); mesh=lib.Mesh(label,col)
    x,y=p; spin=rng.uniform(0,math.tau)
    def pos(dx,dy,z): return (x+dx*h,y+dy*h,z*h)
    beam(mesh,pos(0,0,0),pos(.018,0,.77 if kind=="palm" else .56),min(.34,h*.055),"trunk")
    if kind=="conifer":
        for k,(base,peak,r) in enumerate(((.20,.66,.24),(.42,.83,.19),(.64,1.0,.13))):
            ring=[pos(r*math.cos(spin+i*math.tau/9),r*math.sin(spin+i*math.tau/9),base+(.04 if i%2 else 0)) for i in range(9)]
            mesh.face(ring[::-1],"fir_dark")
            for i,a in enumerate(ring): mesh.face([a,ring[(i+1)%9],pos(.015,0,peak)],"fir_light" if (k+i)%4==0 else "fir_dark")
    elif kind=="palm":
        for i in range(12):
            a=spin+i*math.tau/12; d=Vector((math.cos(a),math.sin(a))); side=Vector((-d.y,d.x))
            base=pos(.018,0,.76)
            mid=d*.16; tip=d*rng.uniform(.26,.35)
            crest=pos(mid.x,mid.y,.94+.05*(i%2))
            for sign in (-1,1):
                edge=mid+sign*side*.045
                mesh.face([base,crest,pos(edge.x,edge.y,.89)],"palm_frond")
                mesh.face([pos(edge.x,edge.y,.89),crest,pos(tip.x,tip.y,.70+.10*(i%3))],"palm_leaf")
    else:
        tones={"broadleaf":("leaf_dark","leaf","leaf_light"),"columnar":("leaf_dark","leaf","leaf_tip"),
               "flowering":("flower_dark","flower_light","flower_light"),"golden":("gold_dark","gold_light","gold_light")}[kind]
        narrow=kind=="columnar"
        for i in range(6):
            a=spin+math.tau*i/6
            r=rng.uniform(.038,.078) if narrow else rng.uniform(.115,.18)
            dx,dy=math.cos(a)*r,math.sin(a)*r
            z=rng.uniform(.53,.72)
            beam(mesh,pos(.012,0,.34),pos(dx,dy,z),h*.035,"trunk")
            rad=h*(.12 if narrow else .20)*rng.uniform(.87,1.1)
            lib.leaf_blob(mesh,pos(dx,dy,z),(rad,rad*.93,h*(.26 if narrow else .20)),tones[i%2],a)
        lib.leaf_blob(mesh,pos(0,0,.81),(.14*h if narrow else .205*h,.13*h if narrow else .195*h,.19*h),tones[2],spin)
    mesh.finish()

def build(region,ground,col):
    source=ROOT/"data/blender_models/vegetation_reference"/(region+".json")
    if not source.exists(): return [],[],[]
    data=json.loads(source.read_text(encoding="utf-8-sig"))
    for k,v in COLORS.items():lib.material(k,v)
    zones=[];positions=[];manifest=[];ids=set()
    for area in data["areas"]:
        poly=[ground(p) for p in area["polygon"]]
        zones.append(poly)
        for record in area["trees"]:
            key=record["id"]; kind=record["kind"]; p=ground(record["at"])
            if key in ids or kind not in HEIGHT: raise ValueError(f"Invalid tree {region}/{key}: {kind}")
            if not lib.inside(p,poly) and min(lib.near_segment(p,a,b) for a,b in zip(poly,poly[1:]+poly[:1]))>.02:
                raise ValueError(f"Tree outside its reference counting area: {region}/{key}")
            ids.add(key)
            seed=int(hashlib.sha256((region+"/"+key).encode()).hexdigest()[:8],16)
            h=float(record.get("height",HEIGHT[kind]*random.Random(seed).uniform(.90,1.10)))
            name="RefTree_"+key
            one(col,name,kind,p,h,seed)
            manifest.append({"id":key,"kind":kind,"mesh":name,"area":area["id"],"tree_index":len(positions)})
            positions.append([p.x,p.y,h])
    return zones,positions,manifest
