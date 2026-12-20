"""python -I register_legacy.py <kit> ... : make scripts/kit_defs.gd aware of the frozen previous production data of a re-manufactured kit (save compatibility, same mechanism as the first eight kits)."""
import sys, os, re
p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "scripts", "kit_defs.gd"); s = open(p, encoding="utf-8").read()
for k in sys.argv[1:]:
    C = "".join(w.capitalize() for w in k.split("_")) + "KitData"; L = "".join(w.capitalize() for w in (k + "_legacy").split("_")) + "KitData"
    if '"%s"' % k in re.search(r"const LEGACY_KITS := \[(.*?)\]", s).group(1): continue
    s = re.sub(r"(const LEGACY_KITS := \[)(.*?)(\])", lambda m: m.group(1) + m.group(2) + ', "%s"' % k + m.group(3), s, count=1)
    s = s.replace('\t\t"lobster": return [LobsterLegacyKitData.JSON_TEXT, LobsterKitData.JSON_TEXT]\n', '\t\t"lobster": return [LobsterLegacyKitData.JSON_TEXT, LobsterKitData.JSON_TEXT]\n\t\t"%s": return [%s.JSON_TEXT, %s.JSON_TEXT]\n' % (k, L, C), 1) if '"%s": return' % k not in s else s
    s = s.replace("JSON.parse_string({\"lion_legacy\"", "JSON.parse_string({\"%s_legacy\": %s.JSON_TEXT, \"lion_legacy\"" % (k, L), 1)
    print("registered", k)
open(p, "w", encoding="utf-8", newline="\n").write(s)
