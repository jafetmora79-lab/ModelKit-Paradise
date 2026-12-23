extends Control
signal chosen(index:int)
var studio=preload("studio.gd").new()
var view=SubViewport.new()
var buttons=[]
var hud=Control.new()
var current=-1
var can_resume=true
var bold=preload("res://assets/ui/fonts/Rajdhani-Bold.ttf")
var orange=Color("ff741a")
var white=Color("fff5e6")
var dark=Color("101627")
func _ready():
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	view.own_world_3d=true
	view.msaa_3d=Viewport.MSAA_2X
	add_child(view)
	view.add_child(studio)
	var frame=TextureRect.new()
	frame.texture=view.get_texture()
	frame.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	frame.mouse_filter=MOUSE_FILTER_IGNORE
	add_child(frame)
	frame.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var fade=TextureRect.new()
	var g=GradientTexture2D.new()
	g.gradient=Gradient.new()
	g.gradient.offsets=PackedFloat32Array([0.,.235,.384,.56,1.])
	g.gradient.colors=PackedColorArray([Color("0e1427ff"),Color("0e1427f5"),Color("0e142759"),Color("0e142700"),Color.TRANSPARENT])
	g.fill_to=Vector2(1,0)
	fade.texture=g
	fade.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	fade.mouse_filter=MOUSE_FILTER_IGNORE
	add_child(fade)
	fade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(hud)
	var logo=TextureRect.new()
	logo.texture=preload("res://assets/ui/title.png")
	logo.texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	logo.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	logo.mouse_filter=MOUSE_FILTER_IGNORE
	logo.accessibility_name="ModelKit Paradise"
	logo.size=Vector2(1,logo.texture.get_size().y/logo.texture.get_size().x)*432
	logo.position=Vector2(-14,192-logo.size.y)
	hud.add_child(logo)
	for i in (3 if OS.has_feature("web") else 4):
		var b=Button.new()
		buttons.append(b)
		b.flat=true
		b.disabled=i==0 and not can_resume
		b.focus_mode=FOCUS_ALL
		b.accessibility_name=["Continue","New Game","Sound","Quit"][i]
		b.position=Vector2(0,219+i*64)
		b.size=Vector2(326,55)
		for state in ["disabled","normal","hover","pressed","focus","hover_pressed"]:
			b.add_theme_stylebox_override(state,StyleBoxEmpty.new())
		hud.add_child(b)
		b.draw.connect(_paint.bind(i))
		b.focus_entered.connect(_select.bind(i))
		b.mouse_entered.connect(func():
			if not b.disabled and get_viewport().gui_get_hovered_control()==b:b.grab_focus())
		b.pressed.connect(func():chosen.emit(i))
	resized.connect(_layout)
	_layout()
	restore()
## A badge under the buttons with a line beside it (the demo version).
func add_note(badge:String,text:String):
	var row=Control.new()
	row.mouse_filter=MOUSE_FILTER_IGNORE
	row.position=Vector2(0,219+buttons.size()*64+16)
	hud.add_child(row)
	row.draw.connect(func():
		var w=bold.get_string_size(badge,HORIZONTAL_ALIGNMENT_LEFT,-1,24).x+26
		row.draw_rect(Rect2(0,0,w,34),orange)
		row.draw_string(bold,Vector2(13,25),badge,HORIZONTAL_ALIGNMENT_LEFT,-1,24,dark)
		row.draw_string(bold,Vector2(w+12,25),text,HORIZONTAL_ALIGNMENT_LEFT,-1,21,white))
func restore():
	buttons[maxi(current,0 if can_resume else 1)].grab_focus()
func _select(i):
	current=i
	for b in buttons:b.queue_redraw()
func _layout():
	if size.y<1:return
	var ratio=size.x/size.y
	var s=minf(size.y/720.,size.x/1280.)
	hud.scale=Vector2.ONE*s
	hud.position=Vector2(.045*size.x,(size.y-545*s)*.5)
	view.size=Vector2i(Vector2(ratio,1)*minf(minf(900,size.y),1800/ratio))
	studio.cam.fov=rad_to_deg(2*atan(tan(deg_to_rad(15))*maxf(1,1.7778/ratio)))
func _gui_input(e):
	if e is InputEventMouseMotion:studio.aim=e.position/size-Vector2(.5,.5)
func _paint(i):
	var b=buttons[i]
	var col=dark if i==current else (Color("868b98") if b.disabled else white)
	if i==current:b.draw_colored_polygon(PackedVector2Array([Vector2.ZERO,Vector2(323,0),Vector2(306,55),Vector2(0,55)]),orange)
	b.draw_string(bold,Vector2(72,38),b.accessibility_name,HORIZONTAL_ALIGNMENT_LEFT,-1,32,col)
	var shapes=[[[22,14],[22,41],[44,27]],[[18,27],[46,27]],[[17,22],[24,22],[33,14],[33,40],[24,32],[17,32],[17,22]],[[34,14],[18,14],[18,41],[34,41]]]
	var pts=PackedVector2Array()
	for p in shapes[i]:pts.append(Vector2(p[0],p[1]))
	if i==0:b.draw_colored_polygon(pts,col)
	else:b.draw_polyline(pts,col,2.7,true)
	if i==1:b.draw_line(Vector2(32,13),Vector2(32,41),col,2.7,true)
	if i==2:
		for r in [10,16]:b.draw_arc(Vector2(31,27),r,-.84,.84,15,col,2.6,true)
	if i==3:
		b.draw_line(Vector2(26,27),Vector2(47,27),col,2.6,true)
		b.draw_polyline(PackedVector2Array([Vector2(38,18),Vector2(47,27),Vector2(38,36)]),col,2.7,true)
