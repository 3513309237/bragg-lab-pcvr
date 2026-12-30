extends "res://LocalStereoBase.gd"
## 在两台单眼相机中渲染真实场景。本场景只写入头、握持和瞄准姿态及模拟按键。
## 不直接改角度、展示层数、实验状态、菜单或观察位。
var right=XRControllerTracker.new()
var timeline=[]
var hands={}
var state
var actions_count=0
var positions=0
var handed={"L":0,"R":0}
var used_buttons=[]
var max_fixed_mm=0.
var max_fixed_deg=0.
var reference_spots={}
var captured_bench
var fixture
var coarse
var fine
var source_transform
var n_turn=0
var lockouts=0
var resulting_data={}
var pose_error=0.
var arrivals={}
var settled_camera=Transform3D.IDENTITY
var route="full"
var evidence={}
var travel=load("res://interaction/Locomotion.gd")
var simulating_focus_loss=false
var menu_audit=false
var delayed_visibility_checks=[]
var pointing_at=""

var eyes=[]
var journey_only=false
var eye_height=1.62
var eye_distance=.064
var accelerate=1.

# 禁用系统 XR 时 Godot 不编译多视图着色器。追踪和射线仍经 XRController3D，
# 双眼各自投影和渲染，不能用这里的帧率代替头显、串流或多视图性能。
func attach_eyes():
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
		eyes.append(eye)
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(),true)
	RenderingServer.frame_pre_draw.connect(sync_eyes)

func sync_eyes():
	for i in 2:
		var tf=game.camera.global_transform*Transform3D(Basis.IDENTITY,Vector3.RIGHT*(i-.5)*sim.ipd)
		eyes[i].global_transform=tf
		sim.eye_transforms[i]=tf
		sim.eye_count[i]+=1
	sim.rendered+=1

func capture(tag):
	var compact="--compact" in OS.get_cmdline_user_args()
	await frames(5)
	if compact and tag not in ["装入样品 A","00-晶面之间","拼出方程","波长拉伸","同时出发与重新对齐","半程相消","第二层与第十层","八组合成","复亮","装入石英","装入方解石","装入样品 X","石英扫描","方解石扫描","样品 X 扫描","三谱对照","鉴别证据","个人报告"]:return
	await RenderingServer.frame_post_draw
	var images=[]
	var merged=Image.create_empty(sim.sz*2,sim.sz,false,Image.FORMAT_RGBA8)
	for i in 2:
		var img=eyes[i].get_viewport().get_texture().get_image()
		check(img.get_size()==Vector2i(sim.sz,sim.sz),"单眼尺寸 "+tag)
		img.convert(Image.FORMAT_RGBA8)
		images.append(img)
		merged.blit_rect(img,Rect2i(0,0,sim.sz,sim.sz),Vector2i(i*sim.sz,0))
	var diff=0
	var detail=[0,0]
	var stride=maxi(1,roundi(sim.sz/650.))
	for y in range(1,sim.sz-1,stride):
		for x in range(1,sim.sz-1,stride):
			if absf(images[0].get_pixel(x,y).r-images[1].get_pixel(x,y).r)>.06:diff+=1
			for i in 2:
				if absf(images[i].get_pixel(x,y).g-images[i].get_pixel(x+1,y).g)>.04:detail[i]+=1
	var separation=sim.eye_transforms[0].origin.distance_to(sim.eye_transforms[1].origin)
	check(absf(separation-sim.ipd)<.0001 and diff>600 and mini(detail[0],detail[1])>180,"左右眼独立成像 "+tag)
	captures.append({"name":tag,"ipd":sim.ipd,"eyeSeparation":separation,"detail":detail,"different":diff,"headHeight":game.camera.global_position.y,"leftPose":str(sim.eye_transforms[0]),"rightPose":str(sim.eye_transforms[1]),"step":state.guide.step,"cue":state.tour.cue,"powder":state.powder.phase,"theta":state.theta,"condition":state.reading()})
	if tag in ["转头读安全须知","转头看装样提示","手柄外观校准"] or tag.begins_with("闭门-"):inspect_panel_pixels(tag,images)
	merged.resize(2160,1080,Image.INTERPOLATE_LANCZOS)
	check(merged.save_png(output.path_join("Godot-"+tag+".png"))==OK,"保存双眼 "+tag)

func measure(name,mode=0):
	if quick:return
	var elapsed=[]
	var draws=[]
	var t=Time.get_ticks_usec()
	for j in 365:
		if mode==4:
			pose(origin*Transform3D(Basis.from_euler(Vector3(-.35+.24*sin(j*.045),.72*sin(.037*j),0)),Vector3(.21*sin(j*.032),.10*sin(.027*j),.15+.1*cos(j*.05))))
		await process_frame
		var now=Time.get_ticks_usec()
		if j>=65:
			var calls=0
			var gpu=0.
			var cpu=0.
			for eye in eyes:
				var rid=eye.get_viewport().get_viewport_rid()
				calls+=RenderingServer.viewport_get_render_info(rid,RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
				gpu+=RenderingServer.viewport_get_measured_render_time_gpu(rid)
				cpu+=RenderingServer.viewport_get_measured_render_time_cpu(rid)
			elapsed.append((now-t)*.001)
			draws.append(calls)
			raw_samples.append([name,str(j-65),str(elapsed.back()),str(calls),str(gpu),str(cpu)])
		t=now
	draws.sort()
	check(draws[150]>0 and elapsed.size()==300,"双相机渲染记录 "+name)
	table.append({"scene":name,"wallIntervalMs":describe(elapsed),"medianDraws":draws[150]})

func secondary(id):
	await rest()
	hands[id].set_input("secondary",true)
	await frames(4)
	hands[id].set_input("secondary",false)
	await rest()
	remember("Y" if id=="L" else "B")

func tools_menu():
	if game.panel.menu!="tools":await secondary("L")
	check(game.panel.menu=="tools","Y opens tools")

# 并行验收时 Windows 可能使镜像窗口失焦。只在空闲时明确通知应用已重新聚焦。
# 已经中断的握持不补写、不重放。专门的失焦和半按检查期间禁用此辅助。
func resume_idle_mirror():
	if not is_instance_valid(game) or game.focused or simulating_focus_loss or not sim.focused:return
	if hands.L.get_input("trigger") or hands.R.get_input("trigger"):return
	evidence.get_or_add("mirrorFocusRestored",[]).append(sim.rendered)
	print("WINDOW resumed in neutral pose frame ",sim.rendered)
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)

func send(id,physical,point,trigger=0.,grip=0.):
	var h=hands[id]
	var inverse=game.rig.global_transform.affine_inverse()
	var held=inverse*Transform3D(Basis.IDENTITY,physical)
	var ray=inverse*Transform3D(Basis.IDENTITY,physical).looking_at(point,Vector3.UP)
	h.set_pose("grip",held,Vector3.ZERO,Vector3.ZERO,confidence)
	h.set_pose("aim",ray,Vector3.ZERO,Vector3.ZERO,confidence)
	h.set_input("trigger",float(trigger))
	h.set_input("grip",float(grip))
	positions+=1

func hand_location(id):
	var flat=-game.camera.global_basis.z
	flat.y=0.
	flat=flat.normalized()
	var right_dir=flat.cross(Vector3.UP)
	return game.camera.global_position+flat*.19+Vector3.DOWN*.26+right_dir*(.21 if id=="R" else -.21)

func neutral(id):
	var off=hand_location(id)
	send(id,off,off+Vector3(3. if id=="R" else -3.,1.,.1))
func rest():
	for id in hands:neutral(id)
	await frames(5)
func remember(name):
	var row={"name":name,"stage":state.stage,"condition":state.reading(),"site":state.point,"k":state.k,"bothEyes":sim.eye_count.duplicate(),"menu":game.panel.menu,"hand":state.hold.get("hand","")}
	if state.get("guide")!=null:
		var a=state.safety
		row.merge({"step":state.guide.step,"door":a.door,"location":a.location,"powered":a.powered,"owner":a.carrier,"handle":a.door_owner,"unlocked":state.study.unlocked()})
	timeline.append(row)
func find_button(tag):
	for b in game.panel.actions:
		if b.id==tag:return b
	return {}
func active_surface():
	# 初始安全提示可以单独居中。固定操作台仍由 fixed_parts() 比较其世界坐标。
	return game.control_surface() if game.has_method("control_surface") else game.vr_screen
func beam_point(id):
	var b=find_button(id)
	if b.is_empty():return null
	var c=b.rect.get_center()
	return active_surface().to_global(Vector3((c.x/720.-.5)*game.PANEL_SIZE.x,(.5-c.y/1000.)*game.PANEL_SIZE.y,0.))

func click(tag,id="R",until_k=0):
	await rest()
	var hit=beam_point(tag)
	check(hit!=null,"button "+tag+" @ "+state.stage+" / "+game.panel.menu)
	if hit==null:return false
	var o=hand_location(id)
	send(id,o,hit)
	await frames(5)
	check(game.panel.hot==tag,"point "+tag+" via "+id+" hit "+game.panel.hot)
	if game.panel.hot!=tag:return false
	send(id,o,hit,1.)
	await frames(4)
	if until_k>0:
		var timeout=Time.get_ticks_msec()+1000+300*until_k
		while state.k<until_k and Time.get_ticks_msec()<timeout:
			await process_frame
		check(state.k==until_k,"held reveal to "+str(until_k))
	send(id,o,hit)
	await frames(4)
	await rest()
	used_buttons.append(tag)
	actions_count+=1
	remember(tag)
	return true

func send_rim(id,which,degrees,trigger,grip=0.):
	var axis=game.instrument.axis_for(which)
	var radius=.155 if which=="wheel" else .047
	var a=deg_to_rad(degrees)
	var point=axis.to_global(Vector3(sin(a)*radius,cos(a)*radius,.025))
	send(id,point,point+Vector3(0,-.2,-.8),trigger,grip)
	await frames(3)
	var error=game.controls[id].grip.global_position.distance_to(point)
	pose_error=maxf(error,pose_error)
	check(error<.00002,"tracking transform "+id+" "+which+" "+str(degrees))

func turn(id,which,target):
	if errors.size()>8:return
	await rest()
	var before=state.theta
	var swing=(target-before)*(game.Config.COARSE_RATIO if which=="wheel" else state.fine_ratio)
	var steps=maxi(1,ceili(absf(swing)/13.))
	await send_rim(id,which,0.,0.)
	check(not state.near_control.is_empty(),"approach "+id)
	await send_rim(id,which,0.,1.)
	check(state.hold.get("hand")==id and state.hold.get("control")==which,"grab "+which+" "+id)
	check(absf(state.theta-before)<.00002,"no angle jump")
	for i in range(1,steps+1):
		await send_rim(id,which,swing*i/steps,1.)
		check(state.hold.get("hand")==id,"owner "+id)
		if errors.size()>8:return
	await send_rim(id,which,swing,0.)
	await rest()
	check(not state.hold and absf(state.theta-target)<.0001,"target "+str(target)+" observed "+str(state.theta))
	check(fixture==game.instrument.stand.global_transform and source_transform==game.instrument.bench.get_node("FixedBench/FixedSource").global_transform,"machine stationary")
	check(coarse==game.instrument.axis.global_transform and fine==game.instrument.fine_axis.global_transform,"wheel axes fixed")
	handed[id]+=1
	n_turn+=1
	remember("turn "+id+" "+which)

func teleport(id,goal,confirm,valid=true):
	if errors.size()>8:return
	await rest()
	var original=game.camera.global_position
	var prior=state.reading()
	var start=hand_location(id)
	send(id,start,goal,0.,1.)
	await frames(5)
	check(game.nav.targeting and game.nav.valid==valid,"floor preview "+str(goal))
	if confirm:
		send(id,start,goal,1.,1.)
		await frames(5)
	await rest()
	check(not game.nav.targeting,"preview dismissed")
	var ground=game.camera.global_position
	ground.y=0.
	check(ground.distance_to(goal)<.0001 if valid and confirm else original.distance_to(game.camera.global_position)<.0001,"land or stay "+str(goal))
	check(state.reading()==prior,"move without data loss")
	remember("teleport "+str([id,valid,confirm]))
func interrupt():
	if errors.size()>8:return
	await rest()
	var prior=state.theta
	await send_rim("L","wheel",0.,0.)
	await send_rim("L","wheel",0.,1.)
	await send_rim("L","wheel",6.,1.)
	var held=state.theta
	check(held>prior and state.hold.get("hand")=="L","turning before focus loss")
	sim.focused=false
	sim.session_visible.emit()
	await frames(6)
	await send_rim("L","wheel",47.,1.)
	check(not state.hold and state.theta==held,"focus loss brake")
	sim.focused=true
	sim.session_focussed.emit()
	await send_rim("L","wheel",90.,1.)
	check(not state.hold and state.theta==held,"held trigger remains blocked")
	await rest()
	await send_rim("R","fine",0.,1.)
	check(state.hold.get("hand")=="R" and state.theta==held,"fresh right grip")
	hands.R.invalidate_pose("grip")
	await frames(5)
	check(not state.hold and state.theta==held,"invalid right hand brakes")
	await send_rim("R","fine",23.,1.)
	check(not state.hold and state.theta==held,"no implicit trigger on recovery")
	await rest()
	for id in ["L","R"]:
		await send_rim(id,"wheel",0.,1.)
		check(state.hold.get("hand")==id,"new grab for aim loss "+id)
		hands[id].invalidate_pose("aim")
		await frames(5)
		check(not state.hold and state.theta==held and game.controls[id].blocked,"aim tracking brake "+id)
		for v in [.45,.69,.28,.99]:
			await send_rim(id,"wheel",45.,v)
			check(not state.hold and state.theta==held and game.controls[id].blocked,"trigger rearm threshold "+id)
		await send_rim(id,"wheel",45.,.19)
		await send_rim(id,"wheel",45.,.9)
		check(state.hold.get("hand")==id and state.theta==held,"safe re-grab "+id)
		await rest()
	# Windows 事件和 XR 会话信号走不同入口。两者都必须解除抓取并要求松开。
	await send_rim("R","wheel",0.,0.)
	await send_rim("R","wheel",0.,1.)
	check(state.hold.get("hand")=="R","grip before desktop application loses focus")
	simulating_focus_loss=true
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(5)
	await send_rim("R","wheel",21.,1.)
	check(not game.focused and not state.hold and state.theta==held,"desktop loss cancels grip")
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	simulating_focus_loss=false
	await send_rim("R","wheel",41.,.47)
	await send_rim("R","wheel",56.,1.)
	check(game.focused and not state.hold and state.theta==held,"desktop focus return does not reactivate half pull")
	await send_rim("R","wheel",56.,.17)
	await send_rim("R","wheel",56.,1.)
	check(state.hold.get("hand")=="R" and state.theta==held,"desktop focus recovery after fresh trigger")
	await rest()
	lockouts+=5
	remember("release after interruption")


func run():
	output=OS.get_cmdline_user_args()[0]
	core_only=OS.get_cmdline_user_args().has("--core-only")
	quick=OS.get_cmdline_user_args().has("--quick")
	menu_audit=OS.get_cmdline_user_args().has("--menu-audit")
	journey_only="--journey-only" in OS.get_cmdline_user_args()
	route="skip" if "--skip" in OS.get_cmdline_user_args() else "full"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--eye-height="):eye_height=arg.get_slice("=",1).to_float()
		if arg.begins_with("--eye-size="):sim.sz=arg.get_slice("=",1).to_int()
		if arg.begins_with("--ipd-mm="):eye_distance=arg.get_slice("=",1).to_float()/1000.
		if arg.begins_with("--clock-scale="):accelerate=clampf(arg.get_slice("=",1).to_float(),1.,8.)
	check(eye_height>=1.15 and eye_height<=2.05 and sim.sz>=960 and eye_distance>.05 and eye_distance<=.075,"校准起始值有效")
	sim.head.origin.y=eye_height
	sim.ipd=eye_distance
	root.disable_3d=true
	var runtime=XRServer.find_interface("OpenXR")
	print("System XR primary ",XRServer.primary_interface," OpenXR enabled ",runtime!=null and runtime.is_initialized())
	if ProjectSettings.get_setting("xr/openxr/enabled") or XRServer.primary_interface or (runtime and runtime.is_initialized()) or not OS.get_cmdline_user_args().has("--simulated-stereo"):
		printerr("FAIL isolated stereo test only")
		quit(1)
		return
	XRServer.add_interface(sim)
	XRServer.primary_interface=sim
	head.name="head"
	head.type=XRServer.TRACKER_HEAD
	XRServer.add_tracker(head)
	hands={"L":hand,"R":right}
	for id in hands:
		var item=hands[id]
		item.name="left_hand" if id=="L" else "right_hand"
		item.hand=XRPositionalTracker.TRACKER_HAND_LEFT if id=="L" else XRPositionalTracker.TRACKER_HAND_RIGHT
		item.profile="/interaction_profiles/oculus/touch_controller"
		XRServer.add_tracker(item)
	origin=sim.head
	pose(origin)
	# 窗口仅作渲染镜像。正式工程不改，测试使用真实通知模拟应用切出和恢复。
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	await frames(6)
	game=LabScene.new()
	root.add_child(game)
	attach_eyes()
	root.focus_entered.connect(func():print("WINDOW focused frame ",sim.rendered))
	root.focus_exited.connect(func():print("WINDOW unfocused frame ",sim.rendered))
	sim.session_begun.emit()
	sim.session_focussed.emit()
	state=game.lab
	await frames(20)
	process_frame.connect(resume_idle_mirror)
	resume_idle_mirror()
	evidence["unfocusable"]=DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS)

	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
	await core()
	if not core_only and errors.is_empty():await journey()
	for result in delayed_visibility_checks:check(result[0],result[1])
	var summary={"type":"Two independent Godot cameras with simulated XRInterfaceExtension head and controllers. OpenXR off. No headset, haptic hardware, compositor or streaming.","checks":tests.size(),"failed":errors,"frames":sim.rendered,"eyePixels":sim.sz,"eyeCounts":sim.eye_count,"turns":n_turn,"turnsByHand":handed,"poses":positions,"buttonPresses":actions_count,"buttons":used_buttons,"trackingErrorMetres":pose_error,"fixedPositionMm":max_fixed_mm,"fixedDegrees":max_fixed_deg,"hapticRequests":game.nav.pulse_count,"brakes":lockouts,"timeline":timeline,"arrivals":arrivals,"record":resulting_data,"tests":tests,"gpu":game.gpu_name,"ipd":eye_distance,"headHeight":eye_height,"journeyOnly":journey_only,"clockScale":accelerate,"motionSamples":motion_samples,"captures":captures,"profiling":table,"coreOnly":core_only,"quick":quick,"notice":"Each profile excludes 65 warm-up frames, includes 300 wall intervals, and reports nominal and +10% thresholds separately."}
	summary["evidence"]=evidence
	var f=FileAccess.open(output.path_join("godot-stereo.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(summary,"  ",true,true))
	f.close()
	if raw_samples:
		f=FileAccess.open(output.path_join("双眼逐帧.csv"),FileAccess.WRITE)
		f.store_csv_line(["scene","frame","interval_ms","draw_calls","viewport_gpu_ms","viewport_cpu_ms"])
		for sample in raw_samples:f.store_csv_line(sample)
		f.close()
	print(JSON.stringify({"checks":tests.size(),"failed":errors,"frames":sim.rendered,"presses":actions_count,"turns":n_turn,"captures":captures.size()}))
	RenderingServer.frame_pre_draw.disconnect(sync_eyes)
	root.use_xr=false
	for eye in eyes:eye.get_viewport().queue_free()
	game.queue_free()
	await frames(5)
	for t in [head,hand,right]:XRServer.remove_tracker(t)
	XRServer.primary_interface=null
	XRServer.remove_interface(sim)
	quit(1 if errors else 0)

func fixed_parts():
	return [game.instrument.stand,game.instrument.axis,game.instrument.fine_axis,game.instrument.bench.get_node("FixedBench/FixedSource"),game.vr_screen,game.instrument.micro_axis,game.instrument.micro_fine_axis,game.instrument.micro_rail]
func remember_parts(site):
	reference_spots[site]=fixed_parts().map(func(n):return n.global_transform)
func compare_parts(label,site="bench"):
	var components=fixed_parts()
	for i in components.size():
		var tf=components[i].global_transform
		var before=reference_spots[site][i]
		if components[i]==game.vr_screen:before.origin.y+=game.board.eye_height-eye_height
		var pos=1000.*tf.origin.distance_to(before.origin)
		var yaw=rad_to_deg(tf.basis.get_rotation_quaternion().angle_to(before.basis.get_rotation_quaternion()))
		max_fixed_mm=maxf(max_fixed_mm,pos)
		max_fixed_deg=maxf(max_fixed_deg,yaw)
		check(pos<1. and yaw<.1,"stable "+label+" "+components[i].name)
func walk_sweep():
	for i in 3:
		sim.ipd=[.058,.064,.072][i]
		for j in 21:
			var t=TAU*j/20.
			var delta=Transform3D(Basis.from_euler(Vector3(-.23-.22*cos(t),.63*sin(t),.03*sin(t))),Vector3(.25*sin(t),[1.45,1.60,1.80][i]-eye_height,.12*(1.-cos(t))))
			pose(origin*delta)
			await frames(3)
			var l=sim.eye_transforms[0]
			var r=sim.eye_transforms[1]
			var mid=(l.origin+r.origin)*.5
			check(absf(l.origin.distance_to(r.origin)-sim.ipd)<.00001,"IPD "+str([i,j]))
			check(mid.distance_to(game.camera.global_position)<.0001,"eye centre "+str([i,j]))
			check(l.basis.is_equal_approx(r.basis) and l.basis.is_equal_approx(game.camera.global_basis),"binocular rotation "+str([i,j]))
			compare_parts(str([i,j]))
			motion_samples+=1
			if j==10:
				await rest()
				await capture(["IPD58-眼高145","IPD64-眼高160","IPD72-眼高180"][i])
			if j==15 and i==1:
				await rest()
				await capture("转头看操作区")
	sim.ipd=eye_distance
	pose(origin)
	await frames(5)
func controller_calibration():
	await rest()
	for id in hands:
		var target=game.controls[id]
		check(target.profile=="/interaction_profiles/oculus/touch_controller","compatible mapping "+id)
		check(target.keys[0].size()==2 and target.keys[1].size()==2,"button pair "+id)
		check(signf(target.stick.position.x)==(1. if id=="R" else -1.),"mirror joystick "+id)
		for i in 2:
			var expected="AB"[i] if id=="R" else "XY"[i]
			for child in target.keys[i]:check((expected+"_") in child.name,"letter "+id+" "+child.name)
		var model_names=target.marker.find_children("*","MeshInstance3D",true,false).map(func(n):return str(n.name))
		check(model_names.any(func(n):return "_HomeIcon_" in n),"Home "+id)
		check(model_names.any(func(n):return ("_CaptureIcon_" if id=="R" else "_MenuIcon_") in n),"special key "+id)
		check(not model_names.any(func(n):return "_Tracking_" in n),"ringless "+id)
		var prev_grip=target.grip.global_transform
		var prev_aim=target.aim.global_transform
		var prev_model=target.marker.global_transform
		var other=game.controls["L" if id=="R" else "R"].marker.global_transform
		game.calibration.change("hand_"+id)
		for j in 6:game.calibration.change("hand_add"+str(j))
		await frames(5)
		check(target.grip.global_transform.is_equal_approx(prev_grip) and target.aim.global_transform.is_equal_approx(prev_aim),"grip/aim independent "+id)
		check(not prev_model.is_equal_approx(target.marker.global_transform) and target.marker.global_transform.is_equal_approx(prev_grip*game.calibration.local_pose(id)),"offset applied to model "+id)
		check(other.is_equal_approx(game.controls["L" if id=="R" else "R"].marker.global_transform),"other model unchanged "+id)
		# 用真实追踪姿态矩阵分开验证握柄、指向和模型修正。角度单位为度。
		for v in [Vector3(-39.,17.,-11.),Vector3(14.,-26.,28.),Vector3(56.,-58.,37.)]:
			var side=1. if id=="R" else -1.
			var seed=Vector3(side*.25,1.21+v.x*.002,-.34)
			var held=Transform3D(Basis.from_euler(v*PI/180.),seed)
			var aim_pose=Transform3D(Basis.IDENTITY,seed+Vector3(.03,.04,-.05)).looking_at(Vector3(0,1.51,-1.48),Vector3.UP)
			var inverse=game.rig.global_transform.affine_inverse()
			hands[id].set_pose("grip",inverse*held,Vector3.ZERO,Vector3.ZERO,confidence)
			hands[id].set_pose("aim",inverse*aim_pose,Vector3.ZERO,Vector3.ZERO,confidence)
			positions+=1
			await frames(4)
			check(target.grip.global_transform.is_equal_approx(held) and target.aim.global_transform.is_equal_approx(aim_pose),"independent pose pair "+str([id,v]))
			check(target.marker.global_transform.is_equal_approx(held*game.calibration.local_pose(id)),"orientation dependent offset "+str([id,v]))
		await rest()
		game.calibration.change("hand_reset")
		var tracker=hands[id]
		tracker.set_input("stick",Vector2(.5,-.7))
		tracker.set_input("primary",true)
		tracker.set_input("secondary",true)
		tracker.set_input("grip",.48)
		tracker.set_input("trigger",.53)
		await frames(4)
		check(prev_model.is_equal_approx(target.marker.global_transform),"offset reset "+id)
		check(absf(target.index.rotation.x)>.1 and absf(target.side.position.x)<.016,"analogue grip and trigger "+id)
		check(absf(target.stick.rotation.x)>.13 and absf(target.stick.rotation.z)>.12,"joystick deflection "+id)
		for j in 2:
			for item in target.keys[j]:check(item.position.y<-.001,"pressed key "+id+" "+item.name)
		tracker.set_input("primary",false)
		tracker.set_input("secondary",false)
		tracker.set_input("stick",Vector2.ZERO)
		await rest()
		check(target.stick.rotation.is_zero_approx() and target.index.rotation.is_zero_approx(),"control release "+id)
	pose(origin*Transform3D(Basis.from_euler(Vector3(-.52,0,0)),Vector3.ZERO))
	await frames()
	for id in hands:
		var q=Vector3(.125 if id=="R" else -.125,1.42,-.31)
		send(id,q,q+Vector3(.1,-.4,-.2))
	await capture("双手按键")
	pose(origin)
	await rest()
func orientation():
	await rest()
	check(game.in_vr and not root.use_xr and eyes.size()==2 and game.xr==sim and game.head_tracking and game.rig is XROrigin3D and game.camera is XRCamera3D,"Godot XR stereo branch")
	check(game.controls.L.grip_ok and game.controls.R.grip_ok and game.controls.L.aim_ok and game.controls.R.aim_ok,"both hands active")
	check(game.anchor.generation==0 and game.panel.menu=="orientation","initial prompt before any alignment")
	await capture("正前方确认")
	if menu_audit:
		var initial_card=game.vr_screen.global_transform
		for shift in [[5.,.0,false],[15.,.0,true],[15.,.07,false],[15.,.31,true],[.0,.0,true]]:
			var old_card=game.vr_screen.global_transform
			pose(origin*Transform3D(Basis(Vector3.UP,deg_to_rad(shift[0])),Vector3(shift[1],0.,0.)))
			await rest()
			var now_card=game.vr_screen.global_transform
			var moved=not now_card.is_equal_approx(old_card)
			check(moved==shift[2] and game.anchor.generation==0,"only orientation prompt follows deliberate motion "+str(shift))
			evidence.get_or_add("orientationPrompt",[]).append({"degrees":shift[0],"shiftMetres":shift[1],"moved":moved,"generation":game.anchor.generation})
		check(initial_card.is_equal_approx(game.vr_screen.global_transform),"return to first prompt without baseline change")
	if not await click("confirmFront","R"):return
	check(game.anchor.generation==1 and game.camera.global_position.distance_to(game.site_anchor(0)+Vector3.UP*eye_height)<.0001 and game.camera.global_basis.is_equal_approx(Basis.IDENTITY),"confirmed centre")
	fixture=game.instrument.stand.global_transform
	coarse=game.instrument.axis.global_transform
	fine=game.instrument.fine_axis.global_transform
	source_transform=game.instrument.bench.get_node("FixedBench/FixedSource").global_transform
	remember_parts("bench")
	if journey_only:return
	await walk_sweep()
	await controller_calibration()
	for height in [1.45,1.8]:
		pose(origin*Transform3D(Basis.from_euler(Vector3(-.21,-.79,.017)),Vector3(.11,height-eye_height,.14)))
		await frames(4)
		var prev=game.rig.global_transform
		game.set_height_adjust(game.Config.EYE_HEIGHT-game.camera.position.y)
		await frames(4)
		check(absf(game.camera.global_position.y-1.6)<.0001 and prev.basis.is_equal_approx(game.rig.global_basis),"height only "+str(height))
		check(Vector2(prev.origin.x,prev.origin.z).distance_to(Vector2(game.rig.global_position.x,game.rig.global_position.z))<.0001,"no lateral shift "+str(height))
		compare_parts("height "+str(height))
		game.set_height_adjust(0.)
		await rest()
		for id in hands:hands[id].set_input("grip",1.)
		await frames(4)
		check(not game.nav.targeting,"dual grip does not move")
		compare_parts("dual grip "+str(height))
		await rest()
	pose(origin)
	await frames(4)
	game.set_height_adjust(0.)
	var prev_rig=game.rig.global_transform
	var n=game.anchor.generation
	game.system_reference_changed()
	await rest()
	check(n==game.anchor.generation and prev_rig.is_equal_approx(game.rig.global_transform),"no second recenter on system event")
	compare_parts("space reset notification")
func test_fine_hub():
	var initial=state.theta
	check(state.fine_ratio==1000.,"默认微调档")
	await tools_menu()
	if not await click("fineRatio"):return
	check(state.fine_ratio==1500. and not game.panel.menu,"切至 1500 ∶ 1")
	await send_rim("R","fine",0.,0.)
	await send_rim("R","fine",0.,1.)
	for x in [.012,.001,-.007,-.012]:
		var at=game.instrument.axis_for("fine").to_global(Vector3(x,.001,.025))
		await touch_object("R",at,1.)
		check(state.hold.get("control")=="fine" and state.hold.get("hub",false) and state.theta==initial,"轮心持续抓取 "+str(x))
	await send_rim("R","fine",180.,1.)
	check(state.hold.get("control")=="fine" and state.theta==initial,"穿过轮心后重新定零")
	await send_rim("R","fine",195.,1.)
	await send_rim("R","fine",195.,0.)
	check(absf(state.theta-initial-.01)<1e-5 and not state.hold,"精调档 15 度手部动作对应 0.010 度")
	await turn("R","fine",initial)
	await tools_menu()
	if not await click("fineRatio"):return
	check(state.fine_ratio==1000. and absf(state.theta-initial)<1e-5,"恢复默认微调档")
	remember("验证微调档与轮心")

func reverse_handle():
	var a=state.safety
	var bay=game.instrument.bay
	var start=bay.handle.global_position
	await touch_object("R",start,0.)
	await touch_object("R",start,1.)
	for x in [.12,.45,.75,.96,.84,.70,.43,.08]:
		await touch_object("R",start+Vector3.RIGHT*x*bay.TRAVEL,1.)
		check(a.door_owner=="R" and absf(a.door-(1. if x>.9 else 0. if x<.1 else x))<.001,"门端点吸附后反向跟手 "+str(x))
	await touch_object("R",start+Vector3.RIGHT*.08*bay.TRAVEL,0.)
	await rest()
	check(a.closed() and state.guide.step=="open","反推后仍可正常开门")

func optical_task(kind:String):
	var initial=state.reading()
	var primary=state.study.primary.duplicate(true)
	var previous=state.powder.record()
	var q=state.tasks
	if not await click("do_model"):return
	check(q.model_active(state) and state.stage=="bragg_task" and not game.board.visible and not state.can_turn,"三维探索 "+kind)
	var bragg=game.instrument.observation.guided.bragg
	var o=hand_location("R")
	var start=bragg.to_global(bragg.grip_center)
	var end=bragg.to_global(bragg.TRACKS[kind][0])
	var original=state.get(kind)
	var angle=state.theta
	var trajectory=[]
	send("R",o,start)
	await frames(5)
	check(game.latest_target.R=="variable" and game.model_cursor.visible,"命中三维调节点 "+kind)
	send("R",o,start,1.)
	await frames(5)
	check(game.knob_owner=="R" and not game.instrument.observation.holder,"调节物理变量 "+kind)
	for k in range(1,9):
		send("R",o,start.lerp(end,k/8.),1.)
		await frames(3)
		trajectory.append([state.get(kind),game.knob_valid,q.model_dragging,state.theta])
		check(state.theta==angle and game.knob_owner=="R","拖动时固定角度 "+kind)
	send("R",o,end)
	await frames(4)
	await rest()
	var trace={"original":original,"final":state.get(kind),"selected":q.model_preset,"from":str(start),"to":str(end),"kind":kind,"trace":trajectory}
	evidence.get_or_add("variableGesture",[]).append(trace)
	print("GESTURE ",JSON.stringify(trace))
	check(state.get(kind)!=original and not game.knob_owner and q.model_preset==bragg.TRACKS[kind][2],"释放吸附到新值 "+kind)
	if not await click("do_model_align"):return
	if not await wait_for(func():return not q.model_aligning,"重新匹配 "+kind,6500):return
	check(absf(q.model_peak(state)-state.theta)<1.e-5,"重新匹配布拉格条件 "+kind)
	await capture("三维探索-"+kind)
	if not await click("do_bench"):return
	check(state.reading()==initial and state.study.primary==primary and state.powder.record()==previous,"返回实验台保留全部实测数据 "+kind)
	remember("自由拖动"+kind)

func core():
	await orientation()
	if errors:return
	if not await prepare_instrument():return
	await rest()
	remember_parts("bench")
	if journey_only:
		await turn("R","wheel",22.68)
		await turn("R","fine",22.64)
		return
	await measure("bench")
	await measure("headMotion",4)
	pose(origin)
	await rest()
	await interrupt()
	if errors:return
	await test_fine_hub()
	if errors:return
	for id in ["L","R"]:
		var base=state.theta
		await turn(id,"fine",base+.01)
		await turn(id,"fine",base+.37)
		await turn(id,"fine",base+.01)
		await turn(id,"fine",base)
		await turn(id,"wheel",base+1.)
		await turn(id,"wheel",base)
		compare_parts("full revolution "+id)
	await turn("R","wheel",22.68)
	await turn("L","fine",22.64)
	check(absf(state.theta-22.64)<.0001,"coarse to fine handoff")
	compare_parts("mixed hands")
	if not errors and state.get("guide")!=null and state.guide.active:await inspect_settings()
	pose(origin*Transform3D(Basis.from_euler(Vector3(-.34,.03,0)),Vector3.ZERO))
	await capture("亮峰前")
	pose(origin)
	await rest()
	if core_only and not errors and state.get("guide")!=null and state.guide.active:await explicit_reorientation()

func inspect_settings():
	var prior=state.reading()
	var frame=game.anchor.reference
	var old_generation=game.anchor.generation
	var head_pose=Basis.from_euler(Vector3(-.19,-.80,.02))
	pose(origin*Transform3D(head_pose,Vector3(.13,0.,.04)))
	await rest()
	if menu_audit:await closed_pages()
	await tools_menu()
	if not await click("settings","R"):return
	if not await click("align","L"):return
	check(game.panel.menu=="reorient" and game.anchor.generation==old_generation and game.anchor.reference==frame,"reorientation requires positive confirmation")
	if not await click("cancelFront","R"):return
	if not await click("hands","L"):return
	if not await click("hand_L","R"):return
	if not await click("hand_add0","R"):return
	check(game.calibration.selected=="L" and game.calibration.values.L[0]==1. and game.calibration.values.R[0]==0.,"left calibration controlled by right trigger")
	if not await click("hand_reset","R"):return
	if not await click("hand_R","L"):return
	if not await click("hand_sub5","L"):return
	check(game.calibration.selected=="R" and game.calibration.values.R[5]==-1. and game.calibration.values.L[5]==0.,"right calibration controlled by left trigger")
	# 关门后身体右移 13 cm，视线偏右约 46 度。这里曾有横杆遮住「上下位置」。
	# 复用拷贝出的双眼画面，独立检查固定的校准面板，避免只验证虚拟按钮命中。
	await capture("手柄外观校准")
	if not await click("hand_reset","L"):return
	if not await click("closeMenu"):return
	if game.panel.menu=="settings":await click("closeMenu")
	pose(origin)
	await rest()
	check(game.anchor.reference==frame and game.anchor.generation==old_generation and prior==state.reading(),"cancel and two-sided calibration preserve heading")
	compare_parts("calibration menu")

func closed_panel(title:String,target:=""):
	# 复现关门时校准页的两眼视角。头部与手柄只靠注入姿态移动。
	if not menu_audit:return
	var prior=sim.head
	var stationary=active_surface().global_transform
	var reading=state.reading()
	var powered=state.safety.powered
	var label="闭门-"+title
	check(active_surface()==game.vr_screen and state.safety.closed(),"closed panel state "+label)
	pose(origin*Transform3D(Basis.from_euler(Vector3(-.19,-.80,.02)),Vector3(.13,0.,.04)))
	await rest()
	if target:
		var hit=beam_point(target)
		check(hit!=null,"visible target "+label+" "+target)
		if hit!=null:
			pointing_at=target
			send("R",Vector3(.22,1.06,-.17),hit)
			await frames(5)
			check(game.panel.hot==target and game.ray_hit.visible,"low hand over "+target)
	var surface=active_surface()
	var margin=47.
	for eye in sim.eye_transforms:
		for x in [-.5,.5]:
			for y in [-.5,.5]:
				var corner=surface.to_global(Vector3(x*game.PANEL_SIZE.x,y*game.PANEL_SIZE.y,0.))
				var ray=eye.affine_inverse()*corner
				var angle=rad_to_deg(atan2(maxf(absf(ray.x),absf(ray.y)),-ray.z))
				margin=minf(margin,47.-angle)
				check(ray.z<0. and angle<47.,"visible menu "+str([title,x,y,angle]))
	evidence.get_or_add("closedPanels",[]).append({"label":label,"target":target,"menu":game.panel.menu,"step":state.guide.step,"power":powered,"reach":game.nav.reach,"tilt":game.nav.tilt,"viewMargin":margin,"overlay":surface.material_override.no_depth_test})
	await capture(label)
	pointing_at=""
	pose(prior)
	await rest()
	check(state.safety.closed() and powered==state.safety.powered and state.reading()==reading,"looking at menu preserves safety and measurement "+title)
	check(stationary.is_equal_approx(active_surface().global_transform),"looking at menu preserves layout "+title)

func closed_pages():
	var old=game.vr_screen.global_transform
	await closed_panel("寻峰","peak")
	await tools_menu()
	if not await click("settings"):return
	await closed_panel("视角与设备","quality0")
	if not await click("sound","L"):return
	await closed_panel("声音设置","eduLess")
	if not await click("settings"):return
	# 只用按钮调节，不向状态写入距离和倾角。
	for i in 4:
		if not await click("farPanel"):return
	await closed_panel("最远档","quality0")
	for i in 6:
		if not await click("tiltUp","L"):return
	await closed_panel("最远上倾","quality0")
	# 校准身高后还原面板，实测玩家、手轮、追踪原点均不能被面板复位改变。
	var previous_adjust=game.nav.height_adjust
	if not await click("height","L"):return
	var calibrated=game.nav.height_adjust
	var height_pose=game.rig.global_transform
	var eye_y=game.camera.global_position.y
	var wheel_pose=game.instrument.axis.global_transform
	check(absf(calibrated-(game.Config.EYE_HEIGHT-eye_height))<.0001 and absf(eye_y-game.Config.EYE_HEIGHT)<.0001,"standing calibration via panel")
	if not await click("defaults"):return
	check(game.rig.global_transform.is_equal_approx(height_pose) and absf(game.camera.global_position.y-eye_y)<.0001 and game.nav.height_adjust==calibrated,"panel defaults preserve calibrated height")
	var adjusted=old
	adjusted.origin.y+=calibrated-previous_adjust
	check(wheel_pose.is_equal_approx(game.instrument.axis.global_transform) and game.vr_screen.global_transform.is_equal_approx(adjusted),"手轮不动，看板复位保留校准眼高")
	evidence["heightReset"]={"offset":calibrated,"eyeBefore":eye_y,"eyeAfter":game.camera.global_position.y,"pose":str(height_pose),"preserved":height_pose.is_equal_approx(game.rig.global_transform)}
	game.set_height_adjust(previous_adjust)
	await rest()
	if not await click("closeMenu"):return
	for pair in [["guide","操作帮助"],["formula","分步原理"],["readings","测量记录"]]:
		await tools_menu()
		if pair[0]=="guide":await closed_panel("工具")
		if not await click(pair[0],"R"):return
		await closed_panel(pair[1])
		if not await click("closeMenu","L"):return
	check(game.vr_screen.global_transform.is_equal_approx(old),"restored settings panel pose")

func explicit_reorientation():
	await tools_menu()
	if not await click("settings"):return
	if not await click("align"):return
	var old=game.anchor.reference
	var generation=game.anchor.generation
	var saved=state.reading()
	pose(origin*Transform3D(Basis(Vector3.UP,-.62),Vector3(.15,0.,.26)))
	await rest()
	check(old==game.anchor.reference and game.anchor.generation==generation,"waiting for explicit confirmation")
	if not await click("confirmFront","L"):return
	check(not old.is_equal_approx(game.anchor.reference) and game.anchor.generation==generation+1,"explicit reference updated once")
	check(game.camera.global_position.distance_to(game.site_anchor(0)+Vector3.UP*eye_height)<.0001 and game.camera.global_basis.is_equal_approx(Basis.IDENTITY),"new heading becomes front")
	check(saved==state.reading(),"manual recenter preserves angle")
	compare_parts("explicit recenter")
func prepare_instrument():
	await cabinet()
	check(state.can_turn and state.safety.powered,"stage enables initial sweep")
	return state.can_turn and state.safety.powered
func cabinet():
	check(state.guide.step=="safety" and not state.can_turn,"safety instructions before handling")
	var panel_anchor=game.vr_screen.global_transform
	if game.has_method("control_surface"):
		var popup=active_surface()
		var center=game.camera.to_local(popup.global_position)
		check(popup!=game.vr_screen and popup.is_visible_in_tree() and center.z<0. and absf(atan2(center.x,-center.z))<deg_to_rad(5.),"standalone safety prompt centered")
	await capture("安全须知")
	await look_at_controls("转头读安全须知")
	if not await click("acceptSafety","R"):return
	check(active_surface()==game.vr_screen and game.vr_screen.is_visible_in_tree() and panel_anchor.is_equal_approx(game.vr_screen.global_transform),"safety dismissal reveals unchanged right console")
	await load_sample(0)

func look_at_controls(label):
	# 新版实验室操作板向右让开手拉门。对晶体仍用原始右转角，保证前后两组可比。
	var prior=sim.head
	var stationary=active_surface().global_transform
	var yaw=-46. if not state.microscopic and absf(stationary.basis.get_euler().y)>.9 else -32.
	if state.guide.step=="safety" and active_surface()!=game.vr_screen:yaw=-12.
	var turn=Basis.from_euler(Vector3(deg_to_rad(-13.),deg_to_rad(yaw),0.))
	pose(origin*Transform3D(turn,Vector3.ZERO))
	if state.guide.step=="safety":
		var hit=beam_point("acceptSafety")
		if hit!=null:send("R",Vector3(.24,1.13,-.2),hit+stationary.basis.x*.115)
	await frames(5)
	if state.guide.step=="safety":check(game.panel.hot=="acceptSafety" and game.ray_hit.visible,"safety button aiming")
	var margin=47.
	for eye in sim.eye_transforms:
		for x in [-.5,.5]:
			for y in [-.5,.5]:
				var corner=stationary*Vector3(x*game.PANEL_SIZE.x,y*game.PANEL_SIZE.y,0.)
				var ray=eye.affine_inverse()*corner
				var angle=rad_to_deg(atan2(maxf(absf(ray.x),absf(ray.y)),-ray.z))
				margin=minf(margin,47.-angle)
				check(ray.z<0. and angle<47.,"visible panel corner "+str([label,x,y,angle]))
	evidence.get_or_add("panelViews",[]).append({"step":state.guide.step,"label":label,"yawDegrees":yaw,"pitchDegrees":-13,"visibleMarginDegrees":margin})
	await capture(label)
	check(stationary.is_equal_approx(active_surface().global_transform),"looking at controls preserves panel "+label)
	if state.guide.step=="safety":neutral("R")
	pose(prior)
	await frames(5)

func inspect_panel_pixels(label,images):
	# 在 2D 纹理中先选取颜色平坦的区域，按 94° 视场投影到真实左右眼纹理。
	# 每个采样点允许 1 像素投影误差，输出大色差区域和两眼局部图供人工复核。
	var reference=game.screen_view.get_texture().get_image()
	var board=active_surface().global_transform
	var half=sim.sz*.5
	var projection=half/tan(deg_to_rad(47.))
	var samples=[]
	for y in range(15,990,10):
		for x in range(15,710,10):
			var center=reference.get_pixel(x,y)
			var acceptable=true
			for offset in [Vector2i(-4,0),Vector2i(4,0),Vector2i(0,-4),Vector2i(0,4)]:
				var d=reference.get_pixel(x+offset.x,y+offset.y)-center
				if absf(d.r)+absf(d.g)+absf(d.b)>.10:
					acceptable=false
					break
			if acceptable:samples.append([x,y,center,board*Vector3((x/720.-.5)*game.PANEL_SIZE.x,(.5-y/1000.)*game.PANEL_SIZE.y,0.)])
	var proof=Image.create_empty(3*360,500,false,Image.FORMAT_RGB8)
	reference.convert(Image.FORMAT_RGB8)
	reference.resize(360,500,Image.INTERPOLATE_LANCZOS)
	proof.blit_rect(reference,Rect2i(0,0,360,500),Vector2i.ZERO)
	for j in 2:
		var inverse=sim.eye_transforms[j].affine_inverse()
		var misses=0
		var blocks={}
		for row in samples:
			var ray=inverse*row[3]
			var x=floori(half+ray.x*projection/(-ray.z))
			var y=floori(half-ray.y*projection/(-ray.z))
			if x<1 or y<1 or x>=sim.sz-1 or y>=sim.sz-1:continue
			var best=INF
			for ix in range(x-1,x+2):
				for iy in range(y-1,y+2):
					var d=images[j].get_pixel(ix,iy)-row[2]
					best=minf(best,absf(d.r)+absf(d.g)+absf(d.b))
			if best>.33:
				misses+=1
				var zone="%d_%d"%[floori(row[0]/120.),floori(row[1]/125.)]
				blocks[zone]=blocks.get(zone,0)+1
		for py in 500:
			for px in 360:
				var ray=inverse*(board*Vector3(((px+.5)/360.-.5)*game.PANEL_SIZE.x,(.5-(py+.5)/500.)*game.PANEL_SIZE.y,0.))
				var x=floori(half+ray.x*projection/(-ray.z))
				var y=floori(half-ray.y*projection/(-ray.z))
				if x>=0 and x<sim.sz and y>=0 and y<sim.sz:proof.set_pixel((j+1)*360+px,py,images[j].get_pixel(x,y))
		var stat={"label":label,"eye":j,"flatSamples":samples.size(),"outliers":misses,"fraction":float(misses)/maxi(1,samples.size()),"regions":blocks}
		if label in ["转头读安全须知","转头看低手位拖动"] or pointing_at:
			var ray=inverse*game.ray_hit.global_position
			var xc=floori(half+ray.x*projection/(-ray.z))
			var yc=floori(half-ray.y*projection/(-ray.z))
			var gold=0
			for i in range(maxi(0,xc-8),mini(sim.sz,xc+9)):
				for k in range(maxi(0,yc-8),mini(sim.sz,yc+9)):
					var px=images[j].get_pixel(i,k)
					if px.r>.65 and px.g>.35 and px.r>px.g and px.g>1.5*px.b:gold+=1
			stat["goldPixels"]=gold
			delayed_visibility_checks.append([gold>=42,"gold dot visible in rendered image "+str([label,j,gold])])
		evidence.get_or_add("projectionAudit",[]).append(stat)
		print("PANEL ",JSON.stringify(stat))
		check(samples.size()>1500,"projected panel samples "+str([label,j]))
		# 历史快照仍可用于复现此前的遮挡。当前工程对两眼分别设定色差上限。
		# 点击安全卡、拖动时间轴时，允许橙色指示光束占用少数平坦色块。
		if "--protect-visibility" in OS.get_cmdline_user_args():
			var allowance=0.004 if label in ["转头读安全须知","转头看低手位拖动"] or pointing_at else 0.001
			delayed_visibility_checks.append([stat.fraction<=allowance,"visible controls "+str([label,j,misses,samples.size()])])
	check(proof.save_png(output.path_join("原图与双眼-"+label+".png"))==OK,"rectified panel saved "+label)

func wait_for(condition:Callable,explanation:String,milliseconds:=2500)->bool:
	var limit=Time.get_ticks_msec()+milliseconds
	while not condition.call() and Time.get_ticks_msec()<limit:
		await process_frame
	var success=bool(condition.call())
	check(success,explanation)
	return success

func touch_object(id:String,point:Vector3,value:float,delay:=4):
	send(id,point,point+Vector3(.025,-.04,-.75),value)
	await frames(delay)

func push_power(id:String,on:bool,expected:bool):
	var bay=game.instrument.bay
	var a=state.safety
	var point=(bay.power_on if on else bay.power_off).global_position
	var rev=a.revision
	await touch_object(id,point,0.)
	await touch_object(id,point,1.)
	check(a.powered==expected and a.revision!=rev,"push "+str([id,on,expected]))
	check(bay.beacon.visible==expected and game.instrument.beam.visible==expected,"warning light and beam "+str([on,expected]))
	await touch_object(id,point,0.)
	neutral(id)
	await frames(4)
	remember("power on" if on else "power off")

func slide(id:String,value:float):
	var a=state.safety
	var bay=game.instrument.bay
	var start=bay.handle.global_position
	var p=a.door
	var held=a.carrier
	await touch_object(id,start,0.)
	await touch_object(id,start,1.)
	check(a.door_owner==id and bay.door_owner==id,"grasp handle "+str([id,p,value]))
	if a.door_owner!=id:return
	var end=start+Vector3.RIGHT*(value-p)*bay.TRAVEL
	for j in range(1,10):
		var pt=start.lerp(end,j/9.)+Vector3.UP*.016*sin(PI*j/9.)
		await touch_object(id,pt,1.,2)
		check(a.door_owner==id and a.carrier==held and not a.powered,"dual ownership "+str([j,id,value,held]))
		check(absf(bay.handle.global_position.y-start.y)<.0001 and absf(bay.handle.global_position.z-start.z)<.0001,"door one axis "+str([value,j]))
	var expected=1. if value>.9 else 0. if value<.10 else value
	check(absf(a.door-expected)<.0001 and not a.can_power(),"end stop and interlock "+str(value))
	var direction=a.assist_direction()
	if direction!=0.:expected=1. if direction>0. else 0.
	await touch_object(id,end,0.)
	neutral(id)
	if not await wait_for(func():return not a.door_moving(),"assist glide completed"):return
	await frames(5)
	check(not a.door_owner and absf(a.door-expected)<.0001,"release and settle "+str([value,expected,a.door]))
	remember("slide "+str(value))

func take_sample(id:String,idx:int):
	var bay=game.instrument.bay
	var p=bay.samples[idx].global_position
	await touch_object(id,p,0.)
	await touch_object(id,p,1.)
	check(state.safety.carrier==id and bay.carrier==id and state.safety.sample_id==idx,"sample acquired "+str([id,idx]))
	remember("take "+str(idx))

func place_sample(id:String,target:Vector3,destination:String,tracking_loss:=false):
	var bay=game.instrument.bay
	var a=state.safety
	var from=game.controls[id].grip.global_position
	for i in range(1,12):
		var u=i/11.
		await touch_object(id,from.lerp(target,u)+Vector3.BACK*.12*sin(u*PI),1.,2)
	check(bay.valid and bay.landing==destination,"correct drop target "+destination)
	if tracking_loss:
		hands[id].invalidate_pose("aim")
		await frames(5)
		check(not a.carrier and not bay.carrier and a.location!="slot" and not a.powered,"cannot commit on lost tracking above slot")
		await touch_object(id,target,.48)
		check(not a.carrier and game.controls[id].blocked,"half trigger after loss over slot")
		lockouts+=1
	else:
		await touch_object(id,target,0.)
		check(not a.carrier and not bay.carrier and a.location==destination,"release sample in "+destination)
	neutral(id)
	await frames(4)
	remember("cancel over slot" if tracking_loss else "place "+destination)

func powder_label()->String:
	return "样品 X" if state.powder.sample_name()=="X" else state.powder.sample_name()

func load_sample(index:int):
	var bay=game.instrument.bay
	var a=state.safety
	var powder=state.stage=="powder"
	var name=powder_label() if powder else "未知样品" if a.unknown else "样品 A"
	if powder and state.powder.round_index>0:
		check(a.opened() and not a.powered and state.guide.step=="pick" and not a.can_power(),"保持开门直接换样 "+name)
	else:
		check(state.guide.step=="open" and not state.can_turn and a.closed(),"先开门 "+name)
		if errors:return
		if not journey_only:
			if menu_audit and not a.unknown:await closed_panel("开门"+name)
			await push_power("R",true,false)
			check(state.guide.step=="open" and a.message!="","未装样禁止开机 "+name)
			var start_angle=state.theta
			await send_rim("L","wheel",0.,1.)
			check(not state.hold and state.theta==start_angle,"出束前手轮锁定")
			await rest()
			await reverse_handle()
			await slide("R",.18)
			check(not a.opened() and state.guide.step=="open" and a.location=="rack","短拉后在原处停下")
		await slide("R",.65)
	check(a.opened() and state.guide.step=="pick" and not a.carrier,"自动滑开后取样 "+name)
	if errors:return
	await take_sample("R",index)
	check(state.guide.step=="load" and not a.door_owner and a.carrier=="R","直接送入中央槽 "+name)
	if errors:return
	if not journey_only and not powder and not a.unknown:
		await look_at_controls("转头看装样提示")
		await place_sample("R",bay.slot.global_position,"slot",true)
		if errors:return
		await take_sample("R",index)
	await place_sample("R",bay.slot.global_position,"slot")
	if not await wait_for(func():return a.seated,"托架到达测角中心 "+name):return
	check(bay.samples[index].global_position.distance_to(game.instrument.crystal.global_position)<.0001,"样品落在光路中心 "+name)
	check(state.guide.step=="close" and a.opened() and not a.can_power(),"开门联锁 "+name)
	if not journey_only:await push_power("R",true,false)
	await slide("R",.42)
	check(state.guide.step=="power" and a.can_power(),"关门才允许出束 "+name)
	if menu_audit and not a.unknown:await closed_panel("开机"+name)
	await push_power("R",true,true)
	if errors:return
	if not journey_only:
		var h=bay.handle.global_position
		await touch_object("R",h,0.)
		var rev=a.revision
		await touch_object("R",h,1.)
		await touch_object("R",h+Vector3.RIGHT*.35,1.)
		check(a.revision>rev and a.powered and a.closed() and not a.door_owner,"出束后柜门锁定 "+name)
		await rest()
	await capture("装入"+name)
	check(a.powered and a.on_count==1,"出束成功 "+name)

func unload_sample(index:int):
	var a=state.safety
	var bay=game.instrument.bay
	var unknown=a.unknown
	var powder=state.stage=="powder"
	var exchange=powder and state.powder.round_index<2
	check(state.guide.step=="power_off" and a.powered and not state.can_turn,"return with warning light "+str(index))
	if not unknown:check(not state.study.unlocked() and not state.guide.finished,"report locked before shutdown")
	if errors:return
	if menu_audit and not unknown:await closed_panel("关机")
	await push_power("R",false,false)
	check(a.off_count==a.on_count and state.guide.step=="unlock","power off before removal")
	await slide("R",.926)
	if not await wait_for(func():return a.carrier_position==0. and state.guide.step=="remove","carrier returns to front"):return
	await take_sample("R",index)
	check(state.guide.step=="return" and a.location=="hand","move sample to rack")
	await place_sample("R",bay.to_global(bay.rest(index)),"rack")
	if exchange:
		check(a.opened() and a.location=="rack" and not a.powered and state.guide.step=="pick" and state.powder.phase=="load" and a.sample_id==state.powder.rack_id(),"样品归架后直接取下一份")
		check(state.guide.safety_log.back().returned and not state.guide.safety_log.back().shut and state.guide.safety_log.back().carrier_home,"真实归架与开门记录")
		remember("continuous exchange")
		return
	check(state.guide.step=="empty" and a.returned and a.opened(),"must close empty cabinet")
	if not unknown:
		check(not state.study.unlocked() and not state.guide.finished,"report locked until last door release")
		await capture(powder_label()+" 卸样归架" if powder else "样品 A 卸样归架")
	if errors:return
	await slide("R",.35)
	check(a.closed() and a.location=="rack" and not a.powered,"final cabinet safe")
	if unknown:
		check(state.guide.step=="select" and state.study.unlocked(),"研究样品归架后返回探索")
	elif powder:
		check(state.powder.scans.size()==3 and state.guide.step=="powder" and state.powder.phase=="compare" and game.board.visible,"三份样品均归架后对照图谱")
	else:
		check(state.guide.step=="interlude" and not state.first_run.is_empty() and not state.study.unlocked() and game.board.visible,"样品 A 归架后只保留小结")
	remember("safe shutdown")

func face_board():
	var eye=game.rig.to_local(game.camera.global_position)
	pose(Transform3D(Basis.IDENTITY,eye).looking_at(game.rig.to_local(game.board.global_position)))
	await rest()

func powder_sequence():
	var first=state.first_run.duplicate(true)
	check(state.guide.step=="interlude" and not state.study.unlocked() and not find_button("nextSummary").is_empty() and find_button("saveReport").is_empty(),"实验一安全收尾未解锁报告")
	if not await click("nextSummary"):return
	check(state.guide.summary_page==1 and state.first_run==first,"第二页小结保留个人数据")
	if not await click("startPowder"):return
	var p=state.powder
	check(state.stage=="powder" and p.phase=="intro" and state.sample=="石英" and not state.safety.powered,"从石英开始三轮扫描")
	if not await click("powderStart"):return
	for j in 3:
		var index=p.rack_id()
		var label=powder_label()
		check(p.round_index==j and index==[1,2,0][j] and state.sample==["石英","方解石","X"][j] and p.progress==0. and not p.peaks,"全新一轮 "+label)
		await load_sample(index)
		if errors:return
		check(p.phase=="scanning" and p.powered and state.safety.powered and not state.can_turn and game.board.visible,"开机自动扫描 "+label)
		Engine.time_scale=accelerate
		var ready=await wait_for(func():return p.arm>=29.41,"扫描臂越过 29.41° "+label,21000)
		Engine.time_scale=1.
		if not ready:return
		check(p.phase=="scanning" and 0.<p.progress and p.progress<1. and absf(state.theta*2.-p.arm)<1e-5 and p.signal_value==state.signal_value,"扫描数据同步 "+label)
		await face_board()
		await capture(label+(" " if label=="样品 X" else "")+"扫描")
		pose(origin)
		await rest()
		Engine.time_scale=accelerate
		var done=await wait_for(func():return p.phase=="unload" and state.guide.step=="power_off","扫描完成等待关机 "+label,25000)
		Engine.time_scale=1.
		if not done:return
		check(p.progress==1. and p.arm==52. and p.values().size()==6801 and p.peaks.size()==[5,7,11][j] and state.safety.powered,"完整扫描及标峰 "+label)
		await unload_sample(index)
		if errors:return
		check(p.scans.size()==j+1 and state.guide.safety_log.size()==j+2 and not state.study.unlocked() and state.first_run==first,"归架保存本轮记录 "+label)
	check(p.phase=="compare" and not p.found and not p.submissions and state.guide.stowed(state),"安全收尾后独立判断三谱")
	await face_board()
	await capture("三谱对照")
	pose(origin)
	await rest()
	if not await click("powderContinue"):return
	if not await click("powderQuartz"):return
	if not journey_only:
		if not await click("powderSubmit"):return
		check(p.phase=="answer" and not p.note.is_empty() and not p.found and not p.submissions.back().ok and not state.study.unlocked(),"单选后保留判断且不提前揭示答案")
	if not await click("powderCalcite"):return
	if not await click("powderSubmit"):return
	check(p.phase=="evidence" and p.found==p.C_PEAKS and p.submissions.back().ok and not state.study.unlocked(),"双选后展示鉴别证据")
	await face_board()
	await capture("鉴别证据")
	pose(origin)
	await rest()
	if not await click("powderContinue"):return
	if not await wait_for(func():return p.phase=="identified" and p.elapsed>=1.,"完整展示鉴别结论"):return
	check(not state.study.unlocked() and not state.guide.finished and not state.safety.powered,"鉴别正确仍需查看报告")
	if not await click("powderReport"):return
	check(state.stage=="result" and state.guide.step=="report" and state.study.unlocked() and state.study.primary==first and state.guide.finished,"最终报告还原实验一数据")
	check(state.guide.safety_log.size()==4 and p.record().identified==["石英","方解石"] and p.record().quartz==p.Q_PEAKS,"四次安全收尾及鉴别结果")
	evidence["powder"]=p.record()
	evidence["safetyCount"]=state.guide.safety_log.size()

func journey():
	await measure_and_fly()
	if errors:return
	await visit_and_zoom()
	if errors:return
	await observation_screen()
	if errors:return
	await unload_sample(0)
	if errors:return
	await powder_sequence()
	if errors:return
	resulting_data={"main":state.study.primary.restored,"peak":state.study.primary.peak,"dark":state.study.primary.dark}
	await face_board()
	await capture("个人报告")
	pose(origin)
	await rest()
	if menu_audit:await closed_panel("报告","saveReport")
	check(game.anchor.generation==1,"only one heading confirmation in entire lesson")
	if not await click("saveReport"):return
	check(game.saved_file and FileAccess.file_exists(game.saved_file) and game.saved_file.begins_with(OS.get_user_data_dir()),"report saved to isolated user directory")
	if errors:return
	var content=FileAccess.get_file_as_string(game.saved_file)
	check(absf(resulting_data.peak.theta-22.64)<.0001 and absf(resulting_data.dark.theta-24.132)<.0001,"student angles match controlled trajectories")
	for item in [["亮峰","peak"],["首个高角暗点","dark"],["手动复亮","main"]]:
		var measured=resulting_data[item[1]]
		var expected="| %s | %.6f° | %.6f° | %.6f%% |"%[item[0],measured.theta,measured.arm,measured.intensity]
		check(expected in content,"report contains actual student row "+expected)
	preload("res://research_test.gd").copy_bundle(game.saved_file,output.path_join("双手模拟主实验"),check,false)
	await click("closeMenu")
	if menu_audit:
		if not await click("study"):return
		await closed_panel("探索目录","task_scan")
		if not await click("mainReport"):return
	if "--tasks" in OS.get_cmdline_user_args() and not errors:await explore()

# Windows 切出镜像时正式应用会主动暂停自由探索扫描。仅在记录到重新聚焦后，
# 用同一条手柄射线点「继续」，核对已采点保持不变，不直接改写任务状态。
func wait_scan(run:Dictionary,label:String,milliseconds:=11000)->bool:
	var limit=Time.get_ticks_msec()+milliseconds
	var focus_count=evidence.get("mirrorFocusRestored",[]).size()
	while run.state!="done" and Time.get_ticks_msec()<limit:
		await process_frame
		var restores=evidence.get("mirrorFocusRestored",[]).size()
		if restores>focus_count and run.state=="pause" and game.focused:
			focus_count=restores
			var kept=run.points.duplicate(true)
			if not await click("do_pause"):return false
			check(run.state in ["run","done"] and kept==run.points.slice(0,kept.size()),"失焦续扫保留已有数据 "+label)
			evidence.get_or_add("scanResumed",[]).append({"label":label,"points":kept.size(),"frame":sim.rendered})
	check(run.state=="done",label)
	return run.state=="done"

func compare_experiment(kind:String,idx:int,peak:float,width:float):
	var q=state.tasks
	if not await click("task_"+kind):return
	check(q.code==kind and state.guide.step=="task" and not state.safety.powered and state.safety.location=="rack" and state.safety.closed(),"simulated fixture "+kind)
	if errors:return
	var compare=q.comparison
	var baseline=compare.current()
	check(baseline.settings.d==.2 and baseline.settings.wavelength==.154 and baseline.settings.n==16,"standard A "+kind)
	if kind=="d":
		if not await click("do_pause","L"):return
		var prior=baseline.points.size()
		await send_rim("R","wheel",0.,1.)
		await send_rim("R","wheel",16.,1.)
		await rest()
		check(not state.can_turn and not state.hold and prior==baseline.points.size(),"paused automatic comparison remains locked")
		if not await click("do_pause"):return
		await measure("comparisonScan")
	if not await wait_scan(baseline,"baseline complete "+kind):return
	check(baseline.points.size()==1201 and absf(baseline.best.theta-22.64)<.00001,"measured A "+kind)
	if not await click("do_value_"+str(idx),"L"):return
	var series=compare.current()
	if not await wait_scan(series,"second scan complete "+kind):return
	check(series.points.size()==1201 and series.index!=baseline.index and series.family==kind,"new trace "+kind)
	check(absf(series.best.theta-peak)<.0001 and absf(series.width2theta-width)<.0001,"observed peak and width "+kind)
	var different=0
	for name in ["d","wavelength","n"]:
		if series.settings[name]!=baseline.settings[name]:different+=1
	check(different==1 and series.settings[kind]!=baseline.settings[kind],"one variable "+kind)
	evidence.get_or_add("comparisons",[]).append({"variable":kind,"rows":series.points.size(),"peak":series.best,"width":series.width2theta,"settings":series.settings})
	if kind in ["d","wavelength"]:
		await optical_task(kind)
		if errors:return
	if not await click("do_conclude","R"):return
	check(q.completed.get(kind,false),"comparison conclusion "+kind)
	await capture("自动对照-"+kind)
	if kind=="d":
		if not await click("do_manual","R"):return
		check(state.can_turn and state.d==.24,"manual follow-up")
		await turn("L","wheel",18.71)
		if not await click("do_peak","R"):return
		await turn("R","wheel",19.93)
		if menu_audit:
			game.panel.capture_layout=true
			game.board.canvas.capture_layout=true
		if not await click("do_dark","L"):return
		check(series.points.size()==1201 and baseline.points.size()==1201 and q.manual_runs.back().state=="done","manual preserves automatic traces")
		if menu_audit:
			var difference=q.manual_runs.back().peak.theta-series.best.theta
			var left_caption="0.000°" if difference==0. else "< 0.001°"
			var right_caption="0.0000°" if difference==0. else "< 0.0001°"
			var left_texts=game.board.canvas.text_rects.map(func(row):return row.caption)
			var right_texts=game.panel.text_rects.map(func(row):return row.caption)
			check(absf(difference)<.00005 and left_caption in left_texts,"no signed zero on board "+str([difference,left_texts]))
			check(right_texts.any(func(t):return right_caption in t),"no signed zero on panel "+str([difference,right_texts]))
			evidence["manualDifference"]={"degrees":difference,"board":left_texts,"operator":right_texts}
			game.panel.capture_layout=false
			game.board.canvas.capture_layout=false
		if not await click("do_auto","R"):return
	await click("study")

func measure_two_darks():
	var q=state.tasks
	if not await click("task_darks","L"):return
	for i in 2:
		await turn(["L","R"][i],"wheel",[24.15,25.67][i])
		if not await click("do_mark_"+str(i)):return
		check(q.marks[i] and q.marks[i].ok and absf(q.marks[i].theta-state.theta)<.0001,"dark mark "+str(i))
		if errors:return
	for i in 2:
		if not await click("do_look_"+str(i)):return
		check(state.microscopic and state.point==2 and q.dark_index==i and state.theta==q.marks[i].theta,"personal angles in crystal "+str(i))
		var model=game.instrument.lesson3d
		if not await click("do_grow","L"):return
		if not await click("do_eight","R"):return
		check(state.k==8 and state.lesson=="chain" and (model.current.amp>5. if not i else model.current.amp<.04),"first eight contributions "+str(i))
		if not await click("do_full"):return
		check(state.k==16 and model.segments.size()==16,"all arrows "+str(i))
		if i:
			if not await click("do_split","L"):return
			check(state.split_loops and model.segments.size()==16 and model.pieces[8].visible and not model.pieces[0].visible,"dashed second group")
			await capture("第二暗点分组")
		else:
			if not await click("do_pair"):return
	if not await click("do_conclude","R"):return
	check(q.completed.get("darks",false),"two minima conclusion")
	if not await click("do_bench"):return
	await click("study")

func measure_unknown():
	if not await click("task_unknown"):return
	await load_sample(2)
	if errors:return
	var q=state.tasks
	check(q.loaded==2 and state.safety.unknown and state.safety.powered and state.can_turn,"real unknown instrument loaded")
	await turn("L","wheel",19.56)
	for key in ["peak","half","solve","check"]:
		if not await click("do_"+key):return
	check(q.solutions.size()==1 and q.solutions[0].ok and q.solutions[0].sample=="U-03","measured unknown")
	if not await click("finishUnknown","L"):return
	await unload_sample(2)

func scan_and_count():
	var q=state.tasks
	if not await click("task_scan"):return
	if not await click("do_step_3","L"):return
	if not await click("do_run"):return
	await create_timer(.45).timeout
	if not await click("do_pause","L"):return
	var partial=q.current().points.size()
	check(q.state=="pause" and not state.can_turn and partial>0 and partial<901,"partial sweep")
	await send_rim("L","wheel",0.,1.)
	await send_rim("L","wheel",26.,1.)
	check(not state.hold and q.current().points.size()==partial,"discrete sweep holds when paused")
	await rest()
	if not await click("do_pause"):return
	await create_timer(.32).timeout
	if not await click("do_stop"):return
	check(q.state=="stop" and q.current().points.size()>partial and q.current().points.size()<901,"stopped sweep incomplete")
	var collected=q.current().points.size()
	if not await click("do_step_0"):return
	if not await click("do_run","L"):return
	if not await wait_scan(q.current(),"full 0.5 degree scan",14000):return
	if not await click("do_theory"):return
	if not await click("do_conclude"):return
	check(q.current().points.size()==19 and q.runs[0].points.size()==collected and q.completed.get("scan",false),"manual decision and retained partial scan")
	if not await click("study"):return
	if not await click("task_count","L"):return
	if not await click("do_place_2"):return
	if not await click("do_lock","L"):return
	check(not state.can_turn,"measurement position fixed")
	if not await click("do_time_0"):return
	if not await click("do_repeat","L"):return
	if not await wait_for(func():return q.counts.size()==5,"five short repeated counts",2800):return
	check(q.counts[0].t==.1 and q.counts[0].place==2,"dark count distribution")
	if not await click("do_time_2"):return
	if not await click("do_once"):return
	if not await click("do_stop"):return
	check(not q.counting and q.counts.size()==5,"unfinished count not recorded")
	if not await click("do_time_1"):return
	if not await click("do_repeat"):return
	if not await wait_for(func():return q.counts.size()==10,"five longer measurements",9000):return
	if not await click("do_conclude","L"):return
	check(q.completed.get("count",false) and q.counts[9].t==1.,"two count times compared")
	await capture("重复计数")
	await click("study")

func explore():
	var q=state.tasks
	var before=state.study.primary.duplicate(true)
	if not await click("study"):return
	await capture("探索目录")
	for group in [["d",1,18.71,2.15291],["wavelength",2,24.83,2.94143],["n",2,22.64,1.32396]]:
		await compare_experiment(group[0],group[1],group[2],group[3])
		if errors:return
	await measure_two_darks()
	if errors:return
	await measure_unknown()
	if errors:return
	await scan_and_count()
	if errors:return
	if not await click("mainReport"):return
	check(state.study.primary==before and state.stage=="result" and q.visits.size()==7 and q.completed.size()==7,"seven tasks preserve main record")
	if not await click("saveReport","R"):return
	var report=FileAccess.get_file_as_string(game.saved_file)
	for section in ["两个暗点","U-03","采样步长","计数时间"]:check(report.contains(section),"report section "+section)
	preload("res://research_test.gd").copy_bundle(game.saved_file,output.path_join("双手模拟探索"),check)
	resulting_data["exploration"]={"codes":q.completed.keys(),"sample":q.solutions[0].sample,"partial":q.runs[0].points.size(),"counts":q.counts.size(),"darkReadings":q.marks}
	await click("closeMenu")
	if menu_audit:
		# 主线与七项测量都已导出，再触发唯一一次主动重新定向，随后重开。
		remember_parts("bench")
		await explicit_reorientation()
		if errors:return
		check(state.study.primary==before and state.guide.step=="report","explicit recenter retains all reports")
	await tools_menu()
	if not await click("requestReset"):return
	if not await click("reset"):return
	check(not state.study.unlocked() and not state.safety.powered and state.safety.location=="rack" and state.safety.closed() and not state.peak and state.theta==18.,"restart without stale lock or data")

func measure_and_fly():
	check(state.guide.step=="peak" and state.signal_value>99. and not state.study.unlocked(),"亮峰可以标记")
	if not await click("peak"):return
	check(state.guide.step=="peak_reason" and state.peak and not state.can_turn,"亮峰原理等待确认")
	if not await click("findDark"):return
	check(state.guide.step=="dark" and state.can_turn and not state.dark and find_button("dark").is_empty(),"未到第一暗点不显示标记按钮")
	if menu_audit:await closed_panel("寻暗")
	await turn("R","wheel",24.16)
	await turn("R","fine",24.132)
	if not await click("dark"):return
	check(state.guide.step=="pair" and not state.can_turn and state.dark and state.peak and absf(state.delta-1.492)<.00015,"保留本次暗点")
	if errors:return
	captured_bench=state.spans.A.duplicate(true)
	if menu_audit:await closed_panel("亮暗对照")
	var old=state.reading()
	var history=state.attempts.duplicate(true)
	var heading=game.anchor.reference
	if not journey_only:
		await tools_menu()
		if not await click("review"):return
		if not await click("reviewPrev"):return
		if menu_audit:await closed_panel("步骤回看")
		if not await click("closeMenu"):return
		check(state.reading()==old and state.attempts==history and state.safety.powered and not state.can_turn,"回看保留测量")
		compare_parts("review")
	pose(origin*Transform3D(Basis.from_euler(Vector3(-.22,-.58,0)),Vector3.ZERO))
	await rest()
	if not await click("fly"):return
	var begin=game.flight_start
	var start_frame=sim.rendered
	var tracked=0
	if route=="skip":
		if not await click("skip"):return
	pose(origin)
	if route=="full":
		check(state.stage=="flight" and game.Config.TRANSITION_SECONDS==6.,"沿光束穿入")
		for u in [.21,.43,.70,.82]:
			if not await wait_for(func():return game.flight_u>=u and state.stage=="flight","穿梭 %.2f"%u,3500):return
			var watch=Basis.from_euler([Vector3(.01,.29,0.),Vector3.ZERO,Vector3(-.08,-.33,.01),Vector3.ZERO][tracked])
			pose(origin*Transform3D(watch,Vector3.ZERO))
			await frames(5)
			check(game.camera.global_basis.is_equal_approx(watch) and game.anchor.reference.is_equal_approx(heading),"自然转头 "+str(tracked))
			check(state.reading()==old and state.spans.A==captured_bench,"穿梭保留测量 "+str(tracked))
			if tracked==0 and not journey_only:
				sim.focused=false
				sim.session_visible.emit()
				await frames(4)
				var paused=game.flight_u
				await create_timer(.18).timeout
				check(game.flight_u==paused and game.flight_paused_at>=0,"失焦暂停")
				sim.focused=true
				sim.session_focussed.emit()
				await frames(6)
				check(game.flight_u>paused and game.flight_paused_ms>=150,"重新聚焦继续")
			if tracked==1:await capture("光束内部")
			tracked+=1
	if not await wait_for(func():return state.stage=="micro" and state.guide.step=="path","穿入后直接进入三维光路",3500):return
	var elapsed=game.fade_start-begin-game.flight_paused_ms
	if route=="full":check(elapsed>=5999 and elapsed<6800,"完整六秒穿梭")
	else:check(elapsed>=0 and elapsed<5500,"主动跳过穿梭")
	await create_timer(.31).timeout
	await rest()
	check(not game.vr_curtain.visible and state.point==1 and state.k==2 and state.propagation and state.tour.cue=="intro","到达后先读光程差说明")
	check(state.reading()==old and state.snapshot==state.dark and state.spans.A==captured_bench and not state.observed_dark,"到达后保留个人暗点")
	check(game.camera.global_position.distance_to(travel.SITES[1]+Vector3.UP*eye_height)<.0001 and game.camera.global_basis.is_equal_approx(Basis.IDENTITY),"穿梭后保留朝向和眼高")
	arrivals[route]={"ms":elapsed,"pauseMs":game.flight_paused_ms,"headSamples":tracked,"frames":sim.rendered-start_frame,"transform":str(game.camera.global_transform),"reading":old,"snapshot":state.snapshot.duplicate(true),"k":state.k,"site":state.point,"phase":state.pair_phase_deg()}
	await capture("00-晶面之间")

func cue(name:String,limit=35000):
	Engine.time_scale=accelerate
	var ok=await wait_for(func():return state.tour.cue==name and game.restore_fade<0.,"自动演示 "+name,limit)
	Engine.time_scale=1.
	await frames(4)
	if ok:
		check(state.spans.A==captured_bench and state.snapshot==state.dark and state.safety.powered,"演示不改原始记录 "+name)
		check(not state.can_turn and not game.board.visible,"只观察当前物理量 "+name)
		remember(name)
	return ok

func model_controls():
	var obs=game.instrument.observation
	var guided=obs.guided
	var before=guided.global_transform
	var console=game.vr_screen.global_transform
	var values=[state.peak.duplicate(true),state.dark.duplicate(true),state.reading(),state.snapshot.duplicate(true)]
	var pivot=guided.global_position
	var origin_r=hand_location("R")
	send("R",origin_r,pivot)
	await frames(3)
	check(game.latest_target.R=="model" and game.model_cursor.visible,"右手指向光路并显示定位点")
	hands.R.set_input("stick",Vector2(0.,1.))
	await frames(20)
	hands.R.set_input("stick",Vector2.ZERO)
	await rest()
	var enlarged=obs.factor
	check(enlarged>1. and guided.global_position.distance_to(pivot)<.003,"围绕右手命中点缩放")
	var origin_l=hand_location("L")
	send("L",origin_l,pivot)
	await frames(4)
	send("L",origin_l,pivot,1.)
	await frames(4)
	check(obs.holder=="L","左手扳机抓取模型")
	for i in range(1,7):
		send("L",origin_l,pivot+Vector3(.018,.009,0.)*i,1.)
		await frames(3)
	var displacement=guided.global_position.distance_to(pivot)
	send("L",origin_l,pivot+Vector3(.108,.054,0.))
	await rest()
	check(not obs.holder and displacement>.055 and game.vr_screen.global_transform==console,"拖动光路时说明板保持原位")
	await secondary("R")
	check(guided.global_transform.is_equal_approx(before) and absf(obs.factor-1.)<.001,"B 恢复模型")
	check(values==[state.peak,state.dark,state.reading(),state.snapshot],"辅助操作不影响个人读数")
	evidence["overheadModel" if state.tour.is_overhead() else "model"]={"zoom":enlarged,"dragM":displacement,"preserveData":true}
	
func visit_and_zoom():
	var t=state.tour
	var obs=game.instrument.observation
	check(obs.mode==1 and not game.can_travel() and t.cue=="intro","第三步自动观察位")
	if not await click("nextCue") or not await cue("path_ready"):return
	check(t.action_label()=="开始播放" and not state.guide.allowed(state,"pausePair"),"先读光程差，再手动开始")
	if not await click("nextCue") or not await cue("incident"):return
	if not journey_only:
		if not await click("pausePair"):return
		var then=t.elapsed
		await frames(20)
		check(state.frozen and t.elapsed==then,"暂停入射段")
		if not await click("pausePair"):return
	if not await cue("exit") or not await cue("triangles") or not await cue("join") or not await cue("bragg"):return
	check(state.theta==state.peak.theta and t.action_id()=="nextCue","回到个人亮峰，等待布拉格方程确认")
	await capture("拼出方程")
	if not journey_only:await model_controls()
	for stage in ["space","lambda","angle"]:
		if not await click("nextCue") or not await cue(stage+"_ready"):return
		check(t.action_label()=="开始播放" and not state.guide.allowed(state,"pausePair"),"预读后手动开始 "+stage)
		if stage=="angle":check(state.theta==15.,"从 15° 开始改变角度")
		if not await click("nextCue") or not await cue(stage+"_hold"):return
		match stage:
			"space":check(state.d==.2 and state.wavelength==.154 and state.theta==state.peak.theta,"间距归位，角度不变")
			"lambda":
				check(state.d==.2 and state.wavelength==.168 and state.theta==state.peak.theta,"增大波长，角度不变")
				await capture("波长拉伸")
			"angle":check(state.theta==27. and state.d==.2 and state.wavelength==.154,"只转动角度到 27°")
	if not await click("nextCue") or not await cue("return_lab"):return
	check(not t.timed() and state.theta==state.dark.theta,"静态讲解后进入晶体")
	if not await click("screenSite"):return
	check(obs.mode==2 and state.point==2 and state.guide.step=="sweep" and state.k==16,"进入完整晶体")

func observation_screen():
	var t=state.tour
	if not await cue("launch"):return
	check(absf(state.theta-state.peak.theta)<1e-5,"第一幕回到亮峰")
	if not await click("nextCue"):return
	if not await cue("ride"):return
	if route=="skip":
		if not await click("skipRide"):return
	else:
		if not await wait_for(func():return t.elapsed>=1.35,"第一幕随波前进",4000):return
		pose(origin*Transform3D(Basis(Vector3.UP,.32),Vector3.ZERO))
		await frames(6)
		check(game.camera.global_basis.is_equal_approx(Basis(Vector3.UP,.32)),"跟随波峰时可转头")
		pose(origin)
		await capture("随波飞行")
	if not await cue("aligned"):return
	pose(origin*Transform3D(Basis.from_euler(Vector3(deg_to_rad(-57.),deg_to_rad(-69.),0.)),Vector3.ZERO))
	await rest()
	await capture("同时出发与重新对齐")
	pose(origin)
	await rest()
	check(state.guide.step=="sweep" and t.action_id()=="nextCue","跳过或飞行均必须阅读同相原理")
	if not journey_only:
		if not await click("replaySweep"):return
		check(t.cue=="ride","第一幕重播")
		if not await click("pauseSweep"):return
		var held=t.elapsed
		await frames(16)
		check(state.frozen and held==t.elapsed,"随波暂停")
		if not await click("skipRide"):return
		check(t.cue=="aligned" and not state.frozen,"暂停时跳过仍回到同相原理")
	if not await click("nextCue") or not await cue("turn_ready"):return
	var guided=game.instrument.observation.guided
	var top=guided.overhead
	check(top.is_visible_in_tree() and not guided.crest.is_visible_in_tree() and not game.instrument.detector_surface.is_visible_in_tree(),"俯视取代旧波场和前屏")
	if not journey_only:await model_controls()
	if not await click("nextCue") or not await cue("turn"):return
	var pose_before=game.camera.global_transform
	Engine.time_scale=accelerate
	var half=await wait_for(func():return t.cue=="turn" and t.elapsed>=4.5,"第二幕到达半程",11000)
	Engine.time_scale=1.
	if not half:return
	check(absf(state.theta-(state.peak.theta+state.dark.theta)/2.)<.0001 and state.signal_value>40. and state.signal_value<43.,"半程实测 16 层约 41%")
	check(top.focus>.99 and absf((top.peaks[1].y-top.peaks[9].y)/top.period-.25)<.02,"半程高亮两峰，接近四分之一周期")
	await capture("半程相消")
	check(game.camera.global_transform.is_equal_approx(pose_before) and t.cue=="turn","转角时观察位不漂移")
	if not await cue("turn_hold"):return
	check(top.is_visible_in_tree() and absf((top.peaks[1].y-top.peaks[9].y)/top.period-.50)<.02,"暗点俯视接近半周期")
	if not await click("nextCue") or not await cue("look_ready"):return
	check(not top.is_visible_in_tree() and guided.crest.is_visible_in_tree() and state.theta==state.dark.theta,"从暗点回到第二层")
	if not await click("nextCue") or not await cue("look"):return
	if route=="skip" and not await click("skipRide"):return
	if not await cue("opposed"):return
	check(state.theta==state.dark.theta and t.action_id()=="nextCue" and not state.observed_dark,"第三幕个人暗点，等待理解两波相消")
	pose(origin*Transform3D(Basis.from_euler(Vector3(deg_to_rad(-56.),deg_to_rad(89.),0.)),Vector3.ZERO))
	await rest()
	await capture("第二层与第十层")
	pose(origin)
	await rest()
	if not await click("nextCue") or not await cue("pairs_ready"):return
	if not await click("nextCue"):return
	for name in ["pairs","collect","sum"]:
		if not await cue(name):return
	check(state.observed_dark and state.guide.step=="cancelled" and state.signal_value>0. and state.signal_value<.01,"第四幕八组累计，保留非零残余")
	await capture("八组合成")
	if not await click("beginRestore"):return
	if not await wait_for(func():return game.restore_fade<0. and state.guide.step=="restore","外部操作台淡入"):return
	check(game.instrument.observation.mode==3 and state.guide.step=="restore" and state.can_turn and state.point==2 and state.k==16,"第五步回到外部反转手轮")
	await turn("R","wheel",22.65)
	check(state.guide.step=="restored" and state.restored and state.signal_value>=99. and not state.hold and not state.can_turn,"松开手轮后解释复亮")
	await capture("复亮")
	if not await click("result"):return
	check(state.stage=="closing" and state.guide.step=="power_off" and not state.study.unlocked(),"返回实验室仍需安全收尾")
