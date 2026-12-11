"""Builds tools/terkepszerkeszto.html with the current island embedded as the default map.
Run from the repo root: python3 tools/worldgen/build_editor.py"""
import os, subprocess, sys, json
here = os.path.dirname(os.path.abspath(__file__))
design = "world/design/yoru_map.json"
src = design if os.path.exists(design) else "/tmp/_yoru_default_map.json"
if src != design:
    subprocess.check_call([sys.executable, os.path.join(here, "gen.py"), "--export-design", src])
data = open(src).read()
json.loads(data)
html = open(os.path.join(here, "editor_template.html")).read().replace("/*DEFAULT_MAP*/null", data)
open("tools/terkepszerkeszto.html", "w").write(html)
print("tools/terkepszerkeszto.html", len(html) // 1024, "KB")
