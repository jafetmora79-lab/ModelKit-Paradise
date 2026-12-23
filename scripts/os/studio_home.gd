extends Control

const HEAD = preload("res://assets/ui/fonts/Rajdhani-Bold.ttf")
const BODY = preload("res://assets/ui/fonts/Inter.ttf")
const MONO = preload("res://assets/ui/fonts/IBMPlexMono-Medium.ttf")
const LION = preload("res://assets/ui/studio_lion.png")
const FG = Color("f4f7ff")
const SUB = Color("a7b7c9")
const AQUA = Color("54ebdc")
const GOLD = Color("ffbd63")
var clock: Label
var canvas := Control.new()
var dispatch: Callable

func _fit() -> void:
	canvas.scale = size / Vector2(1280,505)

func _text(parent: Control, s: String, x: float, y: float, px: int, f: Font, c: Color, w := 0) -> Label:
	var l := Label.new()
	l.text=s
	l.position=Vector2(x,y)
	l.add_theme_font_override("font",f)
	l.add_theme_font_size_override("font_size",px)
	l.add_theme_color_override("font_color",c)
	l.mouse_filter=MOUSE_FILTER_IGNORE
	if w>0:
		l.clip_text=true
		l.size.x=w
		l.tooltip_text=s
	parent.add_child(l)
	return l

func _icon(p: Control,k: String,x: int,y: int,d: int,c: Color) -> void:
	var ic := OsIcon.make(k,d,Color.TRANSPARENT,c)
	ic.position=Vector2(x,y)
	ic.size=Vector2(d,d)
	p.add_child(ic)

func _panel(p: Control,r: Rect2,col: Color,radius:=10) -> Control:
	var frame:=Panel.new()
	frame.position=r.position
	frame.size=r.size
	frame.mouse_filter=MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel",OsUi.sb(col,radius,0))
	p.add_child(frame)
	return frame

func _button(id: String,r: Rect2,color: Color,accent: Color) -> Button:
	var b:=Button.new()
	b.name=id
	b.position=r.position
	b.size=r.size
	b.mouse_default_cursor_shape=CURSOR_POINTING_HAND
	for state in ["normal","hover","pressed","focus"]:
		var on: bool=state!="normal"
		b.add_theme_stylebox_override(state, OsUi.sb(color.lerp(accent,.13) if on else color,12,0,accent if on else Color("2a3b4f"),1))
	b.pressed.connect(dispatch.bind(id))
	canvas.add_child(b)
	return b

func _brand() -> void:
	var t:=Vector2(33,18)
	for x in [0,19]:
		canvas.draw_colored_polygon(PackedVector2Array([t+Vector2(x,27),t+Vector2(x+8,0),t+Vector2(x+17,0),t+Vector2(x+9,27)]),AQUA)
	canvas.draw_line(t+Vector2(10,13),t+Vector2(27,13),AQUA,6)
	for x in [218,739,905,970,1149]:
		canvas.draw_line(Vector2(x,20),Vector2(x,43),Color("314155"),1)
	canvas.draw_line(Vector2(0,62),Vector2(1280,62),Color("2a394b"),1)

func _art(p: Control) -> void:
	p.draw_colored_polygon(PackedVector2Array([Vector2(195,332),Vector2(390,0),Vector2(638,0),Vector2(638,332)]),Color("1a3845"))
	for i in 25:
		p.draw_line(Vector2(236+i*19,332),Vector2(431+i*19,0),Color("29505b"),1)
	for x in [308,329,350]:
		p.draw_line(Vector2(x,350),Vector2(x+206,-2),Color("37868a"),12)
	var c:=Vector2(465,185)
	for r in [137,161,166,210]:
		p.draw_arc(c,r,0,TAU,120,Color("478c95"),1.3,true)
	for i in 80:
		var a:=Vector2.RIGHT.rotated(i*TAU/80)
		p.draw_line(c+169*a,c+a*(178 if i%5==0 else 172),Color("76b2b8"),1.4,true)
	for x in range(17):
		p.draw_line(Vector2(531+5*x,22),Vector2(531+5*x,32 if x%4==0 else 27),Color("9acecb"),1)

func populate(data: Dictionary, go: Callable) -> void:
	dispatch=go
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(canvas)
	canvas.size=Vector2(1280,505)
	resized.connect(_fit)
	_fit()
	canvas.draw.connect(_brand)
	_text(canvas,"HobbyOS",81,10,33,HEAD,FG)
	clock=_text(canvas,data.time,241,20,16,MONO,SUB)
	var awards:=_button("App_awards",Rect2(390,10,120,42),Color("152332"),GOLD)
	_text(awards,"Awards",28,10,16,BODY,GOLD)
	_icon(canvas,"user",565,18,24,SUB)
	if Profile.sandbox():
		_text(canvas,"Sandbox",596,19,17,BODY,AQUA,137)
	else:
		_text(canvas,"%s fans" % data.fans,596,19,17,BODY,FG,137)
		_text(canvas,"$%s" % data.money,762,17,20,MONO,GOLD,138)
	var bell:=_button("Notes",Rect2(918,10,40,42),Color("152332"),AQUA)
	_icon(bell,"bell",7,7,26,FG)
	if data.unread>0:
		_panel(bell,Rect2(26,6,9,9),Color("ff736b"),5)
	var profile:=_button("Profile",Rect2(982,10,154,42),Color("152332"),AQUA)
	_icon(profile,"user",9,9,24,AQUA)
	_text(profile,data.player,40,10,16,BODY,FG,109)
	var leave:=_button("Exit",Rect2(1164,10,90,42),Color("152332"),Color("ff766b"))
	_icon(leave,"power",10,10,22,SUB)
	_text(leave,"Exit",41,10,16,BODY,FG)
	var hero:=_button("Feature",Rect2(28,84,634,332),Color("112633"),AQUA)
	hero.clip_contents=true
	var art:=Control.new()
	art.size=hero.size
	art.mouse_filter=MOUSE_FILTER_IGNORE
	hero.add_child(art)
	art.draw.connect(_art.bind(art))
	var image:=TextureRect.new()
	var demo:=String(data.get("feature","lion"))=="eclipse"          # the demo has no lion
	image.texture=load("res://assets/ui/studio_eclipse.webp") if demo else LION
	image.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	image.position=Vector2(187,-22)
	image.size=Vector2(582,397)
	image.mouse_filter=MOUSE_FILTER_IGNORE
	hero.add_child(image)
	_text(hero,"KIT SPOTLIGHT",27,24,15,MONO,AQUA)
	_text(hero,"NEURAL FRAME" if demo else "SABERTOOTH",25,71,46,HEAD,FG)
	_text(hero,"ECLIPSE" if demo else "LION",23,111,69,HEAD,FG)
	_text(hero,"%s pieces" % data.parts,29,195,19,BODY,SUB)
	var cta:=_panel(hero,Rect2(27,258,164,48),AQUA,8)
	_text(cta,"View kit",19,10,21,HEAD,Color("09262b"))
	_text(cta,"→",118,7,23,BODY,Color("09262b"))
	var ids:=["market","supply","collection","commissions","live","settings"]
	var colors:=["58e4d4","e5abfa","7bbfff","ffc46d","ff8081","b4bed1"]
	for i in ids.size():
		var id:String=ids[i]
		if Profile.sandbox() and id=="commissions":
			continue
		var info:Array=data.apps[id]
		var c:=Color(colors[i])
		var tile:=_button("App_"+id,Rect2(682+290*(i%2),84+115*floori(i/2.0),280,102),Color("162333"),c)
		var pad:=_panel(tile,Rect2(16,23,56,56),Color(c,.12),14)
		_icon(pad,info[2],10,10,36,c)
		_text(tile,info[0],85,22,22,HEAD,FG)
		_text(tile,info[1],86,53,16,BODY,SUB)
		tile.tooltip_text=info[1]
	var foot:=_panel(canvas,Rect2(28,435,1224,51),Color("101e2c"),9)
	_icon(foot,"bookmark",16,13,25,GOLD)
	_text(foot,"NEXT OBJECTIVE",53,15,15,MONO,GOLD)
	var goal:=_text(foot,data.goal,212,13,17,BODY,FG,990)
	goal.name="Goal"
	goal.mouse_filter=MOUSE_FILTER_PASS
