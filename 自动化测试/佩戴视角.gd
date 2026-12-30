extends "res://LocalStereoBase.gd"
## 在独立工程副本内将 godot-stereo.gd 复制为 LocalStereoBase.gd，并禁用 OpenXR。
## --xr-mode off --script <本文件> -- <输出目录> --simulate --simulated-stereo
## 只检查默认站位的静态投影。真实贴图先存档，之后用纯色材质测同一深度缓冲中的遮挡。
const Preview=preload("res://experiment/Preview.gd")
var head_pose=Transform3D(Basis.IDENTITY,Vector3.UP*1.60)
const VIEWS=[
	["01-开门","load","open"],["02-测量","vertical","peak"],["03-两列波","pair","path"],
	["04-拼出方程","overview","path"],["05-波长拉伸","overview","path","lambda_hold"],
	["06-同时出发与重新对齐","chain","sweep","aligned"],["07-半程相消","chain","sweep","turn"],
	["08-第二层与第十层","chain","sweep","opposed"],["09-八组合成","chain","cancelled","sum"],
	["10-手动复亮","restore","restore"],["11-实验一小结","closing","interlude",0],
	["12-实验一原理","closing","interlude",1],["13-装入石英","powder","open",0],
	["14-石英扫描","powder","powder",0],["15-方解石扫描","powder","powder",1],
	["16-样品 X 扫描","powder","powder",2],["17-三谱对照","match","powder","compare"],
	["18-独立判断","match","powder","answer"],["19-鉴别证据","match","powder","evidence"],
	["20-双实验报告","report","report"]]
var report=[]
var cameras=[]

func run():
	var args=OS.get_cmdline_user_args()
	var runtime=XRServer.find_interface("OpenXR")
	if args.is_empty() or not args.has("--simulate") or not args.has("--simulated-stereo") or XRServer.primary_interface or (runtime and runtime.is_initialized()) or ProjectSettings.get_setting("xr/openxr/enabled") or not RenderingServer.get_rendering_device():
		printerr("需要禁用 OpenXR 的独立副本和图形渲染设备")
		quit(2)
		return
	output=args[0]
	for arg in args:
		if arg.begins_with("--eye-height="):head_pose.origin.y=arg.get_slice("=",1).to_float()
		if arg.begins_with("--ipd-mm="):sim.ipd=arg.get_slice("=",1).to_float()/1000.
	check(head_pose.origin.y>=1.15 and head_pose.origin.y<=2.05 and sim.ipd>=.055 and sim.ipd<=.075,"眼高及瞳距有效")
	DirAccess.make_dir_recursive_absolute(output)
	# 只绘制两台独立的单眼相机，根窗口不接收任何多视图帧。
	root.disable_3d=true
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	XRServer.add_interface(sim)
	XRServer.primary_interface=sim
	head.name="head"
	head.type=XRServer.TRACKER_HEAD
	XRServer.add_tracker(head)
	pose(head_pose)
	await frames()
	game=LabScene.new()
	root.add_child(game)
	root.use_xr=false
	game.camera.current=false
	for i in 2:
		var vp=SubViewport.new()
		vp.size=Vector2i(sim.sz,sim.sz)
		vp.msaa_3d=root.msaa_3d
		vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
		root.add_child(vp)
		var eye=Camera3D.new()
		eye.near=game.camera.near
		eye.far=game.camera.far
		eye.fov=94.
		vp.add_child(eye)
		eye.current=true
		cameras.append(eye)
	game.set_process(false)
	game.set_process_input(false)
	sim.session_begun.emit()
	sim.session_focussed.emit()
	await frames()
	game.update_origin()
	check(game.in_vr and game.head_tracking and not game.calibration.persist and game.confirm_orientation(),"仅模拟追踪，完成正前方校准")
	for scene in VIEWS:
		await view(scene)
	var stats={"source":"模拟双眼静态视图，使用 V1.8.1 正式场景及屏幕材质，未连接头显","projection":"两台平行虚拟相机，共用正式运行场景和模拟追踪姿态","systemXR":false,
		"heightM":head_pose.origin.y,"ipdMM":sim.ipd*1000.,"squareFovDeg":94.,"pixelsPerSide":sim.sz,
		"engine":Engine.get_version_info().string,"gpu":game.gpu_name,"checks":tests.size(),
		"failed":errors,"cases":report,"capturedPairs":sim.rendered,"eyeCounts":sim.eye_count}
	var f=FileAccess.open(output.path_join("双眼结果.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(stats,"  ",true,true))
	f.close()
	print("视角检查 ",tests.size()," 项，失败 ",errors.size())
	root.use_xr=false
	game.queue_free()
	await frames(4)
	XRServer.remove_tracker(head)
	XRServer.primary_interface=null
	XRServer.remove_interface(sim)
	quit(0 if errors.is_empty() else 1)

func view(scene):
	var s=Preview.session()
	check(Preview.prepare(s,scene[1]),"生成静态测量样例 "+scene[0])
	if scene[1]=="closing":
		check(Preview._close_example(s) and not s.study.unlocked(),"关机归还后仅显示实验一小结")
		if scene[3]==1:check(s.guide.next_summary(s),"翻到第二页小结")
		check(s.guide.summary_page==scene[3],"小结页码")
	if scene[1]=="overview" and scene.size()>3:
		s.tour.set_cue(s,scene[3])
		check(s.theta==s.peak.theta,"对照本次实测角度")
	if scene[1]=="chain":
		check(s.tour.cue=="launch" and s.tour.act(s,"nextCue"),"跟随第二层入射")
		s.advance_sweep(11.)
		check(s.tour.cue=="aligned","到达观察截面并认出后一波峰")
		if scene[3]!="aligned":
			check(s.tour.act(s,"nextCue") and s.tour.act(s,"nextCue"),"从对齐进入转角")
			s.advance_sweep(5.5)
			check(s.tour.cue=="turn" and absf(s.sweep_fraction-.5)<1e-5,"半程相消")
		if scene[3] in ["sum","opposed"]:
			s.advance_sweep(5.5)
			check(s.tour.act(s,"nextCue") and s.tour.act(s,"nextCue"),"开始两波对比")
			s.advance_sweep(8.3)
		if scene[3]=="sum":
			check(s.tour.act(s,"nextCue") and s.tour.act(s,"nextCue"),"开始八组合成")
			s.advance_sweep(10.4)
		check(s.tour.cue==scene[3],"完整晶体阶段 "+scene[3])
	if scene[1]=="powder":
		var p=s.powder
		check(s.guide.powder_action(s,"powderStart"),"开始三轮装样")
		if scene[2]=="powder":
			for j in scene[3]+1:
				check(p.round_index==j and s.safety.prepare_example(p.rack_id()),"依次装入 "+p.sample_name())
				s.guide.poll(s)
				check(p.phase=="scanning","开机即扫 "+s.sample)
				if j<scene[3]:
					s.advance_powder(p.SCAN_SECONDS)
					check(Preview._close_example(s),"关机归架并准备下一份样品")
			s.advance_powder(6.)
			check(p.phase=="scanning" and p.arm>29.41 and p.scans.size()==scene[3],"扫描 6 秒 "+s.sample)
	if scene[1]=="match":
		if scene[3]!="compare":check(s.guide.powder_action(s,"powderContinue"),"进入独立判断")
		if scene[3]=="evidence":
			for id in ["powderQuartz","powderCalcite","powderSubmit"]:check(s.guide.powder_action(s,id),"鉴别 "+id)
		check(s.powder.phase==scene[3] and s.powder.scans.size()==3 and not s.study.unlocked(),"完整三谱对照 "+scene[3])
	if scene[1]=="report":check(s.study.unlocked() and s.guide.finished,"实验二结束后才有最终报告")
	if scene[1]=="restore":s.adjust(22.91,"wheel")
	if scene[1]=="vertical":s.adjust(22.64,"wheel")
	s.preview_mode=false
	s.revision+=1
	pose(head_pose)
	await frames()
	game.lab=s
	game.panel.s=s
	game.panel.menu=""
	game.wave_time=1.50
	game.sync()
	game.panel.invalidate()
	# 静态相机没有手柄输入。后台镜像窗口若失焦，会在最后一帧重新挂起面板刷新。
	# 等真实绘制提交后再取图，不能把正在等待绘制的上一个画面当成本次视角。
	for j in 24:
		if not game.focused and sim.focused:game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		game.instrument.console_tick=Time.get_ticks_msec()-110
		game.refresh()
		await frames()
		if j>=3 and game.panel.last==s.revision and not game.panel.pending:break
	check(s.guide.step==scene[2] and game.panel.last==s.revision and not game.panel.pending,"实际页面 "+scene[0]+" "+s.guide.step+" rev="+str([game.panel.last,s.revision,game.panel.pending]))
	check(game.board.visible==(scene[2] in ["peak","interlude","powder","report"]),"左板显隐 "+scene[0])
	check(game.vr_screen.visible and game.board.right_stand.is_visible_in_tree() and not game.vr_screen.material_override.no_depth_test,"右板及深度测试 "+scene[0])
	var surfaces={"右板":game.vr_screen}
	if game.board.visible:surfaces["左板"]=game.board.surface
	if s.microscopic:
		check(game.instrument.detector_surface.is_visible_in_tree()!=s.tour.is_overhead(),"仅俯视模型取代前屏 "+scene[0])
		if not s.tour.is_overhead():surfaces["光屏"]=game.instrument.detector_surface
	check(absf(game.camera.global_position.y-head_pose.origin.y)<.0001 and absf(game.board.eye_height-head_pose.origin.y)<.0001,"校准眼高和支架 "+scene[0])
	var record={"sample":s.sample,"summaryPage":s.guide.summary_page,"phase":s.powder.phase if s.stage=="powder" else s.tour.cue,"name":scene[0],"step":s.guide.step,"site":s.point,"theta":s.theta,"intensity":s.signal_value,"origin":str(game.camera.global_transform),"views":[]}
	record["panelDepthM"]=-(game.recall_frame.affine_inverse()*game.vr_screen.global_position).z
	report.append(record)
	check_hardware(record)
	await snap(record,"正视",surfaces)
	if s.microscopic:
		var guided=game.instrument.observation.guided
		if guided.mode==1:
			pose(Transform3D(Basis(Vector3.UP,deg_to_rad(-3.)),head_pose.origin))
			await frames()
			await snap(record,"右转3度",surfaces)
		elif guided.mode==2 and s.tour.is_overhead():
			check(guided.overhead.is_visible_in_tree() and not guided.crest.is_visible_in_tree(),"第二幕正视俯视光路")
			check(record.crestCoverage.size()==2,"双眼均可平视全部 16 层")
		elif guided.mode==2:
			var left=guided.crest.journey.layer==9
			var direction=Vector3(deg_to_rad(-62.),deg_to_rad(89. if left else -72.),0.)
			pose(Transform3D(Basis.from_euler(direction),head_pose.origin))
			await frames()
			await snap(record,"左看波谷" if left else "右看两峰",surfaces)
			verify_crests(record,guided.crest)
		elif guided.mode==3:
			var middle=game.instrument.micro_axis.global_position.lerp(game.instrument.micro_fine_axis.global_position,.5)
			pose(head_pose.looking_at(game.rig.to_local(middle)))
			await frames()
			await snap(record,"双轮",surfaces)
	for tag in surfaces:
		if tag=="光屏":continue
		var look=Transform3D(Basis(),game.rig.to_local(game.camera.global_position)).looking_at(game.rig.to_local(surfaces[tag].global_position))
		pose(look)
		await frames()
		await snap(record,tag,surfaces)
	print(scene[0]," ",record.views[0].eyes)

func bounds(mesh):
	return mesh.global_transform*mesh.get_aabb()

func border_px(pt:Vector3,half:float,focus:float)->float:
	if pt.z>=0.:return -INF
	return half-focus*maxf(absf(pt.x),absf(pt.y))/(-pt.z)

func check_hardware(record):
	var host=game.instrument
	var objects=[]
	var collisions=[]
	var supports=[game.vr_screen]
	if game.board.visible:supports.append(game.board)
	for stand in [game.board.stand,game.board.right_stand]:
		if not stand.is_visible_in_tree():continue
		check(absf(bounds(stand.foot).position.y)<.0001 and stand.column.global_basis.y.is_equal_approx(Vector3.UP),"底脚着地 "+record.name)
	if not game.lab.microscopic:
		for part in host.bench.find_children("*","MeshInstance3D",true,false):
			if not part.mesh is ArrayMesh or host.laboratory.get_node("Room").is_ancestor_of(part):continue
			var box=bounds(part)
			if host.bay.lid.is_ancestor_of(part):
				var other=box
				other.position.x+=host.bay.TRAVEL
				box=box.merge(other)
			if box.end.z>-.58:objects.append([box,part.name])
	else:
		if game.lab.tour.is_overhead():
			var top=host.observation.guided.overhead
			objects.append([top.global_transform*top.BOUNDS,top.name])
		else:objects.append([bounds(host.detector_surface),host.detector_surface.name])
		for node in [host.micro_axis,host.micro_fine_axis,host.micro_rail]:
			for part in node.find_children("*","MeshInstance3D",true,false):
				if part.is_visible_in_tree() and part.mesh:objects.append([bounds(part),part.name])
	for screen in supports:
		var parts=screen.find_children("*","MeshInstance3D",true,false)
		if screen is MeshInstance3D:parts.append(screen)
		for part in parts:
			if not part.is_visible_in_tree():continue
			for body in objects:
				if bounds(part).intersects(body[0]):collisions.append([part.name,body[1]])
	record["obstacles"]=objects.size()
	record["overlaps"]=collisions
	check(objects.size()>0 and collisions.is_empty(),"屏架与仪器边界 "+record.name)

func eyes():
	for i in 2:
		var eye=cameras[i]
		eye.global_transform=game.camera.global_transform*Transform3D(Basis.IDENTITY,Vector3.RIGHT*(i-.5)*sim.ipd)
		sim.eye_transforms[i]=eye.global_transform
	await frames(4)
	await RenderingServer.frame_post_draw
	var images=[]
	for i in 2:
		var img=cameras[i].get_viewport().get_texture().get_image()
		check(img.get_width()==sim.sz and img.get_height()==sim.sz,"单眼分辨率")
		img.convert(Image.FORMAT_RGBA8)
		images.append(img)
		sim.eye_count[i]+=1
	sim.rendered+=1
	return images

# 以包含轮盘及轮毂的圆柱包围体检查视线。半径和轴向范围分别覆盖粗调、微调轮的厚度。
func wheel_gap(wheel,origin:Vector3,target:Vector3)->float:
	var coarse=wheel==game.instrument.micro_axis
	var radius=.195 if coarse else .075
	var eye=wheel.to_local(origin)
	var p=wheel.to_local(target)
	if eye.z<=p.z:return INF
	var a=clampf((eye.z-.035)/(eye.z-p.z),0.,1.)
	var b=clampf((eye.z+(.088 if coarse else .112))/(eye.z-p.z),0.,1.)
	if a>=b:return INF
	var front=eye.lerp(p,a)
	var back=eye.lerp(p,b)
	var nearest=Geometry2D.get_closest_point_to_segment(Vector2.ZERO,Vector2(front.x,front.y),Vector2(back.x,back.y))
	return nearest.length()-radius

func check_wheels(pair,origin:Vector3,inv:Transform3D,half:float,focus:float,tag:String):
	var wheels=[game.instrument.micro_axis,game.instrument.micro_fine_axis]
	var missed=0
	for j in 2:
		var wheel=wheels[j]
		check(wheel.is_visible_in_tree() and game.instrument.console_fade==1.,"复亮时双轮完全显示 "+tag)
		for i in 33:
			var radius=0. if i==32 else .195 if j==0 else .075
			var angle=TAU*i/32.
			var target=wheel.to_global(Vector3(radius*sin(angle),radius*cos(angle),.025))
			if border_px(inv*target,half,focus)<=0. or game.board.right_stand.blocks(origin,target) or wheel_gap(wheels[1-j],origin,target)<=0.:missed+=1
	pair.get_or_add("wheelTargets",[]).append({"tested":66,"missed":missed})
	check(missed==0,"两手轮中心和轮缘完整入镜且彼此无遮挡 "+tag)

func wheel_clearance(origin:Vector3,surface)->Dictionary:
	var margin=INF
	var samples=0
	var hit=0
	var size=surface.mesh.size
	for wheel in [game.instrument.micro_axis,game.instrument.micro_fine_axis]:
		for x in 41:
			for y in 41:
				var point=surface.to_global(Vector3((x/40.-.5)*size.x,(y/40.-.5)*size.y,0.))
				var gap=wheel_gap(wheel,origin,point)
				if gap<=0.:hit+=1
				margin=minf(margin,gap)
				samples+=1
	return {"raysChecked":samples,"blocked":hit,"minimumRadialGapMM":1000.*margin if is_finite(margin) else null}

# 逐眼投影第一人称画面实际绘制的标记。第三幕第 10 层用同一截面上的近波谷。
func crest_sight(w,origin:Vector3,inv:Transform3D,half:float,focus:float,tag:String)->Dictionary:
	var visible=[]
	var outside=[]
	var board=[]
	var wheels=[]
	check(w.marks.is_visible_in_tree() and w.marks.multimesh.visible_instance_count==w.active_layers.size(),"标记随可见层更新 "+tag)
	for j in w.active_layers.size():
		var i=w.active_layers[j]
		var at=w.station if i==1 else w.first_dot if i==0 else w.journey.section(9,true)
		var target=w.marks.to_global(w.marks.multimesh.get_instance_transform(j).origin)
		check(target.distance_to(w.to_global(at))<.0001,"第 %d 层标记位置 "%(i+1)+tag)
		if border_px(inv*target,half,focus)<=0.:outside.append(i+1)
		elif game.board.right_stand.blocks(origin,target):board.append(i+1)
		elif game.lab.guide.step=="restore" and (wheel_gap(game.instrument.micro_axis,origin,target)<=0. or wheel_gap(game.instrument.micro_fine_axis,origin,target)<=0.):wheels.append(i+1)
		else:visible.append(i+1)
	check(board.is_empty(),"右板和支架不挡入镜波峰 "+tag)
	return {"visible":visible,"offscreen":outside,"behindStand":board,"behindWheelEnvelope":wheels}

func verify_crests(record,w):
	var layers=w.active_layers.map(func(i):return i+1)
	check(layers==([1,9] if w.journey.layer==9 else [1,0]).map(func(i):return i+1),"每个晶面对应一条光路 "+record.name)
	for i in 2:
		var side=record.views[1].crests[i]
		var missed=layers.filter(func(n):return n not in side.visible)
		var tag=record.name+str(i)
		record.get_or_add("crestCoverage",[]).append({"total":layers.size(),"unseen":missed})
		check(missed.is_empty(),"侧视须同时看见两个标记 "+tag)

func overhead_sight(record,origin,inv,half,focus,tag):
	var top=game.instrument.observation.guided.overhead
	var missed=[]
	var margin=INF
	var min_step=INF
	var last_x=INF
	var crest_y=[]
	check(top.marks.is_visible_in_tree() and top.waves.is_visible_in_tree() and top.atoms.is_visible_in_tree(),"俯视模型三维图元可见 "+tag)
	for i in 16:
		var p=top.marks.to_global(top.marks.multimesh.get_instance_transform(i).origin)
		var loc=inv*p
		check(p.distance_to(top.to_global(top.peaks[i]))<.0001,"逐眼波峰标记对应第 %d 层 "%(i+1)+tag)
		var x=half+focus*loc.x/(-loc.z)
		crest_y.append(half-focus*loc.y/(-loc.z))
		min_step=minf(min_step,last_x-x)
		last_x=x
		for target in [p,top.to_global(top.sources[i]),top.to_global(top.starts[i]),top.to_global(Vector3(top.sources[i].x,top.TOP,0.))]:
			var px=border_px(inv*target,half,focus)
			margin=minf(margin,px)
			if px<=0. or game.board.right_stand.blocks(origin,target):
				missed.append(i+1)
				break
	var offset=crest_y[9]-crest_y[1]
	record.get_or_add("crestCoverage",[]).append({"total":16,"unseen":missed,"edgePx":margin,"minPitchPx":min_step,"layer2to10Px":offset})
	check(missed.is_empty() and margin>50. and min_step>20. and offset>20.,"正视全体波峰，层间分离且错位清晰 "+tag)

func restore_sight(record,origin,inv,half,focus,tag):
	var screen=game.instrument.detector_surface
	var st=game.lab
	var missed=[]
	var graph=preload("res://ui/CrestPlot.gd")
	var phase=st.Diffraction.phase(st.theta,st.d,st.wavelength)
	for i in 16:
		var pt=graph.overhead(st,i,0.,phase)
		var target=screen.to_global(Vector3((pt.x/1800.-.5)*screen.mesh.size.x,(.5-pt.y/960.)*screen.mesh.size.y,0.))
		if border_px(inv*target,half,focus)<=0. or game.board.right_stand.blocks(origin,target) or wheel_gap(game.instrument.micro_axis,origin,target)<=0. or wheel_gap(game.instrument.micro_fine_axis,origin,target)<=0.:missed.append(i+1)
	record.get_or_add("crestCoverage",[]).append({"total":16,"unseen":missed})
	check(missed.is_empty(),"外部操作台无遮挡 "+tag)

func snap(record,aim,surfaces):
	var tag=record.name+"-"+aim
	var real=await eyes()
	var stereo=Image.create_empty(2*sim.sz,sim.sz,false,Image.FORMAT_RGBA8)
	for i in 2:stereo.blit_rect(real[i],Rect2i(0,0,sim.sz,sim.sz),Vector2i(i*sim.sz,0))
	stereo.resize(2400,1200,Image.INTERPOLATE_LANCZOS)
	check(stereo.save_jpg(output.path_join(tag+".jpg"),.95)==OK,"保存真实材质 "+tag)
	var colors={"左板":Color.RED,"右板":Color.GREEN,"光屏":Color.BLUE}
	var saved={}
	for name in surfaces:
		saved[name]=surfaces[name].material_override
		var marker=saved[name].duplicate()
		marker.albedo_texture=null
		marker.albedo_color=colors[name]
		surfaces[name].material_override=marker
	var mask=await eyes()
	# 16 层波峰、振动箭头是光屏前的教学图元。原图完整存档，保留完整着色掩模，
	# 再只隐藏这一组教学图元核对外部遮挡，机柜、双轮、板架和边框始终在场。
	var hardware_mask=mask
	var optics=game.instrument.observation.guided
	if game.lab.microscopic and optics.mode==2 and surfaces.has("光屏"):
		check(not optics.is_ancestor_of(surfaces["光屏"]),"光屏独立于光线 "+tag)
		optics.hide()
		hardware_mask=await eyes()
		optics.show()
	for name in surfaces:surfaces[name].material_override=saved[name]
	var pair={"aim":aim,"eyes":[],"pitch":rad_to_deg(game.camera.global_basis.get_euler().x),"yawRight":-rad_to_deg(game.camera.global_basis.get_euler().y)}
	record.views.append(pair)
	check(absf(sim.eye_transforms[0].origin.distance_to(sim.eye_transforms[1].origin)-sim.ipd)<.0001,"双眼间距 "+tag)
	var half=sim.sz*.5
	var focus=half/tan(deg_to_rad(47.))
	for i in 2:
		var details={}
		pair.eyes.append(details)
		var inv=sim.eye_transforms[i].affine_inverse()
		var origin_eye=sim.eye_transforms[i].origin
		if game.lab.microscopic and optics.mode in [2,3]:
			if optics.mode==2 and game.lab.tour.is_overhead():
				if aim=="正视":overhead_sight(record,origin_eye,inv,half,focus,tag+str(i))
			elif optics.mode==2 and aim in ["正视","右看两峰","左看波谷"]:
				pair.get_or_add("crests",[]).append(crest_sight(optics.crest,origin_eye,inv,half,focus,tag+str(i)))
			if aim=="双轮":check_wheels(pair,origin_eye,inv,half,focus,tag+str(i))
			if record.step=="restore" and aim=="正视":
				restore_sight(record,origin_eye,inv,half,focus,tag+str(i))
				for surface in ["光屏","右板"]:
					var result=wheel_clearance(origin_eye,surfaces[surface])
					pair.get_or_add("wheelClearance",{}).get_or_add(surface,[]).append(result)
					check(result.raysChecked==3362 and result.blocked==0,"复亮时双轮不遮挡 "+surface+tag+str(i))
		if game.lab.microscopic and optics.mode==1 and aim in ["正视","右转3度"]:
			var missed=0
			for path in optics.paths:
				for point in [path.start,path.point,path.finish]:
					var target=optics.to_global(point)
					if border_px(inv*target,half,focus)<=0. or game.board.right_stand.blocks(origin_eye,target):missed+=1
			check(optics.paths.size()==2 and missed==0,"两层光路完整入镜，右板无遮挡 "+tag+str(i))
			pair.get_or_add("waveEndpoints",[]).append({"count":optics.paths.size()*3,"missedOrBlockedByRightBoard":missed})
		for name in surfaces:
			var transform=inv*surfaces[name].global_transform
			var size=surfaces[name].mesh.size
			var visible=0
			var tested=0
			var projected_marks=0
			var min_col=1.
			var max_col=0.
			var edges=[180.,-180.]
			for x in 41:
				for y in 41:
					var pt=transform*Vector3((x/40.-.5)*size.x,(y/40.-.5)*size.y,0.)
					var az=rad_to_deg(atan2(pt.x,-pt.z))
					edges[0]=minf(edges[0],az)
					edges[1]=maxf(edges[1],az)
					pt=transform*Vector3(((x+.5)/41.-.5)*size.x,((y+.5)/41.-.5)*size.y,0.)
					var p=Vector2i(Vector2.ONE*half+Vector2(pt.x,-pt.y)*focus/(-pt.z))
					if pt.z>=0. or p.x<0 or p.y<0 or p.x>=sim.sz or p.y>=sim.sz:continue
					tested+=1
					var tint=hardware_mask[i].get_pixelv(p) if name=="光屏" else mask[i].get_pixelv(p)
					if name=="光屏":
						var initial=mask[i].get_pixelv(p)-colors[name]
						if absf(initial.r)+absf(initial.g)+absf(initial.b)>=.28:projected_marks+=1
					var brightness=real[i].get_pixelv(p).get_luminance()
					min_col=minf(min_col,brightness)
					max_col=maxf(max_col,brightness)
					var error=tint-colors[name]
					if absf(error.r)+absf(error.g)+absf(error.b)<.28:visible+=1
			details[name]={"withTeachingGraphics":projected_marks,"sampled":tested,"unblocked":visible,"offscreen":1681-tested,"covered":tested-visible,"angularRangeDeg":edges,"contrast":max_col-min_col}
			# 侧身低头时右板可能只剩一条同色边框。对准面板时要求整屏 1681 点可见并检查实际对比度。
			if tested>64 and (name==aim or not (name=="右板" and aim in ["左看波谷","右看两峰"])):check(max_col-min_col>.20,"真实内容有明暗差 "+tag+name+str(i))
			if game.lab.microscopic and aim==("正视" if optics.mode==1 else "右板") and name=="右板":
				var pixels=INF
				for sx in [-.5,.5]:
					for sy in [-.5,.5]:
						pixels=minf(pixels,border_px(transform*Vector3(sx*size.x,sy*size.y,0.),half,focus))
				var frame_pixels=INF
				for mesh in [game.board.right_stand.face,game.board.right_stand.body]:
					for corner in 8:
						var p=inv*mesh.to_global(mesh.get_aabb().get_endpoint(corner))
						frame_pixels=minf(frame_pixels,border_px(p,half,focus))
				details[name]["screenClearancePx"]=pixels
				details[name]["shellClearancePx"]=frame_pixels
				check(pixels>=100. and frame_pixels>=95.,"面向操作板时，内容和屏壳均留出边距 "+tag+str(i))
				check(visible==1681 and tested==1681,"面向操作板时，内容每个采样点均可见 "+tag+str(i))
			if name==aim or name=="光屏" and aim=="正视" or aim=="右转3度":check(tested==1681,"目标完整入镜 "+tag+name+str(i))
			if name==aim or (aim in ["正视","右转3度"] and tested>0):check(tested>0 and visible==tested,"入镜部分无遮挡 "+tag+name+str(i))
