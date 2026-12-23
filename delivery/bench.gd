extends Control
const HEAD=preload("res://assets/ui/fonts/Rajdhani-Bold.ttf")
const MONO=preload("res://assets/ui/fonts/IBMPlexMono-Medium.ttf")
const INK=Color("151d33")
const PAPER=Color("fff2d8")
const HOT=Color("ff782e")
const LOGO=preload("res://assets/ui/title.png")
var art:Texture2D
var title:=""
var info:=""
var resume:=false
var progress:=0.0
var note:=""                 # shown instead of the stage, while a kit is downloaded
var age:=0.0
var origin:=Vector2.ZERO
var k:=1.0
var glow:=GradientTexture2D.new()
func setup(_id:String,model:String,parts:int,level:String,picture:Texture2D,returning:bool=false):
	title=model
	info=("%d PCS   /   "%parts if parts>0 else "")+level.to_upper()
	art=picture
	resume=returning
	texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var g:=Gradient.new()
	g.colors=PackedColorArray([Color("ffbe611e"),Color("ffb04400")])
	glow.gradient=g
	glow.width=128
	glow.height=128
	glow.fill=GradientTexture2D.FILL_RADIAL
	glow.fill_from=Vector2(.5,.5)
	glow.fill_to=Vector2(1,.5)
	queue_redraw()
func update_progress(v:float):
	progress=clampf(v,0.,1.)
	queue_redraw()
func _process(dt):
	var before:=age
	age+=minf(.06,dt)
	if not resume and before<.64 and age>=.64 and AudioServer.get_bus_index("SFX")>=0:
		var cue:=AudioStreamPlayer.new()
		cue.bus="SFX"
		cue.stream=preload("res://delivery/set_down.wav")
		cue.volume_db=-8
		add_child(cue)
		cue.play()
	queue_redraw()
func at(x=0,y=0,r=0.):
	draw_set_transform(origin+Vector2(x,y)*k,r,Vector2.ONE*k)
func rect(x,y,w,h,c):
	draw_rect(Rect2(x,y,w,h),c)
func line(x,y,u,v,c,w=2):
	draw_line(Vector2(x,y),Vector2(u,v),c,w,true)
func disk(x,y,r,c):
	draw_circle(Vector2(x,y),r,c,true,-1,true)
func label(x,y,s,px,c,font=HEAD,width=0):
	if width>0:
		px=mini(px,int(px*width/maxf(1.,font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)))
	draw_string(font,Vector2(x,y),s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,c)
func picture(x,y,w,h):
	if art:
		var sz:=art.get_size()
		sz*=minf(w/sz.x,h/sz.y)
		draw_texture_rect(art,Rect2(Vector2(x,y)-sz*.5,sz),false)
	else:
		rect(x-w*.3,y-h*.24,w*.6,h*.48,INK)
		label(x-w*.25,y+9,"MKP",27,PAPER)
func mat():
	at(908,357,-.072)
	rect(-372,-267,778,572,Color("49293866"))
	rect(-384,-280,778,572,Color("113338"))
	rect(-384,-284,778,572,Color("215354"))
	for i in 31:
		line(-370+i*25,-270,-370+i*25,275,Color("c4e4c944" if i%5==0 else "c4e4c91e"),1.5)
	for i in 23:
		line(-370,-270+i*25,380,-270+i*25,Color("c4e4c944" if i%5==0 else "c4e4c91e"),1.5)
	for i in 150:
		rect(-370+i*5,273,1,8 if i%5==0 else 4,Color("ffe5af88"))
	draw_rect(Rect2(-371,-271,752,548),Color("ffe5af88"),false,2)
func tools():
	at(1115+150*(1.-smoothstep(.1,.67,age)),525,.56)
	for side in [-1,1]:
		line(4,9,side*31+5,107,Color("12152788"),22)
		line(0,0,side*29,90,INK,16)
		line(side*8,29,side*30,98,Color("b53727"),19)
		line(side*8,25,side*30,96,HOT,13)
		line(0,1,side*14,-25,Color("bec4b9"),12)
		line(side*14,-25,side*4,-44,PAPER,6)
	disk(0,0,16,INK)
	disk(0,0,8,Color("d6b58d"))
	disk(0,0,4,INK)
	at(1214,432+180*(1.-smoothstep(.2,.84,age)),.25)
	rect(-3,-49,21,202,Color("12243299"))
	rect(-7,-32,14,155,Color("ffd07c"))
	rect(-7,106,14,19,Color("c67b59"))
	rect(-3,-61,6,31,PAPER)
	at(685,118,-.16)
	for i in 3:
		var x:=i*62
		disk(x+6,8,29,Color("0d2434aa"))
		disk(x,0,28,INK)
		disk(x,0,23,PAPER)
		disk(x,0,19,[HOT,Color("61baca"),Color("f9d185")][i])
		line(x-10,-10,x-3,-13,Color("ffffffaa"),3)
func manual():
	at(829,350+95*(1.-smoothstep(0.,.52,age)),-.13)
	rect(-227,-133,475,303,Color("0b1c2999"))
	rect(-234,-144,470,296,Color("ad8a70"))
	rect(-235,-149,470,296,PAPER)
	rect(-5,-149,10,296,Color("dfcdb1"))
	rect(-4,-149,2,296,Color("bda890"))
	label(-215,-112,"MKP    /    ASSEMBLY",14,INK,MONO)
	picture(-118,-12,214,155)
	label(-213,100,title,25,INK,HEAD,185)
	line(-215,115,-23,115,HOT,4)
	label(21,-112,"PARTS    /    FIT",14,INK,MONO)
	line(20,-100,214,-100,HOT,3)
	for j in 2:
		var y:=-48+j*99
		for x in [56,170]:
			draw_arc(Vector2(x,y),25,0,TAU,24,INK,2,true)
			draw_arc(Vector2(x,y),12,0,TAU,24,INK,2,true)
			rect(x-6,y-5,12,10,INK)
		line(94,y,131,y,HOT,3)
		line(120,y-6,131,y,HOT,3)
		line(120,y+6,131,y,HOT,3)
		line(21,y+42,211,y+42,Color("d9c59f"),1)
	at(776,573+110*(1.-smoothstep(.16,.65,age)),.08)
	for y in [0,65]:line(0,y,240,y,Color("cdd7db"),5)
	for x in [0,80,160,240]:line(x,0,x,65,Color("cdd7db"),5)
	for x in [40,120,200]:
		line(x,0,x,65,Color("cdd7db"),4)
		disk(x,35,21,INK)
		disk(x,32,19,Color("e5dcc9"))
		disk(x,32,10,Color("617581"))
func _draw():
	k=minf(size.x/1280.,size.y/720.)
	if k<=0:return
	origin=(size-Vector2(1280,720)*k)/2
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	at()
	for j in 12:
		rect(0,j*60,1280,60,[Color("b86545"),Color("cf7950"),Color("bd6842")][j%3])
		line(0,j*60,1280,j*60,Color("824340"))
		for i in 6:
			var x:=(j*213+i*413)%1280
			line(x,j*60+i*8+6,x+100,j*60+i*8+6,Color("f9a16b60"),1)
	mat()
	tools()
	if resume:manual()
	else:
		var f:=1.-smoothstep(.0,.65,age)
		at(863+510*f,355-30*f+sin(age*2.)*1.1,.05*f)
		picture(0,0,680,497)
	at()
	rect(0,0,1280,720,Color(.04,.06,.17,.44*(1.-smoothstep(0.,.45,age))))
	draw_texture_rect(glow,Rect2(410,-150,1100,975),false)
	for i in 11:
		disk(590+fmod(i*157+age*8,650),100+fmod(i*71+age*11,500),1.75,Color("fffac897"))
	# Job card
	rect(64,65,456,605,Color("401e2e55"))
	rect(48,49,456,606,PAPER)
	rect(48,49,456,10,HOT)
	draw_texture_rect(LOGO,Rect2(76,64,80.*LOGO.get_width()/LOGO.get_height(),80),false)
	line(80,152,471,152,INK)
	label(80,199,"IN PROGRESS" if resume else "FROM YOUR SHELF",18,Color("a74423"),MONO)
	label(78,272,"Welcome" if resume else "Preparing",77,INK)
	label(78,336,"back!" if resume else "your bench",77,INK)
	label(80,411,title,37,INK,HEAD,387)
	label(81,442,info,15,INK,MONO,383)
	draw_dashed_line(Vector2(48,480),Vector2(504,480),Color("b7a48d"),2,7)
	var step:=0 if progress<.15 else (1 if progress<.7 else (2 if progress<1 else 3))
	var msg:Array=["Finding your project","Organising your parts","Opening the manual","Ready to resume"] if resume else ["Retrieving your kit","Clearing the bench","Setting out tools","Ready to unbox"]
	label(80,546,msg[step] if note=="" else note,28,INK,HEAD,300)
	label(404,546,"%3d%%"%roundi(progress*100),21,INK,MONO)
	rect(81,577,388,10,Color("dfd2ba"))
	rect(81,577,388*progress,10,HOT)
	for i in 4:rect(81+i*99,606,91,3,HOT if i<=step else Color("dfd2ba"))
	at()
	if origin.x>0:rect(1280,0,origin.x/k,720,INK)
	if origin.y>0:
		rect(0,-origin.y/k,1280,origin.y/k,INK)
		rect(0,720,1280,origin.y/k,INK)
