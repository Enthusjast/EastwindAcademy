"""Individually editable avenue trees, in Blender Z-up metres."""
import math
import random
from mathutils import Vector
import build_d201 as lib

PALETTE = {
    "sakura_wood":"#543439","sakura_cut":"#80504b",
    "plane_wood":"#96836a","plane_cream":"#d7c694","plane_fleck":"#655b43",
    "cherry0":"#bd5579","cherry1":"#ec86a5","cherry2":"#ffb6c8","cherry3":"#ffe3dd",
    "green0":"#819546","green1":"#b3c668","green2":"#d4df91","green3":"#fff2bb",
    "plane0":"#275b43","plane1":"#478047","plane2":"#7fa946","plane3":"#adca5c",
}

def build_tree(col,name,kind,p,h,seed):
    rng=random.Random(seed)
    mesh=lib.Mesh(name,col)
    plane=kind=="plane"
    tone="green" if kind=="cherry_green" else kind
    dark,light=("plane_wood","plane_cream") if plane else ("sakura_wood","sakura_cut")
    def radial(a,r,z):
        return Vector((math.cos(a)*r,math.sin(a)*r,z))
    def branch(a,b,ra,rb,main=False):
        axis=(b-a).normalized()
        u=axis.orthogonal().normalized()
        v=axis.cross(u)
        rings=[]
        n=7 if main else 5
        for j in range(9 if main else 2):
            t=j/(8 if main else 1)
            rings.append([a.lerp(b,t)+(u*math.cos(i*math.tau/n)+v*math.sin(i*math.tau/n))*
                          (ra+(rb-ra)*t)*(rng.uniform(.94,1.06) if main else 1) for i in range(n)])
        for low,high in zip(rings,rings[1:]):
            for i in range(n):
                color=rng.choice([dark,dark,light,light,"plane_fleck"]) if plane and main else (light if i==1 else dark)
                mesh.face([low[i-1],low[i],high[i],high[i-1]],color)
        mesh.face(rings[-1],dark)
    def crown(c,r,depth,angle):
        # Scalloped rims with irregular facets; sunlit caps and shaded skirts.
        n=8
        rings=[]
        for z,width in [(-.72,.61),(-.13,1),(.54,.81)]:
            rings.append([c+radial(angle+i*math.tau/n,r*width*rng.uniform(.81,1.15),
                          depth*(z+rng.uniform(-.15,.16))) for i in range(n)])
        for i in range(n):
            mesh.face([c-Vector((0,0,depth)),rings[0][i],rings[0][i-1]],tone+"0")
            for j in range(2):
                lo,hi=rings[j:j+2]
                mesh.face([lo[i-1],lo[i],hi[i],hi[i-1]],tone+str(j+rng.choice([0,1,1])))
            mesh.face([rings[2][i-1],rings[2][i],c+Vector((0,0,depth))],tone+str(rng.choice([2,3])))
        # Little outer florets and leaf tips break the outline at street level.
        for i in range(5):
            a=angle+i*math.tau/5
            q=c+radial(a,.90*r,depth*rng.uniform(-.53,.46))
            s=r*(.175 if plane else .14)
            mesh.box(q,(s*1.75,s*1.18,s),tone+rng.choice(["1","2","3"]),a)
    root=Vector((p.x,p.y,0))
    spin=rng.random()*math.tau
    fork=root+radial(spin,.025*h,h*(.30 if plane else .31))
    branch(root,fork,.028*h,.020*h,True)
    for j in range(6 if plane else 5):
        a=spin+j*2.39996+rng.uniform(-.23,.23)
        apex=j==0
        spread=(.10 if apex else rng.uniform(.23,.35) if plane else rng.uniform(.32,.48))*h
        high=h*(.85 if apex else rng.uniform(.58,.77))
        elbow=fork+radial(a,.52*spread,(high-fork.z)*(.64 if plane else .41))
        end=root+radial(a,spread,high)
        branch(fork,elbow,.015*h,.010*h)
        branch(elbow,end,.010*h,.0035*h)
        crown(end,h*(.21 if plane else .24),h*(.159 if plane else .132),a)
        for sign in (-1,1):
            tip=end+radial(a+sign*1.55,h*rng.uniform(.106,.20),h*rng.uniform(-.073,.045))
            branch(elbow,tip,.007*h,.002*h)
            crown(tip,h*rng.uniform(.105,.155),h*.090,a)
    mesh.finish()

def plant(col,specs,paths,ground,trees):
    """Distance along a traced road, not distance along an image axis."""
    if not specs: return []
    for key,color in PALETTE.items(): lib.material(key,color)
    records=[]
    for spec in specs:
        road=next(path for path in paths if path["id"]==spec["road"])
        pts=[ground(v) for v in road["points"]]
        for row in spec["rows"]:
            for i,station in enumerate(row["distances"]):
                remaining=station
                for a,b in zip(pts,pts[1:]):
                    if remaining<=(b-a).length: break
                    remaining-=(b-a).length
                else: raise ValueError("Avenue station falls off road: "+str(station))
                tangent=(b-a).normalized()
                side=Vector((-tangent.y,tangent.x))
                seed=row["seed"]+i
                rng=random.Random(seed)
                p=a+tangent*remaining+side*(row["offset"]+rng.uniform(-.09,.09))
                kind="cherry_green" if station in row.get("green",[]) else spec["kind"]
                h=rng.uniform(*spec["height_m"])
                name=f'{spec["prefix"]}_{row["id"]}_{i:02d}'
                build_tree(col,name,kind,p,h,seed)
                records.append(dict(mesh=name,road=spec["road"],side=row["id"],kind=kind,
                                    tree_index=len(trees),station=station))
                trees.append([p.x,p.y,h])
    return records
