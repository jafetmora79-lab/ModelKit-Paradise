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
# a page being turned: drawn over the hidden spread, from the lower spread (lo) to the higher one (hi), 0 flat right .. 1 flat left
const TURN_TIME=.45
var turning=false
var held=false
var turn_t=0.
var turn_goal=1.
var lo=1
var hi=2
var speed=0.
var last_ms=0
var book=Control.new()
var under=[]
var cast=Control.new()
var leaf_front=Control.new()
var leaf_back=Control.new()
var shade=Control.new()
var cache={}
var warm=[]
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
	_build_turn()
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
		b.focus_mode=FOCUS_NONE
		for st in ["","hover_","pressed_","hover_pressed_","focus_","disabled_"]:
			b.add_theme_color_override("font_"+st+"color",ink)
		for st in ["normal","hover","pressed","disabled"]:
			var style=StyleBoxFlat.new()
			style.bg_color=Color("fff9e9") if st=="normal" else (Color("88978c") if st=="disabled" else Color("ffae65"))
			style.set_corner_radius_all(5)
			style.content_margin_left=12
			style.content_margin_right=12
			b.add_theme_stylebox_override(st,style)
		controls.add_child(b)
		b.pressed.connect(_action.bind(s))
	resized.connect(_layout)
func open_book(files:Array,targets:Dictionary,first:int=1):
	if paths!=files:cache.clear()
	paths=files
	links=targets
	show()
	go(first)
func go(n):
	if paths.is_empty():return
	_end_turn()
	page=_spread(n)
	count=1 if page==1 or page==paths.size() else 2
	for i in 2:
		var leaf=pages[i]
		leaf.visible=i<count
		leaf.texture=_page(page+i) if leaf.visible else null
		leaf.material.set_shader_parameter("side",0. if count==1 else (-1. if i==0 else 1.))
	status.text=("%02d – %02d"%[page,page+1] if count==2 else "%02d"%page)+" / "+str(paths.size())
	controls.get_child(0).disabled=page==1
	controls.get_child(3).disabled=page+count>paths.size()
	pan=Vector2.ZERO
	zoom=1.
	_layout()
	paper.queue_redraw()
	warm=[page+count,page+count+1,page-1,page-2]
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
		"Previous":_turn_to(page-2)
		"Next":_turn_to(page+count)
		"Index":go(2)
		"Close":
			_end_turn()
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
		if not moved and origin.distance_to(e.position)>6:
			moved=true
			if zoom<1.01:_grab(e.position)
		if held:_pull(e)
		elif moved and zoom>1.01:pan+=e.relative;_layout()
	if e is InputEventMouseButton:
		if e.pressed and e.button_index in [4,5]:_zoom(1.22 if e.button_index==4 else 1./1.22,e.position)
		if e.button_index!=1:return
		if e.pressed:
			_end_turn()
			drag=true
			origin=e.position
			moved=false
			return
		if not drag:return
		drag=false
		if held:_let_go()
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

# ---- turning a page: drag it like paper (or Next / Previous / arrow keys, which turn it by themselves)

func _spread(n:int)->int:
	n=clampi(n,1,paths.size())
	return n-1 if n>1 and n%2 else n
func _left(n:int)->int:
	return 0 if n==1 else n
func _right(n:int)->int:
	return 1 if n==1 else (n+1 if n<paths.size() else 0)
func _page(n:int)->Texture2D:
	if n<1 or n>paths.size():return null
	if not cache.has(n):
		if cache.size()>=8:
			for k in cache.keys():
				if absi(k-page)>3:cache.erase(k)
		cache[n]=_texture(paths[n-1])
	return cache[n]
func _build_turn():
	add_child(book)
	book.mouse_filter=MOUSE_FILTER_IGNORE
	book.visible=false
	book.draw.connect(_draw_block)
	for i in 2:
		var leaf=TextureRect.new()
		leaf.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		leaf.mouse_filter=MOUSE_FILTER_IGNORE
		leaf.size=Vector2(500,640)
		leaf.position.x=i*500
		leaf.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
		leaf.material=ShaderMaterial.new()
		leaf.material.shader=page_shader
		book.add_child(leaf)
		under.append(leaf)
	for c in [cast,leaf_front,leaf_back,shade]:
		c.mouse_filter=MOUSE_FILTER_IGNORE
		book.add_child(c)
	for c in [leaf_front,leaf_back]:
		c.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
		c.material=ShaderMaterial.new()
		c.material.shader=page_shader
	cast.draw.connect(_draw_cast)
	leaf_front.draw.connect(_draw_leaf.bind(leaf_front,true))
	leaf_back.draw.connect(_draw_leaf.bind(leaf_back,false))
	shade.draw.connect(_draw_shade)
func _side(n:int,at_left:bool)->float:
	return 0. if n==1 or (n==paths.size() and n%2==0) else (-1. if at_left else 1.)
func _start_turn(from:int,to:int):
	lo=mini(from,to)
	hi=maxi(from,to)
	turn_t=0. if to>from else 1.
	turning=true
	for i in 2:
		var n=_left(lo) if i==0 else _right(hi)
		under[i].texture=_page(n)
		under[i].visible=n>0
		under[i].material.set_shader_parameter("side",_side(n,i==0))
	leaf_front.material.set_shader_parameter("side",_side(_right(lo),false))
	leaf_back.material.set_shader_parameter("side",_side(_left(hi),true))
	paper.visible=false
	book.visible=true
	_show_turn()
func _end_turn():
	turning=false
	held=false
	book.visible=false
	paper.visible=true
func _turn_to(n:int):
	var from=page
	var to=_spread(n)
	go(to)
	if to==from:return
	_start_turn(from,to)
	turn_goal=1. if to>from else 0.
func _grab(at:Vector2):
	var to=_spread(page+count) if at.x<origin.x else _spread(page-2)
	if to==page or (at.x<origin.x and page+count>paths.size()):return
	held=true
	speed=0.
	last_ms=Time.get_ticks_msec()
	_start_turn(page,to)
	turn_goal=turn_t
## The grabbed point of the page stays under the pointer while the leaf swings round the fold.
func _pull(e):
	var ahead=page==lo
	var fold=_view(page)[1]
	var arm=maxf(absf(origin.x-fold),200.*paper.scale.x)
	var gone=(origin.x-e.position.x) if ahead else (e.position.x-origin.x)
	var t=acos(clampf(1.-gone/arm,-1.,1.))/PI
	turn_t=t if ahead else 1.-t
	var now=Time.get_ticks_msec()
	speed=lerpf(speed,e.relative.x*1000./maxf(now-last_ms,4.),.4)
	last_ms=now
	_show_turn()
func _let_go():
	held=false
	if Time.get_ticks_msec()-last_ms>120:speed=0.
	var ahead=page==lo
	var on=turn_t>(.33 if ahead else .67)
	if absf(speed)>450.:on=speed<0.
	turn_goal=1. if on else 0.
	if on!=ahead:return
	var t=turn_t
	var from=page
	var to=hi if ahead else lo
	go(to)
	_start_turn(from,to)
	turn_t=t
	_show_turn()
func _process(dt):
	if turning and not held:
		turn_t=move_toward(turn_t,turn_goal,dt/TURN_TIME)
		if turn_t==turn_goal:_end_turn()
		else:_show_turn()
	elif not turning and visible and not warm.is_empty():
		_page(warm.pop_front())                          # one neighbour a frame, so a turn starts without a wait
func _view(n:int)->Array:
	var c=1 if n==1 or n==paths.size() else 2
	var f=maxf(.01,minf((size.x-42)/(500.*c),(size.y-72)/640.))
	var at=(size-Vector2(0,48)-Vector2(500.*c,640)*f)*.5
	return [f,at.x+(0. if n==1 else 500.*f),at.y]
func _show_turn():
	var a=_view(lo)
	var b=_view(hi)
	var k=smoothstep(0.,1.,turn_t)
	var f=lerpf(a[0],b[0],k)
	book.scale=Vector2.ONE*f
	book.position=Vector2(lerpf(a[1],b[1],k)-500.*f,lerpf(a[2],b[2],k))
	for c in [book,cast,leaf_front,leaf_back,shade]:c.queue_redraw()
func _draw_block():
	var x0=0. if _left(lo)>0 else 500.
	var x1=1000. if _right(hi)>0 else 500.
	if x1<=x0:return
	for i in range(18,0,-1):
		book.draw_rect(Rect2(x0-i*.7,10-i*.45,x1-x0+1.4*i,635+i),Color(0,0,0,.037))
	for i in range(5,0,-1):
		book.draw_rect(Rect2(x0-i,9+i,x1-x0+2*i,628),Color("c8bba1") if i%2 else Color("f6edd5"))
## The bent leaf as strips from the fold outwards: [x, height, share of the page].
func _strips()->Array:
	var out=[Vector3(500,0,0)]
	var x=500.
	var z=0.
	for i in 20:
		var phi=PI*turn_t+.95*sin(PI*turn_t)*((i+.5)/20.-.5)
		x+=25.*cos(phi)
		z=maxf(0.,z+25.*sin(phi))
		out.append(Vector3(x,z,(i+1)/20.))
	return out
func _quad(a:Vector3,b:Vector3)->PackedVector2Array:
	var ka=1.+a.y*.00022
	var kb=1.+b.y*.00022
	return PackedVector2Array([Vector2(a.x,320-320*ka),Vector2(b.x,320-320*kb),Vector2(b.x,320+320*kb),Vector2(a.x,320+320*ka)])
func _draw_leaf(on:Control,front:bool):
	if not turning:return
	var tex=_page(_right(lo) if front else _left(hi))
	if tex==null:return
	var s=_strips()
	for i in 20:
		if (s[i+1].x>=s[i].x)!=front:continue
		var u=s[i].z if front else 1.-s[i].z
		var v=s[i+1].z if front else 1.-s[i+1].z
		on.draw_primitive(_quad(s[i],s[i+1]),PackedColorArray([Color.WHITE,Color.WHITE,Color.WHITE,Color.WHITE]),PackedVector2Array([Vector2(u,0),Vector2(v,0),Vector2(v,1),Vector2(u,1)]),tex)
func _draw_shade():
	if not turning:return
	var s=_strips()
	for i in 20:
		var slope=1.-absf(s[i+1].x-s[i].x)/25.
		var c=Color(.12,.09,.05,.34*slope)
		shade.draw_primitive(_quad(s[i],s[i+1]),PackedColorArray([c,c,c,c]),PackedVector2Array())
## The soft shadow the raised leaf throws on the page below it.
func _draw_cast():
	if not turning:return
	var s=_strips()
	var edge=s[20].x
	var way=1. if turn_t<.5 else -1.
	if (_right(hi) if way>0 else _left(lo))==0:return
	var far=clampf(edge+way*(30.+s[20].y*.22),0.,1000.)
	if (far-500.)*way<=0.:return
	var dark=Color(0,0,0,.30*sin(PI*turn_t))
	var mid=500.+(far-500.)*.6
	var none=Color(0,0,0,0)
	cast.draw_primitive(PackedVector2Array([Vector2(500,8),Vector2(mid,8),Vector2(mid,634),Vector2(500,634)]),PackedColorArray([dark,dark,dark,dark]),PackedVector2Array())
	cast.draw_primitive(PackedVector2Array([Vector2(mid,8),Vector2(far,8),Vector2(far,634),Vector2(mid,634)]),PackedColorArray([dark,none,none,dark]),PackedVector2Array())
