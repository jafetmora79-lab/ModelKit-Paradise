extends Control
signal closed
signal part_selected(id:String)
signal page_changed(number:int)
var paths=[]
var links={}
var page=1
var zoom=1.
var pan=Vector2.ZERO
var origin=Vector2.ZERO
var drag=false
var moved=false
var factor=1.
var count=2
var pages=[]
var paper=Control.new()
var controls=HBoxContainer.new()
var status=Label.new()
var font=preload("res://assets/ui/fonts/Rajdhani-Bold.ttf")
var ink=Color("243140")
var page_shader=preload("page.gdshader")
func _ready():
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter=MOUSE_FILTER_STOP
	add_child(paper)
	paper.mouse_filter=MOUSE_FILTER_IGNORE
	paper.draw.connect(_paper)
	for i in 2:
		var leaf=TextureRect.new()
		leaf.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		leaf.mouse_filter=MOUSE_FILTER_IGNORE
		leaf.size=Vector2(500,640)
		leaf.position.x=i*500
		leaf.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
		leaf.material=ShaderMaterial.new()
		leaf.material.shader=page_shader
		paper.add_child(leaf)
		pages.append(leaf)
	add_child(controls)
	controls.add_theme_constant_override("separation",5)
	for s in ["Previous","Index","","Next","−","Fit","+","Close"]:
		if s=="":
			controls.add_child(status)
			status.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
			status.custom_minimum_size.x=87
			status.add_theme_color_override("font_color",Color.WHITE)
			status.add_theme_font_override("font",font)
			status.add_theme_font_size_override("font_size",18)
			continue
		var b=Button.new()
		b.text=s
		b.add_theme_font_override("font",font)
		b.add_theme_font_size_override("font_size",19)
		b.custom_minimum_size=Vector2(40,34)
		for st in ["normal","hover","pressed","disabled"]:
			var style=StyleBoxFlat.new()
			style.bg_color=Color("fff9e9") if st=="normal" else (Color("88978c") if st=="disabled" else Color("ffae65"))
			style.set_corner_radius_all(5)
			style.content_margin_left=12
			style.content_margin_right=12
			b.add_theme_stylebox_override(st,style)
			b.add_theme_color_override("font_"+("" if st=="normal" else st+"_")+"color",ink)
		controls.add_child(b)
		b.pressed.connect(_action.bind(s))
	resized.connect(_layout)
func open_book(files:Array,targets:Dictionary,first:int=1):
	paths=files
	links=targets
	show()
	go(first)
func go(n):
	if paths.is_empty():return
	page=clampi(n,1,paths.size())
	if page>1 and page%2:page-=1
	count=1 if page==1 or page==paths.size() else 2
	for i in 2:
		var leaf=pages[i]
		leaf.visible=i<count
		leaf.texture=_texture(paths[page-1+i]) if leaf.visible else null
		leaf.material.set_shader_parameter("side",0. if count==1 else (-1. if i==0 else 1.))
	status.text=("%02d – %02d"%[page,page+1] if count==2 else "%02d"%page)+" / "+str(paths.size())
	controls.get_child(0).disabled=page==1
	controls.get_child(3).disabled=page+count>paths.size()
	pan=Vector2.ZERO
	zoom=1.
	_layout()
	paper.queue_redraw()
	page_changed.emit(page)
func _layout():
	var width=500.*count
	factor=maxf(.01,minf((size.x-42)/width,(size.y-72)/640.))
	paper.scale=Vector2.ONE*factor*zoom
	var extent=Vector2(width,640)*paper.scale
	var limit=((extent-size+Vector2(0,55))*.5).max(Vector2.ZERO)
	pan=pan.clamp(-limit,limit)
	paper.position=(size-Vector2(0,48)-extent)*.5+pan
	controls.size=controls.get_combined_minimum_size()
	controls.scale=Vector2.ONE*minf(1.,(size.x-10)/maxf(controls.size.x,1))
	controls.position=Vector2((size.x-controls.size.x*controls.scale.x)*.5,size.y-46)
func _paper():
	var w=500.*count
	for i in range(18,0,-1):
		paper.draw_rect(Rect2(-i*.7,10-i*.45,w+1.4*i,635+i),Color(0,0,0,.037))
	for i in range(5,0,-1):
		paper.draw_rect(Rect2(-i,9+i,w+2*i,628),Color("c8bba1") if i%2 else Color("f6edd5"))
	if count==2:
		for y in [150,470]:
			paper.draw_line(Vector2(500,y),Vector2(500,y+18),Color("5f5145"),2)
func _action(s):
	match s:
		"Previous":go(page-2)
		"Next":go(page+count)
		"Index":go(2)
		"Close":
			hide()
			closed.emit()
		"Fit":zoom=1.;pan=Vector2.ZERO;_layout()
		"+","−":_zoom(1.25 if s=="+" else .8,size*.5)
func _zoom(k,at):
	var old=zoom
	zoom=clampf(old*k,1.,3.5)
	pan=(pan-(at-size*.5))*zoom/old+(at-size*.5)
	_layout()
func _input(e):
	if not is_visible_in_tree() or paths.is_empty():return
	if e is InputEventKey and e.pressed and not e.echo:
		var action={KEY_RIGHT:"Next",KEY_LEFT:"Previous",KEY_ESCAPE:"Close",KEY_HOME:"Index",KEY_0:"Fit",KEY_EQUAL:"+",KEY_MINUS:"−"}.get(e.keycode,"")
		if action!="":
			get_viewport().set_input_as_handled()
			_action(action)
func _gui_input(e):
	if e is InputEventMouseMotion and drag:
		if origin.distance_to(e.position)>4:moved=true
		if moved:pan+=e.relative;_layout()
	if e is InputEventMouseButton:
		if e.pressed and e.button_index in [4,5]:_zoom(1.22 if e.button_index==4 else 1./1.22,e.position)
		if e.button_index!=1:return
		if e.pressed:
			drag=true
			origin=e.position
			moved=false
			return
		if not drag:return
		drag=false
		if moved:return
		var p=(e.position-paper.position)/paper.scale
		if p.x<0 or p.x>=500*count or p.y<0 or p.y>=640:return
		var side=int(p.x/500)
		var local=Vector2((p.x-side*500)/500,p.y/640)
		for h in links.get(str(page+side),[]):
			if Rect2(h[1],h[2],h[3],h[4]).has_point(local):
				if h[5]>0:go(int(h[5]))
				else:part_selected.emit(h[0])
				return
		if p.x<48 and page>1:_action("Previous")
		elif p.x>500*count-48 or page==1:_action("Next")

func _texture(path:String) -> Texture2D:
	var archive=path.get_base_dir()+"/pages.zip"
	if not FileAccess.file_exists(archive):
		return load(path)
	var z=ZIPReader.new()
	if z.open(archive)!=OK:return null
	var data=z.read_file(path.get_file())
	z.close()
	var img=Image.new()
	if img.load_webp_from_buffer(data)!=OK:return null
	return ImageTexture.create_from_image(img)
