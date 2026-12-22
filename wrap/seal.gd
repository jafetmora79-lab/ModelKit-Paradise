extends Node3D
signal changed
signal removed
signal sound(kind:String)
enum {SEALED,TURN,CUT_A,CUT_B,PEEL,RETURN,DONE}
var phase:=SEALED
var a:=0.0
var b:=0.0
var peel:=0.0
var flip:=0.0
var curl:=0.0
var dragging:=false
var auto:=false
var dims:Vector3
var blade:Node3D
var tip:Node3D
var mats:Array[ShaderMaterial]=[]
var sides:Array[ShaderMaterial]=[]
var elapsed:=0.0
var corners:Array[Vector3]=[]
func state()->Dictionary:
	return {"stage":phase,"first":a,"second":b,"peel":peel,"flip":flip}
func setup(size:Vector3,data:Dictionary={}):
	dims=size
	phase=clampi(int(data.get("stage",0)),0,DONE)
	a=clampf(float(data.get("first",0)),0,1)
	b=clampf(float(data.get("second",0)),0,1)
	peel=clampf(float(data.get("peel",0)),0,1)
	flip=clampf(float(data.get("flip",0)),0,1)
	curl=1. if phase>=PEEL else 0.
	var x:=size.x*.5+.04
	var z:=size.z*.5+.04
	var h:=size.y+.04
	corners=[Vector3(-x,-.07,z),Vector3(x,-.07,z),Vector3(x,-.07,-z),Vector3(-x,-.07,-z)]
	for i in 4:
		var m:=panel(preload("res://wrap/flap.gdshader"),Vector2(1,1),Vector3.ZERO,Vector3.ZERO)
		m.set_shader_parameter("half_size",Vector2(x,z))
		for j in 2:
			var c:=corners[(i+j)%4]
			m.set_shader_parameter("start" if j==0 else "finish",Vector2(c.x,c.z))
		mats.append(m)
	for i in 5:
		var rot:=Vector3(0,[0.,0.,PI,PI/2,-PI/2][i],0)
		if i==0:rot.x=-PI/2
		var pos:Vector3=[Vector3(0,h,0),Vector3(0,h/2,z),Vector3(0,h/2,-z),Vector3(x,h/2,0),Vector3(-x,h/2,0)][i]
		var m:=panel(preload("res://wrap/film.gdshader"),Vector2(2*x if i<3 else 2*z,2*z if i==0 else h),pos,rot)
		m.set_shader_parameter("face",i)
		sides.append(m)
	make_knife()
	refresh()
func panel(shader:Shader,sz:Vector2,pos:Vector3,rot:Vector3)->ShaderMaterial:
	var n:=MeshInstance3D.new()
	var q:=QuadMesh.new()
	q.size=sz
	q.subdivide_width=32
	q.subdivide_depth=28
	var m:=ShaderMaterial.new()
	m.shader=shader
	n.mesh=q
	n.material_override=m
	n.position=pos
	n.rotation=rot
	n.extra_cull_margin=40
	n.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	return m
func slab(at:Vector3,sz:Vector3,c:String,parent:Node3D):
	var n:=MeshInstance3D.new()
	var b:=BoxMesh.new()
	b.size=sz
	var m:=StandardMaterial3D.new()
	m.albedo_color=Color(c)
	m.roughness=.37
	b.material=m
	n.mesh=b
	n.position=at
	parent.add_child(n)
func make_knife():
	blade=Node3D.new()
	add_child(blade)
	tip=Node3D.new()
	blade.add_child(tip)
	slab(Vector3(.9,0,0),Vector3(1.8,.34,.065),"cfdbe3",tip)
	slab(Vector3(3.6,0,0),Vector3(5,.8,.53),"222937",blade)
	slab(Vector3(3.46,.11,0),Vector3(4.5,.72,.65),"ff7214",blade)
	slab(Vector3(3.6,.48,0),Vector3(3.5,.07,.36),"172433",blade)
	slab(Vector3(2.6,.55,0),Vector3(.94,.18,.47),"bac7ce",blade)
	for j in 6:
		slab(Vector3(4.+j*.28,0,.34),Vector3(.09,.61,.065),"39333a",blade)
	blade.rotation=Vector3(.12,.38,.98)
func axis_point(t:float)->Vector3:
	if phase==PEEL:return Vector3(t*10,-1.4,0)
	var i:=1 if phase==CUT_B else 0
	return corners[i].lerp(corners[i+2],t)
func project(t:float)->Vector2:
	return get_viewport().get_camera_3d().unproject_position(to_global(axis_point(t)))
func value()->float:
	return a if phase==CUT_A else (b if phase==CUT_B else peel)
func refresh():
	var theta:=PI*smoothstep(0.,1.,flip)
	var root:=get_parent() as Node3D
	root.rotation.x=theta
	root.position.y=maxf(0.,-cos(theta)*dims.y)+absf(sin(theta))*(dims.z*.5+1.5)+2.*smoothstep(.02,.5,peel)*(1.-smoothstep(.72,1.,peel))
	visible=phase<RETURN
	var cutting:=phase==CUT_A or phase==CUT_B
	# drawn from the start, far too small to see, so its shaders are ready and the first cut does not stall
	blade.visible=cutting or phase==SEALED
	blade.scale=Vector3.ONE*(1. if cutting else .001)
	if cutting:
		blade.position=axis_point(value())
		blade.rotation=Vector3(.12,.32,-1.08 if phase==CUT_A else -2.06)
		tip.position.x=0. if dragging or auto else 1.12
	for m in mats:
		m.set_shader_parameter("first",a)
		m.set_shader_parameter("second",b)
		m.set_shader_parameter("curl",curl)
		m.set_shader_parameter("peel",peel)
	for m in sides:m.set_shader_parameter("peel",peel)
	changed.emit()
func turn():
	if phase==SEALED:
		phase=TURN
		sound.emit("rustle")
func quick():
	dragging=false
	auto=true
	turn()
func handle(e:InputEvent)->bool:
	if auto or phase<CUT_A or phase>PEEL:return false
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
		dragging=e.pressed and e.position.distance_to(project(value()))<40
		if dragging:sound.emit("click")
		refresh()
		return dragging
	if e is InputEventMouseMotion and dragging:
		var p:=project(0)
		var dir:=project(1)-p
		if dir.length()<20:return true
		var t:=clampf((e.position-p).dot(dir)/dir.length_squared(),0,1)
		if absf(dir.normalized().cross(e.position-p))<48 and t>=value() and t-value()<.36:
			advance(1. if t>.965 else t)
		return true
	return false
func advance(t:float):
	if elapsed>.08 and t>value():
		sound.emit("rustle" if phase==PEEL else "slice")
		elapsed=0
	match phase:
		CUT_A:a=t
		CUT_B:b=t
		PEEL:peel=t
	if t>=1.:
		sound.emit("rip" if phase!=PEEL else "rustle")
		dragging=false
		phase+=1
	refresh()
func _process(dt):
	elapsed+=dt
	if phase==TURN or phase==RETURN:
		flip=move_toward(flip,1. if phase==TURN else 0.,dt*1.25)
		if phase==TURN and flip==1.:phase=CUT_A
		if phase==RETURN and flip==0.:
			phase=DONE
			auto=false
			refresh()
			removed.emit()
			return
		refresh()
	elif phase>=CUT_A and phase<=PEEL:
		if phase==PEEL and curl<1.:
			curl=minf(1.,curl+dt*3.)
			refresh()
		if auto or (phase==PEEL and peel>.80):
			advance(minf(1.,value()+dt*(.94 if phase==PEEL else 1.6)))
