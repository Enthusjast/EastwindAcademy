"""Tests the hand-edited source guard without touching any real .blend file."""
import hashlib
import json
import sys
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parent))
import build_d201 as pipeline

source = pipeline.ROOT/"art/blender/test_guard.blend"
report = pipeline.ROOT/"assets/blender_campus/test_guard.json"
key = "art/blender/test_guard.blend"
known = hashlib.sha256(b"original generated model").hexdigest()
report_text = json.dumps({"generated_sources":{key:known}})
checks = 0
for contents,expect_error in [(b"original generated model",False),(b"artist changed model",True)]:
    with patch.object(Path,"exists",return_value=True),patch.object(Path,"read_text",return_value=report_text),patch.object(Path,"read_bytes",return_value=contents):
        failed = False
        try: pipeline.protect_hand_edits(report,[source])
        except RuntimeError: failed = True
        assert failed == expect_error
        checks += 1
with patch.object(Path,"exists",return_value=True),patch.object(Path,"read_text",return_value="{}"),patch.object(Path,"read_bytes",return_value=b"unknown existing model"):
    try: pipeline.protect_hand_edits(report,[source])
    except RuntimeError: checks += 1
    else: raise AssertionError("Unregistered artist source was not protected")
with patch.object(Path,"exists",return_value=False):
    pipeline.protect_hand_edits(report,[source])
    checks += 1
print("BLENDER_SOURCE_GUARD_TEST checks=",checks,"failures=0 files_written=0")
