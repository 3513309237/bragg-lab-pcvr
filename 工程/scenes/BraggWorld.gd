extends Node3D
## 以同一个倾斜截面构造两条光路、晶面、直角投影及额外光程。
## 裁切、扫描和测量归主实验管理。这里只读取该帧参数并返回拖动预览值。
const Wave=preload("res://physics/WaveFrame.gd")
const GOLD=Color("ffca5b")
const PALE=Color("f3f9ff")
const SEA=Color("67eaff")
const BERRY=Color("dfa8ff")
const MINT=Color("75f1b9")
const GUIDE=Color("95b7d5")
const FAINT=Color("566e89")
const TILT:=15.
const D=preload("res://physics/diffraction.gd")
const EARLY=["intro","path_ready"]
const PATH=["incident","exit","triangles"]
const ANGLE=["angle_ready","angle","angle_hold"]
const COLS:=23
const ROWS:=7
const TOP=Vector3(0,.248,0)
const TRACKS={
	"d":[Vector3(-1.082,.175,.053),Vector3(-1.082,-.155,.053),.200,.240,[.200,.240]],
	"wavelength":[Vector3(-.31,.770,.048),Vector3(.31,.770,.048),.135,.168,[.135,.154,.168]]
}
var optics
var inst
var _lines:MultiMeshInstance3D
var _tips:MultiMeshInstance3D
var _pins:MultiMeshInstance3D
var _ghost:MultiMeshInstance3D
var _words:Dictionary={}
var _written:Dictionary={}
var _batch_counts:=PackedInt32Array([0,0,0,0])
var _old_frame:=[]
var _old_shapes:=[]
var _arm:=""
var _value:=0.
var _lift_offset:=-1.
var _last_join_u:=-1.
var _last_join_time:=0.
const LIFT_U:=1.5/3.5
var grip_center:=Vector3.ZERO
var plane_normal:=Vector3.UP
var distances:=[]
var match_bars:=[]
var wavelength_mark:=[]
var arc_points:=[]
var crest_points:=[]
var reference_paths:=[]
var label_targets:=[]
var active_cue:=""

func setup(parent_optics):
	optics=parent_optics
	inst=optics.host
	var rod=CylinderMesh.new()
	rod.top_radius=1.
	rod.bottom_radius=1.
	rod.height=1.
	rod.radial_segments=8
	rod.rings=0
	_lines=_bank("GuideLines",rod,360)
	var outline=rod.duplicate()
	outline.cap_top=false
	outline.cap_bottom=false
	_ghost=_bank("OriginalWave",outline,180)
	_ghost.material_override=optics.sheet.material_override
	var arrow=rod.duplicate()
	arrow.top_radius=0.
	arrow.radial_segments=12
	_tips=_bank("ArrowHeads",arrow,28)
	var dot=SphereMesh.new()
	dot.height=2.
	dot.radius=1.
	dot.radial_segments=14
	dot.rings=6
	_pins=_bank("MeasurePins",dot,80)

func _bank(id:String,mesh:Mesh,capacity:int)->MultiMeshInstance3D:
	var node=MultiMeshInstance3D.new()
	node.name=id
	var m=MultiMesh.new()
	m.transform_format=MultiMesh.TRANSFORM_3D
	m.use_colors=true
	m.mesh=mesh
	m.instance_count=capacity
	m.visible_instance_count=0
	node.multimesh=m
	node.material_override=optics.atoms.material_override
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb=AABB(Vector3(-1.42,-.65,-.63),Vector3(2.84,1.92,1.26))
	add_child(node)
	return node

func _push(bank:MultiMeshInstance3D,kind:int,pose:Transform3D,tint:Color):
	var i=_batch_counts[kind]
	assert(i<bank.multimesh.instance_count)
	bank.multimesh.set_instance_transform(i,pose)
	bank.multimesh.set_instance_color(i,tint)
	_batch_counts[kind]=i+1

func _rod(a:Vector3,b:Vector3,r:float,tint:Color,tip:=false):
	var delta=b-a
	var run=delta.length()
	if run<.00001:return
	var axis=delta/run
	var cross=axis.cross(Vector3.BACK if absf(axis.z)<.93 else Vector3.RIGHT).normalized()
	var frame=Basis(cross*r,delta,cross.cross(axis)*r)
	if tint.a<1.:
		_push(_ghost,3,Transform3D(frame,(a+b)*.5),tint)
	else:
		_push(_tips if tip else _lines,1 if tip else 0,Transform3D(frame,(a+b)*.5),tint)

func _pin(at:Vector3,r:float,tint:Color):
	_push(_pins,2,Transform3D(Basis().scaled(Vector3.ONE*r),at),tint)

func _arrow(a:Vector3,b:Vector3,r:float,tint:Color,both:=false):
	var vector=b-a
	var step=vector.normalized()*minf(vector.length()*.28,r*8.8)
	_rod(a+(step*.7 if both else Vector3.ZERO),b-step*.7,r,tint)
	_rod(b-step,b,r*3.65,tint,true)
	if both:_rod(a+step,a,r*3.65,tint,true)

func _dash(a:Vector3,b:Vector3,tint:Color,n:int=12,r:float=.00165):
	for i in n:
		_rod(a.lerp(b,float(i)/n),a.lerp(b,(i+.56)/n),r,tint)

func _text(id:String,value:String,at:Vector3,tint:Color,width:float=.046):
	var tag=_words.get(id)
	if not tag:
		tag=inst.label(self,at,"",60,width/60.,tint)
		tag.name=id
		tag.outline_size=10
		tag.outline_modulate=Color("071827")
		tag.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_words[id]=tag
	_written[id]=true
	if tag.text!=value:tag.text=value
	tag.visible=true
	tag.modulate=tint
	tag.position=at
	tag.pixel_size=width/60.

func _lattice(i:int,p:Vector3,along:Vector3,back:Vector3,lit:Color):
	var w=1.495
	var h=.370
	optics._put(optics.sheet,i,p,Basis(along*w,back*h,along.cross(back)*.004),Color(lit,.18))
	for u in COLS:
		var center=p+along*w*(float(u)/(COLS-1)-.5)
		for v in ROWS:
			var at=center+back*h*(float(v)/(ROWS-1)-.5)
			var color=lit*(.46+.42*v/(ROWS-1))
			optics._bead(optics.atoms,i*COLS*ROWS+u*ROWS+v,at,.0086,color)

func _construct(s,frame:Basis):
	var scale:float=optics.PAIR_UNIT
	var spacing:float=s.d*Wave.SCALE
	var angle=deg_to_rad(s.theta)
	var extra=spacing*sin(angle)
	var incoming=frame*Vector3(cos(angle),-sin(angle),0.)
	var outgoing=frame*Vector3(cos(angle),sin(angle),0.)
	var in_field=frame*Vector3(sin(angle),cos(angle),0.)
	var out_field=frame*Vector3(-sin(angle),cos(angle),0.)
	var tangent=frame*Vector3.RIGHT
	var depth=frame*Vector3.BACK
	plane_normal=frame*Vector3.UP
	optics.paths.clear()
	distances.clear()
	optics.atoms.multimesh.visible_instance_count=COLS*ROWS*2
	optics.rays.multimesh.visible_instance_count=4
	optics.dots.multimesh.visible_instance_count=4
	optics.sheet.multimesh.visible_instance_count=2
	optics.trace_material.set_shader_parameter("model_unit",scale)
	optics.trace_material.set_shader_parameter("wave_number",TAU/(s.wavelength*Wave.SCALE))
	optics.trace_material.set_shader_parameter("joint_axis",Vector2(-sin(angle),cos(angle)))
	optics.trace_material.set_shader_parameter("joint_size",Vector2(.073,.0071))
	for i in 2:
		var entry=Wave.ENTRY_LENGTH+i*extra
		var run=Wave.EXIT_LENGTH+i*extra
		var p=TOP-plane_normal*spacing*scale*i
		var start=p-incoming*entry*scale
		var finish=p+outgoing*run*scale
		var tint=SEA if i==0 else BERRY
		optics.paths.append({"start":start,"point":p,"finish":finish,"entry":entry,"run":run,"tint":tint})
		_lattice(i,p,tangent,depth,tint)
		optics._bead(optics.dots,i*2,p,.021,tint.lightened(.52))
		optics._bead(optics.dots,i*2+1,finish,.011,tint)
		# 将非当前段压暗，保留推导时前后两条完整光路。
		var before=tint*.50 if active_cue=="exit" else tint
		var after=tint*.50 if active_cue=="incident" else tint
		optics._segment(i*2,start,incoming,in_field,before,0.,entry)
		optics._segment(i*2+1,p,outgoing,out_field,after,entry,run)
	var lower:Vector3=optics.paths[1].point
	for side in [-incoming,outgoing]:
		var foot=lower+side*extra*scale
		distances.append([lower,foot])


func _show_crystal(frame:Basis,s,cue:String):
	var tangent=frame*Vector3.RIGHT
	var depth=frame*Vector3.BACK
	var low:Vector3=optics.paths[1].point
	var bar=-tangent*.854+depth*.012
	var before=TOP+bar
	var after=low+bar
	var d_tint=MINT if cue.begins_with("space") or cue=="explore_d" else PALE
	var emphasize=cue in ANGLE
	var theta_tint=GOLD if emphasize else PALE
	for p in [TOP,low]:
		for sign_x in [-1.,1.]:
			_rod(p+tangent*.748*sign_x-depth*.185,p+tangent*.748*sign_x+depth*.185,.0022,GUIDE)
		for sign_z in [-1.,1.]:
			var edge=p+depth*.185*sign_z
			_rod(edge-tangent*.748,edge+tangent*.748,.0022,GUIDE)
		_dash(p+tangent*-.747,p+bar+tangent*-.04,d_tint,4,.0021)
	var gap=(before+after)*.5
	_arrow(before,after,.0039,d_tint,true)
	_text("Spacing","d",gap+Vector3.LEFT*.089+Vector3.UP*.024+Vector3.BACK*.018,d_tint,.055)
	_text("SpacingValue","%.3f nm"%s.d,gap+Vector3.LEFT*.105+Vector3.DOWN*.045+Vector3.BACK*.018,d_tint,.0365)
	_text("LayerOne","第 1 层",TOP+tangent*.975+Vector3(0,.123,.025),SEA,.043)
	_text("LayerTwo","第 2 层",low+tangent*.88+Vector3(0,.003,.025),BERRY,.043)
	var angle=deg_to_rad(s.theta)
	arc_points.clear()
	for i in 21:
		var phi=angle*i/20.
		var at=TOP+frame*Vector3(-cos(phi),sin(phi),0.)*(.344 if emphasize else .275)+Vector3.BACK*.043
		if i:_rod(arc_points.back(),at,.0056 if emphasize else .0034,theta_tint)
		arc_points.append(at)
	_rod(TOP,TOP+frame*Vector3.LEFT*.46,.0031,theta_tint)
	var theta_x=-.48 if cue.begins_with("explore_") else -.414 if emphasize else -.356
	_text("Angle","θ",TOP+frame*Vector3(theta_x,.076,.086),theta_tint,.058)
	_text("ThetaValue","θ = %.3f°"%s.theta,Vector3(.941,.681,.025),theta_tint,.046)
	reference_paths.clear()
	if emphasize:_compare_angles(s,frame)

func _compare_angles(s,frame:Basis):
	# 仅在 15° 至 27° 的单变量演示中保留起始角虚线。
	var origin=15.
	var phi=deg_to_rad(origin)
	var offset=Vector3.BACK*.013
	for i in 1:
		var p:Vector3=optics.paths[i].point
		var extra:float=i*s.d*Wave.SCALE*sin(phi)
		for sign_x in [-1.,1.]:
			var axis=frame*Vector3(sign_x*cos(phi),sin(phi),0.)
			var run=Wave.ENTRY_LENGTH if sign_x<0. else Wave.EXIT_LENGTH
			var end:Vector3=p+axis*((run+extra)*optics.PAIR_UNIT)
			reference_paths.append([p,end])
			_dash(p+offset,end+offset,GUIDE,17,.0029)
	# 将当前方向略向观察者平移，避免与波形自身的基线发生深度闪烁。
	var lift=Vector3.BACK*.009
	_rod(TOP+lift,optics.paths[0].start+lift,.0037,GOLD)
	_rod(TOP+lift,optics.paths[0].finish+lift,.0037,GOLD)
	_text("StartAngle","虚线  15°",Vector3(.94,.598,.025),GUIDE,.039)

func _triangles(frame:Basis,cue:String,u:float):
	var depth=frame*Vector3.BACK
	var guide_z=depth*.006
	var leader_z=Vector3.BACK*.11
	var low:Vector3=distances[0][0]
	var focus=0 if cue=="incident" else 1 if cue=="exit" else -1
	label_targets.clear()
	if cue in EARLY:return
	var construction=cue in PATH or cue=="join"
	if construction:_dash(TOP+guide_z,low+guide_z,GUIDE,14)
	for i in 2:
		var sign_x=-1. if i==0 else 1.
		var foot:Vector3=distances[i][1]
		var side=(TOP-foot).normalized()
		var towards_center=(low-foot).normalized()
		var leg_mid=foot.lerp(low,.51)
		var highlight=focus==-1 or focus==i
		var tint=GOLD if highlight else FAINT
		if highlight and construction:
			_dash(TOP+guide_z,foot+guide_z,GUIDE,11)
			var h=foot+guide_z+side*.037
			var v=foot+guide_z+towards_center*.037
			var right=foot+guide_z+side*.037+towards_center*.037
			_rod(h,right,.0024,PALE)
			_rod(v,right,.0024,PALE)
		var lift=Vector3.BACK*.023
		var growth=smoothstep(.0,.65,u) if focus==i else 1.
		var end=low.lerp(foot,growth) if i==1 else foot
		var start=low if i==1 else foot.lerp(low,growth)
		_rod(start+lift,end+lift,.0105 if highlight else .004,tint)
		_pin((end if i==1 else start)+lift,.0135 if highlight else .006,tint)
		if not highlight or not construction:continue
		var base=TOP+frame*Vector3(sign_x*.267,-.114,0)+leader_z*.72
		var target=leg_mid+lift
		var origin=base+Vector3(-sign_x*.05,-.036,0)
		var x=TOP+frame*Vector3(sign_x*.183,-.15,.0)+Vector3.BACK*.087
		_rod(origin,x,.0034,GOLD)
		_arrow(x,target,.0049,GOLD)
		label_targets.append(target)
		_text("Leg%d"%i,["入射多走","出射多走"][i],base,GOLD,.047)
	_pin(low+Vector3.BACK*.023,.013,GOLD)
	if construction:
		var index=maxi(0,focus)
		var side_x=-1. if index==0 else 1.
		# 光线与晶面的夹角，也等于上层散射点处虚线和法线的夹角。
		var corner:Vector3=distances[index][1]
		var theta=(corner-TOP).normalized().angle_to(-plane_normal)
		var last=TOP-plane_normal*.156+guide_z
		for i in range(1,15):
			var phi=i*theta/14.
			var p=TOP+frame*Vector3(side_x*sin(phi),-cos(phi),0.)*.156+guide_z
			_rod(last,p,.00265,PALE)
			last=p
		_text("InsideTheta","θ",TOP+frame*Vector3(side_x*.044,-.202,.044),PALE,.04)

func _crest_position(run:float,wl:float,axis:Vector3,normal:Vector3,theta:float)->Vector3:
	# 与 guided_wave 的转折处一致，第三个波峰靠近散射点时振动方向逐渐转到晶面法线。
	var blend=1.-smoothstep(0.,.36,Wave.ENTRY_LENGTH-run)
	var joint=Vector2.DOWN.lerp(Vector2(-sin(theta),cos(theta)),blend).normalized()
	var field=axis*joint.x+normal*joint.y
	return optics.paths[0].start+axis*(run*optics.PAIR_UNIT)+field*(.073*cos(TAU*run/wl))

func _stretch(s,axis:Vector3,normal:Vector3,theta:float,color:Color):
	var start:Vector3=optics.paths[0].start
	var old=D.LAMBDA*Wave.SCALE
	var now:float=s.wavelength*Wave.SCALE
	# 保留原波轮廓。所有波峰使用同一个入射端点，不随播放时间平移。
	if now>old+.00001:
		var last=_crest_position(0.,old,axis,normal,theta)
		for i in range(1,161):
			var p=_crest_position(Wave.ENTRY_LENGTH*i/160.,old,axis,normal,theta)
			_rod(last,p,.0047,Color(SEA,.39))
			last=p
	var prev=start
	for i in 3:
		var tip=_crest_position(now*i,now,axis,normal,theta)
		crest_points.append(tip)
		var mark:Vector3=start+axis*(now*i*optics.PAIR_UNIT)+normal*.143
		_dash(tip,mark,color,4,.002)
		_pin(tip,.014,color)
		_rod(mark-normal*.014,mark+normal*.014,.0028,color)
		if i>0:
			_arrow(prev,mark,.0036,color,true)
			var original:Vector3=start+axis*(old*i*optics.PAIR_UNIT)+normal*.143
			_rod(original-normal*.019,original+normal*.019,.0031,GUIDE)
		_text("Crest%d"%i,["1  固定","2","3"][i],mark+normal*.052,color,.042)
		prev=mark
	if now>old+.00001:
		_text("OldWave","浅色轮廓  0.154 nm",Vector3(.928,.770,.025),GUIDE,.037)

func _overlay(cue:String,s,u:float,time:float):
	match_bars.clear()
	wavelength_mark.clear()
	crest_points.clear()
	var angle=deg_to_rad(s.theta)
	var incident:Vector3=(optics.paths[0].point-optics.paths[0].start).normalized()
	var beam_start:Vector3=optics.paths[0].start
	# 取尺后入射方向还在变化。副本只用取尺那一瞬的方向，跨帧时也不跟着光线转。
	if cue=="join" and u>LIFT_U:
		angle=deg_to_rad(s.dark.theta)
		incident=Vector3.RIGHT*cos(angle)-plane_normal*sin(angle)
		beam_start=TOP-incident*Wave.ENTRY_LENGTH*optics.PAIR_UNIT
	var normal:Vector3=(plane_normal+incident*sin(angle)).normalized()
	var wl:float=s.wavelength*Wave.SCALE*optics.PAIR_UNIT
	var half:float=distances[0][0].distance_to(distances[0][1])
	# 入射标尺截取同一相位的两点。拼接时取下标尺的瞬间必须落在两座相邻波峰。
	var first_crest=0.
	if cue=="join":
		# 教学时钟和波形时钟可能因帧率、慢速播放而相差。跨过提取时刻时，
		# 在前后两帧的实际波形时钟间插值，然后固定副本的取样位置。
		if u<_last_join_u:
			_lift_offset=-1.
			_last_join_u=-1.
		if _lift_offset<0. or u<=LIFT_U or _last_join_u<LIFT_U:
			var seconds_per_u:float=s.tour.TIMED["join"][0]
			if _last_join_u>=0. and u>_last_join_u:
				seconds_per_u=(time-_last_join_time)/(u-_last_join_u)
			var at_lift=0. if time==0. else time+(LIFT_U-u)*seconds_per_u
			_lift_offset=fposmod(at_lift*Wave.SPEED,s.wavelength*Wave.SCALE)*optics.PAIR_UNIT
		first_crest=_lift_offset
		_last_join_u=u
		_last_join_time=time
	else:
		_last_join_u=-1.
		_lift_offset=-1.
	var stretch=cue.begins_with("lambda")
	var foot=beam_start+normal*(.143 if stretch else .105)+incident*first_crest
	var end=foot+incident*wl
	var wavelength_color=MINT if cue.begins_with("lambda") or cue=="explore_wavelength" else SEA
	if stretch:_stretch(s,incident,normal,angle,wavelength_color)
	if cue in EARLY or cue in PATH or (cue=="join" and u<=LIFT_U):
		_arrow(foot,end,.0038,wavelength_color,true)
		for x in [foot,end]:
			_rod(x-normal*.019,x+normal*.019,.0025,wavelength_color)
		_text("Lambda","λ",(foot+end)*.5+normal*.059,wavelength_color,.056)
		if cue=="join":
			var d0=first_crest-fposmod(time*Wave.SPEED,s.wavelength*Wave.SCALE)*optics.PAIR_UNIT
			var displacement=.073*cos(TAU*d0/wl)
			for base in [foot,end]:
				var tip=base+normal*(displacement-.105)
				_dash(base,tip,wavelength_color,4)
				_pin(tip,.0125,PALE)
	wavelength_mark=[foot,end]
	if cue in EARLY:return
	if cue=="triangles":
		_text("Triangle","d sin θ  +  d sin θ",Vector3(0,.733,.022),PALE,.054)
		_text("PathTerm","%.4f nm  +  %.4f nm"%[half/(Wave.SCALE*optics.PAIR_UNIT),half/(Wave.SCALE*optics.PAIR_UNIT)],Vector3(.0,.651,.022),GOLD,.045)
		return
	if cue=="incident" or cue=="exit":
		_text("PathTerm","%.4f nm"%(half/(Wave.SCALE*optics.PAIR_UNIT)),Vector3(.0,.642,.022),GOLD,.057)
		_text("Triangle","d sin θ",Vector3(0,.721,.022),PALE,.053)
		return
	var f=smoothstep(0.,LIFT_U,u) if cue=="join" else 1.
	var g=smoothstep(LIFT_U,.91,u) if cue=="join" else 1.
	var z=.126
	var center=Vector3(-.015,.633,z)
	if stretch:center=Vector3(.11,.696,z)
	elif cue in ANGLE or cue.begins_with("explore_"):center=Vector3(-.068,.660,z)
	var l=center-Vector3.RIGHT*half
	var r=center+Vector3.RIGHT*half
	var units=center+Vector3(.377 if cue.begins_with("explore_") else .349,0,0)
	var symbol=center-Vector3(.350,0,0)
	var gap=clampf(1.-smoothstep(.52,1.,f),0.,1.)*.088
	for i in 2:
		var p:Vector3=distances[i][0]+Vector3.BACK*.023
		var q:Vector3=distances[i][1]+Vector3.BACK*.023
		var final=lerp(l,center,.5)-Vector3.RIGHT*gap if i==0 else lerp(r,center,.5)+Vector3.RIGHT*gap
		var mid=p.lerp(q,.5).lerp(final,f)
		# 绕副本中心旋转和移动，全程不沿弦插值缩短任一段。
		mid+=Vector3(-1. if i==0 else 1.,0.,.55)*.099*sin(PI*f)
		var direction=(q-p).normalized().slerp(Vector3.LEFT if i==0 else Vector3.RIGHT,f)
		var a=mid-direction*half*.5
		var b=mid+direction*half*.5
		_rod(a,b,.012,GOLD)
		_pin(a,.013,PALE)
		_pin(b,.013,GOLD)
		match_bars.append([a,b])
	if f>.97:
		_text("Delta","2d sin θ",symbol,GOLD,.044)
		_text("DeltaNM","%.4f nm"%(2.*half/(Wave.SCALE*optics.PAIR_UNIT)),units,GOLD,.042)
	if g>0.:
		var target=l+Vector3.DOWN*.074+Vector3.RIGHT*(wl*.5)
		var mid=foot.lerp(end,.5).lerp(target,g)
		mid+=Vector3(0,.155,.065)*sin(PI*g)
		var direction=incident.slerp(Vector3.RIGHT,g)
		var a=mid-direction*wl*.5
		var b=mid+direction*wl*.5
		_arrow(a,b,.0038,wavelength_color,true)
		for p in [a,b]:_rod(p+Vector3.UP*.018,p-Vector3.UP*.018,.0026,wavelength_color)
		if g>.97:
			_text("LambdaCmp","λ",symbol+Vector3.DOWN*.075,wavelength_color,.049)
			_text("LambdaNM","%.4f nm"%s.wavelength,units+Vector3.DOWN*.075,wavelength_color,.042)
			_dash(r,r+Vector3.DOWN*.098,GUIDE,4)
		match_bars.append([a,b])
	if cue=="bragg":
		_text("Equation","2d sin θ = λ",Vector3(-.015,.794,.077),PALE,.061)
		_text("General","一般形式   2d sin θ = nλ",Vector3(-.015,.715,.077),GUIDE,.042)
	elif cue.begins_with("space") or stretch or cue in ANGLE or cue in ["restore","restored"]:
		var ratio=2.*half/wl
		var aligned=absf(ratio-1.)<.005
		var state="光程差 ≈ 一个波长" if aligned else "光程差 > 一个波长" if ratio>1. else "光程差 < 一个波长"
		if cue in ANGLE and aligned:
			state="一级亮峰   2d sin θ ≈ λ"
			_pin(r,.0165,MINT)
			_pin(r+Vector3.DOWN*.074,.0165,MINT)
		_text("Relation",state,Vector3(center.x,center.y+.106,.076),MINT if aligned else PALE,.048)


func _controls(s,cue:String):
	_arm=cue.trim_prefix("explore_") if cue in ["explore_d","explore_wavelength"] else ""
	if _arm=="":return
	_value=s.d if _arm=="d" else s.wavelength
	var v=TRACKS[_arm]
	var a:Vector3=v[0]
	var b:Vector3=v[1]
	var axis=(b-a).normalized()
	var normal=Vector3(-axis.y,axis.x,0)
	var t=clampf(inverse_lerp(v[2],v[3],_value),0.,1.)
	grip_center=a.lerp(b,t)
	_rod(a,b,.007,GUIDE)
	for val in v[4]:
		var p=a.lerp(b,inverse_lerp(v[2],v[3],val))
		_rod(p+normal*.024,p-normal*.024,.004,MINT)
	_pin(grip_center,.042,MINT)
	_pin(grip_center+Vector3.BACK*.034,.015,PALE)
	for sign_v in [-1.,1.]:
		_arrow(grip_center+axis*.045*sign_v,grip_center+axis*.089*sign_v,.0045,MINT)
	if _arm=="d":
		_text("Gesture","拖动调间距",Vector3(-.936,.461,.047),MINT,.045)
	else:
		_text("Gesture","拖动调波长",Vector3(-.58,.767,.047),MINT,.045)

func handle_hit(start:Vector3,dir:Vector3)->Dictionary:
	if _arm=="" or not is_visible_in_tree() or not start.is_finite() or not dir.is_finite() or dir.is_zero_approx():return {}
	var pivot=to_global(grip_center)
	var plane=Plane(global_basis.z.normalized(),pivot)
	var p=plane.intersects_ray(start,dir.normalized())
	if p==null or p.distance_to(start)>10. or to_local(p).distance_to(grip_center)>.095:return {}
	return {"kind":_arm,"point":p,"plane":plane,"pose":global_transform,"value":_value}

func handle_value(capture:Dictionary,start:Vector3,dir:Vector3):
	if _arm=="" or not is_visible_in_tree() or capture.get("kind")!=_arm or not start.is_finite() or not dir.is_finite() or dir.is_zero_approx():return null
	if capture.get("pose")!=global_transform:return null
	var p=capture.plane.intersects_ray(start,dir.normalized())
	if p==null or p.distance_to(start)>10.:return null
	var v=TRACKS[_arm]
	var delta=to_local(p)-to_local(capture.point)
	if delta.length()>1.35:return null
	var axis:Vector3=v[1]-v[0]
	var fraction=delta.dot(axis)/axis.length_squared()
	return clampf(capture.value+(v[3]-v[2])*fraction,v[2],v[3])

func update_fields(s,time:float):
	var cue:String=s.tour.cue
	var u:float=s.tour.u
	if cue=="":cue="intro"
	# 在晶体参考系观察。保持晶面水平，只改变光线相对晶面的夹角。
	var frame=Basis(Vector3.RIGHT,deg_to_rad(TILT))
	var shapes=[s.theta,s.d,s.wavelength,cue]
	# 退出再返回时需同时恢复共享的实例池和着色器参数。
	if shapes!=_old_shapes or optics.paths.size()!=2 or not optics.rays.visible or optics.geometry_signature!=shapes:
		for n in [optics.rays,optics.sheet,optics.dots,optics.atoms]:n.show()
		optics.pair_marks.hide()
		active_cue=cue
		_construct(s,frame)
		optics.geometry_signature=shapes
		_old_shapes=shapes
		_old_frame.clear()
	optics.trace_material.set_shader_parameter("travelled",fposmod(time*Wave.SPEED,s.wavelength*Wave.SCALE))
	var signature=[s.theta,s.d,s.wavelength,cue,u if cue in ["join","incident","exit"] else 1.,time if cue=="join" and u<=LIFT_U else 0.,s.peak.get("theta",0.)]
	if _old_frame==signature:return
	_old_frame=signature
	_batch_counts.fill(0)
	_written.clear()
	_show_crystal(frame,s,cue)
	_triangles(frame,cue,u)
	_overlay(cue,s,u,time)
	_controls(s,cue)
	for id in _words:
		if not _written.has(id):_words[id].hide()
	_lines.multimesh.visible_instance_count=_batch_counts[0]
	_tips.multimesh.visible_instance_count=_batch_counts[1]
	_pins.multimesh.visible_instance_count=_batch_counts[2]
	_ghost.multimesh.visible_instance_count=_batch_counts[3]

