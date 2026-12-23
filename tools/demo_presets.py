#!/usr/bin/env python3
"""Write the export presets of the demo: the normal ones plus the feature "demo", without the files of the kits it does not have.

  python3 tools/demo_presets.py web|windows [export template zip/exe] > export_presets.cfg

The demo's kits are the list in scripts/demo.gd. Pictures the shop and the feed show of other kits stay in.
"""
import os, re, sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
read = lambda p: open(os.path.join(root, p), encoding="utf-8").read()
kits = re.findall(r'"(\w+)"', re.search(r"^const KITS := \[(.+)\]", read("scripts/demo.gd"), re.M)[1])
text = read("tools/export_presets.%s.cfg" % sys.argv[1])
skip = []
for k in sorted(os.listdir(os.path.join(root, "assets/kits"))):
    if k not in kits and os.path.isdir(os.path.join(root, "assets/kits", k)):
        skip += ["assets/kits/%s/%s" % (k, end) for end in ("*.glb", "*.png", "retail/*")]
        skip += ["assets/bags/%s.res" % k, "assets/paint/%s/*" % k, "booklet/%s/*" % k]
text, a = re.subn(r'custom_features=""', 'custom_features="demo"', text)
text, b = re.subn(r'(exclude_filter="[^"]*)"', lambda m: m[1] + ", " + ", ".join(skip) + '"', text)
text, c = re.subn(r'export_path="[^"]*"', lambda m: m[0].replace("build/", "build/demo_"), text)
if sys.argv[1] == "web":
    text = text.replace('html/head_include=""', 'html/head_include="<script>document.title += \' - Demo\'</script>"')
if (a, b, c) != (1, 1, 1):
    sys.exit("demo_presets: the preset looks different than expected")
if len(sys.argv) > 2:
    text = text.replace('custom_template/release=""', 'custom_template/release="%s"' % sys.argv[2])
sys.stdout.write(text)
