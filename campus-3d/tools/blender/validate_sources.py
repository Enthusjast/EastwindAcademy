"""Read-only Blender source audit; never saves files or rebuilds geometry.

Counts come from build reports, so adding roof details does not require weakening
tests. The hightech batch still has six independently authored buildings and only
three explicitly permitted residential instances. Opening and counting meshes is
an integrity test, not visual acceptance of the campus reconstruction.
"""
import hashlib
import json
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[2]
EXPECTED_COPIES = {"p18004":"p18003", "p18008":"p18009", "p17999":"p18009"}
checks = 0


def check(condition, message):
    global checks
    checks += 1
    if not condition:
        raise AssertionError("BLENDER_SOURCE: " + message)


def normalized(path):
    return str(path).replace("\\", "/")


def read_json(path):
    return json.loads((ROOT / normalized(path)).read_text(encoding="utf-8"))


def digest(path):
    return hashlib.sha256((ROOT / path).read_bytes()).hexdigest()


def contains_image_texture(tree, seen=None):
    if tree is None:
        return False
    seen = set() if seen is None else seen
    pointer = tree.as_pointer()
    if pointer in seen:
        return False
    seen.add(pointer)
    return any(node.type == "TEX_IMAGE" or
               (node.type == "GROUP" and contains_image_texture(node.node_tree, seen))
               for node in tree.nodes)


def register_sources(report, expected, report_name, sources, hashes):
    registered = {normalized(path):value for path,value in report.get("generated_sources",{}).items()}
    check(set(registered) == set(expected), report_name + " source inventory matches its report")
    check(int(report.get("image_textures",-1)) == 0, report_name + " reports geometry-only materials")
    for path,count in expected.items():
        check(path not in sources, "source path appears only once: " + path)
        check((ROOT/path).is_file(), "source file exists: " + path)
        check(int(count) > 0, "source has a positive reported mesh count: " + path)
        current = digest(path)
        check(current == registered[path],
              "source changed since generation: " + path +
              "; preserve hand edits and export them instead of regenerating")
        sources[path] = int(count)
        hashes[path] = current


def audit_hightech_group(meshes, report, author):
    records = {item["id"]:item for item in report["buildings"]}
    by_id = {bid:[obj for obj in meshes if obj.get("building_id") == bid] for bid in records}
    check({obj.get("building_id") for obj in meshes if obj.get("building_id")} == set(records),
          "hightech group contains exactly the nine declared building IDs")
    data_by_id = {}
    for bid,objects in by_id.items():
        check(len(objects) == int(records[bid]["mesh_objects"]), bid + " group mesh count matches report")
        data_by_id[bid] = {obj.data.as_pointer() for obj in objects}
        check(len(data_by_id[bid]) == len(objects), bid + " has distinct component meshes")
    for clone,prototype in EXPECTED_COPIES.items():
        check(data_by_id[clone] == data_by_id[prototype], clone + " reuses the complete intended mesh prototype")
        check(all(obj.get("clone_of") == prototype for obj in by_id[clone]), clone + " preserves explicit reuse metadata")
        # Every component of a copied dorm must receive the same pure translation.
        # No hidden nonuniform scaling or partial component copy is permitted.
        originals = {obj.data.as_pointer():obj for obj in by_id[prototype]}
        translations = []
        for obj in by_id[clone]:
            original = originals[obj.data.as_pointer()]
            relative = obj.matrix_world @ original.matrix_world.inverted()
            check(all(abs(relative[row][col] - (1.0 if row == col else 0.0)) < 1e-5
                      for row in range(3) for col in range(3)), clone + " has translation-only reuse")
            translations.append(relative.translation.copy())
        check(translations[0].length > 0.01 and
              all((value-translations[0]).length < 1e-5 for value in translations),
              clone + " translates all components by the same nonzero offset")
    independent = [item["id"] for item in report["buildings"] if not item.get("clone_of")]
    for index,bid in enumerate(independent):
        for other in independent[index+1:]:
            check(data_by_id[bid].isdisjoint(data_by_id[other]),
                  bid + " and " + other + " do not share independently authored geometry")
    authored = {item["id"]:item for item in author["buildings"]}
    for clone,prototype in EXPECTED_COPIES.items():
        item = authored[clone]
        check(item.get("clone_of") == prototype and item.get("reuse_kind") == "dormitory" and
              bool(item.get("reuse_evidence","").strip()), clone + " has documented residential reuse evidence")
    print("BLENDER_HIGHTECH_SHARING_VALID unique=6 copies=3 translation_only=true")


def run():
    d201 = read_json("assets/blender_campus/d201/build_report.json")
    sports = read_json("assets/blender_campus/middle_sports/build_report.json")
    hightech = read_json("assets/blender_campus/hightech_living/build_report.json")
    author = read_json(hightech["authoring"])
    sources,hashes = {},{}
    register_sources(d201,{normalized(d201["editable_blend"]):d201["all_mesh_objects"]},
                     "d201",sources,hashes)
    expected = {normalized(item["blend"]):item["mesh_objects"] for item in sports["buildings"]}
    expected["art/blender/middle_sports/middle_sports_group.blend"] = sports["all_mesh_objects"]
    register_sources(sports,expected,"middle_sports",sources,hashes)

    records = hightech["buildings"]
    unique = [item for item in records if not item.get("clone_of")]
    copies = [item for item in records if item.get("clone_of")]
    check(len(records) == 9 and len({item["id"] for item in records}) == 9, "nine distinct hightech building instances")
    check(len(unique) == int(hightech["unique_buildings"]) == 6, "six independent hightech building sources")
    check(len(copies) == int(hightech["residential_copies"]) == 3, "three declared hightech residential copies")
    check({item["id"]:item["clone_of"] for item in copies} == EXPECTED_COPIES, "only the approved dormitory pairs reuse geometry")
    by_id = {item["id"]:item for item in records}
    for item in copies:
        check(item.get("reuse_kind") == "dormitory" and
              normalized(item["blend"]) == normalized(by_id[item["clone_of"]]["blend"]),
              item["id"] + " resolves to its declared dormitory source")
    check(len({normalized(item["blend"]) for item in unique}) == 6, "all independent hightech sources have their own files")
    expected = {normalized(item["blend"]):item["mesh_objects"] for item in unique}
    hightech_group = "art/blender/hightech_living/hightech_living_group.blend"
    expected[hightech_group] = hightech["all_mesh_objects"]
    register_sources(hightech,expected,"hightech_living",sources,hashes)

    for path,count in sources.items():
        bpy.ops.wm.open_mainfile(filepath=str(ROOT/path),load_ui=False)
        # Check the active saved scene: orphan library data must not make an empty
        # document appear valid merely because bpy.data.objects is nonempty.
        check(bpy.context.scene is not None, path + " opens an active scene")
        meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
        check(len(meshes) == count, path + " active scene mesh count: %d / %d"%(len(meshes),count))
        for obj in meshes:
            check(len(obj.data.vertices) > 0 and len(obj.data.polygons) > 0, path + " nonempty mesh: " + obj.name)
            check(obj.library is None and obj.data.library is None, path + " standalone editable geometry: " + obj.name)
            check(not any(contains_image_texture(slot.material.node_tree)
                          for slot in obj.material_slots if slot.material and slot.material.use_nodes),
                  path + " no image texture nodes: " + obj.name)
        if path == hightech_group:
            audit_hightech_group(meshes,hightech,author)
        elif path in {normalized(item["blend"]) for item in unique}:
            bid = next(item["id"] for item in unique if normalized(item["blend"]) == path)
            check(all(obj.get("building_id") == bid for obj in meshes), path + " contains only its independent building")
        print("BLENDER_SOURCE_VALID",path,"mesh_objects=",len(meshes))
    for path,before in hashes.items():
        check(digest(path) == before, "read-only audit did not alter source: " + path)
    print("BLENDER_SOURCE_TEST checks=",checks,"failures=0 sources=",len(sources))


if __name__ == "__main__":
    run()
