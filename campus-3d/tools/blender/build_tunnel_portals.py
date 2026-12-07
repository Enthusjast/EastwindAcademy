"""Author the two campus road underpass mouths. Run in Blender background mode.

Both sources are independent and local to their gate, not placed on a world
map. Blender +Y is the travel direction from the pavement into the tunnel.
No reference raster, font, texture or downloaded mesh is used.
"""
import json
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_d201 as lib

ROOT = lib.ROOT
SPEC = ROOT / "data/blender_models/tunnel_portals.json"
REPORT = ROOT / "assets/blender_campus/tunnel_portals/build_report.json"
PALETTE = {
    "stone": "b7a78b", "sand": "e3cea7", "limestone": "cbbd9d",
    "joint": "928572", "ochre": "c8a679", "terracotta": "ac795d",
    "midstone": "90a49e", "jade": "527f79", "railing": "45595a",
    "edge": "91aaa0", "asphalt": "686d67", "walk": "bfa988",
    "course": "d5bd96", "line": "efdaa1", "fixture": "536468",
    "light": "ffe2a1", "dark": "34454a", "recess": "253136",
    "blue": "4e7079", "drain": "686961", "reflector": "dfa464",
}


def y_strip(mesh, x0, x1, y0, y1, z0, z1, material):
    mesh.face([(x0,y0,z0),(x1,y0,z0),(x1,y1,z1),(x0,y1,z1)], material)


def side_poly(mesh, x0, x1, profile, material):
    """Extrude an anticlockwise Y/Z profile across X."""
    mesh.face([(x0,y,z) for y,z in reversed(profile)], material)
    mesh.face([(x1,y,z) for y,z in profile], material)
    for i,(y0,z0) in enumerate(profile):
        y1,z1 = profile[(i+1) % len(profile)]
        mesh.face([(x0,y0,z0),(x0,y1,z1),(x1,y1,z1),(x1,y0,z0)], material)


def facade_trim(mesh, front, back, profile, material):
    """Extrude an anticlockwise X/Z profile along the axis of travel."""
    mesh.face([(x,front,z) for x,z in profile], material)
    mesh.face([(x,back,z) for x,z in reversed(profile)], material)
    for i,(x0,z0) in enumerate(profile):
        x1,z1 = profile[(i+1) % len(profile)]
        mesh.face([(x0,front,z0),(x0,back,z0),(x1,back,z1),(x1,front,z1)], material)


def prepare(id_, entry, specs):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lib.ASSET_OBJECTS.clear()
    lib.BUILDING_OBJECTS.clear()
    lib.MATERIALS.clear()
    for name, value in PALETTE.items():
        lib.material(name, value)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene["portal_id"] = entry["gate_id"]
    scene["local_axes"] = "Blender +Y goes downhill into the underpass; +Z is up"
    scene["accuracy"] = specs["description"]
    scene["no_raster_map"] = True
    scene["avatar_height_m"] = 1.7
    for area in bpy.context.screen.areas:
        if area.type == "VIEW_3D":
            space = area.spaces.active
            space.region_3d.view_distance = 12
            space.region_3d.view_location = (0, 2.4, .25)
            space.region_3d.view_rotation = Vector((-.8,1,-.8)).to_track_quat("-Z","Y")
            space.shading.color_type = "MATERIAL"
    return lib.collection(("East" if id_ == "east" else "Middle")+"_RoadUnderpass_EDITABLE")


def pavement(col, g, east):
    w, ramp, drop, end = (g[k] for k in ("half_width","ramp_length","drop","end_depth"))
    foot_side = -1 if east else 1  # Roughly continuous side of the road across opposing ends.
    z = lambda y: -drop*min(ramp,max(0.0,y))/ramp
    floor = lib.Mesh("JoinedGrade_RoadAndPedestrianSurface",col)
    deck = lib.Mesh("InlaidFootway_MarkingAndStormDrain",col)
    for a,b in ((0,ramp),(ramp,end)):
        y_strip(floor,-w,w,a,b,z(a),z(b),"asphalt")
        x0,x1 = sorted((foot_side*(w-1.15),foot_side*w))
        y_strip(deck,x0,x1,a,b,z(a)+.009,z(b)+.009,"walk")
        line = foot_side*(w-1.15)
        y_strip(deck,line-.055,line+.055,a,b,z(a)+.02,z(b)+.02,"line")
    # Transverse expansion seams on the footway only; lane remains open to vehicles.
    for i in range(1,10):
        a = i*end/10
        y_strip(deck,x0+.06,x1-.06,a,a+.036,z(a)+.015,z(a+.036)+.015,"course")
    # A few painted centre dashes make the underpass read as a road, not a metro awning.
    for i in (.48, 1.85, 3.22, 4.60):
        x = -foot_side*.52
        y_strip(deck,x-.055,x+.055,i,i+.49,z(i)+.014,z(i+.49)+.014,"line")
    for i in range(12):
        x = -w+.14+i*(2*w-.3)/12
        y_strip(deck,x,x+.29,end-.46,end-.33,-drop+.02,-drop+.02,"drain")
    floor.finish()
    deck.finish()


def cheeks(col, g, east):
    """Separate sloping wing wall silhouette, course rails and side marker lights."""
    hw, wc, thick = (g[k] for k in ("half_width","wall_center_x","wall_width"))
    y0, y1 = -g["wall_front_z"], -g["wall_back_z"]
    r = -g["roof_front_z"]
    bottom = -g["drop"]-.14
    front_height, middle_height, rise = (.38,.55,1.36) if east else (.3,.45,1.46)
    span = r + .015
    for side in (-1,1):
        x = wc*side
        tag = "Left" if side < 0 else "Right"
        masonry = lib.Mesh(tag+"_RetainingWingAndCoping",col)
        rail = lib.Mesh(tag+"_SafetyRailAndWaylights",col)
        joints = lib.Mesh(tag+"_MasonryCourses",col)
        ym = .82 if east else 1.37
        ys = [(y0,front_height),(ym,middle_height),(span,rise),(y1,rise)]
        side_poly(masonry,x-thick/2,x+thick/2,
                  [(y0,bottom),(y1,bottom)]+list(reversed(ys)), "limestone" if east else "midstone")
        for (a,za),(b,zb) in zip(ys,ys[1:]):
            side_poly(masonry,x-thick/2-.035,x+thick/2+.035,
                      [(a,za-.035),(b,zb-.035),(b,zb+.045),(a,za+.045)], "sand")
            if a >= span: continue
            # Two horizontal profiles per end; very thin line details vanish at game scale.
            for dz,width in ((.40,.075),(.18,.045)):
                side_poly(rail,x-width/2,x+width/2,
                          [(a,za+dz),(b,zb+dz),(b,zb+dz+.055),(a,za+dz+.055)],
                          "railing" if dz<.3 else ("railing" if east else "jade"))
            for i in range(1 if b-a < 1.7 else 3):
                f = i/(1 if b-a < 1.7 else 3)
                y,z = a+(b-a)*f,za+(zb-za)*f
                rail.box((x,y,z+.22),(.085,.10,.45),"railing")
            # Place a readable closer on the head of the rail rather than a billboard.
        rail.box((x,span,rise+.21),(.085,.1,.47),"railing")
        edge_x = side*(hw-.009)
        # Tallest exposed faces are at the deep end. Joints sit on the two inner faces.
        for i in range(1,8):
            y = i*r/8
            zh = front_height+(rise-front_height)*(y-y0)/(r-y0)
            low = -g["drop"]*min(1,y/g["ramp_length"])
            joints.box((edge_x,y,(low+zh)/2),(.019,.03,(zh-low)*.85),"joint")
        for y in ((1.25,3.38) if east else (.75,2.75)):
            foot = -g["drop"]*y/g["ramp_length"]
            rail.box((edge_x-side*.02,y,foot+.56),(.07,.36,.16),"fixture")
            rail.box((edge_x-side*.064,y,foot+.57),(.038,.23,.08),"light")
        masonry.finish()
        rail.finish()
        joints.finish()


def deep_shell(col,g,east):
    hw, wall = g["half_width"], g["wall_width"]
    front, back, high, bottom = -g["roof_front_z"], -g["wall_back_z"], g["roof_underside_y"], -g["drop"]
    shell = lib.Mesh("DeepBay_CeilingAndInnerLining",col)
    crown_height = 1.36 if east else 1.46
    # Start the shell where its independent decorative fascia ends; overlapping
    # coplanar undersides / side faces otherwise flicker at game resolution.
    roof_start = front + (.46 if east else .40)
    for side in (-1,1):
        x = (hw+wall/2)*side
        shell.box((x,(front+back)/2,(crown_height+high+.045)/2),
                  (wall,back-front,high-crown_height-.045),"stone")
    shell.box((0,(roof_start+back)/2,high+.11),(2*(hw+wall),back-roof_start,.22),"limestone")
    # No fake projected interior: three actual inset planes and a dark back wall.
    shell.box((0,g["end_depth"]+.05,(bottom+high)/2),(2*hw+.03,.10,high-bottom),"dark")
    for side in (-1,1):
        shell.box((side*(hw-.07),back-.49,1.0),(.08,.55,.12),"light")
    shell.box((0,g["end_depth"]-.013,(bottom+high)/2),(2*hw-.23,.026,high-bottom-.25),"recess")
    shell.finish()


def east_portal(col,g):
    """Low, warm stone crown with square piers and a slightly pitched coping."""
    half, front, high = g["half_width"]+g["wall_width"], -g["roof_front_z"], g["roof_underside_y"]
    rim = lib.Mesh("East_SteppedSandstonePortalCrown", col)
    facade_trim(rim,front,front+.46,[(-half,high),(half,high),(half,high+.39),
                (half-.33,high+.39),(half-.52,high+.58),(-half+.52,high+.58),
                (-half+.33,high+.39),(-half,high+.39)], "ochre")
    rim.box((0,front+.19,high+.62),(2*half-.88,.38,.10),"sand")
    for side in (-1,1):
        rim.box((side*(half-.14),front+.17,high+.14),(.31,.34,.38),"terracotta")
    # Three raised blocks on the lintel keep the central keystone readable at pixel scale.
    for x, width in ((-.37,.21),(0,.33),(.37,.21)):
        rim.box((x,front+.02,high+.28),(width,.041,.29 if x==0 else .2),"limestone")
    rim.finish()


def middle_portal(col,g):
    """Different profile: a flat green-grey cap, slanted shoulders and inset vents."""
    half, front, high = g["half_width"]+g["wall_width"], -g["roof_front_z"], g["roof_underside_y"]
    rim = lib.Mesh("Middle_ClippedSteelFasciaAndVentBank",col)
    facade_trim(rim,front,front+.40,[(-half,high),(half,high),(half,high+.23),
                (half-.32,high+.47),(-half+.32,high+.47),(-half,high+.23)],"jade")
    rim.box((0,front+.24,high+.50),(2*half-.54,.44,.09),"edge")
    for side in (-1,1):
        for i in range(4):
            rim.box((side*(half-.53-i*.21),front+.024,high+.21),(.105,.05,.20),"dark")
    rim.box((0,front+.02,high+.15),(1.35,.046,.09),"sand")
    rim.finish()


def run():
    specs = json.loads(SPEC.read_text(encoding="utf-8"))
    g = specs["geometry"]
    sources = [ROOT / entry["source"] for entry in specs["portals"].values()]
    outputs = [ROOT / path.removeprefix("res://") for path in specs["assets"].values()]
    lib.protect_hand_edits(REPORT, sources)
    lib.protect_hand_edits(REPORT, outputs)  # Do not replace a GLB exported by an artist either.
    result = {}
    for id_, entry in specs["portals"].items():
        col = prepare(id_,entry,specs)
        pavement(col,g,id_=="east")
        cheeks(col,g,id_=="east")
        deep_shell(col,g,id_=="east")
        (east_portal if id_=="east" else middle_portal)(col,g)
        source = ROOT / entry["source"]
        dest = ROOT / specs["assets"][id_].removeprefix("res://")
        source.parent.mkdir(parents=True,exist_ok=True)
        dest.parent.mkdir(parents=True,exist_ok=True)
        for obj in lib.ASSET_OBJECTS:
            obj["portal_id"] = entry["gate_id"]
        lib.export(lib.ASSET_OBJECTS,dest)
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(source))
        result[id_] = {"mesh_objects":len(lib.ASSET_OBJECTS),
                       "faces":sum(len(o.data.polygons) for o in lib.ASSET_OBJECTS),
                       "source":entry["source"],"asset":specs["assets"][id_],
                       "image_textures":sum(n.type=="TEX_IMAGE" for m in lib.MATERIALS.values() for n in m.node_tree.nodes)}
    report = {"blender_version":bpy.app.version_string,"accuracy":specs["description"],
              "models":result,"generated_sources":lib.source_hashes(sources+outputs)}
    REPORT.write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    print("BLENDER_TUNNEL_PORTALS_COMPLETE",json.dumps(result))


if __name__ == "__main__":
    run()
