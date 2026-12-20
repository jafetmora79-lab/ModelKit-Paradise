# MagnaFit manufacturing rule: openings and caps
Do not enforce watertight geometry at the expense of the original design. Classify every opening, then act:
| Class | What it is | Action | Tool |
|---|---|---|---|
| A | Intentional opening in the original (gaps between blades, sockets, hollow ends) | Preserve | prune_caps (removes the cap that covers it) |
| B | Accidental opening made by separating components (cut ends) | Close with a recessed cap, dark interior plastic. Kept only if hidden when assembled | build_pilot / cap_loops |
| C | Seam of the original topology (overlap/T-junction on exterior faces, non-manifold) | Leave untouched if it shows no defect (welding would rewrite normals) | edge_report, diag_edges |
| D | Reconstructed cap that is visible from outside the assembled model, i.e. it blocks a class A opening | Remove the visible faces (+1 edge ring), keep the hidden remainder as a small local interior, drop cap fragments not anchored on the rim | prune_caps.py |
Visibility test: a cap face is "visible" if, from its centre, at least 3 of 96 outward directions escape the whole assembled kit. Exterior (material 0) faces are never touched.
Pipeline order: `build_pilot.py` -> `prune_caps.py ... save=<blend>` -> `export_kit.py` -> `audit_parts.py` / `diag_views.py` / `report_5b.py`. Do not chase zero magenta pixels: judge in the textured comparison (`tex_diff.py`).
