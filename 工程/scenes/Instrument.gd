extends Node3D
## 仪器坐标单位为米。固定架与转轴是兄弟节点，永远不亲子绑定到控制器。
const Config=preload("res://config/Tuning.gd")
const I=Color("163d44")
const TEAL=Color("197973")
const DEEP=Color("105457")
const DARK=Color("233c45")
const PALE=Color("dceae8")
const SILVER=Color("acc4c7")
const GOLD=Color("eba33c")
const MINT=Color("7aebcc")
const FONT=preload("res://assets/NotoSansSC.ttf")
# 屏幕宽度小于两晶面间距，两侧给散射中心和双眼视差留出余量。
const SCREEN_CENTER=Vector3(-1.45,1.6,-10.55)
const STUDY_CENTER=SCREEN_CENTER
const OBS_WIDTH=1.90
const Wave=preload("res://physics/WaveFrame.gd")
const ENTRY_LENGTH=Wave.ENTRY_LENGTH
const EXIT_LENGTH=Wave.EXIT_LENGTH
var laboratory
var wave_world
var detector
var bay
var lesson3d
var observation=preload("res://interaction/ObservationRig.gd").new()
var optical_model:Node3D
var feet=[]
var console_meshes=[]
var console_fade=0.
var console_tick=0
var detector_surface:MeshInstance3D
var main_screen_pose:Transform3D
var close_screen_pose:Transform3D
var console_positions:Dictionary={}
var detector_view:SubViewport
var guide_rings=[]
var bench:Node3D
var micro:Node3D
var flight:Node3D
var crossing:Node3D
var crossing_spot:Node3D
var pulse:Node3D
var spot:Node3D
var flight_sheets=[]
var rings:Node3D
var wheel:Node3D
var stand:Node3D
var axis:Node3D
var fine_plaques=[]
var last_ratio=-1.
var fine_axis:Node3D
var fine:Node3D
var crystal:Node3D
var arm:Node3D
var micro_axis:Node3D
var micro_fine_axis:Node3D
var micro_wheel:Node3D
var micro_fine:Node3D
var micro_rail:Node3D
var platform:Node3D
var beam:MeshInstance3D
var glow:MeshInstance3D
var ref_screen:Node3D
var ref_title:Label3D
var ref_description:Label3D
var extra_path:Label3D
var each_leg:Label3D
var spacing:Node3D
var slider:Node3D
var labels=[]
var layers=[]
var tiles=[]
var paths=[]
var angle_arcs=[]
var env:Environment
var materials={}
var meshes={}
var selected=-1
var last_revision=-1
var last_mic=false
var is_xr=false
var recalled_in_desktop=false
var readout:Node3D
var readout_fields=[]
var readout_hint:Label3D
var readout_bar:Node3D
var strong_font:FontVariation
var shadow_map:GradientTexture2D

func mat(c:Color,flat=false,metal=0.0):
	var key=c.to_html()+str(flat)+str(metal)
	if not materials.has(key):
		var m=StandardMaterial3D.new()
		m.albedo_color=c
		m.roughness=.43
		m.metallic=metal
		if flat:m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		if c.a<1:
			m.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
			m.cull_mode=BaseMaterial3D.CULL_DISABLED
		materials[key]=m
	return materials[key]

func group(p:Node,pos=Vector3.ZERO,title="")->Node3D:
	var o=Node3D.new()
	if title:o.name=title
	p.add_child(o)
	o.position=pos
	return o

func obj(p:Node,pos:Vector3,mesh:Mesh,c=null)->MeshInstance3D:
	var o=MeshInstance3D.new()
	p.add_child(o)
	o.mesh=mesh
	o.position=pos
	if c is Color:o.material_override=mat(c,false,.32 if c==SILVER else 0.)
	elif c is Material:o.material_override=c
	o.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return o

func box(p,pos,size,c):
	if not meshes.has("box"):meshes.box=BoxMesh.new()
	var o=obj(p,pos,meshes.box,c)
	o.scale=size
	return o

func cyl(p,pos,r,h,c,dir="y",n=48):
	var key="c"+str(n)
	if not meshes.has(key):
		var m=CylinderMesh.new()
		m.top_radius=1
		m.bottom_radius=1
		m.height=1
		m.radial_segments=n
		m.rings=0
		meshes[key]=m
	var o=obj(p,pos,meshes[key],c)
	o.scale=Vector3(r,h,r)
	if dir=="z":o.rotation.x=PI/2
	if dir=="x":o.rotation.z=-PI/2
	return o

func ball(p,pos,r,c):
	if not meshes.has("ball"):
		var mesh=SphereMesh.new()
		mesh.radius=1.
		mesh.height=2.
		mesh.radial_segments=16
		mesh.rings=8
		meshes.ball=mesh
	var o=obj(p,pos,meshes.ball,c)
	o.scale=Vector3.ONE*r
	return o

func join(o:Node3D,a:Vector3,b:Vector3,r:float):
	var diff=b-a
	o.visible=diff.length()>.00001
	if not o.visible:return
	o.transform=Transform3D(Basis(Quaternion(Vector3.UP,diff.normalized())).scaled_local(Vector3(r,diff.length(),r)),(a+b)/2)

func line(p,a,b,r,c):
	var o=cyl(p,Vector3.ZERO,r,1,c,"y",10)
	join(o,a,b,r)
	return o

func label(p,pos,caption:String,font_px=48,unit=.00086,col=Color.WHITE,bill=false):
	var o=Label3D.new()
	p.add_child(o)
	if not strong_font:
		strong_font=FontVariation.new()
		strong_font.base_font=FONT
		strong_font.variation_opentype={TextServerManager.get_primary_interface().name_to_tag("wght"):620}
	o.font=strong_font
	o.text=caption
	o.font_size=font_px
	o.pixel_size=unit
	o.modulate=col
	o.outline_size=5 if bill else 0
	o.outline_modulate=Color("132f34")
	o.position=pos
	if bill:o.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	return o

func tag(p,pos,caption,w=.245):
	var a=group(p,pos)
	box(a,Vector3.ZERO,Vector3(w,.071,.005),mat(Color("145158"),true))
	label(a,Vector3(0,0,.004),caption,52,.00086)
	labels.append(a)
	return a

func build(xr:bool):
	is_xr=xr
	env=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("e5efef")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("f6fcff")
	env.ambient_light_energy=Config.AMBIENT_LIGHT
	env.tonemap_mode=Environment.TONE_MAPPER_LINEAR
	var reflections=Sky.new()
	var sky_mat=PanoramaSkyMaterial.new()
	sky_mat.panorama=preload("res://assets/reflection.png")
	reflections.sky_material=sky_mat
	reflections.radiance_size=Sky.RADIANCE_SIZE_128
	env.sky=reflections
	env.reflected_light_source=Environment.REFLECTION_SOURCE_SKY
	var bg=WorldEnvironment.new()
	bg.environment=env
	add_child(bg)
	for pair in [[Vector3(-57,-33,0),.76],[Vector3(-36,128,0),.29]]:
		var light=DirectionalLight3D.new()
		add_child(light)
		light.rotation_degrees=pair[0]
		light.light_energy=pair[1]
		if pair[1]>.7:
			light.name="KeyLight"
			light.shadow_enabled=true
			light.directional_shadow_max_distance=10.
			light.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			light.shadow_bias=.045
			light.shadow_normal_bias=.46
			light.shadow_opacity=.46
			light.shadow_blur=1.15
	bench=$Instrument
	bench.position.y=Config.TABLE_LIFT
	micro=$CrystalInterior
	micro.visible=false
	flight=$BeamRide
	flight.visible=false
	build_bench()
	build_micro()
	build_flight()
	build_readout()
	wave_world=$CrystalInterior/CrystalWorld
	wave_world.wave_half_width=Config.WAVE_WIDTH
	wave_world.build(self)
	build_detector()
	for node in [axis,fine_axis,micro_axis,micro_fine_axis]:
		var coarse=node==axis or node==micro_axis
		var ring=light_ring(node,Vector3(0,0,.035 if coarse else .025),.18 if coarse else .061,.004)
		ring.rotation=Vector3(PI/2,0,0)
		ring.hide()
		guide_rings.append(ring)

func build_detector():
	detector_view=SubViewport.new()
	detector_view.size=Vector2i(1200,492)
	detector_view.disable_3d=true
	detector_view.transparent_bg=true
	detector_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(detector_view)
	detector=preload("res://ui/Observation.gd").new()
	detector_view.add_child(detector)
	detector_surface=wave_world.get_node("CommonObservation")
	# 探索时光屏在世界中固定。引导时它随晶面一起拖动和缩放，完成后恢复原位。
	main_screen_pose=detector_surface.transform
	close_screen_pose=main_screen_pose
	var film=StandardMaterial3D.new()
	film.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	film.albedo_texture=detector_view.get_texture()
	film.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	film.cull_mode=BaseMaterial3D.CULL_DISABLED
	film.render_priority=12
	lesson3d=preload("res://scenes/WaveLesson.gd").new()
	lesson3d.name="WaveLesson"
	detector_surface.add_child(lesson3d)
	lesson3d.build(self)
	detector.model=lesson3d
	detector_surface.material_override=film
	observation.guided=preload("res://scenes/GuidedOptics.gd").new()
	observation.guided.name="GuidedOptics"
	wave_world.add_child(observation.guided)
	observation.guided.setup(self)

func build_readout():
	readout=group(self,Vector3(0,1.61,-1.135),"FixedReadout")
	readout.visible=false
	box(readout,Vector3.ZERO,Vector3(.756,.1344,.006),mat(Color("103e43"),true))
	for x in [-.262,-.023,.232]:
		readout_fields.append(label(readout,Vector3(x,.028,.004),"",48,.00081,Color("ffcd78") if x>0 else Color.WHITE))
	readout_hint=label(readout,Vector3(0,-.029,.004),"",36,.00082,MINT)
	readout_bar=box(readout,Vector3(0,-.064,.004),Vector3(.02,.005,.002),mat(MINT,true))

func attach_readout_spot(panel_texture:Texture2D):
	# 复用面板中相同的像素，保持两个光斑的曝光、时间和曲线读数一致。
	var quad=QuadMesh.new()
	quad.size=Vector2(.1344,.1344)
	var material=StandardMaterial3D.new()
	material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture=panel_texture
	material.uv1_scale=Vector3(142./720.,142./1000.,1.)
	material.uv1_offset=Vector3(42./720.,112./1000.,0.)
	obj(readout,Vector3(-.4452,0,.004),quad,material).name="FrontSignal"

func update_readout(_s):
	# 读数已统一到可移动展示板，绝不在两段额外光程前叠加旧读数条。
	readout.hide()

func build_bench():
	preload("res://scenes/VerticalInstrument.gd").build(self)

func shadow(p,pos,dimensions):
	if not shadow_map:
		shadow_map=GradientTexture2D.new()
		shadow_map.width=128
		shadow_map.height=128
		shadow_map.fill=GradientTexture2D.FILL_RADIAL
		shadow_map.fill_from=Vector2(.5,.5)
		shadow_map.fill_to=Vector2(1,.5)
		shadow_map.gradient=Gradient.new()
		shadow_map.gradient.colors=PackedColorArray([Color(.035,.17,.2,.34),Color(.035,.17,.2,0.)])
	var m=StandardMaterial3D.new()
	m.albedo_texture=shadow_map
	m.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	var plane=PlaneMesh.new()
	plane.size=dimensions
	obj(p,pos,plane,m)

func build_micro():
	optical_model=$CrystalInterior/CrystalWorld/OpticalModel
	observation.setup(optical_model)
	observation.annotate(self)
	micro_axis=$CrystalInterior/CrystalWorld/WheelInCrystal
	micro_wheel=micro_axis.get_node("Rotor")
	cyl(micro_axis,Vector3(0,0,-.069),.193,.036,DARK,"z")
	micro_fine_axis=$CrystalInterior/CrystalWorld/FineInCrystal
	micro_fine=micro_fine_axis.get_node("Rotor")
	cyl(micro_fine_axis,Vector3(0,0,-.074),.074,.075,GOLD,"z")
	micro_rail=$CrystalInterior/CrystalWorld/ConsoleRail
	for part in [micro_axis,micro_fine_axis,micro_rail]:console_positions[part]=part.position+Vector3(0,Config.TABLE_LIFT,.47-Config.WORK_DISTANCE)
	box(micro_rail,Vector3.ZERO,Vector3(.88,.064,.148),DEEP)
	# 两根立柱、轴承和落地底座共同支撑手轮。支脚随校准高度伸缩，轮轴位置不变。
	for x in [-.27,.22]:
		var bearing=Vector3(x,.235,-.068)
		box(micro_rail,Vector3(x,.119,-.068),Vector3(.077,.234,.066),DEEP)
		cyl(micro_rail,bearing,.062,.17,SILVER,"z")
		var stem=box(micro_rail,Vector3(x,-.39,0.),Vector3(.062,.78,.079),SILVER)
		var foot=box(micro_rail,Vector3(x,-.81,0.),Vector3(.194,.042,.34),DEEP)
		feet.append([stem,foot])
	box(micro_rail,Vector3(0.,.032,.065),Vector3(.851,.004,.012),mat(MINT,true))
	label(micro_rail,Vector3(-.27,0,.08),"粗调  25 ∶ 1",42,.00063)
	fine_plaques.append(label(micro_rail,Vector3(.22,0,.08),"微调  %d ∶ 1"%int(Config.FINE_RATIO),42,.00063))
	for part in [micro_axis,micro_fine_axis,micro_rail]:
		part.hide()
		for surface in part.find_children("*","GeometryInstance3D",true,false):console_meshes.append(surface)
	box(micro,Vector3(0,-.04,-2),Vector3(100,.07,100),mat(Color("122d39"),true))
	for i in range(-8,21):
		box(micro,Vector3(i*.5,0,-3),Vector3(.004,.003,14),mat(Color("284957"),true))
		box(micro,Vector3(0,0,-i*.5),Vector3(12,.003,.004),mat(Color("284957"),true))
	var atom=SphereMesh.new()
	atom.radius=.021
	atom.height=.042
	atom.radial_segments=10
	atom.rings=5
	for j in 32:
		var o=group(optical_model,Vector3(2*j-1,1.52,-2.65),"Layer"+str(j+1))
		var pane=box(o,Vector3.ZERO,Vector3(.012,3.1,6.7),mat(Color(.28,.76,.75,.105),true))
		var mm=MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.mesh=atom
		mm.instance_count=77
		var idx=0
		for u in range(-5,6):
			for v in range(-3,4):
				mm.set_instance_transform(idx,Transform3D(Basis(),Vector3(0,v*.448,u*.58)))
				idx+=1
		var dots=MultiMeshInstance3D.new()
		o.add_child(dots)
		dots.multimesh=mm
		dots.material_override=mat(MINT,true)
		var focus=ball(o,Vector3.ZERO,.082,mat(MINT,true))
		if j<2:label(o,Vector3(0,.263,0),"第 %d 层"%(j+1),54,.0012,Color.WHITE,true)
		layers.append({"node":o,"pane":pane,"dots":dots,"focus":focus})
		var tile=group(micro,Vector3(-.87+j*.116,1.899,-2.94))
		var back=box(tile,Vector3.ZERO,Vector3(.104,.158,.014),mat(DEEP,true))
		var number=label(tile,Vector3(0,0,.01),str(j+1),46,.0011)
		var chosen=label(tile,Vector3(0,-.139,.01),"第 %d 层"%(j+1),44,.0011,GOLD,true)
		var indicator=ball(tile,Vector3(0,-.10,.01),.012,mat(MINT,true))
		tiles.append({"node":tile,"back":back,"number":number,"chosen":chosen,"indicator":indicator})
	ref_screen=group(optical_model)
	box(ref_screen,Vector3.ZERO,Vector3(4.36,2.94,.026),mat(Color(.23,.46,.5,.65),true))
	for x in [-2.18,2.18]:box(ref_screen,Vector3(x,0,0),Vector3(.028,3,.027),mat(MINT,true))
	ref_title=label(ref_screen,Vector3(0,.69,.035),"共同参考屏",55,.0029,Color.WHITE,true)
	ref_description=label(ref_screen,Vector3(0,-.62,.035),"同一时刻，比较两束波到达的位置",50,.00185,Color.WHITE,true)
	extra_path=label(optical_model,Vector3(0,2.15,-2.65),"橙色两段  ·  额外光程 2d sin θ",44,.00123,GOLD,true)
	each_leg=label(optical_model,Vector3(1.27,1.82,-3.05),"每段 d sin θ",47,.0015,GOLD,true)
	each_leg.outline_size=12
	each_leg.outline_modulate=Color("091833")
	for i in 2:
		var pieces=[]
		var marks=[]
		for j in 4:
			pieces.append(cyl(optical_model,Vector3.ZERO,.012,1,mat((Color("91ecfa") if i==0 else MINT) if j<2 else GOLD,true),"y",10))
		for j in 7:marks.append(ball(optical_model,Vector3.ZERO,.036,mat(Color("edfffc"),true)))
		paths.append({"pieces":pieces,"marks":marks,"impact":ball(optical_model,Vector3.ZERO,.079,mat(GOLD,true))})
	spacing=group(micro,Vector3(-.2,1.38,-.72))
	cyl(spacing,Vector3.ZERO,.037,.2,GOLD)
	label(spacing,Vector3(0,.145,0),"拉开晶面",44,.00088,GOLD,true)
	slider=box(micro,Vector3(0,1.38,-.74),Vector3(.43,.015,.016),SILVER)

func light_ring(p,where,r,thickness):
	var torus=TorusMesh.new()
	torus.inner_radius=r-thickness
	torus.outer_radius=r+thickness
	torus.ring_segments=8
	torus.rings=48
	var ring=obj(p,where,torus,mat(Color(1.,.79,.35,.79),true))
	ring.rotation.x=PI/2
	return ring

func build_flight():
	flight.build(self)

func crossing_at(s,u):
	return flight.progress(s,u)

func flight_scene(s,u):
	flight.sample_light(s,u)

func hit_layer(ray_start:Vector3,dir:Vector3,k:int)->int:
	if observation.mode:return 0
	if detector_surface.visible and micro.visible and detector:
		var layer=lesson3d.hit_arrow(ray_start,dir)
		if layer>0 and layer<=k:return layer
	if not micro.visible:return 0
	for j in tiles.size():
		if not tiles[j].node.visible or not tiles[j].number.visible or absf(dir.z)<.00001:continue
		var dpos=tiles[j].node.global_position-ray_start
		var t=dpos.z/dir.z
		if t>0. and absf(dir.x*t-dpos.x)<.054 and absf(dir.y*t-dpos.y)<tiles[j].back.scale.y*.505:return j+1
	for j in layers.size():
		if not layers[j].focus.is_visible_in_tree():continue
		var off=layers[j].focus.global_position-ray_start
		if off.dot(dir)>0 and off.cross(dir).length()<.115*optical_model.global_basis.get_scale().x:return j+1
	return 0

func axis_for(kind:String):
	if kind=="wheel":return micro_axis if micro.visible else axis
	return micro_fine_axis if micro.visible else fine_axis

func place(offset:Vector3, heading:=0.,calibrated_eyes:=1.60):
	observation.calibrate(calibrated_eyes)
	var facing=Basis(Vector3.UP,heading)
	for o in [micro_axis,micro_fine_axis,micro_rail]:
		o.basis=facing
		o.position=offset+facing*console_positions[o]+Vector3.UP*(observation.eye_height-1.60)
	for pair in feet:
		var h=maxf(.2,micro_rail.position.y)
		pair[0].scale.y=h-.035
		pair[0].position.y=-h*.5
		pair[1].position.y=.021-h
	last_revision=-1

func _fade_console(active:bool):
	var tick=Time.get_ticks_msec()
	var previous=console_fade
	console_fade=move_toward(console_fade,1. if active else 0.,minf(.1,(tick-console_tick)*.001)*5.)
	console_tick=tick
	if previous==console_fade:return
	for part in [micro_axis,micro_fine_axis,micro_rail]:part.visible=console_fade>.001
	for surface in console_meshes:surface.transparency=1.-console_fade

func refresh(s,time:float):
	preload("res://scenes/VerticalInstrument.gd").refresh(self,s)
	laboratory.update_station(s)
	var mic=s.microscopic or s.stage in ["spacing","predict","bragg_task"]
	_fade_console(s.microscopic and s.can_turn)
	for i in guide_rings.size():
		var coarse=i%2==0
		guide_rings[i].visible=s.can_turn and (s.hold.get("control","")==("wheel" if coarse else "fine") or s.near_control.contains("粗调" if coarse else "微调"))
	if mic:observation.visit(s.point)
	var guided=0
	if s.stage=="bragg_task" and s.point==1 and s.tasks.model_active(s):
		guided=1
	elif s.stage=="micro" and s.guide.active and s.guide.step in s.guide.MICRO:
		if s.point==1 and s.guide.step=="path":guided=1
		elif s.point==2 and s.guide.step!="path":guided=3 if s.guide.step in ["restore","restored"] else 2
	var top=guided==2 and s.tour.is_overhead()
	if guided!=observation.mode or top!=observation.guided.overhead.visible:
		observation.use_guide(guided,top)
		for child in micro.get_children():
			if child is MeshInstance3D and child.mesh is BoxMesh and child.scale.x>50.:child.visible=guided!=2
		last_revision=-1
		for tile in tiles:tile.node.hide()
	if guided:
		if not micro.visible or last_revision<0:
			bench.hide()
			flight.hide()
			micro.show()
			spacing.hide()
			slider.hide()
			env.background_color=Color("08182e")
			detector_surface.visible=not top
		last_mic=true
		last_revision=s.revision
		observation.guided.update_fields(s,time)
		if not top:detector.update_signal(s,time,Wave.REFERENCE_DISTANCE)
		return
	if last_revision!=s.revision or mic!=last_mic:
		last_revision=s.revision
		last_mic=mic
		update_readout(s)
		if s.stage!="flight":
			flight.visible=false
			flight.pulse.visible=false
			flight.lab_plate.visible=false
			pulse.visible=false
			spot.scale=Vector3.ONE*.013
			bench.visible=not mic
		micro.visible=mic
		env.background_color=Color("102934") if micro.visible or flight.visible else Color("e5efef")
		if mic:
			for j in 32:
				var item=layers[j]
				item.node.position.x=-1+j*s.d*10
				var active=s.display_layer(j+1)
				var highlight=s.hover==j+1
				item.node.visible=j<s.n and (active or j<(7 if observation.overhead else 3) or j+1==s.other_layer) and s.point!=2
				item.focus.visible=active
				tiles[j].number.visible=active
				tiles[j].chosen.visible=highlight
				tiles[j].indicator.visible=active and not highlight
				var row=1 if j>=16 else 0
				var count=mini(16,s.n)
				var tile=tiles[j]
				tile.node.visible=j<s.n and s.point==2 and s.microscopic and s.lesson=="chain"
				tile.node.position=close_screen_pose.origin+Vector3((j%16-(count-1)*.5)*.116,-.498-.139*row,0)
				tile.back.scale.y=.127 if s.n>16 else .158
				tile.indicator.visible=active and not highlight and s.n<=16
				tile.chosen.position.y=-.139 if s.n<=16 else -.253+.151*row
				tile.number.modulate=I if highlight else Color.WHITE
			ref_title.visible=false
			ref_description.visible=false
			extra_path.visible=s.point==0 and s.microscopic
			each_leg.visible=s.point==1
			each_leg.position=Vector3(s.d*10-1.54,2.25,-3.2)
			spacing.visible=s.stage=="spacing"
			slider.visible=spacing.visible
			spacing.position.x=-.2+10*(s.d-.2)
	if not mic:
		detector_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
		return
	var a=deg_to_rad(s.theta)
	var dist=s.d*10.
	var ex=dist*sin(a)
	var incoming=Vector3(sin(a),0,-cos(a))
	var outgoing=Vector3(-sin(a),0,-cos(a))
	var first=Vector3(-1,1.52,-2.65)
	ref_screen.position=first+outgoing*EXIT_LENGTH+Vector3(cos(a),0,-sin(a))*cos(a)*dist*.5
	ref_screen.rotation.y=a
	for i in 2:
		var p=first+Vector3(dist*i,0,0)
		var start=p-incoming*(ENTRY_LENGTH+ex*i)
		var end=p+outgoing*(EXIT_LENGTH+ex*i)
		var wave=paths[i]
		join(wave.pieces[0],start,p,.011 if s.point else .0028)
		join(wave.pieces[1],p,end,.011)
		join(wave.pieces[2],p-incoming*ex*i,p,.024)
		join(wave.pieces[3],p,p+outgoing*ex*i,.024)
		wave.impact.position=end
		for j in 7:
			var r=j*s.wavelength*10.+fmod(time*.6,s.wavelength*10.)
			var in_len=ENTRY_LENGTH+ex*i
			wave.marks[j].visible=(r<=in_len+EXIT_LENGTH+ex*i) and (s.point!=0 or r>in_len-.91)
			wave.marks[j].position=start+incoming*r if r<in_len else p+outgoing*(r-in_len)
	wave_world.refresh(s,time)
	var was_screen=detector_surface.visible
	detector_surface.visible=s.microscopic and s.point==2
	if detector_surface.visible:
		if not was_screen:detector.last_revision=-1
		ref_title.visible=false
		ref_description.visible=false
		detector.update_signal(s,time,ENTRY_LENGTH+EXIT_LENGTH)
	else:detector_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	wave_world.protect_view(detector_surface)
