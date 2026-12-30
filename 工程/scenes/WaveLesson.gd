extends Node3D
## 实体几何与透明底板按 1200 × 492 的局部标尺对齐。波形、箭头与射线共用此坐标。
const Wave=preload("res://physics/WaveFrame.gd")
const CYAN=Color("62ecff")
const VIOLET=Color("d4a4ff")
const GOLD=Color("ffcd70")
const GREEN=Color("68f7cf")
const SECOND=Color("c7abff")
const PX=1.9/1200.
const RANGE=Vector2(78.,844.)
const ZERO_Y=239.
const SCALE_PX=66.
var host
var bars=[]
var stems=[]
var pieces=[]
var heads=[]
var tips=[]
var sum_ring
var sum_end
var elbow
var cursor_pos=-1.
var geometry=[]
var segments=[]
var last_count=2
var bloom_at=-1000
var arrow_pool
var cone=CylinderMesh.new()
var last_stamp=[]
var unit_pixels=0.
var old_count=-1
var lap_size:=0
var current={}

static func at(x:float,y:float,z=.028)->Vector3:
	return Vector3((x-600.)*PX,(246.-y)*PX,z)

func build(inst):
	host=inst
	cone.top_radius=0
	cone.bottom_radius=1
	cone.height=1
	cone.radial_segments=12
	cone.rings=0
	for c in [CYAN,VIOLET,GOLD]:
		var m=host.mat(c,true)
		bars.append([host.cyl(self,Vector3.ZERO,.007,1,m,"y",12),host.ball(self,Vector3.ZERO,.014,m)])
	elbow=host.cyl(self,Vector3.ZERO,.003,1,host.mat(GOLD,true),"y",8)
	sum_ring=host.light_ring(self,Vector3.ZERO,.018,.0029)
	sum_end=host.ball(self,Vector3.ZERO,.007,host.mat(GOLD,true))
	for o in [elbow,sum_ring,sum_end]:o.hide()
	arrow_pool=host.group(self,Vector3.ZERO,"Phasors")
	for i in 33:
		var m=host.mat(GOLD if i==32 else GREEN,true)
		stems.append(host.cyl(arrow_pool,Vector3.ZERO,.006,1,m,"y",10))
		pieces.append(host.cyl(arrow_pool,Vector3.ZERO,.006,1,m,"y",10))
		heads.append(host.obj(arrow_pool,Vector3.ZERO,cone,m))
		tips.append(host.ball(arrow_pool,Vector3.ZERO,.005,m))
		for o in [stems[i],pieces[i],heads[i],tips[i]]:o.visible=false

func ray_local(from:Vector3,dir:Vector3,z:=0.):
	var n=global_basis.z.normalized()
	var hit=Plane(n,to_global(Vector3(0,0,z))).intersects_ray(from,dir)
	if hit==null:return null
	var p=to_local(hit)
	return Vector2(600.+p.x/PX,246.-p.y/PX)

func hit_arrow(from:Vector3,dir:Vector3)->int:
	if not arrow_pool.visible or not is_visible_in_tree():return 0
	var best=17.
	var selected=0
	# 每个深度仅投影一次。重合的第二圈通过细虚线、更靠前的深度和层编号区分。
	var planes={}
	for segment in segments:
		if not planes.has(segment[3]):planes[segment[3]]=ray_local(from,dir,segment[3])
		var p=planes[segment[3]]
		if p==null:continue
		var d=Geometry2D.get_closest_point_to_segment(p,segment[0],segment[1]).distance_to(p)
		if d<best:
			selected=segment[2]
			best=d
	return selected

func hide_one(i):
	for o in [stems[i],pieces[i],heads[i],tips[i]]:o.hide()

func draw_one(i,a,b,c,gap=false,hot=false,z=.038):
	var v=b-a
	var l=v.length()
	if l<.35:
		hide_one(i)
		return
	var tail=at(a.x,a.y,z)
	var tip=at(b.x,b.y,z)
	var mat=host.mat(c,true)
	for o in [stems[i],pieces[i],heads[i],tips[i]]:o.material_override=mat
	var shaft=tip-tail
	var unit=shaft.normalized()
	var head_len=minf(.028,shaft.length()*.36)
	var foot=tip-unit*head_len
	var width=minf(.009 if hot else .0047 if i==32 else .0042 if gap else .006,shaft.length()*.095)
	# 第二圈使用断线以区别第一圈。索引 32 是总相量，绝不分段。
	gap=gap and i!=32
	var last=tail.lerp(foot,.34) if gap else foot
	host.join(stems[i],tail,last,width)
	pieces[i].visible=gap
	if gap:host.join(pieces[i],tail.lerp(foot,.66),foot,width)
	host.join(heads[i],foot,tip,minf(head_len*.47,width*3.1))
	tips[i].position=tail
	tips[i].scale=Vector3.ONE*width*1.25
	tips[i].visible=true

func plot_chain(s,f):
	segments.clear()
	geometry.clear()
	var split=s.split_loops and s.n==16
	var chain=f.chain
	# 若前半组已经闭合，两圈在图上重合。也覆盖 32 层试样在第二暗点的情形。
	lap_size=0
	var half=s.n>>1
	if split or (s.stage=="inside_task" and s.tasks.dark_index==1):lap_size=8
	elif s.k>half and absf(absf(f.relative)*half-TAU)<.09:lap_size=half
	var rect=Rect2(Vector2.ZERO,Vector2.ZERO)
	for j in chain.size():
		var group=8 if split and j>8 else 0
		var v=Vector2(chain[j][0]-chain[group][0],chain[group][1]-chain[j][1])
		rect=rect.expand(v)
		geometry.append(v)
	var scale_px=minf(128.,minf((310. if split else 628.)/maxf(rect.size.x,1.),242./maxf(rect.size.y,1.)))
	unit_pixels=scale_px
	var origin=Vector2(208 if split else 367,234)-rect.get_center()*scale_px
	for i in 32:
		if i>=s.k:
			if i<old_count:hide_one(i)
			continue
		var second=split and i>=8
		var lap_two=lap_size>0 and i>=lap_size
		var offset=Vector2(349.,0.) if second else Vector2.ZERO
		var a=origin+offset+(Vector2.ZERO if i==8 and second else geometry[i])*scale_px
		var b=origin+offset+geometry[i+1]*scale_px
		var hot=s.hover==i+1 or (i==s.k-1 and Time.get_ticks_msec()-bloom_at<330)
		var col=Color.WHITE if hot else CYAN if i==0 else SECOND if lap_two else VIOLET if i+1==s.other_layer else GREEN
		var z=.032 if lap_two else .017
		draw_one(i,a,b,col,lap_two,hot,z)
		segments.append([a,b,i+1,z])
	sum_ring.visible=not split
	sum_end.visible=not split
	if split:hide_one(32)
	else:
		var endpoint=origin+geometry[-1]*scale_px
		draw_one(32,origin,endpoint,GOLD,false,false,.05)
		sum_ring.position=at(origin.x,origin.y,.053)
		sum_end.position=at(endpoint.x,endpoint.y,.053)
		sum_ring.scale=Vector3.ONE*(1.21 if f.amp<.25 else .82)
	old_count=s.k

func present(s,time:float,dist:float):
	current=Wave.measure(s,time,dist)
	var f=current
	var show_sum=s.lesson=="chain"
	arrow_pool.visible=show_sum
	cursor_pos=s.time_cursor if s.time_cursor>=0. and s.frozen else f.u
	var x=lerpf(RANGE.x,RANGE.y,cursor_pos)
	var starts=[0.,f.a,0.]
	var values=[f.a,f.sum,f.sum]
	# 紫色从青色端点接续，反向时用较细的紫色保留青色边缘。金色一列从零出发。
	for j in 3:
		var bar=bars[j]
		bar[0].visible=not show_sum
		bar[1].visible=not show_sum
		if not show_sum:
			var px=x+(23. if j==2 else 0.)
			var z=[.012,.026,.018][j]
			var p=at(px,ZERO_Y-starts[j]*SCALE_PX,z)
			var q=at(px,ZERO_Y-values[j]*SCALE_PX,z)
			host.join(bar[0],p,q,[.013,.006,.008][j])
			bar[1].position=q
			bar[1].scale=Vector3.ONE*[.015,.009,.012][j]
	elbow.visible=not show_sum
	if not show_sum:
		sum_ring.hide()
		sum_end.hide()
		host.join(elbow,bars[1][1].position,bars[2][1].position,.0024)
		last_stamp=[]
		if not segments.is_empty():segments.clear()
	if s.k>last_count:bloom_at=Time.get_ticks_msec()
	last_count=s.k
	if show_sum:update_chain(s)

func update_chain(s):
	var stamp=[s.theta,s.d,s.n,s.wavelength,s.k,s.hover,s.other_layer,s.split_loops,s.stage,s.tasks.dark_index,Time.get_ticks_msec()-bloom_at<330]
	if last_stamp!=stamp:
		plot_chain(s,current)
		last_stamp=stamp
