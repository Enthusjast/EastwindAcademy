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
    "cherry_leaf":"#977155","kerb_pale":"#c6b49e","paver_light":"#d2b8ac","paver_rose":"#b79d96",
    "fallen_pink":"#edb9ca","fallen_light":"#ffe0dc","fallen_muted":"#d596a7",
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
                quad=[low[i-1],low[i],high[i],high[i-1]]
                mesh.face(quad,color)
                if plane and main and rng.random()<.52:
                    # Small overlapping exfoliated patches, not entire rings of alternate colour.
                    along=low[i]-low[i-1]; rise=high[i-1]-low[i-1]
                    normal=along.cross(rise).normalized()*.008
                    start=low[i-1]+along*.17+rise*.19+normal
                    patch=[start+along*s+rise*t for s,t in [(0,.15),(.16,0),(.47,.09),(.65,.55),(.27,.74),(.05,.55)]]
                    mesh.face(patch,light if color!=light else "plane_wood")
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
        if not plane:
            # Hanging sprays read from below. Light underside faces and copper
            # new leaves keep a nearby bough from reading as a solid pink slab.
            for i in range(4):
                a=angle+i*math.tau/4+rng.uniform(-.28,.28)
                end=c+radial(a,r*.73,-depth*rng.uniform(.94,1.16))
                stem=c+radial(a,r*.57,-depth*.44)
                branch(stem,end,.015,.007)
                for k in range(3):
                    q=end+radial(a+k*2.1,r*.095,depth*(.05*k-.045))
                    s=r*rng.uniform(.063,.096)
                    mesh.box(q,(s*1.9,s*1.45,s*1.35),tone+("2" if k==1 else "3"),a+k)
                leaf=end+radial(a+.8,.16*r,.09*depth)
                mesh.box(leaf,(r*.21,r*.062,r*.048),"cherry_leaf",a+.8)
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

def avenue_surface(col,spec,road,pts,intersections):
    """Low-relief kerbs, inset paving and petal drifts, not a road texture."""
    mesh=lib.Mesh("VergePaving_"+spec["road"],col)
    spring=spec["kind"]=="cherry"
    rng=random.Random(113 if spring else 221)
    lengths=[(b-a).length for a,b in zip(pts,pts[1:])]
    def basis(t):
        for i,length in enumerate(lengths):
            if t<=length: break
            t-=length
        front=(pts[i+1]-pts[i]).normalized()
        return pts[i]+front*t,Vector((-front.y,front.x))
    limit=sum(lengths)
    for side in (-1,1):
        t=.9
        while t<limit-1.25:
            length=.78 if spring else 1.22
            a,u=basis(t);b,v=basis(t+length-.035)
            edge=road["width"]*.5
            check=(a+b)*.5+u*((edge+.26)*side)
            if any(lib.near_segment(check,c,d)<margin+.62 for c,d,margin in intersections):
                t+=length
                continue
            for inner,outer,z,color in [(edge-.10,edge+.03,.048,"kerb_pale"),(edge+.04,edge+.59,.045,"paver_rose" if rng.random()<.32 else "paver_light")]:
                quad=[(*pt,z) for pt in [a+u*inner*side,a+u*outer*side,b+v*outer*side,b+v*inner*side]]
                mesh.face(quad if side<0 else quad[::-1],color)
            if spring and rng.random()<.62:
                for k in range(rng.randrange(4,12)):
                    pt,n=basis(t+rng.random()*length)
                    pt+=n*side*(edge-rng.uniform(.06,1.25)*rng.random())
                    dx=rng.uniform(.025,.061);dy=dx*rng.uniform(.46,.83)
                    mesh.face([(pt.x-dx,pt.y,.054),(pt.x,pt.y-dy,.054),(pt.x+dx,pt.y,.054),(pt.x,pt.y+dy,.054)],rng.choice(["fallen_pink","fallen_light","fallen_muted"]))
            t+=length
    mesh.finish()

def plant(col,specs,paths,ground,trees):
    """Distance along a traced road, not distance along an image axis."""
    if not specs: return []
    for key,color in PALETTE.items(): lib.material(key,color)
    records=[]
    for spec in specs:
        road=next(path for path in paths if path["id"]==spec["road"])
        pts=[ground(v) for v in road["points"]]
        junctions=[(ground(a),ground(b),other["width"]/2) for other in paths if other["id"]!=road["id"]
                   for a,b in zip(other["points"],other["points"][1:])]
        avenue_surface(col,spec,road,pts,junctions)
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
