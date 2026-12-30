extends Node3D
## 光路以实测角度构造，再把整个世界变到第 2 层波峰的随动坐标系。
## 不改 XROrigin3D、头部追踪姿态、控制器射线和正前方校准。
const F=preload("res://scenes/CrestFrame.gd")
const J=F.J
const CORD=preload("res://shaders/crest_ribbon.gdshader")
const SHEET=preload("res://shaders/crest_plane.gdshader")
const GLOW=preload("res://shaders/crest_glow.gdshader")
const SKY=preload("res://shaders/crest_distance.gdshader")
const BOUNDS=AABB(Vector3(-40.,-10.,-36.),Vector3(80.,20.,75.))
const COLS=45
const ROWS=13
const CELL=.67
const BOTH=["launch","ride","aligned"]
var host
var guide
var ribbon:MultiMeshInstance3D
var fill:MultiMeshInstance3D
var marks:MultiMeshInstance3D
var halos:MultiMeshInstance3D
var lattices:MultiMeshInstance3D
var sites:MultiMeshInstance3D
var scatterers:MultiMeshInstance3D
var axes:MultiMeshInstance3D
var distant:MeshInstance3D
var ref_glass:MeshInstance3D
var ref_line:MeshInstance3D
var extension:MultiMeshInstance3D
var reference:Label3D
var tags:Dictionary={}
var arrows=[]
var extras=[]
var ring:MeshInstance3D
var diamond:MeshInstance3D
var cue:=""
var active_layers:=[]
var peaks:=[]
var sources:=[]
var side_points:=[Vector3.ZERO,Vector3.ZERO]
var last_key:=[]
var ready_count:=0
var active_pairs:=0
var aggregate:=0.
var pair_residual:=0.
var all_residual:=0.
var screen_phase:=0.
var progress:=0.
var station:=Vector3(0.,F.LEVEL,0.)
var first_dot:=Vector3.ZERO
var follower:=Vector3.ZERO
var journey
var screen_visible:=false

static func _mesh(skirt:bool)->ArrayMesh:
	var v=PackedVector3Array()
	var uv=PackedVector2Array()
	var idx=PackedInt32Array()
	var n=2 if skirt else 8
	const COUNT=608
	for i in COUNT+1:
		for j in n:
			var x=float(i)/COUNT
			var angle=TAU*j/n
			v.append(Vector3(x,cos(angle),sin(angle)))
			uv.append(Vector2(x,j))
			if i==COUNT or (skirt and j==1):continue
			var a=i*n+j
			var b=i*n+(j+1)%n
			idx.append_array(PackedInt32Array([a,a+n,b,b,a+n,b+n]))
	var arr=[]
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX]=v
	arr[Mesh.ARRAY_TEX_UV]=uv
	arr[Mesh.ARRAY_INDEX]=idx
	var m=ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
	return m

func _batch(title:String,mesh:Mesh,count:int,material:Material,custom:=false)->MultiMeshInstance3D:
	var batch=guide._batch(title,mesh,count,material,custom)
	batch.reparent(self,false)
	batch.custom_aabb=BOUNDS
	return batch

func _shade(code:Shader,priority:=0)->ShaderMaterial:
	var m=ShaderMaterial.new()
	m.shader=code
	m.render_priority=priority
	return m

func _label(parent,text:String,at:Vector3,c:Color,unit:float):
	var item=host.label(parent,at,text,52,unit,c)
	item.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	item.outline_size=10
	item.outline_modulate=Color("06182f")
	item.render_priority=17
	item.outline_render_priority=16
	return item

func _sheet(c:Color,priority:int)->MeshInstance3D:
	var mesh=QuadMesh.new()
	mesh.size=Vector2.ONE
	var glass=host.mat(c,true).duplicate()
	glass.render_priority=priority
	glass.cull_mode=BaseMaterial3D.CULL_DISABLED
	var obj=host.obj(self,Vector3.ZERO,mesh,glass)
	return obj

func setup(g):
	host=g.host
	guide=g
	top_level=true
	for i in 16:
		peaks.append(Vector3.ZERO)
		sources.append(Vector3.ZERO)
	var sky=SphereMesh.new()
	sky.radius=30.
	sky.height=60.
	distant=host.obj(self,Vector3.ZERO,sky,_shade(SKY,-120))
	distant.name="DistantLight"
	var tube=_shade(CORD,6)
	var core=_shade(CORD,3)
	core.set_shader_parameter("fill",true)
	for m in [tube,core]:m.set_shader_parameter("taper",J.TAPER)
	ribbon=_batch("IncidentAndOutgoing",_mesh(false),4,tube,true)
	fill=_batch("HorizontalFields",_mesh(true),4,core,true)
	var pearl=host.mat(Color.WHITE,true).duplicate()
	pearl.vertex_color_use_as_albedo=true
	pearl.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	pearl.distance_fade_mode=BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	pearl.distance_fade_min_distance=.42
	pearl.distance_fade_max_distance=.64
	var bead=SphereMesh.new()
	bead.radius=1.
	bead.height=2.
	bead.rings=5
	bead.radial_segments=10
	var highlight=pearl.duplicate()
	pearl.render_priority=1
	highlight.render_priority=10
	marks=_batch("SimultaneousCrests",bead,3,highlight)
	var flare=QuadMesh.new()
	flare.size=Vector2(2.,2.)
	halos=_batch("CrestHalos",flare,5,_shade(GLOW,11))
	lattices=_batch("CrystalPlanes",QuadMesh.new(),2,_shade(SHEET,-3))
	sites=_batch("Atoms",bead,2*COLS*ROWS,pearl)
	scatterers=_batch("ScatteringCenters",bead,2,highlight)
	axes=_batch("Equilibrium",BoxMesh.new(),4,pearl)
	extension=_batch("WaveLengthExtension",BoxMesh.new(),14,highlight)
	var torus=TorusMesh.new()
	torus.inner_radius=.049
	torus.outer_radius=.073
	torus.rings=32
	torus.ring_segments=10
	ring=host.obj(self,station,torus,host.mat(F.CYAN,true))
	ring.name="Layer2ReferenceRing"
	diamond=host.box(self,Vector3.ZERO,Vector3(.089,.015,.089),host.mat(F.GOLD,true))
	diamond.rotation.y=PI*.25
	diamond.name="FollowingCrest"
	ref_glass=_sheet(Color(.33,.87,1.,.09),2)
	ref_line=host.line(self,Vector3.ZERO,Vector3.UP,.0035,host.mat(F.ICE,true))
	for entry in [["one","第 1 层",F.FIRST],["two","第 2 层",F.CYAN],["ten","第 10 层",F.VIOLET],
			["dot","同时出发",F.ICE],["diamond","后一波峰",F.GOLD],["origin","第 2 层 · 你",F.CYAN],
			["extra","入射多走",F.GOLD],["bend","出射方向",F.ICE],["gap","约 1 λ",F.GOLD],
			["trough","第 10 层 · 近波谷",F.VIOLET]]:
		tags[entry[0]]=_label(self,entry[1],Vector3.ZERO,entry[2],.001)
	reference=tags.origin
	for i in [1,9]:
		extras.append(host.line(self,Vector3.ZERO,Vector3.UP,.015,host.mat(F.GOLD,true)))
		var tint=host.mat(Color(F.CYAN if i==1 else Color('cf79ff'),.999),true).duplicate()
		tint.render_priority=9
		var cone=CylinderMesh.new()
		cone.top_radius=0.
		cone.bottom_radius=.034
		cone.height=.054 if i==1 else .093
		cone.radial_segments=14
		arrows.append([host.line(self,Vector3.ZERO,Vector3.UP,.009,tint),host.obj(self,Vector3.ZERO,cone,tint)])
	hide()

func _tag(id:String,at:Vector3,scale_factor:=1.,alpha:=1.):
	var item=tags[id]
	item.visible=alpha>.02
	item.position=at
	item.modulate.a=alpha
	item.outline_modulate.a=alpha
	item.pixel_size=clampf(at.length(),.85,10.)*.00066*scale_factor

func _crystal(slot:int,i:int,tint:Color,opacity:float):
	var c:Vector3=sources[i]
	var u:Vector3=journey.relative_pose*journey.tangent
	var y=Vector3.UP
	var frame=Basis(u,y,u.cross(y))
	var plate=frame.scaled_local(Vector3(CELL*(COLS-1),CELL*(ROWS-1),1.))
	guide._put(lattices,slot,c,plate,Color(tint,opacity*.74))
	var delta=absf(journey.distance-journey.offset(i))
	var pulse=1.-smoothstep(.04,.47,delta) if cue=="ride" else 0.
	var bright=tint.lerp(F.ICE,.34+.64*pulse)
	# 经过散射点时缩小实心原子，外围光晕仍然发亮，青色定位环始终可辨。
	var close=1.-smoothstep(.10,.56,c.distance_to(station))
	var radius=lerpf(.065+.012*pulse,.029,close)
	guide._bead(scatterers,slot,c,radius,Color(bright,opacity))
	guide._put(halos,slot+3,c,Basis().scaled(Vector3.ONE*(.25+pulse*.14)),Color(tint,.73*opacity))
	for col in COLS:
		var middle=c+u*(col-(COLS-1)*.5)*CELL
		for row in ROWS:
			var at=middle+y*(row-(ROWS-1)*.5)*CELL
			var weight=smoothstep(.48,1.65,at.length())*(1.-smoothstep(6.,14.,at.length()))
			var index=(slot*COLS+col)*ROWS+row
			guide._bead(sites,index,at,.021,Color(tint,.44*weight*opacity))
	# 远近相同的层号字高，转向后不让晶面标签落到前屏上。
	if c.z<-.7 and journey.incoming_view and not (i==0 and journey.distance> -1.52):
		_tag("one" if i==0 else "two",c+y*maxf(.18,.082*c.length()),1.02,opacity)

func _trace(slot:int,i:int,exit_ray:bool,tint:Color,opacity:float):
	var run:float=J.LEG+journey.offset(i)
	if exit_ray:run+=J.EXTEND+2.*journey.period
	else:run=-run-1.6*journey.period
	var dir:Vector3=journey.relative_pose*(journey.outgoing if exit_ray else journey.incident)
	var field_dir=dir.cross(Vector3.UP)
	var b=Basis(dir,field_dir,Vector3.DOWN)
	var pos:Vector3=sources[i]
	var phase=TAU*(journey.offset(i)-journey.distance)/journey.period
	var data=Color(run,phase,J.AMPLITUDE,.012)
	for node in [ribbon,fill]:
		guide._put(node,slot,pos,b,Color(tint,opacity))
		node.multimesh.set_instance_custom_data(slot,data)
	guide._put(axes,slot,pos+dir*run*.5,b.scaled_local(Vector3(absf(run),.006,.006)),Color(tint,opacity*.65))

func _extra():
	for l in extras:l.hide()
	if cue!="ride":return
	var chi:float=journey.half_extra
	var c=sources[1]
	var t=journey.distance
	if t< -3.4 or t>1.1:return
	if journey.incoming_view:
		host.join(extras[0],journey.position_at(1,-chi),c,.016)
		if t<-.95:
			tags.extra.text="入射多走"
			_tag("extra",journey.position_at(1,-chi*.5)+Vector3(-.36,.09,0),.89)
	if t>-.2:
		host.join(extras[1],c,journey.position_at(1,chi),.016)
		if journey.incoming_view:
			tags.bend.text="转向  %.1f°"%rad_to_deg(2.*journey.angle)
			_tag("bend",journey.position_at(1,.79)+Vector3(.12,.065,0),1.22)
		else:
			tags.extra.text="出射多走"
			_tag("extra",journey.position_at(1,chi*.5)+Vector3(-.32,.10,0),.9,1.-smoothstep(.24,.65,t))

func _marker(slot:int,at:Vector3,c:Color,r:float,opacity:=1.):
	guide._bead(marks,slot,at,r,Color(c,opacity))
	guide._put(halos,slot,at,Basis().scaled(Vector3.ONE*r*5.2),Color(c,.79*opacity))

func _section():
	var compare=journey.contrast and cue not in F.GROUPS
	var arrival=cue=="aligned" or (cue=="ride" and journey.distance>=J.LEG-2.08)
	ref_line.visible=compare or arrival
	ref_glass.visible=ref_line.visible
	extension.visible=arrival
	for pair in arrows:
		for item in pair:item.visible=compare
	if not ref_line.visible:return
	var a:Vector3=journey.section(1)
	var b:Vector3=journey.section(journey.layer)
	var center=(a+b)*.5
	ref_glass.position=center
	ref_glass.scale=Vector3(absf(a.x-b.x)+.52,.33,1.)
	if arrival:
		host.join(ref_line,station,b+F.FIELD,.004)
		var from=b+F.FIELD
		var to=first_dot
		for k in 14:
			var p=from.lerp(to,(k+.35)/14.)+Vector3.RIGHT*.135
			guide._put(extension,k,p,Basis().scaled(Vector3(.009,.009,from.distance_to(to)*.042)),F.GOLD)
		_tag("gap",(from+to)*.5+Vector3(.22,.075,0.),.87)
	else:
		host.join(ref_line,a,b,.004)
		for k in 2:
			var i=[1,9][k]
			var base:Vector3=journey.section(i)
			var tip:Vector3=journey.section(i,true)
			side_points[k]=tip
			var dir=base.direction_to(tip)
			var pair=arrows[k]
			# 箭头画在平衡线和标记边缘之间，避免锥尖被光环或实心标记覆盖。
			var head=tip-dir*(.076 if k==0 else .036)
			host.join(pair[0],base,head-dir*(.046 if k==0 else .088),.010 if k==0 else .016)
			# 远侧箭头几乎顺着视线。顺法向压平锥头，波谷标记就不会盖住箭尖。
			var arrow=Basis(Quaternion(Vector3.UP,dir))
			if k==1:arrow=arrow.scaled_local(Vector3(.10,1.,1.1))
			pair[1].transform=Transform3D(arrow,head-dir*(.027 if k==0 else .0465))

func _markers():
	var shade=.44 if cue in F.GROUPS else 1.
	station=journey.simultaneous(1)
	ring.position=station+Vector3.UP*.006
	ring.transparency=1.-shade
	_marker(0,station,F.ICE,.025,shade)
	_tag("origin",station+Vector3(0,.028,-.207),.90,shade)
	first_dot=journey.simultaneous(0)
	follower=journey.simultaneous(0,1)
	diamond.visible=journey.layer==0
	if journey.layer==0:
		var alpha=journey.opacity
		_marker(1,first_dot,F.ICE,.044,alpha)
		diamond.position=follower
		diamond.transparency=1.-alpha
		guide._put(halos,2,follower,Basis().scaled(Vector3.ONE*.176),Color(F.GOLD,.58*alpha))
		if cue in BOTH:
			_tag("dot",first_dot+Vector3.UP*.14,.97,alpha)
			_tag("diamond",follower+Vector3.UP*.14,.88,alpha)
	else:
		var alpha=journey.opacity*shade
		var p:Vector3=journey.section(9,true)
		_marker(1,p,F.VIOLET,lerpf(.044,.020,smoothstep(.84,1.,journey.squeeze)),alpha)
		if journey.contrast:_tag("trough",p+Vector3.UP*.14,.95,alpha)
		else:_tag("ten",p+Vector3.UP*maxf(.18,p.length()*.064),1.07,alpha)
		guide._put(halos,2,station,Basis().scaled(Vector3.ONE*.12),Color(F.CYAN,0.))
	marks.multimesh.visible_instance_count=2
	_section()

func update_fields(s,_time:float):
	var id=F.cue(s)
	var layout=[id,s.tour.elapsed,s.theta,s.d,s.wavelength,s.auto_turn,s.peak.get("theta",0.)]
	if layout==last_key:return
	last_key=layout
	cue=id
	journey=J.of(s)
	var f=J.measure(s)
	screen_phase=f.phase
	active_layers=[1,journey.layer]
	ready_count=active_layers.size()
	active_pairs=F.pair_count(s)
	aggregate=F.collecting(s)
	pair_residual=f.pair_amp
	all_residual=f.amp
	progress=journey.progress
	distant.rotation.y=journey.turn
	screen_visible=cue not in ["launch","ride"]
	host.detector_surface.visible=screen_visible
	for item in tags.values():item.hide()
	for m in [ribbon,fill]:m.material_override.set_shader_parameter("wavelength",journey.period)
	guide.paths.clear()
	var to_guide=guide.global_transform.affine_inverse()*global_transform
	for i in 16:
		sources[i]=journey.position_at(i,0.)
		var p:Dictionary=journey.path(i)
		for key in ["start","point","finish"]:p[key]=to_guide*p[key]
		p.tint=F.color_of(i)
		guide.paths.append(p)
		peaks[i]=journey.position_at(i,journey.distance+journey.offset(i)+F.crest_distance(i,f.relative),true)
	for slot in 2:
		var i=active_layers[slot]
		var alpha=(1. if i==1 else journey.opacity)*(.38 if cue in F.GROUPS else 1.)
		var tone=F.color_of(i)
		_crystal(slot,i,tone,alpha)
		_trace(slot*2,i,false,tone,alpha)
		_trace(slot*2+1,i,true,tone,alpha)
	_extra()
	_markers()
