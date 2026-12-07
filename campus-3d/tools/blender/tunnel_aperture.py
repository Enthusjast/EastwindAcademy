"""Cut the actual portal opening in both faces of the campus slab and in paving.

N-gon clipping alone can join disconnected pieces of a concave campus outline.
Tessellate intersecting faces first; keep the rest and their materials untouched.
The exported coordinates are also used for Godot's matching floor and gate.
"""
import json
from pathlib import Path
from mathutils import Vector
from mathutils.geometry import tessellate_polygon

ROOT = Path(__file__).resolve().parents[2]


class Aperture:
    @classmethod
    def for_region(cls, region, ground):
        game = json.loads((ROOT/"data/blender_models/campus_gameplay.json").read_text(encoding="utf-8"))
        gate = next((m for m in game["regions"][region]["markers"] if m.get("mode") == "tunnel"), None)
        if not gate:
            return None
        spec = json.loads((ROOT/"data/blender_models/tunnel_portals.json").read_text(encoding="utf-8"))
        return cls(region, gate, ground, spec)

    def __init__(self, region, gate, ground, spec):
        self.anchor = ground(gate["position"])
        self.out = (ground(gate["arrival_toward"]) - self.anchor).normalized()
        # Godot right axis mapped into Blender ground XY, where Y = -Godot Z.
        self.right = Vector((-self.out.y, self.out.x))
        self.geometry = spec["geometry"]
        self.width = self.geometry["half_width"]
        self.depth = self.geometry["end_depth"]
        self.runtime = {"region": region, "gate": gate["id"], "anchor": list(self.anchor),
                        "outward": list(self.out)}

    def local(self, p):
        delta = Vector(p[:2]) - self.anchor
        return delta.dot(self.right), delta.dot(self.out)

    def point(self, x, z, h):
        xy = self.anchor + self.right*x + self.out*z
        return Vector((xy.x, xy.y, h))

    def cut(self, mesh):
        planes = [(0, 1, self.width), (0, -1, self.width),
                  (1, 1, 0), (1, -1, self.depth)]
        old_vertices, old_faces, old_colors = mesh.vertices, mesh.faces, mesh.colors
        mesh.vertices, mesh.faces, mesh.colors = [], [], []
        for face, color in zip(old_faces, old_colors):
            points = [Vector(old_vertices[i]) for i in face]
            coords = [self.local(p) for p in points]
            if any(min(q[axis]*sign for q in coords) >= limit-0.00001 for axis, sign, limit in planes):
                mesh.face(points, color)
                continue
            for tri in tessellate_polygon([points]):
                inside = [points[i] if isinstance(i, int) else i for i in tri]
                for axis, sign, limit in planes:
                    if not inside:
                        break
                    outside, rest = [], []
                    a = inside[-1]
                    da = self.local(a)[axis]*sign-limit
                    for b in inside:
                        db = self.local(b)[axis]*sign-limit
                        if (da > 0) != (db > 0):
                            cut = a.lerp(b, da/(da-db))
                            outside.append(cut)
                            rest.append(cut)
                        (outside if db > 0 else rest).append(b)
                        a, da = b, db
                    if len(outside) >= 3 and sum(
                            (outside[i]-outside[0]).cross(outside[i+1]-outside[0]).length
                            for i in range(1,len(outside)-1)) > 0.000001:
                        mesh.face(outside, color)
                    inside = rest

    def apron(self, mesh, approach_width):
        # A short, tapered, paved connection from the traced path to both lanes.
        for trim, h, color in [(0.20, .025, "path_dark"), (0, .032, "road")]:
            points = [self.point(x,z,h) for x,z in [
                (-self.width-trim,0), (self.width+trim,0),
                (approach_width/2+trim,4.5), (-approach_width/2-trim,4.5)]]
            mesh.face(list(reversed(points)), color)
