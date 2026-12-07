"""Raised stone edging and a small open pavilion on independently traced decks."""
import math
import random
from mathutils import Vector
import build_d201 as lib
from build_hightech_living import ccw, surface, ribbon

def flowering_tree(col, point, height, index):
    """The two pink rows in the campus illustration, built as trunks, forks and crowns."""
    from build_middle_sports import beam
    rng=random.Random(137+index)
    mesh=lib.Mesh("LakeAvenue_FloweringTree_%02d"%index,col)
    x,y=point; h=height
    beam(mesh,(x,y,0),(x+.05,y,h*.53),.28,"trunk")
    for k in range(5):
        a=(k+rng.uniform(-.16,.16))*math.tau/5
        d=Vector((math.cos(a),math.sin(a)))
        fork=point+d*h*.21
        z=h*rng.uniform(.66,.79)
        beam(mesh,(x+.05,y,h*.36),(*fork,z),.105,"trunk")
        lib.leaf_blob(mesh,(*fork,z),(h*.25,h*.21,h*.21),"blossom_shade",a)
        lib.leaf_blob(mesh,(*(fork+d*.15),z+h*.10),(h*.21,h*.19,h*.16),"blossom_petals" if k%3 else "blossom_light",a)
    lib.leaf_blob(mesh,(x,y,h*.88),(h*.25,h*.23,h*.16),"blossom_light",.4)
    mesh.finish()

def build(col, specs, ground):
    crossings, routes, posts = [], [], []
    for spec in specs:
        deck = ccw([ground(v) for v in spec["points"]])
        mesh = lib.Mesh(spec["id"]+"_StoneDeck", col)
        # Triangulate the concave deck, not a convex hull over the whole lake.
        surface(mesh, deck, .065, "lake_stone")
        for a,b in zip(deck,deck[1:]+deck[:1]):
            mesh.face([(*a,-.05),(*b,-.05),(*b,.065),(*a,.065)],"lake_masonry")
        ribbon(mesh,deck,.105,.069,"lake_coping",True)
        mesh.finish()
        crossings.append([list(v) for v in deck])
        routes.append({"id":spec["id"],"walkline":[list(ground(v)) for v in spec["walkline"]],"deck_height":.065})
        if not spec.get("pavilion"): continue
        p=spec["pavilion"]; c=ground(p["center"]); r=p["radius_m"]
        eave,ridge=p["eave_m"],p["ridge_m"]
        roof=lib.Mesh(spec["id"]+"_PavilionTiles",col)
        piers=lib.Mesh(spec["id"]+"_PavilionColumns",col)
        unit=[Vector((math.cos(i*math.tau/6),math.sin(i*math.tau/6))) for i in range(6)]
        for i,d in enumerate(unit):
            n=unit[(i+1)%6]
            pole=c+d*r*.71
            piers.box((*pole,(eave+.065)/2),(.12,.12,eave-.065),"pavilion_pillar")
            posts.append({"id":spec["id"]+"_pier_"+str(i),"center":[pole.x,-pole.y],"size":[.12,eave,.12],"yaw":0})
            v=[(*(c+d*r),eave),(*(c+n*r),eave),(*(c+n*r*.53),eave+.22),(*(c+d*r*.53),eave+.22)]
            roof.face(v,"pavilion_tile" if i%2 else "pavilion_tile_light")
            roof.face([v[3],v[2],(*c,ridge)],"pavilion_tile" if i%2 else "pavilion_tile_light")
            roof.face([(*(c+n*r),eave-.09),(*(c+d*r),eave-.09),v[0],v[1]],"lake_masonry")
        roof.face([(*(c+d*r),eave-.09) for d in reversed(unit)],"pavilion_tile")
        roof.finish();piers.finish()
    return crossings,routes,posts
