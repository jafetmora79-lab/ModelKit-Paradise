extends Node3D
var cam=Camera3D.new()
var mats={}
var clock=0.
var aim=Vector2.ZERO
func mat(color):
	if color is Material:return color
	if mats.has(color):return mats[color]
	var m=StandardMaterial3D.new()
	if color is Texture2D:m.albedo_texture=color
	else:m.albedo_color=Color(color)
	m.roughness=.65
	mats[color]=m
	return m
func obj(mesh,p,col):
	var o=MeshInstance3D.new()
	o.mesh=mesh
	o.position=p
	o.material_override=mat(col)
	add_child(o)
	return o
func box(p,s,c):
	var b=BoxMesh.new()
	b.size=s
	return obj(b,p,c)
func tube(p,r,h,c,top=-1.):
	var b=CylinderMesh.new()
	b.radial_segments=24
	b.bottom_radius=r
	b.top_radius=r if top<0 else top
	b.height=h
	return obj(b,p,c)
func bar(a,b,r,c):
	var o=tube((a+b)*.5,r,a.distance_to(b),c)
	o.quaternion=Quaternion(Vector3.UP,(b-a).normalized())
	return o
func glow(c):
	var m=mat(c)
	m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	return m
func lamp(p,c,e,dist):
	var l=OmniLight3D.new()
	add_child(l)
	l.position=p
	l.light_color=Color(c)
	l.light_energy=e
	l.omni_range=dist
func _ready():
	var rng=RandomNumberGenerator.new()
	rng.seed=31
	add_child(cam)
	cam.position=Vector3(0,4.2,9)
	cam.rotation_degrees.x=-18.8
	cam.fov=30
	cam.current=true
	var env=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("fc997b")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("ffebee")
	env.ambient_light_energy=.39
	cam.environment=env
	var key=DirectionalLight3D.new()
	add_child(key)
	key.rotation_degrees=Vector3(-42,135,0)
	key.light_energy=1.06
	key.light_color=Color("ffb471")
	key.shadow_enabled=true
	key.directional_shadow_max_distance=22
	lamp(Vector3(2.9,2.95,1.3),"ffdaab",2.45,6)
	lamp(Vector3(-1,3,3),"fff3ec",1.55,6)
	var wood=ShaderMaterial.new()
	wood.shader=preload("wood.gdshader")
	box(Vector3(0,-.14,0),Vector3(18,.26,9),wood)
	var grid=ShaderMaterial.new()
	grid.shader=preload("grid.gdshader")
	box(Vector3(2,0,.3),Vector3(5.5,.03,4.6),grid).rotation.y=-.14
	var wolf=preload("res://assets/kits/wolf/wolf_blockout.glb").instantiate()
	add_child(wolf)
	for piece in wolf.find_children("*","MeshInstance3D",true,false):
		piece.material_override=mat(preload("res://assets/kits/wolf/wolf_albedo.png"))
	wolf.scale=Vector3.ONE*.425
	wolf.position=Vector3(2.14,-.01,0)
	wolf.rotation.y=-2.48
	var navy="252539"
	var oak="673f31"
	var ivory="ebded1"
	var warm=glow("ffbd72")
	# Oak display bays and strip lights
	box(Vector3(-3,2,-6),Vector3(11,9,.3),"302032")
	for x in [-4.,-.9,2.2]:
		box(Vector3(x,2,-5.25),Vector3(.13,8,1.4),oak)
	for y in [.45,2.35,4.25,6.15]:
		box(Vector3(-1,y,-5.25),Vector3(6.5,.13,1.45),oak)
		box(Vector3(-1,y-.09,-4.72),Vector3(6.1,.045,.06),warm)
		lamp(Vector3(.8,y-.34,-4.45),"ff8229",2.,2.5)
		if y<6:
			var mini=wolf.duplicate()
			add_child(mini)
			mini.scale=Vector3.ONE*.215
			mini.position=Vector3(.6,y+.07,-5.05)
			mini.rotation.y=-2.4+y*.18
			for k in range(5):
				box(Vector3(-3.35+k*.43,y+.67,-5),Vector3(.4,1.2,.66),[oak,navy,ivory][k%3])
	var sky=StandardMaterial3D.new()
	sky.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	sky.albedo_texture=preload("res://assets/room/view/city_dusk.jpg")
	sky.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var quad=QuadMesh.new()
	quad.size=Vector2(6.42,3.21)
	var pane=obj(quad,Vector3(5.04,1.97,-5.4),sky)
	pane.cast_shadow=0
	box(Vector3(4.9,.04,-4.87),Vector3(5.8,1.22,.18),"492c2d")
	box(Vector3(2.04,2,-4.94),Vector3(.62,7,.12),"37212a")
	for x in [2.35,6.35]:
		box(Vector3(x,3,-4.8),Vector3(.13,8,.22),navy)
	for i in 9:
		box(Vector3(5,2.94+i*.22,-4.68),Vector3(5.6,.055,.18),oak).rotation.x=.4
	box(Vector3(5,.62,-4.55),Vector3(5.6,.2,.7),oak)
	# Product box, booklet, paints
	var pack=box(Vector3(-.72,.717,-1.68),Vector3(2.06,1.43,.64),navy)
	pack.rotation.y=.26
	var front=box(pack.position+pack.basis.z*.323,Vector3(2.05,1.42,.004),preload("cover.jpg"))
	front.rotation.y=.26
	for i in 3:
		var p=Vector3(-.65+i*.34,0,-.67-i*.14)
		tube(p+Vector3.UP*.27,.157,.52,["f3e9db","f86820","428eb3"][i])
		tube(p+Vector3.UP*.29,.159,.28,ivory)
		tube(p+Vector3.UP*.34,.16,.07,navy)
		tube(p+Vector3.UP*.57,.145,.13,navy)
		tube(p+Vector3.UP*.71,.08,.18,navy,.036)
	for i in 2:
		var p=Vector3(-1.89+i*1.25,.055,1.05-i*.18)
		box(p,Vector3(1.25,.08,1.56),ivory).rotation=Vector3(0,.14,.055-i*.11)
		var sheet=PlaneMesh.new()
		sheet.size=Vector2(1.246,1.553)
		obj(sheet,p+Vector3.UP*.045,[preload("p4.png"),preload("p7.png")][i]).rotation=Vector3(0,.14,.055-i*.11)
	var tool=preload("res://assets/props/nippers_basic.glb").instantiate()
	add_child(tool)
	tool.position=Vector3(.19,.105,2.23)
	tool.scale=Vector3.ONE*.485
	tool.rotation.y=2.03
	# Real Wolf back pods staged separately on the bench.
	for i in 2:
		var pod=wolf.find_child(["Pod_L","Pod_R"][i],true,false)
		pod.reparent(self,false)
		pod.scale=wolf.scale
		pod.rotation=Vector3(PI*i,-2.94+i*.055,0)
		var bounds=AABB()
		var first=true
		for surf in pod.mesh.get_surface_count():
			for point in pod.mesh.surface_get_arrays(surf)[Mesh.ARRAY_VERTEX]:
				var v=pod.basis*point
				if first:
					bounds=AABB(v,Vector3.ZERO)
					first=false
				else:bounds=bounds.expand(v)
		var center=bounds.get_center()
		pod.position=Vector3(2.06+i*.10-center.x,.018-bounds.position.y,1.74+i*.65-center.z)
	# Task lamp, brush cup
	var shade=Vector3(3.53,2.91,-.55)
	bar(shade+Vector3.UP*.33,Vector3(5.1,4,-1),.055,navy)
	tube(shade,.56,.63,navy,.245).rotation.z=-.29
	tube(shade+Vector3(-.094,-.31,0),.54,.04,glow("fff0bc")).rotation.z=-.29
	tube(shade+Vector3.UP*.36,.18,.19,navy)
	var cup=Vector3(4.89,0,-2.33)
	tube(cup+Vector3.UP*.48,.31,.96,"985638")
	tube(cup+Vector3.UP*.965,.28,.01,navy)
	for i in 6:
		var end=cup+Vector3(rng.randf_range(-.46,.46),rng.randf_range(1.37,1.93),rng.randf_range(-.25,.25))
		bar(cup+Vector3.UP*.44,end,.028,oak)
		bar(end,end+Vector3.UP*.14,.036,ivory)
		tube(end+Vector3.UP*.21,.044,.16,"623229",.009)
func _process(delta):
	clock+=delta
	cam.position.x=lerpf(cam.position.x,aim.x*.058+sin(clock*.34)*.024,minf(delta*3,1))
	cam.position.y=lerpf(cam.position.y,4.2+aim.y*.035,minf(delta*3,1))
