extends Control
const HEAD = preload("res://assets/ui/fonts/Rajdhani-Bold.ttf")
const MONO = preload("res://assets/ui/fonts/IBMPlexMono-Medium.ttf")
const INK = Color("171f38")
const PAPER = Color("fff6df")
const ORANGE = Color("fa641c")
const LOGO = preload("res://assets/ui/title.png")
var kit := ""
var title := ""
var count := 0
var difficulty := ""
var art: Texture2D
var resume := false
var progress := 0.0
var sky := GradientTexture2D.new()

func setup(id:String, model:String, parts:int, level:String, picture:Texture2D, returning:bool=false):
	kit=id
	title=model
	count=parts
	difficulty=level
	art=picture
	resume=returning
	texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var g := Gradient.new()
	g.offsets=PackedFloat32Array([0,0.38,0.67,1])
	g.colors=PackedColorArray([Color("ef97a0"),Color("ffb176"),Color("ffdc91"),Color("ff7d52")])
	sky.gradient=g
	sky.fill_from=Vector2.ZERO
	sky.fill_to=Vector2.DOWN
	sky.height=512
	queue_redraw()

func update_progress(value:float):
	progress=clampf(value,0,1)
	queue_redraw()

func box(x,y,w,h,c):
	draw_rect(Rect2(x,y,w,h),c)
func poly(points,c):
	draw_colored_polygon(PackedVector2Array(points),c)
func txt(x,y,s,px,c,font=HEAD,limit=0):
	if limit>0:
		px=mini(px,int(px*limit/maxf(1,font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)))
	draw_string(font,Vector2(x,y),s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,c)

# Visual time is independent of the loader. Ignore long frame gaps.
var travel := 0.0
var van_x := 182.0

func _process(delta:float) -> void:
	var dt := minf(delta, 0.05)
	travel += dt
	van_x = move_toward(van_x, 182.0 + 461.0 * progress, 112.0 * dt)
	queue_redraw()

func city():
	draw_texture_rect(sky,Rect2(-1400,0,4080,530),false)
	for i in range(12,0,-1):
		draw_circle(Vector2(655,301),94+i*5,Color(1,0.86,0.54,0.038))
	draw_circle(Vector2(655,301),94,Color("fff2b1"))
	for p in [Vector2(468,258),Vector2(679,190),Vector2(81,310),Vector2(561,331)]:
		p.x = fposmod(p.x + 200.0 - travel*9.0, 1560.0) - 200.0
		poly([p,p+Vector2(33,-6),p+Vector2(91,-6),p+Vector2(109,-2),p+Vector2(164,0)],Color("ffe4ae"))
	var rng:=RandomNumberGenerator.new()
	rng.seed=741
	for j in 3:
		var base:int=411+j*56
		var col:Color=[Color("dc8274"),Color("975974"),Color("513d60")][j]
		var offset := fposmod(travel * [18.0, 46.0, 92.0][j], 1360.0)
		var x := 0
		while x<1360:
			var w:=rng.randi_range(20,64)
			var high:=rng.randi_range(29,106)
			w=mini(w,1360-x)
			var y:=base-high
			var left:=x
			x=roundi(fposmod(left-offset+68,1360.0)-68)
			box(x,y,w,high+40,col)
			box(x+5,y-6,w*0.45,7,col)
			if rng.randf()<0.25:
				box(x+7,y-25,2,23,col)
			if j>0:
				for a in range(x+5,x+w-5,10):
					for b in range(y+7,base,14):
						if rng.randf()<0.34:
							box(a,b,5,4,Color("ffb574") if j==2 else Color("ec947b"))
			x=left+w
	# Rooftop aerial and utility cables
	var pole := 39.0 - fposmod(travel*142.0,716.0)
	for j in range(-1,3):
		var x := pole + j*716.0
		box(x,282,7,242,INK)
		box(x-19,295,45,5,INK)
		for y in [288,302,313]:
			box(x-10,y,28,4,INK)
			var cable:=PackedVector2Array()
			for i in 41:
				var f:=i/40.0
				cable.append(Vector2(x+3+716*f,y+sin(f*PI)*(70+y-288)))
			draw_polyline(cable,INK,1.7,true)
	box(-1400,508,4080,212,INK)
	box(-1400,492,4080,7,INK)
	for x in range(-20,1450,64):
		box(x-fposmod(travel*270.0,64.0),498,5,11,INK)
	for x in range(-40,1500,120):
		box(x-fposmod(travel*360.0,120.0),547,74,3,Color("51516a"))

func van():
	var bounce := sin(travel*11.0)*1.35 + sin(travel*17.0)*0.5
	draw_set_transform(Vector2(0,bounce)*view_scale+van_origin,0,Vector2.ONE*view_scale)
	box(-92,-86,135,73,PAPER)
	poly([Vector2(38,-66),Vector2(79,-66),Vector2(100,-35),Vector2(112,-31),Vector2(112,-13),Vector2(38,-13)],ORANGE)
	poly([Vector2(54,-60),Vector2(76,-60),Vector2(92,-36),Vector2(54,-36)],INK)
	box(102,-29,10,7,Color("fff9bb"))
	box(-92,-21,134,8,ORANGE)
	box(-96,-14,212,7,Color("30304d"))
	box(-95,-33,6,9,Color("ff4330"))
	txt(-77,-38,"MKP",40,INK)
	for x in [0,13]:
		poly([Vector2(x,-65),Vector2(x+9,-65),Vector2(x-1,-40),Vector2(x-10,-40)],ORANGE)
	draw_set_transform(van_origin,0,Vector2.ONE*view_scale)
	for x in [-57,74]:
		draw_circle(Vector2(x,-8),18,Color("10152a"),true,-1,true)
		draw_circle(Vector2(x,-8),10,PAPER,true,-1,true)
		draw_circle(Vector2(x,-8),5,INK)
		for bolt in 3:
			var angle := (360.0*travel+van_x)/18.0 + TAU*bolt/3.0
			draw_circle(Vector2(x,-8)+Vector2.from_angle(angle)*7.4,1.55,INK)
	for i in 3:
		box(-135+i*11,-68+15*i,31-i*5,3,PAPER)

func label():
	box(818,81,381,489,Color("34223865"))
	box(811,73,381,489,PAPER)
	box(811,73,381,9,INK)
	txt(836,115,"MKP   /   HOBBY EXPRESS",17,INK,MONO)
	txt(1119,115,"1/1",17,INK,MONO)
	box(836,131,330,2,INK)
	if art:
		var sz:=Vector2(art.get_size())
		sz*=minf(338/sz.x,196/sz.y)                       # the box thumbnail: as large as the label allows without touching text
		draw_texture_rect(art,Rect2(Vector2(1001,236)-sz/2,sz),false)
	else:
		txt(850,252,"MKP",78,INK)
	txt(836,370,title,40,INK,HEAD,331)
	var details:=("%d PCS" % count if count>0 else "MODEL KIT")
	if difficulty!="":
		details+="  /  "+difficulty.to_upper()
	txt(837,400,details,15,INK,MONO,328)
	draw_dashed_line(Vector2(811,424),Vector2(1192,424),Color("ae9d8a"),2,7)
	for x in [811,1192]:
		draw_circle(Vector2(x,424),6,INK)
	txt(837,452,"SHIP TO",13,Color("874627"),MONO)
	txt(837,482,"Your kit shelf",29,INK)
	var rng:=RandomNumberGenerator.new()
	rng.seed=kit.hash()
	var x:=837
	while x<1030:
		var w:=rng.randi_range(1,5)
		box(x,495,w,38,INK)
		x+=w+rng.randi_range(1,4)
	txt(1048,522,kit.to_upper(),16,INK,MONO,117)

var van_origin := Vector2.ZERO
var view_scale := 1.0
func _draw():
	if size.x<=0 or size.y<=0:return
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	var k:=minf(size.x/1280,size.y/720)
	var origin:=(size-Vector2(1280,720)*k)/2
	draw_set_transform(origin,0,Vector2.ONE*k)
	city()
	# Mask the edges outside the illustrated stage on wide displays.
	if origin.x>0:
		box(-origin.x/k,0,origin.x/k,720,INK)
		box(1280,0,origin.x/k,720,INK)
	draw_texture_rect(LOGO,Rect2(80,14,108.*LOGO.get_width()/LOGO.get_height(),108),false)
	var stage:=0 if progress<0.14 else (1 if progress<0.69 else (2 if progress<1 else 3))
	var status:String=["Packing your kit","In transit","Out for delivery","Delivered"][stage]
	if resume:status=["Finding your kit","Back to the workshop","Setting up the bench","Ready to resume"][stage]
	txt(82,199,status,80,INK,HEAD,680)
	txt(88,237,"Returning to your build" if resume else "From the hobby shop to your door",20,INK,MONO)
	label()
	view_scale=k
	van_origin=origin+Vector2(van_x,520)*k
	van()
	draw_set_transform(origin,0,Vector2.ONE*k)
	box(87,618,1106,4,Color("474e63"))
	box(87,618,1106*progress,4,ORANGE)
	for i in 4:
		var x:float=87+[0.0,0.15,0.70,1.0][i]*1106
		draw_circle(Vector2(x,620),8,ORANGE if i<=stage else Color("687089"))
		if i==stage:draw_circle(Vector2(x,620),14,PAPER,false,2,true)
	var captions:=["PACKING","DISPATCHED","ON YOUR STREET","DELIVERED"] if not resume else ["SAVED KIT","WORKSHOP","WORKBENCH","READY"]
	for i in 4:
		txt([87,230,792,1099][i],663,captions[i],16,PAPER if i<=stage else Color("a2aac1"),MONO)
	txt(1126,603,"%3d%%" % roundi(progress*100),21,PAPER,MONO)
