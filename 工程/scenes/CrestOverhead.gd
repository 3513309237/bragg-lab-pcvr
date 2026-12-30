extends Node3D
## A4.2 固定出射方向的俯视模型。局部 XY 是光路平面，+Z 朝向观察者。
## 相位以第 2 层为零点。只在这里展开纵向示意波长，不改动实验记录。
const F=preload("res://scenes/CrestFrame.gd")
const J=F.J
const WAVE=preload("res://shaders/overhead_wave.gdshader")
const ATOM=preload("res://shaders/overhead_atom.gdshader")
const GLOW=preload("res://shaders/crest_glow.gdshader")
const SIZE=Vector2(2.40,1.76)
const COUNT=J.D.N
const ROWS=7
const TOP=.756
const AMPLITUDE=.038
const REFERENCE_Y=.434
const REFERENCE_X=.793
const BASE_Y=-.313
const CELL=.120
const ATOM_PITCH=.077
const ENTRY=.331
const DISPLAY_PERIOD=.564
const BOUNDS=AABB(Vector3(-1.20,-.88,-.06),Vector3(2.40,1.76,.12))
const TINT_TWO=Color("25efff")
const TINT_TEN=Color("d37aff")
var peaks:=PackedVector3Array()
var sources:=PackedVector3Array()
var starts:=PackedVector3Array()
var incident:=Vector3.UP
var tangent:=Vector3.UP
var outgoing:=Vector3.UP
var relative:=0.
var period:=DISPLAY_PERIOD
var focus:=0.
var marks:MultiMeshInstance3D
var scatterers:MultiMeshInstance3D
var waves:MultiMeshInstance3D
var atoms:MultiMeshInstance3D
var incoming:MultiMeshInstance3D
var halos:MultiMeshInstance3D
var bonds:MultiMeshInstance3D
var hints:MultiMeshInstance3D
var ring:MeshInstance3D
var tags:Dictionary={}
var last_key:=[]

func _batch(title:String,shape:Mesh,n:int,mat:Material,custom:=false)->MultiMeshInstance3D:
	var m=MultiMesh.new()
	m.transform_format=MultiMesh.TRANSFORM_3D
	m.use_colors=true
	m.use_custom_data=custom
	m.mesh=shape
	m.instance_count=n
	var obj=MultiMeshInstance3D.new()
	obj.name=title
	obj.multimesh=m
	obj.material_override=mat
	obj.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	obj.custom_aabb=BOUNDS
	add_child(obj)
	return obj

func _shade(shader:Shader,priority:=0)->ShaderMaterial:
	var m=ShaderMaterial.new()
	m.shader=shader
	m.render_priority=priority
	return m

func _flat(priority:int)->StandardMaterial3D:
	var m=StandardMaterial3D.new()
	m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo=true
	m.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	m.render_priority=priority
	return m

func _ready():
	peaks.resize(COUNT)
	sources.resize(COUNT)
	starts.resize(COUNT)
	var sphere=SphereMesh.new()
	sphere.radius=1.
	sphere.height=2.
	sphere.radial_segments=16
	sphere.rings=8
	atoms=_batch("LatticeAtoms",sphere,COUNT*ROWS,_shade(ATOM))
	bonds=_batch("LatticePlanes",BoxMesh.new(),COUNT,_flat(-3))
	scatterers=_batch("ScatteringCenters",sphere,COUNT,_shade(ATOM))
	marks=_batch("CrestMarkers",sphere,COUNT,_flat(8))
	var halo=QuadMesh.new()
	halo.size=Vector2(2.,2.)
	halos=_batch("LightPools",halo,2*COUNT,_shade(GLOW,6))
	var ribbon=QuadMesh.new()
	ribbon.subdivide_depth=160
	waves=_batch("ReflectedWaves",ribbon,COUNT,_shade(WAVE,2),true)
	var entry=_shade(WAVE,1)
	entry.set_shader_parameter("incident",true)
	incoming=_batch("IncidentRays",ribbon,COUNT,entry,true)
	var arrow=CylinderMesh.new()
	arrow.top_radius=0.
	arrow.bottom_radius=.010
	arrow.height=.032
	arrow.radial_segments=8
	hints=_batch("IncidentDirections",arrow,COUNT,_flat(1))
	var rim=TorusMesh.new()
	rim.inner_radius=.025
	rim.outer_radius=.033
	rim.rings=48
	rim.ring_segments=10
	ring=MeshInstance3D.new()
	ring.name="Layer2ReferenceRing"
	ring.mesh=rim
	ring.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.rotation.x=PI*.5
	var light=_flat(9)
	light.albedo_color=TINT_TWO
	ring.material_override=light
	add_child(ring)
	var font=FontVariation.new()
	font.base_font=preload("res://assets/NotoSansSC.ttf")
	font.variation_opentype={TextServerManager.get_primary_interface().name_to_tag("wght"):620}
	for layer in [J.REF,J.COMPARE]:
		var label=Label3D.new()
		label.name="Layer%d"%(layer+1)
		label.text="第 %d 层"%(layer+1)
		label.font=font
		label.font_size=54
		label.pixel_size=.0012
		label.modulate=F.color_of(layer)
		label.outline_size=5
		label.outline_modulate=Color("071832")
		add_child(label)
		tags[layer]=label

func _put(bank:MultiMeshInstance3D,i:int,p:Vector3,b:Basis,c:Color):
	bank.multimesh.set_instance_transform(i,Transform3D(b,p))
	bank.multimesh.set_instance_color(i,c)

func _bead(bank:MultiMeshInstance3D,i:int,p:Vector3,r:float,c:Color):
	_put(bank,i,p,Basis.IDENTITY.scaled(Vector3.ONE*r),c)

func _lattice(i:int,c:Vector3,tint:Color):
	# 每层原子都沿同一晶面方向排列。层间法向距离始终是 CELL。
	var reach=ROWS*ATOM_PITCH
	var across=Vector3(tangent.y,-tangent.x,0.)
	var axes=Basis(across,tangent,Vector3.BACK)
	_put(bonds,i,c-tangent*reach*.5,axes.scaled_local(Vector3(.0035,reach,.0035)),Color(tint,.12))
	for j in ROWS:
		var at=c-tangent*((j+1)*ATOM_PITCH)
		var color=tint.srgb_to_linear()*(.37-.037*j)
		color.a=1.
		_bead(atoms,i*ROWS+j,at,.018,color)

func update_fields(s,_time:float=0.):
	var f=F.tenth_focus(s)
	var anchor=deg_to_rad(s.peak.theta)
	var key=[s.theta,s.d,s.wavelength,anchor,f]
	if key==last_key:return
	last_key=key
	focus=f
	var angle=deg_to_rad(s.theta)
	relative=J.measure(s).relative
	period=DISPLAY_PERIOD*s.wavelength/J.D.LAMBDA
	tangent=Vector3(-sin(angle),cos(angle),0.)
	incident=Vector3(-sin(2.*angle),cos(2.*angle),0.)
	var reverse=Basis(Vector3.BACK,2.*angle+PI)
	# 亮峰时各层散射点共线。晶体绕第 2 层整体转动，晶面间距保持不变。
	var pitch=CELL*s.d/J.D.SPACING/cos(anchor)
	var step=Vector3(cos(angle-anchor),sin(angle-anchor),0.)*pitch
	var pivot=Vector3(REFERENCE_X,BASE_Y,0.)
	for i in COUNT:
		var main=i in [J.REF,J.COMPARE]
		var tint=Color("7acdea").lerp(Color("ae9eee"),i/15.)
		if i==J.REF:tint=TINT_TWO
		elif i==J.COMPARE:tint=TINT_TEN
		# 波峰的有向纵坐标独立于散射点的转动，以免重复计入同一段光程差。
		var c=pivot+(J.REF-i)*step
		var peak=Vector3(c.x+AMPLITUDE,REFERENCE_Y-period*(i-J.REF)*relative/TAU,0.)
		peaks[i]=peak
		sources[i]=c
		starts[i]=c-incident*ENTRY
		_lattice(i,c,tint)
		var weight=1. if main else lerpf(.81,.32,focus)
		var hue=tint.srgb_to_linear()
		_put(waves,i,c,Basis.IDENTITY,Color(hue,weight))
		waves.multimesh.set_instance_custom_data(i,Color(period,peak.y-c.y,AMPLITUDE,TOP-c.y))
		_put(incoming,i,c,reverse,Color(hue,.65*weight))
		incoming.multimesh.set_instance_custom_data(i,Color(period,c.y-peak.y,0.,ENTRY))
		_put(hints,i,c-incident*.143,Basis(Vector3.BACK,2.*angle),Color(tint,.65*weight))
		_bead(scatterers,i,c,.021 if main else .017,tint.lerp(F.ICE,.13).srgb_to_linear())
		_bead(halos,i,c,.058,Color(hue,.32*weight))
		var r=.011 if i==J.REF else .022 if main else .016
		if main:r*=1.+.22*focus
		var pearl=tint.lerp(F.ICE,.27 if i==J.COMPARE else .66)
		_bead(marks,i,peak,r,Color(pearl,1. if main else 1.-.48*focus))
		_bead(halos,COUNT+i,peak,(.091+.026*focus) if main else .068,Color(hue,.77*weight))
		if main:tags[i].position=Vector3(c.x,.802,0.)
	ring.position=peaks[J.REF]
	ring.scale=Vector3.ONE*(1.+.18*focus)
