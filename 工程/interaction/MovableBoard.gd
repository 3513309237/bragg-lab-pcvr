extends Node3D
## 圆柱面中心来自观察位，和头部追踪、瞬时落脚点无关。局部 X 为横向。
const Config=preload("res://config/Tuning.gd")
const Canvas=preload("res://ui/DisplayBoard.gd")
const Stand=preload("res://interaction/ScreenStand.gd")
const Travel=preload("res://interaction/Locomotion.gd")
var stand=Stand.new()
var right_stand
var console
var host
var head_floor:Callable
var eye_height=Config.EYE_HEIGHT
var in_crystal=false
var manual={}
const LAB_SITES=["lab","task","result"]
var desktop=false
var radius=Config.BOARD_RADIUS
var holder=""
var handle
var canvas
var viewport
var surface
var anchor=Transform3D.IDENTITY
var key=""
var layouts={}
var saved_point=Vector2.ZERO
var saved_layout=Vector2.ZERO
var enabled=true
var folded=false
var last_rev=-1
var last_time=-1
var active=false
var micro=false
var dimensions=Vector2(1.03,.584)
var grip_local=false
var initial_hit=Vector3.ZERO
var changes=0
var cached_session

func build(inst):
	host=inst
	add_child(stand)
	stand.build(inst)
	viewport=SubViewport.new()
	viewport.name="DisplayTexture"
	viewport.size=Vector2i(1200,680)
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	viewport.transparent_bg=true
	viewport.disable_3d=true
	add_child(viewport)
	canvas=Canvas.new()
	viewport.add_child(canvas)
	var mesh=QuadMesh.new()
	mesh.size=dimensions
	var m=StandardMaterial3D.new()
	m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture=viewport.get_texture()
	m.no_depth_test=false
	surface=inst.obj(self,Vector3.ZERO,mesh,m)
	surface.name="ObservationCard"
	handle=inst.box(self,Vector3(0,dimensions.y*.5+.012,.016),Vector3(.25,.022,.028),inst.mat(Color("5de8c9"),true).duplicate())
	handle.name="GrabHandle"
	handle.material_override.no_depth_test=false
	hide()

func attach_console(screen:MeshInstance3D):
	console=screen
	console.material_override.cull_mode=BaseMaterial3D.CULL_BACK
	right_stand=Stand.new()
	screen.add_child(right_stand)
	right_stand.build(host)
	right_stand.hide()

func show_console_stand(enabled_now:bool):
	if right_stand:right_stand.visible=enabled_now

func dock_console(frame:Transform3D,crystal:bool,eyes:float,reach:float,tilt:float,immersed:=false,restoring:=false):
	in_crystal=crystal
	var calibrated=clampf(eyes,1.15,2.05) if eyes>.1 else Config.EYE_HEIGHT
	if not is_equal_approx(eye_height,calibrated):
		eye_height=calibrated
		for tag in LAB_SITES+["unload"]:
			if not manual.has(tag):layouts.erase(tag)
		if key and not layouts.has(key):
			layouts[key]=defaults()
			apply_layout()
	if not console:return
	var offset=Config.PANEL_OFFSET if crystal else Config.LAB_PANEL_OFFSET
	var yaw=Config.PANEL_YAW if crystal else Config.LAB_PANEL_YAW
	if immersed:
		offset=Vector3(1.12,1.64,-.78)
		yaw=-.962
	elif restoring:
		# 复亮时对准比上方两层晶面更靠右的位置，保留侧移和屏幕俯仰的余量。
		offset=Vector3(.942,1.48,-1.016)
		yaw=-.748
	var pitch=clampf(tilt,-.35,.44)
	var basis_y=Basis(Vector3.UP,yaw)
	var orientation=basis_y*Basis(Vector3.RIGHT,pitch)
	offset.y=eye_height+(offset.y-Config.EYE_HEIGHT)
	offset.x*=clampf(reach,.84,1.22)
	offset.z*=clampf(reach,.84,1.22)
	var half=Config.PANEL_SIZE*.5+Vector2.ONE*Stand.RIM
	if crystal:
		# 右侧屏幕距复亮轮导轨外沿至少 3 cm，含最低眼高、最近档和两端俯仰。
		var inward=absf(orientation.x.x)*half.x+absf(orientation.y.x)*half.y
		offset.x=maxf(offset.x,.47+inward)
	else:
		# 保护门最前缘、手轮和柜脚。屏幕内下角随俯仰向仪器接近，故以完整屏壳限位。
		var depth=absf(orientation.x.z)*half.x+absf(orientation.y.z)*half.y+orientation.z.z*.038
		offset.z=maxf(offset.z,-.36+depth-frame.origin.z)
		offset.x=maxf(offset.x,.605)
	console.transform=frame*Transform3D(orientation,offset)
	right_stand.fit(Config.PANEL_SIZE)
	# 跟随波峰时没有地面。保留屏框，收起会从光路中穿过的落地立柱。
	right_stand.column.visible=not immersed

func clear_foot(point:Vector3)->bool:
	if console and console.visible and not Stand.clear_foot(point,console.global_transform,Config.PANEL_SIZE):return false
	return not visible or Stand.clear_foot(point,global_transform,dimensions)

func can_deploy(point:Vector3,reset:bool)->bool:
	return Stand.clear_foot(point,proposed_pose(reset),panel_size())

func blocks_ray(start:Vector3,dir:Vector3,distance:=10.)->bool:
	var end=start+dir*distance
	return stand.blocks(start,end) or (right_stand!=null and right_stand.blocks(start,end))

func behind_machine(start:Vector3,end:Vector3)->bool:
	if in_crystal:return false
	# 使用实物外壳而非含人体余量的禁行区，避免手伸向面板时提前截断射线。
	if AABB(Vector3(-1.02,0.,-1.98),Vector3(2.04,2.14,1.415)).intersects_segment(start,end)!=null:return true
	for i in range(1,Travel.OBJECTS.size()):
		if Travel.OBJECTS[i].intersects_segment(start,end)!=null:return true
	return false

func console_clear(start:Vector3,point:Vector3)->bool:
	return console!=null and console.global_basis.z.dot(start-point)>.0001 and not stand.blocks(start,point) and not behind_machine(start,point)

func target_clear(start:Vector3,dir:Vector3,palm=null)->bool:
	if not cached_session:return true
	var bay=host.bay
	var pick=bay._closest(cached_session,start,dir,palm)
	if pick.is_empty():return false
	var target=bay.to_global(pick.where)
	if pick.direct:return not blocks_ray(palm,palm.direction_to(target),palm.distance_to(target))
	return not blocks_ray(start,dir,maxf(0.,(target-start).dot(dir)))

func set_site(site:String,frame:Transform3D):
	if site==key and frame.is_equal_approx(anchor):return
	if layouts.is_empty():manual.clear()
	release(holder)
	anchor=frame
	key=site
	micro=key.begins_with("micro")
	in_crystal=micro
	radius=Config.BOARD_RADIUS if micro else .922 if desktop else .844
	if not layouts.has(key):layouts[key]=defaults()
	apply_layout()
	last_rev=-1

func defaults()->Vector2:
	if key=="unload":
		return Vector2(deg_to_rad(-59.),1.54) if desktop else Vector2(deg_to_rad(-63.),eye_height-.12)
	if micro:
		# 共同光屏、入射与出射位为层编号和额外光程留白。只在首次进入或手动复位时采用。
		if key.right(1) in ["2","3","4"]:return Vector2(deg_to_rad(-4.),.90)
		return Vector2(deg_to_rad(-5.),1.055)
	return Vector2(deg_to_rad(-57.),1.52) if desktop else Vector2(deg_to_rad(-51.75),eye_height-.12)

func reset_layout():
	release(holder)
	manual.erase(key)
	layouts[key]=defaults()
	folded=false
	apply_layout()

func panel_width()->float:
	return 1.03 if micro else .68 if desktop else .59

func panel_size()->Vector2:
	var w=panel_width()
	return Vector2(w,w*(.21 if micro else 680./1200.))

func right_limit()->float:
	if key=="unload":return deg_to_rad(-58. if desktop else -62.)
	return deg_to_rad(-7. if micro else -56. if desktop else -51.5)

func bounded_layout(a:Vector2)->Vector2:
	a.x=clampf(a.x,deg_to_rad(-79. if micro else -65.),right_limit())
	a.y=clampf(a.y,.87 if micro else 1.00,2.21 if micro else 1.98)
	if desktop and key=="unload":a.y=clampf(a.y,1.51,1.66)
	return a

func layout_pose(a:Vector2)->Transform3D:
	var orbit=Basis(Vector3.UP,-a.x)
	var yaw=orbit if micro else Basis(Vector3.UP,.24 if desktop else .39)
	# 退样时看板稍向外转，让屏幕内沿避开样品 X 的归还位置。
	if key=="unload" and not desktop:yaw=Basis(Vector3.UP,1.02)
	var center=orbit*Vector3(0,a.y,-radius)
	if not micro:
		# 立柱和框体始终在手轮、样品架前方，即使缩短工作距离也不会进入机柜。
		center.z=maxf(center.z,-.33+sin(yaw.get_euler().y)*(panel_width()*.5+Stand.RIM)+.038-anchor.origin.z)
	return anchor*Transform3D(yaw,center)

func proposed_pose(reset:bool)->Transform3D:
	var a=defaults() if reset else layouts[key]
	var local=layout_pose(bounded_layout(a))
	var parent=get_parent_node_3d()
	# 桌面版直接挂在 SubViewport，头显版挂在世界节点。
	return parent.global_transform*local if parent else local

func apply_layout():
	layouts[key]=bounded_layout(layouts[key])
	# 经过晶体空间再回实验室时，任务、读数和报告也沿用同一台显示器。
	if key in LAB_SITES:
		for tag in LAB_SITES:
			layouts[tag]=layouts[key]
			if manual.has(key):manual[tag]=true
			else:manual.erase(tag)
	transform=layout_pose(layouts[key])
	dimensions=panel_size()
	surface.mesh.size=dimensions
	handle.position.y=dimensions.y*.5+.012
	stand.fit(dimensions)

func move_to(angle:float,height:float):
	if not is_finite(angle+height):return
	var next=bounded_layout(Vector2(angle,height))
	if head_floor.is_valid() and not Stand.clear_foot(head_floor.call(),layout_pose(next),dimensions):return
	layouts[key]=next
	manual[key]=true
	apply_layout()
	changes+=1

# 图谱操作使用显示区域，保留原有顶部与边框的独立移动判定。
func plot_hit(start:Vector3,dir:Vector3)->Dictionary:
	if not visible or folded or micro or not start.is_finite() or not dir.is_finite():return {}
	var normal=global_basis.z.normalized()
	if normal.dot(dir)>=-.0001:return {}
	var pt=Plane(normal,global_position).intersects_ray(start,dir)
	if pt==null or pt.distance_to(start)>8.:return {}
	var q=to_local(pt)
	var pixel=(Vector2(q.x,-q.y)/dimensions+Vector2(.5,.5))*Vector2(1200.,680.)
	if not Rect2(0,0,1200,680).has_point(pixel):return {}
	if (right_stand and right_stand.blocks(start,pt)) or behind_machine(start,pt):return {}
	return {"pos":pt,"pixel":pixel}

func intersection(start:Vector3,dir:Vector3):
	var n=global_basis.z
	if n.dot(dir)>=-.0001:return null
	var pt=Plane(n,global_position).intersects_ray(start,dir)
	if pt==null:return null
	var local=to_local(pt)
	if absf(local.x)>dimensions.x*.5+.041 or absf(local.y)>dimensions.y*.5+.054:return null
	if (right_stand and right_stand.blocks(start,pt)) or behind_machine(start,pt):return null
	var top=absf(local.y-dimensions.y*.5)<.061
	if top or absf(local.x)>dimensions.x*.5-.038 or local.y<-.5*dimensions.y+.036:return pt
	return null

func polar_at(start:Vector3,dir:Vector3,grip=null):
	var flat=anchor.affine_inverse()
	var o=flat*start
	var d=flat.basis*dir
	var r=Vector2(o.x,o.z)
	var v=Vector2(d.x,d.z)
	var vv=v.length_squared()
	var point=null
	if grip_local and grip!=null:
		point=flat*grip
	elif vv>.000001:
		var b=r.dot(v)
		var disc=b*b-vv*(r.length_squared()-radius*radius)
		if disc>=0.:
			for signum in [-1.,1.]:
				var t=(-b+signum*sqrt(disc))/vv
				if t<0.:continue
				var p=o+d*t
				if p.z<.01:
					point=p
					break
	if point==null:
		var p=Plane(global_basis.z,global_position).intersects_ray(start,dir)
		if p==null:return null
		point=flat*p
	return Vector2(atan2(point.x,-point.z),point.y)

func grab(hand:String,start:Vector3,dir:Vector3,grip=null)->bool:
	if not visible or holder or not hand:return false
	grip_local=grip!=null and grip.distance_to(handle.global_position)<.104
	if not grip_local and intersection(start,dir)==null:return false
	var hit=polar_at(start,dir,grip)
	if hit==null:return false
	holder=hand
	saved_point=hit
	saved_layout=layouts[key]
	handle.material_override.albedo_color=Color("ffcb78")
	return true

func drag_to(hand:String,start:Vector3,dir:Vector3,grip=null):
	if not holder or holder!=hand:return
	var hit=polar_at(start,dir,grip)
	if hit==null:return
	var shift=hit-saved_point
	move_to(saved_layout.x+wrapf(shift.x,-PI,PI),saved_layout.y+shift.y)

func release(hand:String):
	if holder and holder==hand:
		holder=""
		grip_local=false
		handle.material_override.albedo_color=Color("5de8c9")

func present(s,clock:float,allowed:bool):
	var short=s.microscopic
	var display=allowed and not folded and s.guide.step not in ["front","safety","flight","select","pick","open","load","close","power","unlock","remove","return","empty"]
	if s.stage=="powder":
		display=allowed and not folded and s.powder.phase not in ["intro","load"]
	if s.stage=="bragg_task" or (s.stage=="micro" and s.guide.active and s.point in [1,2]):display=false
	if s!=cached_session:last_rev=-1
	cached_session=s
	if not display:
		release(holder)
		visible=false
		return
	if not visible:
		last_rev=-1
		visible=true
	var now=Time.get_ticks_msec()
	if last_rev==s.revision and (not short or s.frozen or now-last_time<70):return
	last_time=now
	last_rev=s.revision
	var height=252 if short else 680
	if viewport.size.y!=height:
		viewport.size=Vector2i(1200,height)
		canvas.size=viewport.size
	canvas.vr=not desktop
	canvas.s=s
	canvas.clock=clock
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	canvas.queue_redraw()
