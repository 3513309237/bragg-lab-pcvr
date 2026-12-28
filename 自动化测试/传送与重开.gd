extends SceneTree
## 无窗口空间回归。用预览的物理夹具准备各阶段，进入被测路径后只发送跟踪姿态和按钮。
## 不借助系统 OpenXR 或真实设备。必须指定 --headless --xr-mode off -- <输出目录> --simulate。
const Preview=preload("res://experiment/Preview.gd")
const HIGH=XRPose.XR_TRACKING_CONFIDENCE_HIGH
const START=Transform3D(Basis.IDENTITY,Vector3(0.,1.60,0.))

class SimulatedGame extends "res://main.gd":
	func experiment_interface()->XRInterface:
		return XRServer.primary_interface

class LocalTracking extends XRInterfaceExtension:
	signal session_focussed
	signal session_visible
	signal session_begun
	var head=START
	func _get_name()->StringName:return &"HeadlessSpatialTest"
	func _is_initialized()->bool:return true
	func _initialize()->bool:return true
	func _uninitialize()->void:pass
	func _get_capabilities()->int:return XRInterface.XR_STEREO
	func _get_render_target_size()->Vector2:return Vector2(32,32)
	func _get_view_count()->int:return 2
	func _get_camera_transform()->Transform3D:return head
	func _get_transform_for_view(_view:int,base:Transform3D)->Transform3D:return base*head
	func _get_projection_for_view(_view:int,_aspect:float,_near:float,_far:float)->PackedFloat64Array:
		return PackedFloat64Array([1.,0.,0.,0.,0.,1.,0.,0.,0.,0.,1.,0.,0.,0.,0.,1.])
	func get_session_state():return OpenXRInterface.SESSION_STATE_FOCUSED
	func get_display_refresh_rate():return 0.

var sim=LocalTracking.new()
var head=XRPositionalTracker.new()
var hands={"L":XRControllerTracker.new(),"R":XRControllerTracker.new()}
var game
var checks=0
var failed=[]
var evidence={"device":false,"openxr":false,"cases":[],"buttons":[],"simulation":"XRControllerTracker + XRCamera3D"}
var presses=0
var output=""
var frame_count=0
var flight_ms=-1

func _init():call_deferred("run")
func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failed.append(what)
		printerr("FAIL ",what)

func frames(n:=2):
	for j in n:await process_frame

func tick():
	# 主程序将按墙钟计时。仅固定实验画面的采样时刻，让低速运行也能验证同一帧的跳过按钮。
	if flight_ms>=0 and game.lab.stage=="flight":
		game.flight_start=Time.get_ticks_msec()-flight_ms
	game._process(1./60.)
	frame_count+=1

func move_head(value:Transform3D):
	sim.head=value
	head.set_pose("default",value,Vector3.ZERO,Vector3.ZERO,HIGH)
	await frames()
	tick()

func hand(id:String,where:Vector3,target:Vector3,trigger:=0.,squeeze:=0.):
	var h=hands[id]
	var inv=game.rig.global_transform.affine_inverse()
	var pose=Transform3D(Basis.IDENTITY,where)
	h.set_pose("grip",inv*pose,Vector3.ZERO,Vector3.ZERO,HIGH)
	h.set_pose("aim",inv*pose.looking_at(target,Vector3.UP),Vector3.ZERO,Vector3.ZERO,HIGH)
	h.set_input("trigger",float(trigger))
	h.set_input("grip",float(squeeze))
	await frames()
	tick()
	await frames(1)

func rest(id:String):
	var v=1. if id=="R" else -1.
	var o=game.camera.global_position+Vector3(v*.2,-.42,-.19)
	await hand(id,o,o+Vector3(v*1.8,.41,.53))

func secondary(side:String):
	var h=hands[side]
	h.set_input("secondary",true)
	await frames()
	tick()
	h.set_input("secondary",false)
	await frames()
	tick()
	presses+=1
	evidence.buttons.append(side+"/secondary")

func click(id:String,side:="R")->bool:
	await frames(2)
	tick()
	if id in ["tools","settings","requestReset"] and game.panel.menu=="":
		await secondary("L")
		check(game.panel.menu=="tools","左手 Y 打开辅助菜单")
		if id=="tools":return game.panel.menu=="tools"
		await frames(2)
		tick()
	var surface=game.control_surface()
	for item in game.panel.actions:
		if item.id!=id:continue
		var p=item.rect.get_center()
		var target=surface.to_global(Vector3((p.x/720.-.5)*game.PANEL_SIZE.x,(.5-p.y/1000.)*game.PANEL_SIZE.y,0.))
		var eye=game.camera.global_position
		var o=eye+Vector3(0,-.32,0.)+(target-eye).normalized()*.19
		await hand(side,o,target)
		check(game.panel.hot==id,"按键命中 "+id+"，实际 "+game.panel.hot)
		if game.panel.hot!=id:return false
		await hand(side,o,target,1.)
		await rest(side)
		presses+=1
		evidence.buttons.append(side+"/"+id)
		return true
	check(false,"缺少按钮 "+id+" / "+game.lab.guide.step+" / "+game.panel.menu)
	return false

func fixture(kind:String):
	var s=Preview.session()
	check(Preview.prepare(s,kind),"初始化 "+kind)
	s.preview_mode=false
	game.cancel()
	game.lab=s
	game.panel.s=s
	game.panel.menu=""
	game.last_stage=""
	game.last_step=""
	game.fixed_zone=""
	game.sync()
	tick()
	await rest("L")
	await rest("R")

func floor_of(pos:Vector3)->Vector3:
	return Vector3(pos.x,0.,pos.z)

func fixed_nodes()->Array:
	var inst=game.instrument
	return [game.vr_screen,game.board,inst.detector_surface,inst.micro_axis,inst.micro_fine_axis,inst.axis,inst.fine_axis]

func same_measures()->Array:
	var s=game.lab
	return [s.reading(),s.k,s.point,s.guide.step,s.safety.powered,s.safety.location,s.guide.finished,s.time_cursor]

func teleport(label:String,goal:Vector3,valid:bool,side:="R"):
	var before=game.camera.global_position
	var anchor=game.anchor.reference
	var measurements=same_measures()
	var fixed=fixed_nodes().map(func(n):return n.global_transform)
	var o=before+Vector3(.19 if side=="R" else -.19,-.34,-.145)
	await hand(side,o,goal)
	await hand(side,o,goal,0.,1.)
	var proposed=game.nav.valid
	check(game.nav.targeting and game.nav.owner==side,label+" 侧握预览")
	check(game.nav.landing.distance_to(goal)<.0001,label+" 射线投影")
	check(proposed==valid,label+" 预览有效性")
	await hand(side,o,goal,1.,1.)
	await rest(side)
	tick() # 同帧松开扳机和侧握时，主入口先解除扳机，再于下一帧收起预览。
	var after=game.camera.global_position
	var intended=goal if valid else floor_of(before)
	var residual=1000.*floor_of(after).distance_to(intended)
	check(residual<1.,label+" 传送确认，落点偏差 %.3f mm"%residual)
	check(absf(before.y-after.y)<.0001,label+" 高度不突跳")
	check(not game.nav.targeting and not game.busy(),label+" 释放侧握和扳机")
	check(game.anchor.reference==anchor,label+" 朝向基准")
	check(same_measures()==measurements,label+" 保留实验值和教学步骤")
	for i in fixed.size():
		check(fixed[i].is_equal_approx(fixed_nodes()[i].global_transform),label+" 固定组件 "+str(i))
	evidence.cases.append({"label":label,"side":side,"goal":str(goal),"expected":valid,"preview":proposed,"actual":str(after),"error_mm":residual})
	if residual>=1.:
		# 失败后回到固定位置，防止一个失败落点污染后续独立案例。
		game.recall_console()
		tick()
		await rest(side)

func panel_space():
	await fixture("peak")
	var base=game.nav.position
	await teleport("操作面板正下方",floor_of(game.vr_screen.global_position),false)
	await teleport("防护柜内部",Vector3(.18,0.,-.9),false,"L")
	await teleport("默认面板靠外 26 cm",floor_of(game.vr_screen.to_global(Vector3(0.,0.,-.26))),false)
	await teleport("默认面板背后 32 cm 仍在底座安全范围",floor_of(game.vr_screen.to_global(Vector3(0.,0.,-.32))),false)
	await teleport("右侧屏幕旁空地",base+Vector3(1.33,0.,.87),true)
	await teleport("返回仪器中心",base,true,"L")
	for spec in [["最近下倾","nearPanel",3,"tiltDown",5,.84,-.35],["最远上倾","farPanel",7,"tiltUp",10,1.22,.44]]:
		await click("settings")
		for i in spec[2]:await click(spec[1])
		for i in spec[4]:await click(spec[3])
		await click("closeMenu")
		var name=spec[0]
		check(absf(game.nav.reach-spec[5])<.001 and absf(game.nav.tilt-spec[6])<.001,name+" 已调整")
		for edge in [-1.,1.]:
			var point=game.vr_screen.to_global(Vector3(.46*game.PANEL_SIZE.x*edge,.48*game.PANEL_SIZE.y*edge,0.))
			await teleport(name+" 边缘 "+str(edge),floor_of(point),false,"L" if edge<0. else "R")
		var axis=floor_of(game.vr_screen.global_basis.z).normalized()
		var tilt_span=.5*game.PANEL_SIZE.y*absf(sin(game.nav.tilt))
		var boundary=floor_of(game.vr_screen.global_position)-axis*(tilt_span+.26)
		check(not game.board.clear_foot(boundary),name+" 边界在人身净空内")
		await teleport(name+" 倾角投影外 26 cm",boundary,false,"L")
	await click("settings")
	await click("defaults")
	await click("closeMenu")
	check(absf(game.nav.reach-1.)<.001 and absf(game.nav.tilt)<.001,"复位面板距离和角度")
	await teleport("仪器左侧可用空地",base+Vector3(-1.1,0.,.88),true,"L")
	await secondary("R")
	check(floor_of(game.camera.global_position).distance_to(base)<.001,"返回仪器操作位")
	await teleport("仪器内部",base+Vector3(0.,0.,-1.76),false)
	for kind in ["pair","chain","restore"]:
		await fixture(kind)
		var position=game.camera.global_transform
		var measured=same_measures()
		check(game.is_micro() and not game.can_travel() and not game.relocate(game.nav.position+Vector3.RIGHT*.5),"教学中禁止传送 "+kind)
		check(position.is_equal_approx(game.camera.global_transform) and measured==same_measures(),"教学站位和测量不变 "+kind)

func board_space():
	await fixture("report")
	var b=game.board
	var base=game.nav.position
	var prior=same_measures()
	var o=game.camera.global_position+Vector3(-.18,-.29,-.22)
	var down=b.handle.global_position
	var radius=b.radius
	var goal=base+Vector3(-sin(1.12)*radius,1.80,-cos(1.12)*radius)
	await hand("L",o,down)
	await hand("L",o,down,1.)
	check(b.holder=="L","左手扣住可移动看板上沿")
	await hand("L",o,goal,1.)
	await rest("L")
	var moved=b.global_transform
	check(b.visible and not b.holder and not game.busy(),"松手后固定看板")
	check(moved.origin.x<base.x-.70 and moved.origin.y>1.55,"看板已向左移动并升高")
	check(moved.is_equal_approx(b.proposed_pose(false)),"看板保留机柜净空")
	check(prior==same_measures(),"移动看板不改测量")
	await teleport("移动后看板中心",floor_of(moved.origin),false)
	for signum in [-1.,1.]:
		var edge=b.to_global(Vector3(signum*b.dimensions.x*.44,0,0))
		await teleport("移动后看板边缘 "+str(signum),floor_of(edge),false,"L" if signum<0 else "R")
	await click("settings")
	await click("closeMenu")
	check(b.global_transform.is_equal_approx(moved),"退出设置保留看板位置")
	await click("tools")
	await click("boardFold")
	check(not b.visible,"看板已收起")
	var open_foot=floor_of(moved.origin)+Vector3(0.,0.,.20)
	await teleport("收起看板后旧位置前方可用",open_foot,true,"L")
	await try_occupied("boardFold",moved,prior)
	await click("tools")
	await click("boardFold")
	if game.panel.menu=="boardBlocked":await click("recall")
	await click("tools")
	await click("boardFold")
	check(b.visible and b.global_transform.is_equal_approx(moved),"回位后能展开原布局")
	await click("tools")
	await click("boardReset")
	check(b.visible and b.global_transform.is_equal_approx(b.proposed_pose(true)) and not b.global_transform.is_equal_approx(moved),"复位看板")
	var default_pos=b.global_position
	await click("tools")
	await click("boardFold")
	await teleport("收起后到默认看板前方",floor_of(default_pos)+Vector3(0.,0.,.20),true)
	await try_occupied("boardReset",b.global_transform,prior)
	await click("tools")
	await click("boardReset")
	if game.panel.menu=="boardBlocked":await click("recall")
	check(floor_of(game.camera.global_position).distance_to(base)<.001,"仅明确返回操作位后才移动")
	await click("tools")
	await click("boardReset")
	check(b.visible and b.global_position.is_equal_approx(default_pos),"回站后能恢复默认看板")
	await teleport("复位看板前的空地",base+Vector3(-.9,0.,.44),true)

func try_occupied(id:String,expected:Transform3D,prior:Array):
	var eye=game.camera.global_transform
	await click("tools")
	await click(id)
	var blocked=game.panel.menu=="boardBlocked"
	check(blocked and game.board.folded and not game.board.visible,"站在看板预定位置，不在身上展开 "+id)
	check(game.camera.global_transform.is_equal_approx(eye) and game.board.global_transform.is_equal_approx(expected),"看板被挡时不挪动用户或旧布局 "+id)
	check(same_measures()==prior,"看板收放不改测量 "+id)
	if blocked:await click("closeMenu")
	elif not game.board.folded:
		await click("tools")
		await click("boardFold")

func side_menu_orientation():
	await fixture("peak")
	var initial=game.anchor.reference
	var gen=game.anchor.generation
	var desk=game.recall_frame
	var normal=game.vr_screen.global_transform
	var side=-atan2(game.Config.LAB_PANEL_OFFSET.x,-game.Config.LAB_PANEL_OFFSET.z)
	await move_head(Transform3D(Basis(Vector3.UP,side),START.origin))
	await click("settings")
	await click("align")
	check(game.panel.menu=="reorient","打开重新定向")
	await move_head(START)
	var delta=absf(rad_to_deg(game.anchor.yaw_of(game.vr_screen.global_transform)))
	evidence["orientation_return"]={"start_deg":rad_to_deg(side),"end_error_deg":delta}
	check(delta<1.,"转回正前方后，确认卡仍能正视 "+str(delta))
	check(game.anchor.reference==initial and game.anchor.generation==gen and game.recall_frame==desk,"确认前不重排实验台")
	var new_card=game.vr_screen.global_transform
	await move_head(Transform3D(Basis(Vector3.UP,.025),START.origin+Vector3(.022,0.,.01)))
	check(game.vr_screen.global_transform.is_equal_approx(new_card),"小幅转头和侧移不抖动")
	await click("cancelFront")
	check(game.anchor.reference==initial and game.anchor.generation==gen and game.vr_screen.global_transform.is_equal_approx(normal),"取消时还原右侧操作区")
	await click("closeMenu")
	await move_head(START)

func restart():
	await fixture("report")
	check(game.lab.guide.step=="report" and game.lab.guide.finished,"报告已解锁")
	var anchor=game.anchor.reference
	var initial_count=game.anchor.generation
	await teleport("报告页从仪器前绕至左侧",Vector3(-1.80,0.,.69),true)
	await teleport("报告页停在安全须知侧面",Vector3(-1.80,0.,-1.08),true)
	await secondary("R")
	check(floor_of(game.camera.global_position).distance_to(game.site_anchor(0))<.001,"右手 B 从机柜侧面返回")
	check(game.lab.guide.step=="report" and game.lab.guide.finished,"复位保留报告")
	await teleport("报告页在右后方空地重开",Vector3(1.,0.,1.18),true)
	await click("requestReset")
	await click("reset")
	var eye=game.camera.global_position
	var notice=game.control_surface()
	var normal_distance=notice.global_basis.z.dot(eye-notice.global_position)
	evidence["restart"]={"eye":str(eye),"notice":str(notice.global_position),"front_m":normal_distance}
	check(game.lab.guide.step=="safety" and notice==game.safety_card and notice.is_visible_in_tree(),"重开后显示安全须知")
	check(normal_distance>.75 and normal_distance<1.5,"重开后须知正面可读，法向距离 %.5f m"%normal_distance)
	check(floor_of(eye).distance_to(game.site_anchor(0))<.001,"重开后回操作位")
	check(game.anchor.reference==anchor and game.anchor.generation==initial_count,"重开不再次定向")
	check(not game.can_travel() and not game.lab.guide.finished,"重开保留安全锁")
	if normal_distance>.75:
		await click("acceptSafety")
		check(game.lab.guide.step=="open","射线确认安全须知后先开门")

func flight(setting:String,distance:float):
	await fixture("peak")
	await click("settings")
	await click("defaults")
	if setting=="nearPanel":
		for j in 3:await click(setting)
	if setting=="farPanel":
		for j in 4:await click(setting)
	await click("closeMenu")
	check(absf(game.nav.reach-distance)<.001,"穿梭前面板距离 "+setting)
	var before=game.anchor.reference
	await teleport("穿梭前走到空地",Vector3(-2.,0.,2.),true)
	var displacement=Vector3(.631,0,-.694)
	await move_head(Transform3D(Basis.IDENTITY,START.origin+displacement))
	check(floor_of(game.camera.global_position).distance_to(Vector3(-2.,0.,2.)+displacement)<.001,"模拟真实侧移已生效")
	await teleport("侧移后传回仪器",game.site_anchor(0),true)
	await click("fly")
	flight_ms=1700
	tick()
	check(game.lab.stage=="flight" and game.instrument.flight.visible,"进入光束内部")
	var surface=game.control_surface()
	var eye=game.camera.global_position
	var dist=surface.global_basis.z.dot(eye-surface.global_position)
	evidence.get_or_add("flights",[]).append({"setting":setting,"reach":distance,"eye":str(eye),"panel":str(surface.global_position),"front_m":dist})
	var expected_radius=floor_of(game.Config.FLIGHT_PANEL_OFFSET).length()*distance
	check(absf(floor_of(surface.global_position-eye).length()-expected_radius)<.001,"穿梭面板沿用距离 "+setting)
	check(dist>.55 and dist<1.45,"穿梭中跳过按钮有合理距离，实测 %.4f m"%dist)
	check(surface.global_position.x-eye.x>.21 and surface.global_position.z-eye.z<-.24,"跳过操作区仍在右前方")
	if dist>.55:
		await click("skip","L")
	else:
		flight_ms=6010
		tick()
	flight_ms=-1
	check(game.lab.guide.step=="path" and game.lab.point==1 and not game.board.visible,"到达截面位")
	check(game.anchor.reference==before,"穿梭保留正前方")
	check(floor_of(game.camera.global_position).distance_to(game.site_anchor(1))<.001,"截面位落脚准确")
	await move_head(START)

func height_and_panel():
	# 在实验室和光屏分别用不同手校准。恢复面板只应影响面板本身。
	evidence["panelReset"]=[]
	for row in [["peak",1.35,"L"],["pair",1.86,"R"]]:
		await fixture(row[0])
		var seat=game.nav.position
		var initial=game.anchor.reference
		var old_generation=game.anchor.generation
		var measured=same_measures()
		await move_head(Transform3D(Basis(Vector3.UP,-.66),Vector3(.16,row[1],.08)))
		await click("settings")
		await click("height",row[2])
		var calibrated=game.nav.height_adjust
		check(absf(calibrated-(game.Config.EYE_HEIGHT-row[1]))<.0001,"按眼高校准 "+str(row))
		check(absf(game.vr_screen.global_position.y-game.camera.global_position.y+.12)<.001,"操作屏与校准眼高相差 12 cm "+str(row))
		if game.board.visible:check(absf(game.board.global_position.y-game.camera.global_position.y+.12)<.001,"看板与校准眼高相差 12 cm "+str(row))
		await click("farPanel")
		await click("tiltUp")
		check(game.nav.reach>1. and game.nav.tilt>0.,"确实改变距离和倾角")
		var physical=game.rig.global_transform
		var eye=game.camera.global_transform
		var station=game.recall_frame
		var wheels=game.instrument.micro_axis.global_transform if game.is_micro() else game.instrument.axis.global_transform
		var screen=game.vr_screen.global_transform
		await click("defaults",row[2])
		var drift_mm=1000.*eye.origin.distance_to(game.camera.global_position)
		evidence.panelReset.append({"session":row[0],"hand":row[2],"height_m":row[1],"before_m":calibrated,"after_m":game.nav.height_adjust,"eye_change_mm":drift_mm})
		check(absf(game.nav.height_adjust-calibrated)<.00001,"面板复位保留站高 "+str(row))
		check(physical.is_equal_approx(game.rig.global_transform) and eye.is_equal_approx(game.camera.global_transform) and drift_mm<1.,"眼位不能随面板移动 "+str(row))
		check(seat==game.nav.position and game.anchor.reference==initial and game.anchor.generation==old_generation,"保留站位与初始朝向")
		check(station==game.recall_frame and wheels.is_equal_approx(game.instrument.micro_axis.global_transform if game.is_micro() else game.instrument.axis.global_transform),"保留手轮与操作区锚点")
		check(game.nav.reach==1. and game.nav.tilt==game.Config.PANEL_TILT and not game.vr_screen.global_transform.is_equal_approx(screen),"只恢复面板距离与倾角")
		check(measured==same_measures(),"面板复位保留读数、联锁、步骤")
		await move_head(START)
		await click("height")
		await click("closeMenu")
		check(absf(game.nav.height_adjust)<.0001,"能够单独重新校准站高")

func run():
	var args=OS.get_cmdline_user_args()
	var runtime=XRServer.find_interface("OpenXR")
	if args.is_empty() or not args.has("--simulate") or DisplayServer.get_name()!="headless" or XRServer.primary_interface or (runtime and runtime.is_initialized()):
		printerr("请使用 --headless --xr-mode off --script <脚本> -- <输出目录> --simulate")
		quit(2)
		return
	output=args[0]
	DirAccess.make_dir_recursive_absolute(output)
	XRServer.add_interface(sim)
	XRServer.primary_interface=sim
	head.name="head"
	head.type=XRServer.TRACKER_HEAD
	XRServer.add_tracker(head)
	for side in hands:
		var h=hands[side]
		h.name="left_hand" if side=="L" else "right_hand"
		h.hand=XRPositionalTracker.TRACKER_HAND_LEFT if side=="L" else XRPositionalTracker.TRACKER_HAND_RIGHT
		h.profile="/interaction_profiles/oculus/touch_controller"
		XRServer.add_tracker(h)
	head.set_pose("default",START,Vector3.ZERO,Vector3.ZERO,HIGH)
	await frames(3)
	game=SimulatedGame.new()
	root.add_child(game)
	game.set_process(false)
	game.audit_mode=true
	game.set_process_input(false)
	sim.session_begun.emit()
	sim.session_focussed.emit()
	await frames(3)
	tick()
	check(game.in_vr and game.head_tracking and not game.calibration.persist,"模拟头显、追踪与独立校准")
	await rest("L")
	await rest("R")
	await click("confirmFront")
	check(game.lab.guide.step=="safety" and game.anchor.generation==1,"开场定位")
	await panel_space()
	await board_space()
	await restart()
	await flight("default",1.)
	await flight("nearPanel",.84)
	await flight("farPanel",1.22)
	await height_and_panel()
	await side_menu_orientation()
	root.use_xr=false
	game.queue_free()
	await frames(3)
	for tracker in [head,hands.L,hands.R]:XRServer.remove_tracker(tracker)
	XRServer.primary_interface=null
	XRServer.remove_interface(sim)
	evidence.merge({"checks":checks,"failed":failed,"engine":Engine.get_version_info().string,"frames":frame_count,"presses":presses})
	var file=FileAccess.open(output.path_join("传送与重开.json"),FileAccess.WRITE)
	if file==null:
		printerr("输出文件不可写")
		quit(2)
		return
	file.store_string(JSON.stringify(evidence,"  ",true,true))
	file.close()
	print("TELEPORT_RESTART checks=",checks," failures=",failed.size()," cases=",evidence.cases.size()," presses=",presses)
	quit(0 if failed.is_empty() else 1)

