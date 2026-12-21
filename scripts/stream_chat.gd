class_name StreamChat
extends RefCounted
## The words of HobbyLive's audience: local templates, chosen by what just happened and what is true about this player.
## A line is [who, text, needs...]; every need must be in the context's flags, so chat never claims things that did not happen.
## Placeholders: {kit} {part} {colour} {other} (a kit the player really finished before) {n}.

## persona -> the names that talk like that
const PEOPLE := {
	"regular": ["kit_witch", "plastic_pete", "mecha_mia"],
	"new": ["snapfan_77", "tiny_turret", "glue_goblin"],
	"builder": ["nippers_ned", "panel_liner", "grey_primer"],
	"collector": ["sprue_queen", "runner_rae", "hex_bolt"],
	"painter": ["topcoat_tina", "decal_dan", "ryuji_builds"],
	"beginner": ["lowpoly_leo", "snap_fit_sam", "mochi_mecha"],
	"joker": ["gate_gremlin", "build_bot_9"],
}

const LINES := {
	"start": [["regular", "Here we go, {kit} night!"], ["collector", "I've been waiting for someone to build this kit!", "newkit"],
		["regular", "Another {kit}? I'm not complaining.", "repeat"], ["regular", "This is my favourite stream to relax to.", "veteran"],
		["regular", "I remember when you built the {other}.", "built_other"], ["new", "First time watching, what kit is this?"],
		["builder", "{kit} is a proper challenge. Good luck.", "hard"]],
	"cut_good": [["builder", "That cut was so clean!"], ["builder", "Flush on the first go."], ["builder", "Zero nub, nice."],
		["beginner", "How do you cut it that clean?"], ["joker", "The runner never felt a thing."]],
	"cut_bad": [["builder", "A bit close. Sanding will sort it."], ["regular", "It happens, no rush."], ["builder", "Careful with that tiny piece!"],
		["joker", "The gate fought back."]],
	"fix": [["painter", "That gate mark is gone, well done."], ["builder", "Nice cleanup."]],
	"join": [["regular", "That snap was so satisfying."], ["beginner", "Click! I love that sound."], ["builder", "Seated perfectly."],
		["new", "Wait, no glue? Nice."], ["joker", "I felt that click from here."]],
	"step": [["regular", "The {part} is looking great!"], ["builder", "{part} done. Tidy work."], ["collector", "It is starting to look like a {kit}."]],
	"legs": [["builder", "The mechanical legs look incredible."], ["regular", "Those legs can already stand on their own."]],
	"head": [["collector", "That head sculpt. Wow."], ["new", "Oh, it has a face now!"]],
	"streak": [["builder", "{n} clean in a row. You're on a roll."], ["regular", "Not a single mistake so far."], ["joker", "Is this a robot building robots?"]],
	"progress": [["beginner", "{n} percent already? That went fast."], ["regular", "{n} percent there. Looking good."]],
	"paint": [["painter", "That {colour} is beautiful."], ["painter", "Good coverage on the {part}."], ["collector", "Painted kits always look special."]],
	"paint_many": [["painter", "That colour combination is beautiful."], ["painter", "Those colours really work together."]],
	"ambient": [["regular", "Take your time, no rush."], ["regular", "The lighting in here is so cosy."], ["new", "First time here, love the workshop."],
		["builder", "What cutters are those?"], ["beginner", "Which runner is that from?"], ["joker", "Anyone else love the sprue smell?"],
		["regular", "Chat, be nice, they're concentrating."], ["collector", "This kit is so underrated."],
		["painter", "Are you going to paint this one?", "unpainted"], ["collector", "Where will the {kit} go? Cabinet?"],
		["regular", "I remember when you built the {other}.", "built_other"], ["regular", "This is my favourite stream to relax to.", "veteran"],
		["beginner", "My first kit is on the way, taking notes.", ""], ["new", "First time watching, what kit is this?"]],
	"question": [["beginner", "Do you read the manual first or just go for it?"], ["beginner", "How do you keep track of the small pieces?"],
		["painter", "Gloss or matte, which do you prefer?"], ["new", "How long have you been building kits?"]],
	"request": [["collector", "Could you build the {other} some time?"], ["new", "Viewer request: the {other}, please!"]],
	"follow": [["new", "Followed. See you next build."], ["new", "That was worth a follow."]],
	"return": [["regular", "Back again, what did I miss?"], ["regular", "Caught the last one, had to come back."]],
	"surge": [["new", "Hi all, someone shared this stream!"], ["joker", "The crowd has arrived."]],
	"donate": [["regular", "Generous chat today."]],
	"complete": [["regular", "It's finished! Beautiful work."], ["collector", "Another one for the display cabinet!", "built_other"],
		["painter", "That final look is superb."], ["builder", "Every part in place. Great {kit}."]],
	"first_complete": [["regular", "Your first finished {kit}! Congratulations."], ["collector", "First {kit} for the shelf. Lovely."]],
}

var flags: Array = []
var vars := {}
var _rng := RandomNumberGenerator.new()
var _said := {}                                  # text -> time
var _last: Array = []                            # the last lines said, never repeated while here


func _init() -> void:
	_rng.randomize()


func context(f: Array, v: Dictionary) -> void:
	flags = f
	vars = v


static func fits(line: Array, have: Array) -> bool:
	for i in range(2, line.size()):
		if line[i] != "" and not have.has(line[i]):
			return false
	return true


## [name, text] for `event`, or [] when nothing suitable is fresh. `extra` fills placeholders for this event only.
func pick(event: String, extra := {}, now := -1.0) -> Array:
	if now < 0.0:
		now = Time.get_ticks_msec() / 1000.0
	var v := vars.duplicate()
	v.merge(extra, true)
	var pool := []
	for line in LINES.get(event, []):
		if not fits(line, flags):
			continue
		var text := String(line[1])
		for k in v:
			text = text.replace("{%s}" % k, String(v[k]))
		if text.contains("{") or _last.has(text) or (_said.has(text) and now - float(_said[text]) < 90.0):
			continue
		pool.append([line[0], text])
	if pool.is_empty():
		return []
	var p: Array = pool[_rng.randi() % pool.size()]
	_said[p[1]] = now
	_last.append(p[1])
	if _last.size() > 10:
		_last.pop_front()
	var names: Array = PEOPLE[p[0]]
	return [names[_rng.randi() % names.size()], p[1]]
