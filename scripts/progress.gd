class_name Progress
extends RefCounted
## Follower milestones: what each number of followers opens, and what to aim for next.

## [followers, what it opens], ascending
static func milestones() -> Array:
	var by := {}
	for id in KitDefs.IDS:
		var d := KitDefs.get_def(id)
		var n := int(d["need_followers"])
		if n > 0:
			by[n] = (by.get(n, []) as Array) + ["%s at KitMarket" % d["title"]]
	by[40] = (by.get(40, []) as Array) + ["a third commission slot"]
	by[150] = (by.get(150, []) as Array) + ["a fourth commission slot"]
	var keys := by.keys()
	keys.sort()
	return keys.map(func(n): return [n, " and ".join(by[n])])


## Messages for milestones passed since the last call.
static func tick(col: Collection, eco: Economy) -> Array:
	if Profile.sandbox():
		return []
	var seen := int(col.social.get("milestone", 0))
	var out := []
	for m in milestones():
		if int(m[0]) > seen and eco.followers >= int(m[0]):
			out.append("%d followers: %s" % [m[0], m[1]])
			col.social["milestone"] = m[0]
	if not out.is_empty():
		col.save()
	return out


static func next(eco: Economy) -> String:
	for m in milestones():
		if int(m[0]) > eco.followers:
			return "%d more followers opens %s" % [int(m[0]) - eco.followers, m[1]]
	return "Every kit is unlocked"


## One line saying what is worth doing now.
static func goal(col: Collection, eco: Economy) -> String:
	if Profile.sandbox():
		return "Build, paint and display whatever you like"
	var active: Array = col.jobs.get("active", [])
	for o in active:
		if col.models.any(func(m): return Commissions.meets(col, o, m)):
			return "A model is ready to ship to %s" % o["customer"]
	if not active.is_empty():
		var o: Dictionary = active[0]
		return "Build a %s for %s ($%d)" % [KitDefs.get_def(o["kit"])["title"], o["customer"], o["pay"]]
	if not (col.jobs.get("offers", []) as Array).is_empty():
		return "A customer is waiting at CommissionDesk"
	return next(eco)
