extends SceneTree
## 使用游戏内实际操作板、支架、手轮和光路。相机模拟两眼，不能代替 PICO 真人试戴。
const Travel=preload("res://interaction/Locomotion.gd")
const Preview=preload("res://experiment/Preview.gd")
const Config=preload("res://config/Tuning.gd")
const SCENES=[["launch",0.],["ride",2.],["ride",4.18,"first-hit"],["ride",5.3,"bend"],["ride",6.25,"exit"],["ride",9.7,"last-leg"],["aligned",0.],
	["turn_ready",0.],["turn",5.35],["turn",8.75,"turn-late"],["turn_hold",.8],["look_ready",0.],["look",1.74,"far"],["look",2.7],["look",5.2,"follow"],["opposed",.5],
	["pairs_ready",0.],["pairs",6.45],["collect",1.9],["sum",0.],["restore",0.]]
const Plot=preload("res://ui/CrestPlot.gd")
const F=preload("res://scenes/CrestFrame.gd")
const SIDE=1800
const BASE=Travel.SITES[2]
var checks=0
var errors=[]
var patterns={}
var view:SubViewport
var eye:Camera3D
var board
var host
var panel
var face
var s=Preview.session()
var g
var w
var folder=""
var render=false
var eye_images=0
var samples=0
var changed=0
var occluded={}
var rows=[]
var sweep_samples=0
var min_clearance=INF

func _init():call_deferred("run")

func check(ok,msg):
	checks+=1
	if not ok:
		errors.append(msg)
		var kind=msg.left(msg.find(", ",msg.find(", ")+2)) if ", " in msg else msg
		if not patterns.has(kind):printerr("首个问题 ",msg)
		patterns[kind]=patterns.get(kind,0)+1
		

func setup():
	render=DisplayServer.get_name()!="headless"
	if OS.get_cmdline_user_args().size():folder=OS.get_cmdline_user_args()[0]
	if not folder:render=false
	if render:
		DirAccess.make_dir_recursive_absolute(folder)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	view=SubViewport.new()
	view.size=Vector2i(SIDE,SIDE)
	view.msaa_3d=Viewport.MSAA_2X
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	host=preload("res://scenes/World.tscn").instantiate()
	view.add_child(host)
	host.build(true)
	g=host.observation.guided
	w=g.crest
	eye=Camera3D.new()
	eye.fov=94.
	eye.near=.024
	eye.far=90.
	view.add_child(eye)
	eye.current=true
	board=preload("res://interaction/MovableBoard.gd").new()
	view.add_child(board)
	board.build(host)
	var ui=SubViewport.new()
	ui.size=Vector2i(720,1000)
	ui.disable_3d=true
	ui.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	view.add_child(ui)
	panel=preload("res://ui/GuidedPanel.gd").new()
	ui.add_child(panel)
	panel.nav=Travel.new()
	panel.vr=true
	panel.s=s
	var quad=QuadMesh.new()
	quad.size=Config.PANEL_SIZE
	var m=StandardMaterial3D.new()
	m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture=ui.get_texture()
	face=host.obj(host,Vector3.ZERO,quad,m)
	board.attach_console(face)
	board.show_console_stand(true)
	host.wave_world.control_panel=face
	check(Preview.prepare(s,"chain"),"未进入第四步")

func place(height:float,preset:Vector2):
	host.place(BASE,0.,height)
	board.dock_console(Transform3D(Basis(),BASE),true,height,preset.x,preset.y,s.guide.step in ["sweep","cancelled"],s.guide.step in ["restore","restored"])
	host.refresh(s,s.tour.clock)
	for _j in 3:
		host.console_tick=Time.get_ticks_msec()-115
		host.refresh(s,s.tour.clock)
	panel.invalidate()
	panel.queue_redraw()

func targets()->Dictionary:
	var front=[]
	var result={}
	if s.tour.is_overhead():
		var top=g.overhead
		check(top.is_visible_in_tree() and not w.is_visible_in_tree() and not host.detector_surface.is_visible_in_tree(),"第二幕无旧波场与前屏")
		check(top.peaks.size()==16 and top.sources.size()==16 and top.starts.size()==16,"完整的 16 条光路")
		for i in 16:
			var label=str(i+1)
			front.append(["波峰"+label,top.to_global(top.peaks[i])])
			front.append(["散射点"+label,top.to_global(top.sources[i])])
			front.append(["入射点"+label,top.to_global(top.starts[i])])
			front.append(["波尾"+label,top.to_global(Vector3(top.sources[i].x,top.TOP,0.))])
		for i in 8:front.append(["完整模型边界",top.to_global(top.BOUNDS.get_endpoint(i))])
		result["正前方"]=[front,0.,0.]
		return result
	check(not g.overhead.is_visible_in_tree(),"其他幕不出现俯视晶格")
	if host.detector_surface.visible:
		for j in 7:
			for k in 6:
				var local=Vector3((j/6.-.5)*g.SCREEN_DIMENSIONS[g.mode].x,(.5-k/5.)*g.SCREEN_DIMENSIONS[g.mode].y,0.)
				front.append(["前屏",host.detector_surface.to_global(local)])
		result["正前方"]=[front,0.,0.]
	if g.mode==3:
		var model=[]
		for path in g.paths:
			for field in ["start","point","finish"]:model.append(["外部光路",g.to_global(path[field])])
		result["上方模型"]=[model,0.,5.]
		result["操作台"]=[[["粗调",host.micro_axis.global_position],["微调",host.micro_fine_axis.global_position]],0.,-38.]
		return result
	var ring=["第二层光环",w.ring.global_position]
	result["向下看"]=[[ring,["定位",w.reference.global_position]],0.,-79.]
	if w.journey.layer==0:
		result["右方"]=[[["同发白点",w.to_global(w.first_dot)]],-75.,-31.]
		result["右方后一峰"]=[[["菱形",w.to_global(w.follower)]],-109.,-36.]
		if w.journey.incoming_view:
			result["前方第二层"]=[[["第二层散射点",w.to_global(w.sources[1])]],0.,-48.]
			if w.sources[0].z<=0.:
				result["右前方"]=[[["第一层散射点",w.to_global(w.sources[0])]],-43.,-19.]
			if w.tags.bend.visible:result["出射方向"]=[[["散射角",w.tags.bend.global_position]],-50.,-39.]
		if w.extension.visible:
			result["同一截面"]=[[ring,["后一波峰",w.to_global(w.follower)],["约一个波长",w.tags.gap.global_position]],-72.,-62.]
	else:
		var near=w.journey.contrast
		var left=[["第十层波谷",w.to_global(w.journey.section(9,true))]]
		if near:left.append_array([ring,["近波谷标注",w.tags.trough.global_position]])
		elif w.tags.ten.visible:left.append(["远处层号",w.tags.ten.global_position])
		result["左侧"]=[left,89.,-62. if near else -15.]
		if w.arrows[0][1].visible:
			result["截面"]=[[[ "第十层箭头",w.arrows[1][1].global_position],["第二层箭头",w.arrows[0][1].global_position]],89.,-62.]
	return result

func sight(name):
	for h in [1.15,1.60,2.05]:
		for preset in [Vector2(.84,-.35),Vector2(1.,0.),Vector2(1.22,.44)]:
			place(h,preset)
			var items=targets()
			var fixed=g.overhead.global_transform if s.tour.is_overhead() else w.global_transform
			for shift in [-.18,0.,.18]:
				for distance in [.058,.064,.072]:
					for sign_x in [-1.,1.]:
						for angle in items:
							var group=items[angle]
							if group[0].is_empty():continue
							eye.rotation=Vector3(deg_to_rad(group[2]),deg_to_rad(group[1]),0.)
							eye.position=BASE+Vector3(shift,h,0.)+eye.basis.x*(distance*.5*sign_x)
							var missed=[]
							var blocked=0
							for item in group[0]:
								var t=item[1]
								if not eye.is_position_in_frustum(t):missed.append(item[0])
								if board.right_stand.blocks(eye.position,t):
									var tag=name+" "+item[0]
									occluded[tag]=occluded.get(tag,0)+1
									blocked+=1
							var context=str([name,angle,h,preset,shift,distance,sign_x])
							check(blocked==0,"板架遮挡 "+str(blocked)+" "+context)
							check(missed.is_empty(),"目标越界 "+str(missed)+" "+context)
							if s.tour.is_overhead():
								var front=g.overhead.global_position-BASE-Vector3.UP*h
								check(fixed==g.overhead.global_transform and front.normalized().dot(Vector3.FORWARD)>.999 and g.overhead.global_basis.y.normalized().dot(Vector3.UP)>.99999,"俯视模型随眼高校准，镜头无需低头")
							elif g.mode==2:check(fixed==w.global_transform and absf(w.global_position.y-h)<.00001,"转头不带动身边晶面")
							else:check(not w.is_visible_in_tree() and g.bragg.is_visible_in_tree(),"复亮独立模型")
							check(s.peak.theta<s.dark.theta and not s.restored,"校准不改记录")

func grab():
	await process_frame
	await RenderingServer.frame_post_draw
	return view.get_texture().get_image()

func capture(name,yaw:=0.,pitch:=0.):
	if not render:return
	place(1.6,Vector2(1.,0.))
	for _i in 3:await process_frame
	var previous
	var disparity=0.
	for sign_x in [-1.,1.]:
		eye.rotation=Vector3(deg_to_rad(pitch),deg_to_rad(yaw),0.)
		eye.position=BASE+Vector3(0.,1.6,0.)+eye.basis.x*(sign_x*.032)
		var image=await grab()
		var suffix="-L" if sign_x<0 else "-R"
		check(image.save_jpg(folder.path_join(name+suffix+".jpg"),.97)==OK,"图片")
		eye_images+=1
		if previous:
			for y in range(325,SIDE-325,13):
				for x in range(120,SIDE-120,13):
					disparity+=absf(previous.get_pixel(x,y).g-image.get_pixel(x,y).g)
		previous=image.duplicate()
		if sign_x<0:
			image.resize(940,940,Image.INTERPOLATE_LANCZOS)
			image.save_jpg(folder.path_join(name+".jpg"),.97)
	check(disparity>6.,"缺少双眼视差 "+name)
	rows.append({"scene":name,"yaw":yaw,"pitch":pitch,"difference":disparity})

func panel_pixels(name):
	if not render:return
	for preset in [Vector2(.84,-.35),Vector2(1.,0.),Vector2(1.22,.44)]:
		place(1.60,preset)
		for sign_x in [-1.,1.]:
			eye.position=BASE+Vector3(sign_x*.032,1.6,0)
			eye.rotation=Vector3(-.09,-.96 if g.mode==2 else -.748,0.)
			await process_frame
			var shown=await grab()
			var screen_vis=host.detector_surface.visible
			g.hide()
			host.detector_surface.hide()
			var hidden=await grab()
			host.detector_surface.visible=screen_vis
			g.show()
			var diff=0
			var total=0
			for u in range(12,710,7):
				for v in range(10,992,7):
					var loc=(Vector2(u,v)/Vector2(720,1000)-Vector2(.5,.5))*Config.PANEL_SIZE
					var pixel=Vector2i(eye.unproject_position(face.to_global(Vector3(loc.x,-loc.y,0))))
					if not Rect2i(0,0,SIDE,SIDE).has_point(pixel):continue
					var d=shown.get_pixelv(pixel)-hidden.get_pixelv(pixel)
					if absf(d.r)+absf(d.g)+absf(d.b)>.045:diff+=1
					total+=1
			samples+=total
			changed+=diff
			check(total>13000 and diff==0,"模型遮挡操作板 "+str([name,preset,sign_x,diff,total]))
			var diagnostic=folder.path_join("遮挡-"+name+str(preset.x)+"-"+str(sign_x)+".jpg")
			if diff>0:shown.save_jpg(diagnostic,.96)
			elif FileAccess.file_exists(diagnostic):DirAccess.remove_absolute(diagnostic)

# 反转手轮的完整区间。用包住轮缘的实心圆柱做保守检验，连轮辐间空隙也视为遮挡。
func verify_restoration_clearance():
	place(1.6,Vector2(1.,0.))
	var prior=s.theta
	var probe=Preview.session()
	check(Preview.prepare(probe,"restore"),"测量复亮视线")
	check(probe.drive("grab","R",[0.,.15,0.]),"检查中保持手轮抓取")
	var eyes=[]
	for offset in [-.18,0.,.18]:
		for half in [.029,.032,.036]:
			for direction in [-1.,1.]:
				eyes.append(BASE+Vector3(offset+direction*half,1.6,0.))
	for n in 171:
		var theta=24.19-n*.01
		probe.adjust(theta)
		check(absf(probe.theta-theta)<1e-6,"反转手轮到达实际检查角度")
		host.refresh(probe,0.)
		var gap=INF
		var points=[]
		for i in 16:
			var px=Plot.overhead(probe,i,0.,host.detector.instants.relative)
			points.append(host.detector_surface.to_global(Vector3((px.x/1800.-.5)*1.47,(.5-px.y/960.)*.784,0.)))
		for wheel in [host.micro_axis,host.micro_fine_axis]:
			var coarse=wheel==host.micro_axis
			var radius=.195 if coarse else .075
			for from in eyes:
				var origin=wheel.to_local(from)
				for i in 16:
					var p=wheel.to_local(points[i])
					sweep_samples+=1
					if origin.z<=p.z:continue
					var front=clampf((origin.z-.035)/(origin.z-p.z),0.,1.)
					var back=clampf((origin.z+(.088 if coarse else .112))/(origin.z-p.z),0.,1.)
					if front>=back:continue
					var a=origin.lerp(p,front)
					var b=origin.lerp(p,back)
					var nearest=Geometry2D.get_closest_point_to_segment(Vector2.ZERO,Vector2(a.x,a.y),Vector2(b.x,b.y))
					gap=minf(gap,nearest.length()-radius)
		min_clearance=minf(min_clearance,gap)
		check(gap>.018,"波峰与轮缘至少保留 18 mm 径向净距 "+str([theta,gap]))
	check(s.theta==prior and sweep_samples==171*18*2*16,"原始角度与复亮视线覆盖")
	host.refresh(s,s.tour.clock)

func run():
	setup()
	await process_frame
	for spec in SCENES:
		var cue=spec[0]
		var name=spec[2] if spec.size()>2 else cue
		if cue=="restore":check(s.begin_restore(),"从汇总进入复亮")
		else:s.tour.set_cue(s,cue)
		s.tour.tick(s,spec[1])
		sight(name)
		await capture(name,0.,-16. if cue in ["restore","launch","ride"] else 0.)
		if cue in ["launch","ride","aligned"]:await capture(name+"-right",-67.,-54.)
		if name=="bend":await capture("scatter",-28.,-71.)
		if name in ["far","look"]:await capture(name+"-left",85.,-13.)
		if name in ["follow","opposed","sum"]:await capture(name+"-left",89.,-53.)
		if name=="restore":await capture("controls",0.,-38.)
		if name in ["launch","ride","turn","look","pairs","restore"]:await panel_pixels(name)
	verify_restoration_clearance()
	var result={"method":"Godot dual cameras, no XR compositor or headset","checks":checks,
		"restoreSweep":{"degrees":[22.49,24.19],"angles":171,"rayPairs":sweep_samples,"minClearanceMM":1000.*min_clearance},
		"failures":errors.size(),"examples":errors.slice(0,15),"eye_images":eye_images,
		"ipd_mm":[58,64,72],"head_height_m":[1.15,1.6,2.05],"head_offset_m":[-.18,0.,.18],
		"hidden_by_panel":occluded,"panel_samples":samples,"panel_changed":changed,"frames":rows}
	if render:FileAccess.open(folder.path_join("四幕双眼.json"),FileAccess.WRITE).store_string(JSON.stringify(result,"  "))
	result.erase("frames")
	result.erase("examples")
	print(JSON.stringify(result))
	view.queue_free()
	await process_frame
	quit(int(not errors.is_empty()))
