extends RefCounted
## 主实验与探索任务分别保存模型姿态。相机、地面、手轮和 XR 原点始终不动。
const Travel=preload("res://interaction/Locomotion.gd")
const OVERHEAD=[1,3,4]
const MIN_FACTOR=.5
const MAX_FACTOR=4.
# 交替指着光屏和前景缩放时，防止累积深度漂移穿过面板或超出射线可达范围。
const NEAR_SCREEN=1.72
const FAR_SCREEN=6.75
# 真实光路处在 y = 1.52 的 XZ 平面，散射点 x = -1 与 −1 + 10d。
# 先将传播方向从 −Z 旋至 +X，再让示意物保留小倾角以显露晶格纵深。
const CUT_Y=1.52
const CENTERS={1:Vector3(.95,CUT_Y,-2.8),3:Vector3(-.145,CUT_Y,-1.24),4:Vector3(-.16,CUT_Y,-4.16)}
const SCALES={1:.336,3:.542,4:.516}
var site:=-1
var factor:=1.
var optics:Node3D
var cache={}
var stamp:=0
var base:=Transform3D.IDENTITY
var holder:=""
var guided
var mode:=0
var drag_origin:=Vector3.ZERO
var drag_start:=Vector3.ZERO
var drag_plane:=Plane()
var guide_base:=Transform3D.IDENTITY
var eye_height:=1.60
var overhead:bool:
	get:return site in OVERHEAD

func setup(node:Node3D):
	optics=node
	visit(0)

func visit(index:int):
	if index==site or index<0 or index>=Travel.SITES.size():return
	use_guide(0)
	release(holder)
	site=index
	factor=1.
	base=Transform3D.IDENTITY
	if overhead:
		var orientation=Basis(Vector3.RIGHT,-.25)*Basis(Vector3.UP,.074)*Basis(Vector3.BACK,-PI*.5)*Basis(Vector3.RIGHT,PI*.5)
		var rotated=orientation.scaled(Vector3.ONE*SCALES[site])
		base=Transform3D(rotated,Travel.TARGETS[site]-rotated*CENTERS[site])
	if cache.has(site):
		factor=cache[site].factor
		optics.transform=cache[site].pose
	else:optics.transform=base
	stamp+=1

func use_guide(index:int,top:=false):
	if index==mode and (not mode or guided.overhead.visible==top):return
	release(holder)
	mode=index
	optics.visible=mode==0
	guided.select_view(mode,top)
	if mode:
		# A4 的屏幕正对出射方向，A5 单独布置上方光路与下方全晶体图。
		var front=Basis.IDENTITY
		var center=Vector3(0.,eye_height+.29,-2.55)
		if top:
			# 以校准眼高呈现俯视光路，模型一进一出各自复位，不改动头显姿态。
			center=Vector3(0.,eye_height,-2.55)
		elif mode==1:
			front=Basis(Vector3.UP,deg_to_rad(8. if host.is_xr else 5.5))
			center=Vector3(-.08 if host.is_xr else 0.,eye_height-.02,-2.18 if host.is_xr else -2.1)
		elif mode==3:center=Vector3(0.,eye_height+.32,-2.48)
		guide_base=Transform3D(front,Travel.SITES[site]+front*center)
		guided.transform=guide_base
		guided.align_screen()
		factor=1.
	else:
		factor=cache[site].factor if cache.has(site) else 1.
	stamp+=1

func calibrate(eyes:float):
	var height=clampf(eyes,1.15,2.05) if is_finite(eyes) and eyes>.1 else 1.60
	var shift=Vector3.UP*(height-eye_height)
	eye_height=height
	if mode and not shift.is_zero_approx():
		guide_base.origin+=shift
		guided.position+=shift
		guided.align_screen()
		stamp+=1

func _set_pose(pose:Transform3D):
	if mode:
		guided.global_transform=pose
		guided.align_screen()
	else:
		optics.global_transform=pose
		cache[site]={"pose":optics.transform,"factor":factor}
	stamp+=1

func grab(hand:String,start:Vector3,dir:Vector3)->bool:
	if holder!="" or hand not in ["L","mouse"]:return false
	var target=hit(start,dir)
	if target==null:return false
	var model=guided if mode else optics
	holder=hand
	drag_start=target
	drag_origin=model.global_position
	drag_plane=Plane((model.global_basis.z if mode else model.global_basis.y).normalized(),target)
	return true

func drag_to(hand:String,start:Vector3,dir:Vector3):
	if holder=="" or hand!=holder or not start.is_finite() or not dir.is_finite() or dir.is_zero_approx():return null
	var point=drag_plane.intersects_ray(start,dir.normalized())
	if point==null or point.distance_to(start)>10.:return null
	var model=guided if mode else optics
	var pose:Transform3D=model.global_transform
	var delta=point-drag_start
	# 防止丢失追踪时的一帧异常射线把整组内容甩出视野。
	if delta.length()>2.7:return null
	pose.origin=drag_origin+delta
	_set_pose(pose)
	return point

func release(hand:String):
	if hand==holder:holder=""

func reset_zoom()->bool:
	release(holder)
	if mode:
		guided.transform=guide_base
		guided.align_screen()
		factor=1.
		stamp+=1
		return true
	if not overhead:return false
	cache.erase(site)
	factor=1.
	optics.transform=base
	stamp+=1
	return true

func reset_all():
	release(holder)
	cache.clear()
	factor=1.
	optics.transform=base
	if mode:
		guided.transform=guide_base
		guided.align_screen()
	stamp+=1

func zoom_center(multiplier:float)->bool:
	if not (mode or overhead):return false
	return zoom_at(Travel.SITES[site]+Vector3.UP*eye_height,Vector3.FORWARD,multiplier)

func hit(start:Vector3,dir:Vector3):
	if not start.is_finite() or not dir.is_finite() or dir.is_zero_approx():return null
	if mode:return guided.hit(start,dir.normalized())
	if not overhead:return null
	var n=optics.global_basis.y.normalized()
	var flat=Plane(n,optics.to_global(Vector3(0,CUT_Y,0)))
	var p=flat.intersects_ray(start,dir.normalized())
	if p==null or p.distance_to(start)>10.:return null
	var xz=optics.to_local(p)
	if xz.x< -6.5 or xz.x>14. or xz.z< -10. or xz.z>3.5:return null
	return p

func zoom_at(start:Vector3,dir:Vector3,multiplier:float)->bool:
	if holder!="" or not (mode or overhead) or not is_finite(multiplier) or multiplier<=0.:return false
	var next=clampf(factor*multiplier,MIN_FACTOR,MAX_FACTOR)
	if is_equal_approx(next,factor):return false
	var p=hit(start,dir)
	if p==null:return false
	var ratio=next/factor
	var world:Transform3D=guided.global_transform if mode else optics.global_transform
	# 围绕射线命中的同一个物点作相似变换，平行关系和 d sin θ 几何比例保持不变。
	world.origin=p+(world.origin-p)*ratio
	world.basis=world.basis.scaled(Vector3.ONE*ratio)
	if mode==2:
		var normal=guide_base.basis.z
		var depth=normal.dot(Travel.SITES[site]-world.origin)
		var correction=depth-clampf(depth,NEAR_SCREEN,FAR_SCREEN)
		if not is_zero_approx(correction):
			# 到达纵深边界时沿原射线平移，手柄仍指向用户选中的同一物点。
			var aim=dir.normalized()
			var projection=normal.dot(aim)
			if projection>-.1:return false
			var shift=correction/projection
			if p.distance_to(start)+shift<.20:return false
			world.origin+=aim*shift
	factor=next
	_set_pose(world)
	return true

# 几何标注也在同一个模型坐标系内。两个垂足由实时 θ 和 d 推出，不根据屏幕像素拼接。
const CYAN=Color("7ef3ff")
const PEARL=Color("eaf5ff")
const GOLD=Color("ffcd71")
const MINT=Color("84e3cd")
var rulers
var host
var guides=[]
var distance_note
var spacing_note
var d_bar
var d_edges=[]
var layer_names=[]
var tips=[]

func _caption(msg,col,size_px=.0029):
	var tag=host.label(rulers,Vector3.ZERO,msg,48,size_px,col,true)
	tag.set_meta("unit",size_px)
	tag.outline_size=11
	tag.outline_modulate=Color("071b37")
	tag.no_depth_test=true
	tag.render_priority=14
	tag.outline_render_priority=13
	return tag

func annotate(inst):
	host=inst
	rulers=host.group(optics,Vector3.ZERO,"PathConstruction")
	distance_note=_caption("",GOLD,.00317)
	spacing_note=_caption("",MINT,.00292)
	d_bar=host.line(rulers,Vector3.ZERO,Vector3.RIGHT,.009,host.mat(MINT,true))
	for e in 2:
		d_edges.append(host.line(rulers,Vector3.ZERO,Vector3.FORWARD,.008,host.mat(MINT,true)))
		layer_names.append(_caption("第 %d 层"%(e+1),[CYAN,Color("dfb9ff")][e]))
	var cone=CylinderMesh.new()
	cone.top_radius=0.
	cone.bottom_radius=1.
	cone.height=1.
	cone.radial_segments=16
	cone.rings=0
	for j in 2:
		var p=host.group(rulers,Vector3.ZERO,"Incoming" if j==0 else "Outgoing")
		var parts=[]
		for k in 13:parts.append(host.line(p,Vector3.ZERO,Vector3.RIGHT,.006,host.mat(Color("82adc5"),true)))
		var edges=[]
		for k in 2:edges.append(host.line(p,Vector3.ZERO,Vector3.RIGHT,.008,host.mat(PEARL,true)))
		var arc=[]
		for k in 14:arc.append(host.line(p,Vector3.ZERO,Vector3.RIGHT,.011,host.mat(GOLD,true)))
		var foot=host.ball(p,Vector3.ZERO,.034,host.mat(GOLD,true))
		var base=host.line(p,Vector3.ZERO,Vector3.FORWARD,.006,host.mat(MINT,true))
		guides.append({"node":p,"foot":foot,"arc":arc,"parts":parts,"edges":edges,"base":base,
			"caption":_caption("入射" if j==0 else "平行出射",PEARL,.00339),"angle":_caption("",GOLD,.00307)})
		for layer in 2:
			var tip=host.obj(rulers,Vector3.ZERO,cone,host.mat(Color("ffbf53") if j==0 else CYAN if layer==0 else Color("e8c2ff"),true))
			tips.append(tip)

func show_rulers(s,angle:float,dist:float,extra:float):
	rulers.visible=overhead
	if not overhead:return
	for label in rulers.get_children():
		if label is Label3D:label.pixel_size=label.get_meta("unit")*(1.74 if site==1 else 1.12)
	var a=Vector3(-1,CUT_Y,-2.65)
	var b=a+Vector3.RIGHT*dist
	var mid=(a+b)*.5
	var toward=Vector3.UP*.03
	var rank=0
	for j in 2:
		var info=guides[j]
		var focus=site==1 or site==j+3
		info.node.visible=focus
		info.caption.visible=focus
		info.angle.visible=site==j+3
		var sign_z=1. if j==0 else -1.
		var way=Vector3(-sin(angle),0,sign_z*cos(angle))
		var foot=b+way*extra
		var across=(a-foot).normalized()
		for i in info.parts.size():
			var q=float(i)/info.parts.size()
			host.join(info.parts[i],a.lerp(foot,q),a.lerp(foot,q+.043),.0067)
		var corner=foot+across*.118+way*.118
		host.join(info.edges[0],foot+across*.118,corner,.008)
		host.join(info.edges[1],foot+way*.118,corner,.008)
		info.foot.position=foot
		host.join(info.base,a,a+Vector3.BACK*sign_z*1.74,.0066)
		info.base.visible=site!=1
		for k in info.arc.size():
			var p0=angle*k/info.arc.size()
			var p1=angle*(k+1)/info.arc.size()
			host.join(info.arc[k],a+Vector3(-sin(p0),0,sign_z*cos(p0))*.83,a+Vector3(-sin(p1),0,sign_z*cos(p1))*.83,.011)
			info.arc[k].visible=site!=1
		info.angle.text="θ  %.2f°"%s.theta
		info.angle.position=a+Vector3(-sin(angle*.5),0,sign_z*cos(angle*.5))*1.38+toward
		info.caption.position=a+way*2.81+Vector3.LEFT*(.60 if site==1 else .52)+toward
		for layer in 2:
			var center=a if layer==0 else b
			var loc=center+way*(2.34+layer*extra*.41)
			var u=way*(-1. if j==0 else 1.)
			host.join(tips[rank],loc-u*.09,loc+u*.09,.059)
			rank+=1
	for j in 2:
		layer_names[j].visible=site==1
		layer_names[j].position=(a if j==0 else b)+Vector3(.28,.01,3.01)
	var edge_direction=-1. if site==4 else 1.
	var edge_offset=Vector3(0.,.02,edge_direction*2.22)
	host.join(d_bar,a+edge_offset,b+edge_offset,.008)
	for j in 2:
		var point=(a if j==0 else b)+edge_offset
		host.join(d_edges[j],point-Vector3.BACK*.09,point+Vector3.BACK*.09,.008)
	spacing_note.position=mid+edge_offset+Vector3(.29 if site==1 else .39,0.,edge_direction*(.32 if site==1 else .74))
	spacing_note.text="d" if site==1 else "d = %.3f nm"%s.d
	distance_note.position=b+Vector3(.70 if site==1 else .54,.07,0. if site==1 else .48*edge_direction)
	distance_note.text="ΔL = 2d sin θ" if site==1 else ("入射多走  " if site==3 else "出射多走  ")+"d sin θ = %.4f nm"%(extra*.1)
