extends Node3D
## 光束在实验仪器、穿梭、晶格中的识别色相同。局部 +X 为晶面法向，−Z 为入射方向。
## 相机仅由外层平移，本节点绝不更改 XR 头姿、相机滚转或视野。
const VOLUME=preload("res://shaders/incident_volume.gdshader")
const FRONT=preload("res://shaders/incident_front.gdshader")
const SPARK=preload("res://shaders/incident_streak.gdshader")
const INCIDENT=Color("ffbf53")
const START=.15
const PASS=.813
const END=.94
const EXTENT=16.
const DEMO_SPEED=6.35
const ATOM=preload("res://shaders/crystal_atom.gdshader")
const GRATICULE=preload("res://shaders/crystal_shell.gdshader")
const HALO=preload("res://shaders/volume_halo.gdshader")
var h
var surface:Node3D
var slabs=[]
var fields=[]
var sites=[]
var beacons=[]
var shell:MeshInstance3D
var seeds:MultiMeshInstance3D
var core:MeshInstance3D
var lab_glow:MeshInstance3D
var lab_plate:Node3D
var beam_radius:=0.
var travelled:=0.
var halo:MeshInstance3D
var reticle:Node3D
var target:Node3D
var frame:Node3D
var pulse
var lens
var relief=[]
var title:Label3D
var distance:Label3D
var qlevel=1
func shader(program:Shader,c:Color):
	var m=ShaderMaterial.new()
	m.shader=program
	m.set_shader_parameter("tint",c)
	return m

func build(host):
	h=host
	surface=$EntrySurface
	# Nine layers build up in depth. Their spacing is always d. Near-camera clipping
	# is done in the shader by shrinking the site down to its lattice centre.
	var dot=SphereMesh.new()
	dot.height=.084
	dot.radius=.042
	dot.radial_segments=12
	dot.rings=6
	for i in range(9):
		var slab=h.group(surface,Vector3(i*2.,0,0),"Plane%02d"%(i+1))
		var c=Color("63ecff") if i==0 else Color("bd9dff") if i==1 else Color("518ae7")
		var q=QuadMesh.new()
		q.size=Vector2(19.14,6.72)
		var film=shader(GRATICULE,c)
		film.set_shader_parameter("repeats",Vector2(33,15))
		var sheet=h.obj(slab,Vector3.ZERO,q,film)
		sheet.rotation.y=PI/2
		var mm=MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.mesh=dot
		mm.instance_count=33*15-1
		var k=0
		for row in range(-7,8):
			for col in range(-16,17):
				if not col and not row:continue
				mm.set_instance_transform(k,Transform3D(Basis.IDENTITY,Vector3(0,row*.448,col*.58)))
				k+=1
		var atoms=MultiMeshInstance3D.new()
		slab.add_child(atoms)
		atoms.multimesh=mm
		atoms.material_override=shader(ATOM,c)
		atoms.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		slabs.append(slab)
		fields.append(film)
		sites.append(atoms)
		if i<2:
			for level in [-1.,1.]:
				var strip=h.line(slab,Vector3(0.,level*1.343,-9.),Vector3(0.,level*1.343,9.),.0025,h.mat(Color(c,.49),true))
				relief.append(strip)
	reticle=h.group(surface,Vector3.ZERO,"EntrySpot")
	lens=h.ball(reticle,Vector3.ZERO,.049,h.mat(Color("ffda87"),true))
	var q=QuadMesh.new()
	q.size=Vector2(1.66,1.66)
	halo=h.obj(reticle,Vector3.ZERO,q,shader(HALO,Color("ffba52")))
	halo.rotation.y=PI*.5
	frame=$BeamVolume
	_make_volume()
	target=h.group(self,Vector3(0,1.52,0),"ScaleKey")
	title=h.label(target,Vector3(0,.69,-2.05),"",56,.0016,Color("bcf6ff"),true)
	distance=h.label(target,Vector3(0,.57,-2.05),"",46,.0012,Color("ffda87"),true)
	# A nearby lattice site can cross the text. Keep the two labels in the same
	# world-space plane in both eyes, behind the fade curtain but above the atoms.
	var strip=QuadMesh.new()
	strip.size=Vector2(1.42,.26)
	var shade=StandardMaterial3D.new()
	shade.albedo_color=Color("061931e8")
	shade.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.no_depth_test=true
	shade.render_priority=110
	var caption=h.obj(target,Vector3(0,.632,-2.058),strip,shade)
	caption.name="SubtitleBack"
	for label in [title,distance]:
		label.billboard=BaseMaterial3D.BILLBOARD_DISABLED
		label.no_depth_test=true
		label.render_priority=112
		label.outline_render_priority=111
		label.outline_size=4
		label.outline_modulate=Color("061931")
	# Cross-hairs in the real sample mark the same entry point before the scale change.
	var q2=QuadMesh.new()
	q2.size=Vector2(.40,.40)
	pulse=h.obj(h.crystal,Vector3(0,0,.058),q2,shader(HALO,INCIDENT))
	pulse.hide()
	lab_plate=h.group(h.crystal.get_parent().get_node("Incident"),Vector3.ZERO,"EntryLight")
	lab_glow=h.cyl(lab_plate,Vector3(-.173,0,0),.019,.346,h.mat(Color(INCIDENT,.14),true),"x")
	var beam_label=h.label(lab_plate,Vector3(-.14,.166,.105),"沿入射光进入",42,.00066,Color("ffe3a6"),true)
	beam_label.outline_modulate=Color("07182a")
	beam_label.outline_size=12
	lab_plate.hide()
	h.crossing=surface
	h.flight_sheets=slabs
	h.crossing_spot=reticle
	h.rings=frame

func _make_volume():
	# 圆柱只有侧壁，波前穿过时不会有不透明端盖扫过眼睛。
	var tube=CylinderMesh.new()
	tube.height=1.
	tube.top_radius=1.
	tube.bottom_radius=1.
	tube.cap_top=false
	tube.cap_bottom=false
	tube.radial_segments=96
	tube.rings=0
	shell=h.obj(frame,Vector3(0.,0.,EXTENT*.5),tube,shader(VOLUME,INCIDENT))
	shell.name="BeamEnvelope"
	shell.rotation.x=PI*.5
	shell.scale=Vector3(1.,EXTENT,1.)
	shell.material_override.set_shader_parameter("extent",EXTENT)
	var disc=QuadMesh.new()
	disc.size=Vector2.ONE*2.07
	for j in 14:
		var f=h.obj(frame,Vector3.ZERO,disc,shader(FRONT,INCIDENT))
		f.name="IsoPhase%02d"%j
		beacons.append(f)
	# 固定随机种子的光丝只用于深度和速度提示，不表示光子数。
	var mm=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.use_custom_data=true
	var fleck=BoxMesh.new()
	fleck.size=Vector3(.004,.004,1.)
	mm.mesh=fleck
	mm.instance_count=420
	var rng=RandomNumberGenerator.new()
	rng.seed=1404
	for j in mm.instance_count:
		var a=rng.randf()*TAU
		var r=.47+sqrt(rng.randf())*.53
		mm.set_instance_transform(j,Transform3D(Basis.IDENTITY,Vector3(cos(a)*r,sin(a)*r,0.)))
		mm.set_instance_custom_data(j,Color(rng.randf(),rng.randf(),rng.randf(),1.))
	seeds=MultiMeshInstance3D.new()
	seeds.name="DirectionalStreaks"
	frame.add_child(seeds)
	seeds.multimesh=mm
	seeds.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	seeds.custom_aabb=AABB(Vector3(-1.12,-1.12,-.5),Vector3(2.24,2.24,EXTENT+1.))
	seeds.material_override=shader(SPARK,INCIDENT)
	seeds.material_override.set_shader_parameter("extent",EXTENT)
	var q=QuadMesh.new()
	q.size=Vector2.ONE*2.28
	core=h.obj(frame,Vector3.ZERO,q,shader(HALO,INCIDENT))
	core.name="IncidentFocus"

func _travel_z(u:float,finish:float)->float:
	# 两段三次曲线在第一层位置与速度均连续。起点、终点速度为零。
	var start=$Approach.position.z
	var tangent=clampf(finish*1.52/(END-PASS),-2.75*start/(PASS-START),0.)
	if u<=PASS:
		var t=clampf((u-START)/(PASS-START),0.,1.)
		return start*(1.-t*t*(3.-2.*t))+(PASS-START)*t*t*(t-1.)*tangent
	var v=clampf((u-PASS)/(END-PASS),0.,1.)
	return finish*v*v*(3.-2.*v)+(END-PASS)*v*(1.-v)*(1.-v)*tangent

func _update_envelope(s,u:float,z:float):
	var spacing=s.wavelength*10.
	var entering=smoothstep(.156,.343,u)
	var fading=1.-smoothstep(.546,.802,u)
	beam_radius=lerpf(.29,1.74,entering)
	travelled=(u-START)*h.Config.TRANSITION_SECONDS*DEMO_SPEED
	frame.visible=fading>.0001
	if not frame.visible:return
	frame.scale=Vector3(beam_radius,beam_radius,1.)
	var glow=(.45+.55*entering)*fading
	shell.material_override.set_shader_parameter("strength",glow)
	shell.material_override.set_shader_parameter("spacing",spacing)
	shell.material_override.set_shader_parameter("travelled",travelled)
	seeds.material_override.set_shader_parameter("strength",glow*.78)
	seeds.material_override.set_shader_parameter("travelled",travelled)
	seeds.multimesh.visible_instance_count=[124,268,420][qlevel]
	core.material_override.set_shader_parameter("visibility",fading*1.3)
	core.material_override.set_shader_parameter("cycle",u*TAU)
	for j in beacons.size():
		var f=beacons[j]
		var axial=j*spacing+fposmod(-travelled,spacing)
		f.position.z=axial
		f.visible=axial<EXTENT and (qlevel>0 or absf(z-axial)<7.5)
		if f.visible:
			var fade=smoothstep(.0,.6,axial)*(1.-smoothstep(EXTENT-1.,EXTENT,axial))
			f.material_override.set_shader_parameter("strength",glow*fade)

func progress(s,u):
	u=clampf(u,0.,1.)
	var a=deg_to_rad(s.theta)
	surface.rotation.y=a
	var base=s.d*10.
	var z=_travel_z(u,-base*.5/sin(a))
	_update_envelope(s,u,z)
	for i in slabs.size():
		slabs[i].position.x=i*base
		var reveal=smoothstep(.514+.012*i,.74+.018*i,u)
		slabs[i].visible=reveal>.001 and (i<3 or (qlevel>0 and i<7) or qlevel==2)
		if not slabs[i].visible:continue
		sites[i].material_override.set_shader_parameter("size_factor",reveal)
		fields[i].set_shader_parameter("strength",(.95 if i<=1 else .21)*reveal)
		var factor=.31+.69*smoothstep(.525,.783,u)
		slabs[i].scale=Vector3(1.,factor,factor)
	for line in relief:line.visible=u>.694
	reticle.visible=z>.14
	lens.scale=Vector3.ONE*lerpf(.085,.041,smoothstep(.54,.78,u))
	target.position.z=z
	target.visible=u>=.198 and u<.866
	title.text="沿入射光传播" if u<.542 else "接近第一层晶面" if u<PASS else "进入晶面之间"
	distance.text="X 射线不可见，金色光束为教学示意" if u<.393 else ("相邻波前相距  λ = %.3f nm"%s.wavelength if u<.6 else "实测 θ = %.3f°   ·   d = %.3f nm"%[s.theta,s.d])
	halo.material_override.set_shader_parameter("cycle",TAU*u*1.24)
	halo.material_override.set_shader_parameter("visibility",smoothstep(.16,.96,z))
	return z

func sample_light(s,u):
	var fly=s.stage=="flight" and s.entry=="fly"
	visible=fly and u>=START
	h.bench.visible=not visible
	h.pulse.visible=fly and u<START
	var t=smoothstep(0.,START,u)
	h.pulse.scale=Vector3.ONE*(.72+t*1.25)
	h.spot.scale=Vector3.ONE*lerpf(.013,.034,t) if h.pulse.visible else Vector3.ONE*.013
	pulse.visible=h.pulse.visible
	lab_plate.visible=h.pulse.visible
	lab_glow.scale.y=.013+.025*t
	lab_glow.scale.x=lab_glow.scale.y
	pulse.material_override.set_shader_parameter("visibility",t*1.65)
	pulse.material_override.set_shader_parameter("cycle",u*18.)
	h.env.background_color=Color("071632") if visible else Color("e5efef")
