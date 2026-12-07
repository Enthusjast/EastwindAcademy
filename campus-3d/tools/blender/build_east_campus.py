"""East-campus buildings → Blender meshes → GLB + pixel-art preview.

Run:
  blender.exe --background --factory-startup --python tools/blender/build_east_campus.py -- [--limit N]

Style target: warm low-resolution pixel-art language (Stardew-like), original campus
geometry. Every building gets its own mesh from its own traced footprint, floors,
roof type and sampled colours — no shared prototype boxes.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as meshlib

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "data/reconstruction/individual_rebuild/east.json"
OUT = ROOT / "assets/blender_campus/east_20261104"
SOURCE = ROOT / "art/blender/east_20261104"
PREVIEW = ROOT / "tools/qa/blender_east_preview.png"

Mesh = meshlib.Mesh

ORIGIN = Vector((540, 400))
UNIT = 0.62                      # overview unit → design metre (not survey)
FLOOR = 3.4

CAM = Vector((0.0, -0.62, 1.55)).normalized()   # scene → camera (steeper, Stardew-like)
RIGHT = Vector((1.0, 0.0, 0.0))
UP = RIGHT.cross(CAM).normalized()
if UP.z < 0:
    UP = -UP

PALETTE = {
    "grass": "#79a94a", "grass2": "#6b9a42", "grass3": "#8cb85a",
    "path": "#d3b585", "path_edge": "#e3cda2", "soil": "#8a6a45",
    "trim": "#f2e7c9", "trim2": "#e3d3b0",
    "glass": "#4a6d7c", "glass_light": "#7ea3ac", "glass_dark": "#3a565f",
    "door": "#7a5236", "stone": "#9aa08e", "metal": "#8d968c",
    "roof_red": "#b8503a", "roof_red2": "#c9603f", "roof_dark": "#6b7a72",
    "roof_blue": "#83939c", "roof_brown": "#8a6a4f",
    "wall_cream": "#ead8b2", "wall_ochre": "#cf9257", "wall_brick": "#b96345",
    "wall_grey": "#b9bdb0", "wall_white": "#e8e2d0",
    "tree_dark": "#4e7134", "tree_mid": "#5f8740", "tree_light": "#77a04d",
    "trunk": "#6b4e33", "flower_a": "#d4736b", "flower_b": "#e0c060",
    "roof_red_dk": "#8e3d2c", "roof_red2_dk": "#9c4630", "roof_dark_dk": "#58655e",
    "roof_blue_dk": "#6b7a83", "roof_brown_dk": "#6f5440",
}
SHADE = {"roof_red": "roof_red_dk", "roof_red2": "roof_red2_dk", "roof_dark": "roof_dark_dk",
         "roof_blue": "roof_blue_dk", "roof_brown": "roof_brown_dk"}

WALLS = ["wall_cream", "wall_ochre", "wall_brick", "wall_grey", "wall_white"]
ROOFS = ["roof_red", "roof_dark", "roof_blue", "roof_brown", "roof_red2"]


def h01(*parts):
    """Deterministic 0..1 hash so each building keeps its own consistent details."""
    s = "|".join(str(p) for p in parts)
    h = 2166136261
    for ch in s:
        h = (h ^ ord(ch)) * 16777619 & 0xFFFFFFFF
    return (h % 100000) / 100000.0


def to_world(raw):
    """Overview pixel → world ground plane, inverting the fixed orthographic view."""
    p = (Vector(raw) - ORIGIN) * UNIT
    a, b, c, d = RIGHT.x, RIGHT.y, -UP.x, -UP.y
    det = a * d - b * c
    return Vector(((d * p.x - b * p.y) / det, (-c * p.x + a * p.y) / det))


def area(poly):
    s = 0.0
    for i in range(len(poly)):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % len(poly)]
        s += x1 * y2 - x2 * y1
    return abs(s) / 2


def centroid(poly):
    return (sum(p[0] for p in poly) / len(poly), sum(p[1] for p in poly) / len(poly))


def part_ok(poly):
    """剔除描摹残留的"发丝碎条"：它们会生成悬空的幽灵墙和窗线。"""
    if len(poly) < 3:
        return False
    a_ = area(poly)
    if a_ < 10.0:
        return False
    per = sum((Vector(poly[(i + 1) % len(poly)]) - Vector(poly[i])).length
              for i in range(len(poly)))
    return (4 * math.pi * a_) / max(per * per, 1e-6) >= 0.12


def edge_pieces(poly, z, height, width, depth, color, count, offset=0.06, sill=None):
    """Recessed window band pieces along one footprint edge."""
    for i in range(count):
        u = (i + 0.5) / count
        meshlib.wall_box(window_mesh, poly[i % len(poly)], poly[(i + 1) % len(poly)],
                         u, z, width, height, depth, color, offset)



def outward_normal(poly, i):
    """外法线优先按质心判定，避免不同足迹绕向导致门窗/步道跑到背面。"""
    a, b = Vector(poly[i]), Vector(poly[(i + 1) % len(poly)])
    edge = b - a
    n = Vector((edge.y, -edge.x)).normalized()
    c = Vector(centroid(poly))
    if n.dot((a + b) / 2 - c) < 0:
        n = -n
    return n

def add_windows(col, poly, floors, h, seed, wall_key="wall_cream"):
    """每层一条窗带 + 竖向窗棂。低分辨率下比一颗颗小窗更干净，接近星露谷的立面读法。"""
    mesh = Mesh("WindowBands", col)
    n = len(poly)
    for i in range(n):
        a, b = Vector(poly[i]), Vector(poly[(i + 1) % n])
        edge = b - a
        length = edge.length
        if length < 3.4:
            continue
        normal = outward_normal(poly, i)
        mid = (a + b) / 2 - Vector(centroid(poly))
        if normal.dot(Vector((CAM.x, CAM.y))) < 0.12:       # 背向摄像机
            continue
        if mid.dot(Vector((CAM.x, CAM.y))) < -0.5:          # 位于建筑后半侧
            continue
        # 离散窗块：每格一块玻璃，间隔留墙。低分辨率下最像星露谷的立面
        fh = h / floors
        count = max(2, int(length / 3.2))
        cell = 1.0 / count
        for floor in range(floors):
            z_lo = floor * fh + fh * 0.30
            z_hi = z_lo + fh * 0.42
            for k in range(count):
                u = cell * (k + 0.5)
                glass = "glass_light" if (k + floor) % 4 == 0 else "glass"
                meshlib.wall_box(mesh, a, b, u, z_lo, max(0.9, length * cell * 0.46),
                                 z_hi - z_lo, 0.24, glass, 0.03)
                # 窗框：薄薄一圈浅色边，低分辨率下就是 1px 描边
                meshlib.wall_box(mesh, a, b, u, z_lo - 0.10, max(1.1, length * cell * 0.56),
                                 0.16, 0.16, "trim2", 0.02)
    mesh.finish()


def add_door(col, poly, h, seed):
    mesh = Mesh("Door", col)
    n = len(poly)
    best, best_len = 0, -1
    for i in range(n):
        a, b = Vector(poly[i]), Vector(poly[(i + 1) % n])
        edge = b - a
        normal = outward_normal(poly, i)
        if normal.dot(Vector((CAM.x, CAM.y))) < 0.12:
            continue
        if edge.length > best_len:
            best, best_len = i, edge.length
    if best_len < 2.0:
        return
    a = Vector(poly[best])
    b = Vector(poly[(best + 1) % n])
    meshlib.wall_box(mesh, a, b, 0.5, 0.0, 2.2, 2.6, 0.30, "door", 0.08)
    meshlib.wall_box(mesh, a, b, 0.5, 2.6, 2.8, 0.28, 0.55, "trim", 0.06)
    mesh.finish()


def roof_cap(col, poly, h, roof_type, rise, color, wall):
    """Flat / gable / hip roof from the actual footprint, with visible thickness."""
    mesh = Mesh("Roof", col)
    n = len(poly)
    if roof_type == "gable" and n == 4:
        p0, p1, p2, p3 = [Vector(p) for p in poly]
        # ridge along the longer pair of edges
        if (p1 - p0).length >= (p2 - p1).length:
            ra, rb = (p0 + p3) / 2, (p1 + p2) / 2
        else:
            ra, rb = (p0 + p1) / 2, (p3 + p2) / 2
        za, zb = h + rise, h + rise
        A, B, C, D = (Vector((p.x, p.y, h)) for p in (p0, p1, p2, p3))
        RA, RB = Vector((ra.x, ra.y, za)), Vector((rb.x, rb.y, zb))
        mesh.face([A, B, RB, RA], color)
        mesh.face([D, C, RB, RA], color)
        mesh.face([A, RA, D], wall)
        mesh.face([B, C, RB], wall)
        # eave board
        for a, b in ((A, B), (B, C), (C, D), (D, A)):
            mesh.face([a, b, Vector((b.x, b.y, h - 0.18)), Vector((a.x, a.y, h - 0.18))], "trim")
    elif roof_type == "hip" and n == 4:
        p = [Vector((q.x, q.y, h)) for q in poly]
        cx = sum(q.x for q in p) / 4
        cy = sum(q.y for q in p) / 4
        ridge_dir = (p[1] - p[0])
        if ridge_dir.length < 0.1:
            ridge_dir = Vector((1, 0))
        ridge_dir.normalize()
        half = min((p[1] - p[0]).length, (p[2] - p[1]).length) * 0.28
        r1 = Vector((cx - ridge_dir.x * half, cy - ridge_dir.y * half, h + rise))
        r2 = Vector((cx + ridge_dir.x * half, cy + ridge_dir.y * half, h + rise))
        mesh.face([p[0], p[1], r2, r1], color)
        mesh.face([p[2], p[3], r1, r2], "roof_dark")
        mesh.face([p[1], p[2], r2], color)
        mesh.face([p[3], p[0], r1], "roof_dark")
        for a, b in ((p[0], p[1]), (p[1], p[2]), (p[2], p[3]), (p[3], p[0])):
            mesh.face([a, b, Vector((b.x, b.y, h - 0.2)), Vector((a.x, a.y, h - 0.2))], "trim")
    else:
        top = [Vector((p.x, p.y, h)) for p in poly]
        mesh.face(top, color)
        # 屋面瓦楞：沿最长边方向每隔 ~2.6m 一道深色条。
        # 从质心向两侧推进，端点用 inside() 射线采样——旋转屋顶也贴边不越界。
        li = max(range(n), key=lambda i: (Vector(poly[i]) - Vector(poly[(i + 1) % n])).length)
        dirv = Vector(poly[(li + 1) % n]) - Vector(poly[li])
        if dirv.length > 0.5:
            dirv = dirv.normalized()
            perp = Vector((-dirv.y, dirv.x))
            c2 = Vector(centroid(poly))
            ext = max(abs(perp.dot(Vector((p_.x, p_.y)) - c2)) for p_ in top)
            halfr = max(abs(dirv.dot(Vector((p_.x, p_.y)) - c2)) for p_ in top)
            z2 = h + 0.012
            shade_k = SHADE.get(color, "roof_dark")
            off = 2.6
            while off < ext:
                for sgn in (1.0, -1.0):
                    base2 = c2 + perp * (off * sgn)
                    ends = []
                    for sd in (1.0, -1.0):
                        last, t = None, 0.0
                        while t < halfr + 1.0:
                            q2 = base2 + dirv * (sd * t)
                            if not meshlib.inside((q2.x, q2.y), poly):
                                break
                            last = q2
                            t += 0.4
                        ends.append(last)
                    if ends[0] is not None and ends[1] is not None:
                        a2, b2 = ends[1], ends[0]
                        if (a2 - b2).length > 1.2:
                            w2 = 0.30
                            mesh.face([Vector((a2.x, a2.y, z2)), Vector((b2.x, b2.y, z2)),
                                       Vector((b2.x + perp.x * w2, b2.y + perp.y * w2, z2)),
                                       Vector((a2.x + perp.x * w2, a2.y + perp.y * w2, z2))],
                                      shade_k)
                off += 2.6
        # parapet lip
        for i in range(n):
            a, b = top[i], top[(i + 1) % n]
            mesh.face([a, b, Vector((b.x, b.y, h + 0.34)), Vector((a.x, a.y, h + 0.34))], "trim")
        inset = [Vector((p.x + (sum(q.x for q in top) / n - p.x) * 0.06,
                         p.y + (sum(q.y for q in top) / n - p.y) * 0.06, h + 0.02)) for p in top]
        mesh.face(inset, SHADE.get(color, "roof_dark"))
    mesh.finish()
    return mesh


def roof_props(col, poly, h, seed, big):
    """Rooftop water tank / stair house / vents — cheap silhouettes, big Stardew energy."""
    mesh = Mesh("RoofProps", col)
    c = centroid(poly)
    cx, cy = c
    if big:
        # 楼梯间：贴着屋面，带一点坡度感
        mesh.box((cx - 1.2, cy + 0.5, h + 0.75), (2.4, 2.0, 1.5), "wall_grey")
        mesh.face([Vector((cx - 2.5, cy + 1.6, h + 1.5)), Vector((cx + 0.1, cy + 1.6, h + 1.5)),
                   Vector((cx + 0.1, cy - 0.6, h + 1.5)), Vector((cx - 2.5, cy - 0.6, h + 1.5))],
                  "trim")
    if h01(seed, "tank") > 0.55:
        mesh.box((cx + 1.6, cy - 0.9, h + 0.9), (1.0, 1.0, 1.5), "metal")
        mesh.box((cx + 1.6, cy - 0.9, h + 1.72), (1.2, 1.2, 0.16), "trim2")
    for k in range(2 if big else 1):
        ox = (h01(seed, "vent", k) - 0.5) * 2.6
        oy = (h01(seed, "vent2", k) - 0.5) * 2.0
        mesh.box((cx + ox, cy + oy, h + 0.26), (0.5, 0.5, 0.45), "stone")
    mesh.finish()


def add_bush(col, x, y, seed):
    """低矮三团灌木墩，填楼间空地，星露谷草地标配。"""
    mesh = Mesh("Bush", col)
    s = 0.8 + h01(seed, "b") * 0.6
    for k in range(2):
        r = (1.15 - 0.4 * k) * s
        z = (0.5 + 0.55 * k) * s
        ring = [Vector((x + math.cos(a * math.tau / 6 + k * 0.5) * r,
                        y + math.sin(a * math.tau / 6 + k * 0.5) * r, z)) for a in range(6)]
        topv = Vector((x, y, z + r * 0.9))
        for a in range(6):
            mesh.face([ring[a], ring[(a + 1) % 6], topv],
                      ("tree_dark", "tree_mid", "tree_light")[a % 3])
    mesh.finish()


def add_poplar(col, x, y, seed):
    """钻天杨：细高柱形，摆在楼与楼之间拉竖向节奏。"""
    mesh = Mesh("Poplar", col)
    s = 1.3 + h01(seed, "p") * 0.5
    mesh.box((x, y, 1.0 * s), (0.26 * s, 0.26 * s, 2.0 * s), "trunk")
    r = 0.72 * s
    z0, z1 = 2.0 * s, 5.4 * s
    ring_lo = [Vector((x + math.cos(a * math.tau / 6) * r,
                       y + math.sin(a * math.tau / 6) * r, z0)) for a in range(6)]
    ring_hi = [Vector((x + math.cos(a * math.tau / 6) * r,
                       y + math.sin(a * math.tau / 6) * r, z1 - 0.8 * s)) for a in range(6)]
    for a in range(6):
        mesh.face([ring_lo[a], ring_lo[(a + 1) % 6], ring_hi[(a + 1) % 6], ring_hi[a]],
                  "tree_mid" if a % 2 else "tree_dark")
    tip = Vector((x, y, z1))
    for a in range(6):
        mesh.face([ring_hi[a], ring_hi[(a + 1) % 6], tip],
                  "tree_light" if a % 2 else "tree_mid")
    mesh.finish()


def add_tree(col, x, y, seed):
    mesh = Mesh("Tree", col)
    s = 1.5 + h01(seed, "t") * 0.8
    mesh.box((x, y, 0.9 * s), (0.34 * s, 0.34 * s, 1.9 * s), "trunk")
    # 三层圆冠，低分辨率下就是星露谷那种圆团树
    for i, (dz, r, color) in enumerate(((3.0, 2.15, "tree_dark"), (4.0, 1.7, "tree_mid"),
                                        (4.8, 1.1, "tree_light"))):
        rr = r * s
        z = dz * s
        ring = []
        for k in range(8):
            ang = k * math.tau / 8
            ring.append(Vector((x + math.cos(ang) * rr, y + math.sin(ang) * rr, z)))
        top = Vector((x, y, z + rr * 0.75))
        bot = Vector((x, y, z - rr * 0.55))
        for k in range(8):
            mesh.face([ring[k], ring[(k + 1) % 8], top], color)
            mesh.face([ring[(k + 1) % 8], ring[k], bot], "tree_mid" if i else "tree_dark")
    mesh.finish()


def build_building(record, idx):
    bid = record["id"]
    parts = []
    built_polys = []
    for part in record.get("parts") or []:
        wp = [to_world(q) for q in part["footprint"]]
        if part_ok(wp):
            parts.append((part, wp))
            built_polys.append(wp)
    if not parts:
        return None
    col = meshlib.collection("east_" + bid)
    wall = record.get("wall_color")
    wall_key = None
    for key in WALLS:
        if PALETTE[key].lower() == str(wall).lower():
            wall_key = key
    if wall_key is None:
        wall_key = WALLS[int(h01(bid, "wall") * len(WALLS)) % len(WALLS)]
    total_area = sum(area(wp) for _, wp in parts)

    for pi, (part, raw_poly) in enumerate(parts):
        floors = max(1, int(part.get("floors", 3)))
        h = floors * FLOOR
        roof_type = part.get("roof_type") or "flat"
        rise = 1.6 + h01(bid, pi, "rise") * 1.4
        roof_hex = str(part.get("roof_color", "")).lower()
        roof_key = None
        for key in ROOFS:
            if PALETTE[key].lower() == roof_hex:
                roof_key = key
        if roof_key is None:
            roof_key = ROOFS[int(h01(bid, pi, "roof") * len(ROOFS)) % len(ROOFS)]

        walls = Mesh("Walls", col)
        walls.prism(raw_poly, 0.0, h, wall_key)
        # 石砌墙脚 + 檐口线，给建筑"落地"的重量感
        base = [Vector((p.x, p.y, 0.0)) for p in raw_poly]
        for i in range(len(base)):
            a, b = base[i], base[(i + 1) % len(base)]
            walls.face([a, b, Vector((b.x, b.y, 0.85)), Vector((a.x, a.y, 0.85))], "stone")
            walls.face([Vector((a.x, a.y, h - 0.45)), Vector((b.x, b.y, h - 0.45)),
                        Vector((b.x, b.y, h)), Vector((a.x, a.y, h))], "trim")
        walls.finish()

        add_windows(col, raw_poly, floors, h, bid + str(pi), wall_key)
        add_door(col, raw_poly, h, bid + str(pi))
        roof_cap(col, raw_poly, h, roof_type, rise, roof_key, wall_key)
        roof_props(col, raw_poly, h, bid + str(pi), big=(floors >= 5 or len(raw_poly) > 6))

    for obj in col.objects:
        obj["building_id"] = bid
        obj["reference"] = record.get("source_reference", "")
        obj["accuracy"] = "oblique_reference_interpretation_not_surveyed"
    meshlib.export(list(col.objects), OUT / (bid + ".glb"))
    return {"id": bid, "label": record.get("label", ""), "objects": len(col.objects),
            "floors": max(int(p.get("floors", 3)) for p, _ in parts),
            "file": "assets/blender_campus/east_20261104/" + bid + ".glb"}, built_polys


def build_ground(col, polys):
    mesh = Mesh("GrassField", col)
    xs = [p[0] for poly in polys for p in poly]
    ys = [p[1] for poly in polys for p in poly]
    x0, x1 = min(xs) - 26, max(xs) + 26
    y0, y1 = min(ys) - 26, max(ys) + 26
    mesh.box(((x0 + x1) / 2, (y0 + y1) / 2, -0.6), (x1 - x0, y1 - y0, 1.2), "grass")

    def blocked(px, py, margin=0.0):
        for poly in polys:
            if meshlib.inside((px, py), poly):
                return True
            if margin > 0:
                near = min(meshlib.near_segment((px, py), poly[k], poly[(k + 1) % len(poly)])
                           for k in range(len(poly)))
                if near < margin:
                    return True
        return False

    # 草地色斑：小菱形比方块柔和，像手绘草坪
    for i in range(220):
        px = x0 + h01("gx", i) * (x1 - x0)
        py = y0 + h01("gy", i) * (y1 - y0)
        rx = 1.6 + h01("gw", i) * 3.2
        ry = rx * (0.55 + h01("gh", i) * 0.35)
        if blocked(px, py):
            continue
        mesh.face([Vector((px - rx, py, 0.02)), Vector((px, py - ry, 0.02)),
                   Vector((px + rx, py, 0.02)), Vector((px, py + ry, 0.02))],
                  ("grass2", "grass3")[i % 2])
    # 草丛：两片交叉窄叶，远看就是星露谷的杂草颗粒
    for i in range(520):
        px = x0 + h01("tx1", i) * (x1 - x0)
        py = y0 + h01("ty1", i) * (y1 - y0)
        if blocked(px, py, 2.2):
            continue
        s_ = 0.45 + h01("ts", i) * 0.5
        for k in range(2):
            ang = h01("ta", i, k) * math.pi
            dx, dy = math.cos(ang) * s_ * 0.9, math.sin(ang) * s_ * 0.9
            mesh.face([Vector((px - dx, py - dy, 0.04)), Vector((px + dx, py + dy, 0.04)),
                       Vector((px + dx * 0.2, py + dy * 0.2, 0.04 + s_)), ], "tree_light")
    mesh.finish()

    # 正脸前庭 + 路缘；记录正面元数据给路灯/行道树用
    paths = Mesh("Paths", col)
    fronts = []
    for poly in polys:
        best = None
        for i in range(len(poly)):
            a, b = Vector(poly[i]), Vector(poly[(i + 1) % len(poly)])
            edge = b - a
            if edge.length < 3.0:
                continue
            normal = outward_normal(poly, i)
            if normal.dot(Vector((CAM.x, CAM.y))) < 0.20:
                continue
            if best is None or edge.length > best[0]:
                best = (edge.length, a, b, normal)
        if best is None:
            continue
        elen, a, b, normal = best
        mid = (a + b) / 2
        inner = mid + normal * 0.4
        outer = mid + normal * 4.0
        width = max(3.4, min(elen * 0.5, 6.0))
        u = (b - a).normalized()
        corners = [inner - u * width / 2, inner + u * width / 2,
                   outer + u * width / 2, outer - u * width / 2]
        paths.face([Vector((p.x, p.y, 0.05)) for p in corners], "path")
        for sign in (-1, 1):
            e0 = inner + u * width / 2 * sign
            e1 = outer + u * width / 2 * sign
            n = (e1 - e0).normalized()
            perp = Vector((-n.y, n.x)) * sign * 0.28
            paths.face([Vector((e0.x, e0.y, 0.055)), Vector((e1.x, e1.y, 0.055)),
                        Vector((e1.x + perp.x, e1.y + perp.y, 0.055)),
                        Vector((e0.x + perp.x, e0.y + perp.y, 0.055))], "path_edge")
        fronts.append({"mid": mid, "u": u, "normal": normal, "len": elen, "outer": outer})

    # ── 路网：格点相位扫描，沿线只在"可走段"铺路（遇楼断开不整线放弃）──
    def strip(a_pt, b_pt, half_w, z=0.045, color="path", edge=True):
        d = b_pt - a_pt
        if d.length < 0.5:
            return
        dd = d.normalized()
        pp = Vector((-dd.y, dd.x, 0.0)) * half_w
        quad = [a_pt + pp, b_pt + pp, b_pt - pp, a_pt - pp]
        paths.face([Vector((v.x, v.y, z)) for v in quad], color)
        if edge:
            for sign in (1, -1):
                ep = Vector((-dd.y, dd.x, 0.0)) * (half_w * sign)
                e0, e1 = a_pt + ep, b_pt + ep
                ew = Vector((-dd.y, dd.x, 0.0)) * (0.3 * sign)
                paths.face([Vector((e0.x, e0.y, z + 0.008)), Vector((e1.x, e1.y, z + 0.008)),
                            Vector((e1.x + ew.x, e1.y + ew.y, z + 0.008)),
                            Vector((e0.x + ew.x, e0.y + ew.y, z + 0.008))], "path_edge")

    bboxes = [(min(q[0] for q in poly), max(q[0] for q in poly),
               min(q[1] for q in poly), max(q[1] for q in poly)) for poly in polys]
    gx0 = min(b[0] for b in bboxes) - 6
    gx1 = max(b[1] for b in bboxes) + 6
    gy0 = min(b[2] for b in bboxes) - 6
    gy1 = max(b[3] for b in bboxes) + 6
    CLEAR = 2.15                       # 路面半宽 + 小边距

    def clearance(px, py):
        best = 99.0
        for (bx0, bx1, by0, by1), poly in zip(bboxes, polys):
            if px < bx0 - 5 or px > bx1 + 5 or py < by0 - 5 or py > by1 + 5:
                continue
            if meshlib.inside((px, py), poly):
                return -1.0
            d = min(meshlib.near_segment((px, py), poly[k], poly[(k + 1) % len(poly)])
                    for k in range(len(poly)))
            if d < best:
                best = d
        return best

    def lay_line(fixed, vertical, hw=CLEAR):
        """沿线采样，把连续可走的 >=9m 段落铺成路。返回铺出的总长。"""
        lo, hi = (gy0, gy1) if vertical else (gx0, gx1)
        step = 1.5
        pts = []
        t = lo
        while t <= hi:
            ok = clearance((fixed if vertical else t), (t if vertical else fixed)) >= hw
            pts.append((t, ok))
            t += step
        ok_ratio = sum(1 for _, o in pts if o) / max(len(pts), 1)
        laid = 0.0
        run_start = None
        for i in range(len(pts) + 1):
            o = pts[i][1] if i < len(pts) else False
            if o and run_start is None:
                run_start = i
            elif not o and run_start is not None:
                seg_len = (pts[i - 1][0] - pts[run_start][0])
                if seg_len >= 14.0:
                    a_, b_ = pts[run_start][0], pts[i - 1][0]
                    if vertical:
                        strip(Vector((fixed, a_, 0)), Vector((fixed, b_, 0)), hw)
                    else:
                        strip(Vector((a_, fixed, 0)), Vector((b_, fixed, 0)), hw)
                    laid += seg_len
                run_start = None
        return laid if ok_ratio >= 0.45 else 0.0

    # 双线相位（相位差半格），贪心去重：新线与已铺平行线至少隔 8m
    chosen_v, chosen_h = [], []
    cands = []
    for base, ph in ((gx0, 4.0), (gx0, 12.5)):
        f = base + ph
        while f < gx1:
            cands.append((f, True)); f += 17.0
    for base, ph in ((gy0, 4.0), (gy0, 12.5)):
        f = base + ph
        while f < gy1:
            cands.append((f, False)); f += 17.0
    scored = []
    for fixed, vertical in cands:
        lo, hi = (gy0, gy1) if vertical else (gx0, gx1)
        good = tot = 0
        t = lo
        while t <= hi:
            ok = clearance((fixed if vertical else t), (t if vertical else fixed)) >= CLEAR
            good += int(ok); tot += 1
            t += 1.5
        if tot and good / tot >= 0.45:
            scored.append((good / tot, fixed, vertical))
    scored.sort(reverse=True)
    for score, fixed, vertical in scored:
        used = chosen_v if vertical else chosen_h
        if any(abs(fixed - u) < 12.0 for u in used):
            continue
        if lay_line(fixed, vertical) > 0:
            used.append(fixed)
    paths.finish()

    # 路灯：每块前庭端头一支，形成街道节奏
    props = Mesh("StreetProps", col)
    for f in fronts:
        lp = f["outer"] + f["u"] * 2.6
        if blocked(lp.x, lp.y, 0.5):
            continue
        props.box((lp.x, lp.y, 1.15), (0.16, 0.16, 2.3), "trunk")
        props.box((lp.x, lp.y, 2.5), (0.46, 0.46, 0.42), "trim")

    # 主楼前广场：贴着"正脸边"铺，不再从质心偏移（大楼质心会让广场啃进墙）
    main_poly = max(polys, key=area)
    best_main = None
    for i in range(len(main_poly)):
        a_ = Vector((main_poly[i][0], main_poly[i][1]))
        b_ = Vector((main_poly[(i + 1) % len(main_poly)][0], main_poly[(i + 1) % len(main_poly)][1]))
        edge = b_ - a_
        if edge.length < 3.0:
            continue
        nrm = outward_normal(main_poly, i)
        if nrm.dot(Vector((CAM.x, CAM.y))) < 0.20:
            continue
        if best_main is None or edge.length > best_main[0]:
            best_main = (edge.length, a_, b_, nrm)
    if best_main is not None:
        elen_m, a_m, b_m, nrm_m = best_main
        mid_m = (a_m + b_m) / 2
        u_m = (b_m - a_m).normalized()
        half_l = min(max(elen_m * 0.55, 6.0), 12.0)
        near = [mid_m + u_m * half_l + nrm_m * 0.5, mid_m - u_m * half_l + nrm_m * 0.5]
        far = [p + nrm_m * 9.0 for p in near]
        plaza = Mesh("Plaza", col)
        plaza.face([Vector((p.x, p.y, 0.055)) for p in
                    (near[0], far[0], far[1], near[1])], "path")
        plaza.face([Vector((p.x, p.y, 0.06)) for p in
                    (far[0], far[0] + nrm_m * 0.4, far[1] + nrm_m * 0.4, far[1])], "path_edge")
        plaza.finish()
        for k in (-1, 1):   # 长凳两张，摆在广场两侧
            bp = mid_m + u_m * (half_l * 0.55) * k + nrm_m * 5.5
            props.box((bp.x, bp.y, 0.26), (1.8, 0.55, 0.5), "trunk")
            backp = bp + nrm_m * 0.35
            props.box((backp.x, backp.y, 0.62), (1.8, 0.18, 0.5), "door")
    props.finish()

    # 行道树：前庭两端各种一棵，星露谷的街道是成排的
    placed = []

    def try_tree(px, py, seed):
        if blocked(px, py, 3.4):
            return
        for qx, qy in placed:
            if (px - qx) ** 2 + (py - qy) ** 2 < 26.0:
                return
        placed.append((px, py))
        if h01(seed, "kind") < 0.4:
            add_poplar(col, px, py, seed)
        else:
            add_tree(col, px, py, seed)

    for fi, f in enumerate(fronts):
        for k in (-1, 1):
            tp = f["mid"] + f["u"] * (f["len"] / 2 + 2.6) * k + f["normal"] * 5.6
            try_tree(tp.x, tp.y, "street_%d_%d" % (fi, k))

    # 花丛：沿前庭零星点缀
    flowers = Mesh("Flowers", col)
    for i in range(120):
        if not fronts:
            break
        f = fronts[i % len(fronts)]
        px = f["outer"].x + (h01("fx", i) - 0.5) * 20
        py = f["outer"].y + (h01("fy", i) - 0.5) * 14
        if blocked(px, py, 1.0):
            continue
        flowers.box((px, py, 0.16), (0.34, 0.34, 0.24),
                    ("flower_a", "flower_b", "trim")[i % 3])
    flowers.finish()


def add_trees(col, polys, count=210):
    for i in range(count):
        for attempt in range(40):
            px = -150 + h01("tx", i, attempt) * 300
            py = -120 + h01("ty", i, attempt) * 260
            if all(not meshlib.inside((px, py), poly) for poly in polys):
                near = min(meshlib.near_segment((px, py), poly[k], poly[(k + 1) % len(poly)])
                           for poly in polys for k in range(len(poly)))
                if near > 4.0:
                    sd = "tree%d_%d" % (i, attempt)
                    v = h01(sd, "kind")
                    if v < 0.18:
                        add_bush(col, px, py, sd)
                    elif v < 0.36:
                        add_poplar(col, px, py, sd)
                    else:
                        add_tree(col, px, py, sd)
                    break


def setup_render(focus, size, res=(320, 200)):
    scene = bpy.context.scene
    cam_data = bpy.data.cameras.new("PixelCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = size
    cam = bpy.data.objects.new("PixelCam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = Vector(focus) + CAM * 320
    direction = (Vector(focus) - cam.location).normalized()
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam

    sun_data = bpy.data.lights.new("Sun", type="SUN")
    sun_data.energy = 3.4
    sun_data.angle = 0.22
    sun_data.color = (1.0, 0.94, 0.80)
    sun = bpy.data.objects.new("Sun", sun_data)
    scene.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(52), math.radians(6), math.radians(-38))

    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.72, 0.92, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.55
    scene.world = world

    for engine in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE", "BLENDER_WORKBENCH"):
        try:
            scene.render.engine = engine
            break
        except TypeError:
            continue
    scene.render.resolution_x, scene.render.resolution_y = res
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.filter_size = 0.0
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.35
    scene.display_settings.display_device = "sRGB"


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--limit", type=int, default=0)
    args = parser.parse_args(argv)

    data = json.loads(SRC.read_text(encoding="utf-8"))
    records = [b for b in data["buildings"] if b.get("parts")]
    if args.limit:
        records = records[:args.limit]

    OUT.mkdir(parents=True, exist_ok=True)
    SOURCE.mkdir(parents=True, exist_ok=True)
    (ROOT / "tools/qa").mkdir(parents=True, exist_ok=True)

    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for key, color in PALETTE.items():
        meshlib.material(key, color)

    built, polys = [], []
    for idx, record in enumerate(records):
        result = build_building(record, idx)
        if result:
            info, part_polys = result
            built.append(info)
            polys.extend(part_polys)

    ground_col = meshlib.collection("EastGround")
    build_ground(ground_col, polys)
    add_trees(ground_col, polys, 180)

    focus = Vector((sum(p[0] for poly in polys for p in poly) / sum(len(p) for p in polys),
                    sum(p[1] for poly in polys for p in poly) / sum(len(p) for p in polys), 6))
    setup_render(focus, 330, res=(320, 200))

    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "east_campus.blend"))
    meshlib.export(meshlib.ASSET_OBJECTS, OUT / "east_campus_group.glb")

    bpy.context.scene.render.filepath = str(PREVIEW)
    bpy.ops.render.render(write_still=True)

    # 近景：挑一栋层数最多的楼做"步行尺度"校对
    tall = max(polys, key=lambda poly: area(poly)) if polys else None
    if tall is not None:
        cam = bpy.context.scene.camera
        focus_near = Vector((sum(p[0] for p in tall) / len(tall),
                             sum(p[1] for p in tall) / len(tall), 5))
        cam.data.ortho_scale = 62
        bpy.context.scene.render.resolution_x, bpy.context.scene.render.resolution_y = 640, 400
        cam.location = focus_near + CAM * 320
        direction = (focus_near - cam.location).normalized()
        cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        bpy.context.scene.render.filepath = str(PREVIEW.with_name("blender_east_close.png"))
        bpy.ops.render.render(write_still=True)
        cam.data.ortho_scale = 190
        cam.location = focus + CAM * 320
        direction = (focus - cam.location).normalized()
        cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()

    # 给 Godot 的场景描述：包围盒、出生点、每栋楼的足迹（供碰撞与镜头取景）
    flat = [p for poly in polys for p in poly]
    xmin, xmax = min(p[0] for p in flat), max(p[0] for p in flat)
    ymin, ymax = min(p[1] for p in flat), max(p[1] for p in flat)
    main_poly = max(polys, key=area) if polys else None
    entrance = list(centroid(main_poly)) if main_poly else [0.0, 0.0]
    scene_data = {
        "schema_version": 1, "id": "east_20261104",
        "label": "东校区 · Blender 像素风（首批 64 栋独特建筑）",
        "accuracy": "Reference-inferred oblique geometry; not measured building dimensions",
        "style": "warm low-resolution pixel art, original campus geometry",
        "source_reference": "assets/reconstruction/references/full_east/official_zoom2.png",
        "floor_height": FLOOR,
        "parts": [{"id": b["id"], "floors": b["floors"], "height": b["floors"] * FLOOR}
                  for b in built],
        "bounds": [xmin, ymin, xmax, ymax],
        "entrance": entrance,
        "spawn": [entrance[0], entrance[1] - 9.0],
        "glb_dir": "assets/blender_campus/east_20261104",
        "group_glb": "assets/blender_campus/east_20261104/east_campus_group.glb",
    }
    (ROOT / "data/blender_models/east_20261104.json").write_text(
        json.dumps(scene_data, ensure_ascii=False, indent=2), encoding="utf-8")

    report = {"blender": bpy.app.version_string, "buildings": built,
              "count": len(built), "image_textures": 0,
              "style": "warm low-resolution pixel art, original geometry",
              "status": "generated_pending_visual_review"}
    (OUT / "build_report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2),
                                           encoding="utf-8")
    print("EAST_BUILD_COMPLETE", json.dumps({"count": len(built), "preview": str(PREVIEW)},
                                            ensure_ascii=False))


if __name__ == "__main__":
    main()
