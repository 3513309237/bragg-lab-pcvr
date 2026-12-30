extends RefCounted
## X-Y 为测角平面，+Z 朝向检修侧。机柜、光源和轴座完全独立于两个转轴。
const Config=preload("res://config/Tuning.gd")
const CENTER=Vector3(0,1.345,0)
const INCOMING=Color("ffbf53")
const EXIT=Color("44e7ff")
const BASE=Color("123847")
const CYAN=Color("51efe0")
const TEXT=Color("f4fdff")

static func _badge(h,node,pos,text,width,size=.026):
	var tag=h.group(node,pos)
	h.box(tag,Vector3.ZERO,Vector3(width,.054,.005),h.mat(BASE,true))
	h.label(tag,Vector3(0,0,.004),text,48,size/48.,TEXT)
	h.labels.append(tag)
	return tag

static func build(h):
	var rig=h.bench.get_node("FixedBench")
	var src=rig.get_node("FixedSource")
	h.crystal=rig.get_node("CrystalTheta")
	h.arm=rig.get_node("DetectorTwoTheta")
	h.axis=h.bench.get_node("WheelAxis")
	h.wheel=h.axis.get_node("Rotor")
	h.stand=h.axis.get_node("FixedStand")
	h.fine_axis=h.bench.get_node("FineAxis")
	h.fine=h.fine_axis.get_node("Fine")
	h.shadow(h.bench,Vector3(0,.005-Config.TABLE_LIFT,-1.25),Vector2(3.24,2.28))
	h.shadow(rig,Vector3(-.666,.924,0),Vector2(.65,.51))
	h.shadow(rig,Vector3(0,.924,-.42),Vector2(1.04,.96))
	for j in range(0,360,15):
		var a=deg_to_rad(j)
		var n=h.label(rig,CENTER+Vector3(.226*cos(a),.226*sin(a),-.161),str(j),40,.000343,Color("152f3c"))
		n.double_sided=false
	h.spot=h.ball(h.crystal,Vector3.ZERO,.013,h.mat(INCOMING,true))
	h.spot.name="BeamSpot"
	h.pulse=h.light_ring(h.crystal,Vector3(0,0,.048),.035,.003)
	h.pulse.rotation.x=PI/2
	h.pulse.visible=false
	var incident=h.group(rig,CENTER,"Incident")
	h.cyl(incident,Vector3(-.175,0,0),.004,.35,h.mat(INCOMING,true),"x").name="IncomingAxis"
	h.cyl(incident,Vector3(-.175,0,0),.010,.35,h.mat(Color(INCOMING,.23),true),"x")
	h.beam=h.cyl(h.arm,Vector3(.192,0,0),.004,.384,h.mat(EXIT,true),"x")
	h.beam.name="ExitBeam"
	h.glow=h.cyl(h.arm,Vector3(.192,0,0),.016,.384,h.mat(Color(EXIT,.30),true),"x")
	h.glow.name="IntensityHalo"
	for j in 13:h.box(incident,Vector3(.086+j*.032,0,.048),Vector3(.019,.003,.003),h.mat(Color("81a6b2"),true))
	h.box(h.crystal,Vector3(0,0,.048),Vector3(.316,.004,.003),h.mat(CYAN,true)).name="CrystalPlane"
	for idx in 2:
		var arc=MeshInstance3D.new()
		arc.mesh=ImmediateMesh.new()
		var material=h.mat(CYAN if idx==0 else INCOMING,true).duplicate()
		material.cull_mode=BaseMaterial3D.CULL_DISABLED
		arc.material_override=material
		incident.add_child(arc)
		arc.position.z=.052
		arc.name="Theta" if idx==0 else "TwoTheta"
		h.angle_arcs.append(arc)
	h.label(src,Vector3(-.051,.083,.137),"X-RAY     /     01",46,.00053,h.DARK)
	h.label(rig,Vector3(.697,.816,.491),"B R A G G   /   01",40,.00062)
	_badge(h,src,Vector3(-.014,.202,.158),"固定射线源",.248,.032)
	_badge(h,h.crystal,Vector3(.154,-.126,.068),"晶面  θ",.137)
	_badge(h,h.arm,Vector3(.434,.153,.103),"探测器   2θ",.222)
	_badge(h,incident,Vector3(-.145,.101,.082),"入射",.102)
	_badge(h,h.arm,Vector3(.387,-.123,.113),"出射",.104)
	_badge(h,incident,Vector3(.142,.024,.073),"θ",.048)
	_badge(h,incident,Vector3(.247,.105,.084),"2θ",.063)
	for tup in [[h.axis,"粗调   25 ∶ 1",-.255],[h.fine_axis,"微调   %d ∶ 1"%int(Config.FINE_RATIO),-.255]]:
		var plate=h.group(tup[0],Vector3(0,tup[2],.039),"Reduction")
		h.box(plate,Vector3.ZERO,Vector3(.246,.056,.007),h.mat(BASE,true))
		var tag=h.label(plate,Vector3(0,0,.005),tup[1],50,.000548,TEXT)
		if tup[0]==h.fine_axis:h.fine_plaques.append(tag)
	h.bay=h.bench.get_node("SampleBay")
	h.bay.build(h)
	h.laboratory=h.bench.get_node("Laboratory")
	h.laboratory.build(h)

static func refresh(h,s):
	var sim=s.guide.simulation(s)
	var teaching=h.laboratory.is_cutaway
	var on=sim or s.safety.powered
	if h.last_ratio!=s.fine_ratio:
		h.last_ratio=s.fine_ratio
		for tag in h.fine_plaques:tag.text="微调   %d ∶ 1"%int(s.fine_ratio)
		h.bay.last_theta=INF
	if h.bay.last_theta!=s.theta:
		h.bay.last_theta=s.theta
		h.wheel.rotation.z=-deg_to_rad((s.theta-18.)*Config.COARSE_RATIO)
		h.micro_wheel.rotation.z=h.wheel.rotation.z
		h.fine.rotation.z=-deg_to_rad((s.theta-18.)*s.fine_ratio)
		h.micro_fine.rotation.z=h.fine.rotation.z
		h.crystal.rotation.z=deg_to_rad(s.theta)
		h.arm.rotation.z=deg_to_rad(s.arm)
		h.labels[1].rotation.z=-h.crystal.rotation.z
		h.labels[2].rotation.z=-h.arm.rotation.z
		h.labels[4].rotation.z=-h.arm.rotation.z
		for idx in 2:
			var radius=.146 if idx==0 else .265
			var a=deg_to_rad(s.theta*(idx+1))
			var mesh=h.angle_arcs[idx].mesh
			mesh.clear_surfaces()
			mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
			for j in 33:
				var u=a*j/32.
				var v=Vector3(cos(u),sin(u),0.)
				for signum in [-1.,1.]:mesh.surface_add_vertex(v*(radius+.0022*signum))
			mesh.surface_end()
			h.labels[5+idx].position=Vector3((radius+.025)*cos(a*.5),(radius+.025)*sin(a*.5),.085)
	h.glow.scale.x=.0045+.0075*sqrt(s.signal_value/100.)
	h.glow.scale.z=h.glow.scale.x
	for part in h.laboratory.overlays:part.visible=on and teaching
	h.bay.refresh(s)
