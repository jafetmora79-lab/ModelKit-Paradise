"""Merge audit metrics + visibility + edge data into status.json and a markdown table.
python report_5b.py <scratch_dir> <out_dir>"""
import sys, os, json
S, out = sys.argv[1:3]
M = json.load(open(os.path.join(S, "audit/metrics.json"))); A = json.load(open(os.path.join(S, "diag/magenta_attrib.json")))
P = A["parts"] if "parts" in A else A
E = json.load(open(os.path.join(S, "diag/edge_vis.json"))) if os.path.exists(os.path.join(S, "diag/edge_vis.json")) else {}
notes = {} if os.environ.get("NO_NOTES") else json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "recipes/audit_notes.json")))
st = {}; rows = []
for i, (n, m) in enumerate(M.items(), 1):
    vis = sum(P.get(n, [0])); why = []; status = "PASS"
    if vis >= 30: why.append("reconstructed surface visible when assembled (%d px/12 views)" % vis); status = "REVIEW"
    if vis >= 500: status = "FAIL"
    if m["cap_area_pct"] >= 20: why.append("large flat artificial cap when loose (%.0f%% of area)" % m["cap_area_pct"]); status = "REVIEW" if status == "PASS" else status
    if m["open_edges"]: why.append("%d open source edges (hidden seam)" % m["open_edges"]); status = "REVIEW" if status == "PASS" else status
    if m["nonmanifold"]: why.append("%d non-manifold source edges (hidden)" % m["nonmanifold"]); status = "REVIEW" if status == "PASS" else status
    if m["inverted_pct"] >= 10: why.append("source self-overlap (%.0f%% ray-parity)" % m["inverted_pct"]); status = "REVIEW" if status == "PASS" else status
    if m["thin_pct"] >= 3: why.append("thin walls %.0f%%" % m["thin_pct"]); status = "REVIEW" if status == "PASS" else status
    if m["faces"] < 100: why.append("very low detail slab (%d faces)" % m["faces"]); status = "REVIEW" if status == "PASS" else status
    if m["stretch_pct"] > 1: why.append("texture stretch %.1f%%" % m["stretch_pct"]); status = "REVIEW" if status == "PASS" else status
    nt = notes.get(n, {})
    if nt.get("status"): status = nt["status"]
    st[n] = dict(status=status, why=why, vis_px=vis)
    rows.append("| %02d | %s | %s | %s | %s | %s |" % (i, n, status, "; ".join(why) or "none found", nt.get("repair", "none"), nt.get("done", "n/a")))
json.dump(st, open(os.path.join(out, "status.json"), "w"), indent=1)
hdr = "| ID | Part | Status | Geometry defects | Repair required | Repair completed |\n|---|---|---|---|---|---|\n"
open(os.path.join(out, "COMPONENT_QUALITY_TABLE.md"), "w").write(hdr + "\n".join(rows) + "\n")
c = {k: sum(1 for v in st.values() if v["status"] == k) for k in ("PASS", "REVIEW", "FAIL")}
print(c)
