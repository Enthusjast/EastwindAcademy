"""Check source hashes and open each editable Blender library without saving it."""
import hashlib
import json
from pathlib import Path

import bpy


def main():
    root = Path(__file__).resolve().parents[2]
    sources = set()
    for report in sorted((root / "assets").rglob("build_report.json")):
        document = json.loads(report.read_text(encoding="utf-8"))
        for name, expected in document.get("generated_sources", {}).items():
            path = root / name
            if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
                raise ValueError(f"Changed source: {name}")
            if path.suffix == ".blend":
                sources.add(path)

    for path in sorted(sources):
        with bpy.data.libraries.load(str(path)) as (library, _):
            if not library.meshes:
                raise ValueError(f"No geometry found in {path.name}")

    print(f"Verified {len(sources)} editable Blender libraries")


if __name__ == "__main__":
    main()
