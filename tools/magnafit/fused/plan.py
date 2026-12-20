"""python plan.py <work dir>  -> prints the export arguments (forward, rot, scale, gamefwd) from stage1.json: the new kit keeps the facing, size and placement of the previous production model"""
import sys, json, math
S = json.load(open(sys.argv[1] + "/stage1.json")); f = S["forward"]; ax = "xyz".index(f[1]); sg = 1 if f[0] == "+" else -1
v = [0, 0, 0]; v[ax] = sg; builtin = 180 if (f[1] == "x" and f[0] == "-") else 0
nose = (v[0] * math.cos(math.radians(builtin)) - v[1] * math.sin(math.radians(builtin)), v[0] * math.sin(math.radians(builtin)) + v[1] * math.cos(math.radians(builtin)))
gf = S["game_forward"]; tgt = {"+x": (1, 0), "-x": (-1, 0), "-z": (0, 1), "+z": (0, -1)}[gf]
rot = (math.degrees(math.atan2(tgt[1], tgt[0])) - math.degrees(math.atan2(nose[1], nose[0]))) % 360
print("forward=%s scale=%s rot=%d gamefwd=%s" % (f, S["scale_kd"], round(rot / 90) * 90 % 360, gf))
