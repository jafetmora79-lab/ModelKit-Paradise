#!/usr/bin/env python3
"""Writes docs/ROOM_ASSET_MANIFEST.md from assets/room/manifest.json (run: python3 -I tools/room_manifest_doc.py)."""
import json, pathlib
r = pathlib.Path(__file__).resolve().parent.parent
m = json.load(open(r / "assets/room/manifest.json"))
o = ["# Room asset manifest", "",
     "Units: " + m["units"] + ".", "",
     "Drop a GLB at `assets/room/<id>.glb`: the room loads it instead of the placeholder, scales it uniformly to fit the listed size (largest fitting scale) and puts its bottom centre at the slot origin. No code changes are needed. Orientation: glTF front is +Z; the room turns it to face the player.", "",
     "No Meshy credits are used by the game; the placeholders are procedural.", "",
     "**Art direction.** " + m.get("art_direction", ""), "", "**Conventions.** " + m.get("conventions", ""), ""]
for s in m["slots"]:
    o += ["## `%s` - %s" % (s["id"], s["name"]), "",
          "| | |", "|---|---|",
          "| Size W x D x H (cm) | %s x %s x %s |" % tuple(s["size"]),
          "| Orientation | %s |" % s["orientation"],
          "| Function | %s |" % s["function"],
          "| Collision | %s |" % s["collision"],
          "| Independently movable parts | %s |" % s["movable"],
          "| Used in the room | %s |" % s["used_in"],
          "| Materials | %s |" % (s.get("materials") or "-"),
          "| Instances | %s |" % s.get("instances", 1), ""]
(r / "docs/ROOM_ASSET_MANIFEST.md").write_text("\n".join(o))
