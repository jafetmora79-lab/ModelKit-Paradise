extends RefCounted
## The demo version: the whole game with three kits (an animal, a chibi and a humanoid), all free, painted
## in their original colours only (free paint, paint swatches and shop paints are for the full game). Switched on by the export feature "demo"
## (tools/demo_presets.py makes those exports and leaves the other kits' files out), or by the environment variable MKP_DEMO=1
## for tests. KitDefs.IDS is the list the whole game goes by.

## The simplest well-made kits of three different kinds. tools/demo_presets.py reads this line.
const KITS := ["wolf", "chibi_phantom", "eclipse"]


static func on() -> bool:
	return OS.has_feature("demo") or OS.get_environment("MKP_DEMO") == "1"


## How many of the demo's kits have been finished at least once.
static func built(col: Collection) -> int:
	var done := {}
	for m in col.models + col.shipped:
		done[String(m["kit"])] = true
	return KITS.filter(func(k): return done.has(k)).size()


## The line on the "model complete" card.
static func progress_text(col: Collection) -> String:
	var n := built(col)
	if n >= KITS.size():
		return "That was every kit in the demo. Thank you for playing!\nThe full game has %d kits." % KitDefs.ALL.size()
	return "Demo: %d of %d kits built. The others are free at KitMarket on the computer." % [n, KITS.size()]
