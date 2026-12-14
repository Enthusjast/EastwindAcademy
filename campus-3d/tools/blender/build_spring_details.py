"""Daylight campus kit. No edits to the traced Blender buildings or walks.
Extract framed bays from actual exported glass faces, including translated
dorms. Sample new low meadow plants only on known clear native ground."""
import json
from math import pi, sin, cos, tau
from pathlib import Path
import random
import struct
import sys
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0,str(Path(__file__).parent))
import build_d201 as lib

ROOT=lib.ROOT
ART=ROOT/"art/blender/campus_spring"
OUT=ROOT/"assets/campus_spring"
SOURCE=ART/"campus_details.blend"
KIT=OUT/"campus_details.glb"
REPORT=OUT/"build_report.json"
REGIONS=["east","middle","west","north","south","hightech"]
COLORS={"AshWood":"b47746","SeatEdge":"8e5135","Navy":"224153","Frame":"c1d0cd",
        "Enamel":"236766","RoofTile":"30817b","Ink":"1f3949","Paper":"fff2ce",
        "Edge":"efa854","Recess":"405c66","Sill":"e0ded0","Shadow":"435861",
        "Tip":"bad867","Blade":"6aa451","Root":"3c7851","Flax":"fff6d5",
        "Center":"ffc93f","Bloom":"ffa695","Bluebell":"9696db"}

class SurfaceReader:
    def __init__(self,path):
        with path.open("rb") as stream:
            stream.seek(12)
            size,=struct.unpack("<I",stream.read(4))
            assert stream.read(4)==b"JSON"
            self.doc=json.loads(stream.read(size))
            stream.read(8)
            self.data=stream.read()
    def array(self,index):
        a=self.doc["accessors"][index]
        view=self.doc["bufferViews"][a["bufferView"]]
        size={"SCALAR":1,"VEC3":3}[a["type"]]
        dtype=np.dtype({5121:"u1",5123:"<u2",5125:"<u4",5126:"<f4"}[a["componentType"]])
        return np.ndarray((a["count"],size),dtype,buffer=self.data,
            offset=view.get("byteOffset",0)+a.get("byteOffset",0),
            strides=(view.get("byteStride",size*dtype.itemsize),dtype.itemsize))
    def surfaces(self,ground=False):
        for node in self.doc["nodes"]:
            if "mesh" not in node: continue
            assert not any(k in node for k in ("scale","rotation","matrix","children")),node["name"]
            if ground and ("Tree_" in node["name"] or "Grass" in node["name"] or "RefTree" in node["name"]):continue
            for p in self.doc["meshes"][node["mesh"]]["primitives"]:
                mat=self.doc["materials"][p["material"]]["name"].split(".")[0]
                if not ground and "glass" not in mat and "window" not in mat and mat!="academic_blue":continue
                verts=self.array(p["attributes"]["POSITION"])+np.array(node.get("translation",[0,0,0]))
                yield mat,verts,self.array(p["indices"]).ravel(),self.array(p["attributes"]["NORMAL"])

def apertures(path):
    result={}
    for _,verts,idx,norm in SurfaceReader(path).surfaces():
        if len(idx)%6:continue
        faces=idx.reshape(-1,6)
        pts=verts[faces]
        n=norm[faces[:,0]]
        pos=pts.mean(1)
        hi=pts.max(1); lo=pts.min(1)
        d=hi-lo
        w=np.hypot(d[:,0],d[:,2])
        h=d[:,1]
        square=np.logical_or(abs(pts[:,:,1]-lo[:,1,None])<.001,abs(pts[:,:,1]-hi[:,1,None])<.001).all(1)
        vertical=(abs(n[:,1])<.005)&(h>.57)&(h<3.7)&(w>.50)&(w<4.6)&(lo[:,1]>.38)&square
        thickness=np.max(abs(np.sum((pts-pos[:,None,:])*n[:,None,:],axis=-1)),axis=1)
        # Ignore back faces of boxed glazing when they share the same bay.
        for i in np.flatnonzero(vertical&(thickness<.002)):
            c=(hi[i]+lo[i])*.5
            key=tuple(np.rint(c*4).astype(int))
            result.setdefault(key,[*c,n[i,0],n[i,2],w[i],h[i]])
    return np.round(list(result.values()),4).tolist() if result else []

def landscaping(doc,rng):
    # Use Blender's BVH for exclusion. Roads, lake edges, courts, stairs,
    # bridges and paths all participate with their actual triangle footprints.
    points=[]; polygons=[]; grass=set()
    for mat,v,idx,_ in SurfaceReader(ROOT/doc["assets"][0]).surfaces(True):
        if mat=="grass":
            grass.update(range(len(polygons),len(polygons)+len(idx)//3))
        polygons.extend((idx.astype(np.int32).reshape(-1,3)+len(points)).tolist())
        points.extend(v.tolist())
    for p in doc["parts"]:
        poly=p["polygon"]
        polygons.append(list(range(len(points),len(points)+len(poly))))
        points.extend((x,1.,-z) for x,z in poly)
    bvh=BVHTree.FromPolygons(points,polygons)
    def clear(x,z):
        h=bvh.ray_cast((x,6.,z),(0,-1,0),10.)
        return h[2] in grass and abs(h[0].y)<.12
    beds=[]
    x0,y0,x1,y1=doc["bounds"]
    # Small native plants around trunks and open lawns. Each tuft is an
    # instance of a voxel grass / flower model with a local radial spread.
    def tuft(x,z,kind,size):
        if not clear(x,z):return
        if not all(clear(x+dx*size,z+dz*size) for dx,dz in ((.45,0),(-.45,0),(0,.45),(0,-.45))):return
        beds.append([round(x,3),round(z,3),kind,round(size,2),round(rng.random()*tau,3)])
    for x,y,h in doc["trees"]:
        for j in range(6):
            a=rng.random()*tau
            r=rng.uniform(.36,.99)
            tuft(x+cos(a)*r,-y+sin(a)*r,rng.choice((0,1,1,1,2)),rng.uniform(.72,1.29))
    for _ in range(min(18500,int((x1-x0)*(y1-y0)*.049))):
        x=rng.uniform(x0,x1); z=-rng.uniform(y0,y1)
        if not clear(x,z):continue
        kind=rng.choice((0,0,0,1,2,3))
        for _ in range(4 if kind>1 else 2):
            tuft(x+rng.uniform(-.96,.96),z+rng.uniform(-.8,.8),kind,rng.uniform(.58,1.12))
    return beds

def frame(col):
    m=lib.Mesh("WindowCasement",col)
    for x in [-.483,.483]:
        m.box((x,-.026,0),(.034,.072,1.),"Frame")
    for z in [-.48,.48]:
        m.box((0,-.024,z),(1.,.074,.04),"Frame")
    m.box((0,-.031,-.495),(1.065,.166,.037),"Sill")
    m.box((0,-.030,.19),(.952,.033,.017),"Frame")
    m.box((.039,-.032,-.142),(.021,.044,.66),"Frame")
    m.box((0,-.012,.43),(.943,.014,.067),"Recess")
    m.finish()
    m=lib.Mesh("StoneStringcourse",col)
    m.box((0,0,.13),(1,.076,.26),"Shadow")
    m.box((0,0,.275),(1,.108,.045),"Sill")
    m.finish()

def plants(col):
    # Square stems on the same 5 cm grid as the student. Shared by all cells.
    for k in range(4):
        m=lib.Mesh("Meadow%d"%k,col)
        rng=random.Random(513+k)
        sites=[(x,y) for x in range(-5,6) for y in range(-5,6) if x*x+y*y<=30]
        for i,(x,y) in enumerate(rng.sample(sites,14 if k==1 else 10)):
            h=rng.choice([2,3,4,5] if k==1 else [1,2,3])*.05
            x,y=x*.05,y*.05
            m.box((x,y,h*.5-.009),(.049,.049,h+.02),"Root" if i%3 else "Blade")
            m.box((x,y,h+.024),(.049,.049,.049),"Blade" if i%3 else "Tip")
            if k>=2 and i<3:
                z=h+.094
                m.box((x,y,z-.022),(.029,.029,.055),"Root")
                for dx,dy,dz in [(1,0,0),(-1,0,0),(0,1,0),(0,-1,0)]:
                    m.box((x+dx*.04,y+dy*.04,z+dz*.04),(.04,.04,.04),
                          "Bluebell" if k==3 else ("Bloom" if i==1 else "Flax"))
                m.box((x,y,z+.01),(.042,.042,.056),"Center")
        m.finish()

def transit(col):
    # A single 3 m module for outlines missing their visible fence. X is the
    # span, with the post at the start so adjacent panels do not double it.
    rail=lib.Mesh("FenceBay",col)
    rail.box((-1.5,0,.54),(.19,.19,1.12),"Navy")
    rail.box((-1.5,0,1.115),(.21,.21,.061),"Sill")
    rail.box((-1.5,0,.13),(.27,.27,.28),"Sill")
    for z in (.61,.996):
        rail.box((0,0,z),(3.,.10,.091),"Enamel")
    rail.finish()
    m=lib.Mesh("WaitingPavilion",col)
    for x in (-2.2,2.2):
        m.box((x,1.8,1.238),(.126,.126,2.48),"Ink")
        m.box((x,1.8,.13),(.24,.24,.26),"Frame")
        m.box((x,1.8,2.34),(.19,1.92,.094),"Navy")
    for i in range(9):
        y=.78+i*.252
        z=2.436+.187*(1-((i-4)/4)**2)
        m.box((0,y,z),(5.,.259,.074),"RoofTile" if i%2 else "Enamel")
        m.box((0,y-.121,z+.032),(5.01,.023,.034),"Frame")
    for sign in (-1,1):
        m.box((0,1.8+sign*1.05,2.445),(5.05,.109,.225),"Navy")
        m.box((0,1.8+sign*1.109,2.361),(5.06,.010,.039),"Edge")
    for i in range(5):
        m.box((0,1.9+.10*i,.479),(3.19,.083,.071),"AshWood")
    for i in range(3):
        m.box((0,2.302+.012*i,.66+.106*i),(3.19,.067,.087),"SeatEdge" if i==0 else "AshWood")
    for x in (-1.23,1.23):
        m.box((x,2.1,.22),(.086,.42,.44),"Ink")
        m.box((x,2.30,.532),(.068,.069,.79),"Ink")
    m.finish()
    m=lib.Mesh("Wayfinder",col)
    m.box((0,0,.76),(.103,.103,1.52),"Ink")
    m.box((0,0,.077),(.181,.181,.154),"Frame")
    m.box((0,0,1.657),(1.246,.091,.528),"Navy")
    m.box((0,0,1.93),(1.266,.124,.043),"Edge")
    for s in (-1,1):
        m.box((0,.05*s,1.466),(1.23,.018,.075),"Enamel")
        m.box((0,.052*s,1.882),(1.218,.017,.008),"Paper")
    m.finish()

def main():
    OUT.mkdir(parents=True,exist_ok=True); ART.mkdir(parents=True,exist_ok=True)
    layouts=[OUT/(r+".json") for r in REGIONS]
    lib.protect_hand_edits(REPORT,[SOURCE,KIT,*layouts])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system="METRIC"
    col=lib.collection("CampusArchitecturalDetails")
    for key,c in COLORS.items():lib.material(key,c)
    frame(col);plants(col);transit(col)
    lib.export(lib.ASSET_OBJECTS,KIT)
    for i,obj in enumerate(lib.ASSET_OBJECTS):obj.location=(i%4*4,(i//4)*5,0)
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE))
    counts={}
    for region,output in zip(REGIONS,layouts):
        doc=json.loads((ROOT/("data/blender_models/"+region+"_campus.json")).read_text(encoding="utf8"))
        rows={b["id"]:apertures(ROOT/b["glb"]) for b in doc["buildings"]}
        beds=landscaping(doc,random.Random(220+REGIONS.index(region)))
        output.write_text(json.dumps({"windows":rows,"beds":beds},separators=(",",":")),encoding="utf8")
        counts[region]=dict(bays=sum(map(len,rows.values())),buildings=sum(bool(v) for v in rows.values()),tufts=len(beds))
        print("SPRING",region,counts[region],flush=True)
    REPORT.write_text(json.dumps(dict(campuses=counts,generated_sources=lib.source_hashes([SOURCE,KIT,*layouts])),indent=2),encoding="utf8")
if __name__=="__main__":main()
