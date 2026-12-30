extends SceneTree
## 第四步直达入口。分别运行桌面与 --mock-headset 两次，后者模拟头显和手柄姿态。
## --headless --xr-mode off --script <本脚本> -- <输出目录> --crest --simulate [--mock-headset]
## 停用系统 OpenXR 和校准写入。只通过入口参数、操作板、手轮和时钟推进教学。
const Router=preload("res://interaction/InteractionRouter.gd")
const HIGH=XRPose.XR_TRACKING_CONFIDENCE_HIGH
const BLOCKED=["result","saveReport","previewMenu","study","mainReport","task_d","reset","requestReset",
	"startPowder","powderStart","powderScan","powderContinue","powderReport","do_run","screenSite","enter","remeasure"]
var game
var s
var out=""
var mock=false
var sim
var head
var hands={}
var checks=0
var failed=[]
var presses=[]
var trace=[]
var initial=[]
var anchor
var final_pending=false
var stamp=""
var log_events=0
var sessions=0

func _init():call_deferred("run")

func check(ok,reason:String):
	checks+=1
	if not ok:
		failed.append(reason)
		if failed.size()<=12:printerr("FAIL ",reason)

func frames(n:=2):
	for i in n:await process_frame

func tick(dt:=0.):
	game._process(dt)

func idle():
	tick()
	await frames()
	tick()

func boot():
	if mock:
		# 共用独立空间测试已有的本地 XR 接口，只装载类，不运行另一套流程。
		var models=load(get_script().resource_path.get_base_dir().path_join("传送与重开.gd"))
		sim=models.LocalTracking.new()
		XRServer.add_interface(sim)
		XRServer.primary_interface=sim
		head=XRPositionalTracker.new()
		head.name="head"
		head.type=XRServer.TRACKER_HEAD
		head.set_pose("default",sim.head,Vector3.ZERO,Vector3.ZERO,HIGH)
		XRServer.add_tracker(head)
		for side in ["L","R"]:
			var h=XRControllerTracker.new()
			h.name="left_hand" if side=="L" else "right_hand"
			h.hand=XRPositionalTracker.TRACKER_HAND_LEFT if side=="L" else XRPositionalTracker.TRACKER_HAND_RIGHT
			h.profile="/interaction_profiles/oculus/touch_controller"
			hands[side]=h
			XRServer.add_tracker(h)
		await frames(3)
		game=models.SimulatedGame.new()
	else:game=load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.set_process_input(false)
	game.panel.capture_layout=true
	game.panel.invalidate()
	s=game.lab
	if mock:
		sim.session_begun.emit()
		sim.session_focussed.emit()
	await frames(3)
	await idle()
	if mock:
		await rest("L")
		await rest("R")
		check(game.in_vr and game.head_tracking and game.allow_xr_input,"本地模拟头显及双手已就绪")
	else:
		check(not game.in_vr and "示例" in game.mode.text,"桌面标明示例")
	check(not game.calibration.persist,"本次自动检查不改动手柄校准")
	check(game.direct_crest and not game.preview_enabled and game.selector==null,"第四步直达与快速预览目录互斥")
	check(game.log_file and game.log_file.get_path().get_file()=="crest-session.jsonl","独立示例日志")
	check(game.panel.menu=="orientation" and s.guide.step=="front" and game.anchor.generation==0,"先确认正前方")
	check(not s.safety.powered and s.peak.is_empty() and s.dark.is_empty(),"确认前无示例测量与射线")
	check(game.panel.text_rects.any(func(item):return "示例数据" in item.caption),"正前方校准卡清楚标明示例")
	blocked("定位")
	game.action("nextCue")
	game.action("skipRide")
	game.action("beginRestore")
	check(s.guide.step=="front" and not s.peak,"定位卡不可跳过")
	await click("confirmFront")
	anchor=game.anchor.reference
	check(game.anchor.generation==1 and game.panel.menu=="","确认正前方只校准一次")
	check(game.preview_key=="chain" and game.fixed_zone=="crystal" and s.lesson=="chain","直达完整晶体")
	check(not s.peak.is_empty() and not s.dark.is_empty(),"读取示例标记")
	if not s.peak or not s.dark:return
	initial=[s.peak.duplicate(true),s.dark.duplicate(true),s.attempts.duplicate(true)]
	check(absf(s.peak.theta-22.64211576533334)<1.e-8 and absf(s.dark.theta-24.131814743964497)<1.e-8,"示例角度正确")
	check(s.peak.intensity>99.999 and 0.<s.dark.intensity and s.dark.intensity<.01,"亮峰与非零暗点")
	check(game.instrument.observation.mode==2,"显示第四步观察位")

func hand(side:String,start:Vector3,target:Vector3,trigger:=0.):
	var h=hands[side]
	var inv=game.rig.global_transform.affine_inverse()
	var pose=Transform3D(Basis.IDENTITY,start)
	h.set_pose("grip",inv*pose,Vector3.ZERO,Vector3.ZERO,HIGH)
	h.set_pose("aim",inv*pose.looking_at(target,Vector3.UP),Vector3.ZERO,Vector3.ZERO,HIGH)
	h.set_input("trigger",float(trigger))
	await frames(1)
	tick()

func rest(side:String):
	var sign_x=1. if side=="R" else -1.
	var start=game.camera.global_position+Vector3(sign_x*.20,-.42,-.19)
	await hand(side,start,start+Vector3(sign_x*1.8,.41,.53))

func key(code):
	var e=InputEventKey.new()
	e.pressed=true
	e.keycode=code
	game._input(e)

func secondary(side:String):
	if mock:
		for press in [true,false]:
			hands[side].set_input("secondary",press)
			await frames()
			tick()
	else:key(KEY_F1 if side=="L" else KEY_ESCAPE if game.panel.menu else KEY_HOME)
	await idle()

func mouse(pos,pressed:bool,motion:=false):
	var e=InputEventMouseMotion.new() if motion else InputEventMouseButton.new()
	e.position=pos
	if not motion:
		e.button_index=MOUSE_BUTTON_LEFT
		e.pressed=pressed
	game._input(e)

func click(id:String):
	await idle()
	var items=game.panel.actions.filter(func(item):return item.id==id)
	check(items.size()==1,"操作板按钮 "+id+" / "+s.guide.step+" / "+s.tour.cue)
	if items.size()!=1:return
	var pixel=items[0].rect.get_center()
	check(s.guide.allowed(s,id) and game.panel.hit(pixel)==id,"操作许可与板面一致 "+id)
	presses.append(id)
	if mock:
		var surface=game.control_surface()
		var target=surface.to_global(Vector3((pixel.x/720.-.5)*game.PANEL_SIZE.x,(.5-pixel.y/1000.)*game.PANEL_SIZE.y,0.))
		var eye=game.camera.global_position
		var start=eye+Vector3(0,-.32,0.)+(target-eye).normalized()*.19
		await hand("R",start,target)
		check(game.panel.hot==id,"右手射线命中 "+id+"，实际 "+game.panel.hot)
		await hand("R",start,target,1.)
		if id=="end":return
		await rest("R")
	else:
		var pos=game.screen.position+pixel*game.screen.size/Router.RES
		mouse(pos,true)
		mouse(pos,false)
		if id=="end":return
	await idle()

func blocked(place:String):
	check(game.direct_crest and s.preview_mode and s.crest_only and game.lab==game.panel.s,place+" 独立模式")
	check(s.first_run.is_empty() and not s.study.unlocked() and not s.tasks.visits and s.powder.phase=="intro",place+" 不触发实验二、报告或探索")
	var before=[s.guide.step,s.tour.cue,s.reading(),s.restored.duplicate(),game.panel.menu]
	for id in BLOCKED:
		check(not s.guide.allowed(s,id) and not game.panel.actions.any(func(item):return item.id==id),place+" 隔离 "+id)
		game.action(id)
	check(before==[s.guide.step,s.tour.cue,s.reading(),s.restored,game.panel.menu],place+" 拒绝绕过流程")
	check(not game.saved_file and game.Report.text(s,"示例")=="" and game.Report.save(s,"示例",stamp)=="",place+" 导出受限")
	check(not DirAccess.dir_exists_absolute(stamp),place+" 不创建个人报告文件")

func expect(cue:String):
	check(s.tour.cue==cue,"期望 "+cue+"，实际 "+s.tour.cue)
	var step="cancelled" if cue=="sum" else cue if cue in ["restore","restored"] else "sweep"
	check(s.guide.step==step and s.stage=="micro" and s.point==2 and s.k==16,"完整晶体 "+cue)
	check(s.safety.powered and s.safety.closed() and s.safety.seated,"联锁 "+cue)
	check(s.can_turn==(cue=="restore"),"手轮只允许复亮时调节 "+cue)
	check(s.guide.allowed(s,"restartCrest")== (cue=="restored") and s.guide.allowed(s,"end")== (cue=="restored"),"复亮后才可重开或结束 "+cue)
	check(s.guide.allowed(s,"beginRestore")== (cue=="sum"),"先阅读完整相消解释 "+cue)
	check(s.guide.allowed(s,"skipRide")== (cue in ["ride","turn","look"]),"跳过仅限跟随和俯视动画 "+cue)
	var optics=game.instrument.observation.guided
	var overhead=cue in ["turn_ready","turn","turn_hold"]
	check(s.tour.is_overhead()==overhead and optics.overhead.is_visible_in_tree()==overhead,"仅在第二幕显示俯视模型 "+cue)
	if overhead:
		check(not optics.crest.is_visible_in_tree() and not game.instrument.detector_surface.is_visible_in_tree(),"无第一人称和小屏 "+cue)
		check(optics.overhead.peaks.size()==16 and optics.overhead.ring.position==optics.overhead.peaks[1],"完整俯视光路与第二层光环 "+cue)
		check(not game.panel.text_rects.any(func(item):return "前屏" in item.caption or "三倍" in item.caption or "跳过转向" in item.caption),"无过期引导 "+cue)
	check(game.anchor.reference==anchor and game.anchor.generation==1,"保留校准 "+cue)
	check([s.peak,s.dark,s.attempts]==initial,"原始两次标记无改动 "+cue)
	trace.append({"cue":s.tour.cue,"theta":s.theta,"percent":s.signal_value,"step":s.guide.step})

func advance(seconds:float):
	# 通过正式每帧逻辑播放。按钮等待、系统菜单及暂停均接受同一时钟检验。
	while seconds>1.e-8:
		var dt=minf(.1,seconds)
		tick(dt)
		seconds-=dt

func check_tools():
	var state=[s.tour.cue,s.reading(),s.tour.clock]
	key(KEY_F2)
	key(KEY_1)
	check(game.selector==null and game.lab==s,"快捷键不能切换快速预览")
	await secondary("L")
	check(game.panel.menu=="tools","辅助菜单")
	blocked("辅助菜单")
	advance(.4)
	check(state==[s.tour.cue,s.reading(),s.tour.clock],"打开菜单暂停示例")
	await click("readings")
	check(game.panel.menu=="readings","查看示例记录")
	blocked("查看记录")
	await secondary("R")
	check(game.panel.menu=="","B 或 Esc 关闭辅助")
	check(not s.guide.allowed(s,"zoomPlus"),"第一幕出发前无前屏缩放")

func check_zoom():
	var state=[s.tour.cue,s.reading(),s.tour.clock]
	await secondary("L")
	if s.tour.is_overhead():
		check(not game.panel.actions.any(func(item):return item.id=="autoTurn"),"俯视状态无自动转向选项")
		await click("guide")
		var gesture="左手扳机拖动俯视模型，右摇杆缩放。" if mock else "左键拖动俯视模型，滚轮缩放。"
		check(game.panel.text_rects.any(func(item):return item.caption==gesture),"第二幕帮助与俯视模型操作一致")
		await secondary("R")
		await secondary("L")
	await click("zoomPlus")
	check(game.instrument.observation.factor>1.,"辅助菜单可缩放")
	await secondary("R")
	check(is_equal_approx(game.instrument.observation.factor,1.) and state==[s.tour.cue,s.reading(),s.tour.clock],"复位只改变视图")

func cross_view(next:String):
	# Home 和 B 复位使用系统毫秒计时，模拟帧只推进教学时钟。
	# 单独核验复位遮罩已经退去，再从清晰画面开始测量转场。
	var deadline=Time.get_ticks_msec()+250
	while Time.get_ticks_msec()<game.ray_fade_until and Time.get_ticks_msec()<deadline:
		await process_frame
	tick()
	check(not game.busy() and (not game.vr_curtain.visible if mock else game.flash.color.a<.001),"复位遮罩已退去 "+next)
	var prior=s.tour.cue
	var before=s.reading()
	var pose=game.camera.global_transform
	await click("nextCue")
	check(game.busy() and s.tour.cue==prior,"淡出先于视角切换 "+next)
	for i in 4:tick(.04)
	var alpha=game.vr_curtain.material_override.albedo_color.a if mock else game.flash.color.a
	check(game.busy() and alpha>.75 and s.tour.cue==prior,"淡出遮挡 "+next)
	game.action("nextCue")
	check(s.tour.cue==prior,"禁止提前切换 "+next)
	tick(.06)
	alpha=game.vr_curtain.material_override.albedo_color.a if mock else game.flash.color.a
	check(alpha>.999 and game.busy() and s.tour.cue==next,"全遮挡时切换 "+next)
	game.action("nextCue")
	check(s.tour.cue==next and not s.tour.timed(),"淡入期间不误触播放 "+next)
	for i in 6:tick(.04)
	await idle()
	check(not game.busy() and (not game.vr_curtain.visible if mock else game.flash.color.a<.001),"淡入后解锁 "+next)
	check(before==s.reading() and s.tour.cue==next and (not mock or pose.is_equal_approx(game.camera.global_transform)),"保持测量值及头显姿态 "+next)
	check(is_equal_approx(game.instrument.observation.factor,1.) and not game.instrument.observation.holder,"视角切换无残留缩放或拖动")

func restore():
	await click("beginRestore")
	check(game.busy() and s.guide.step=="cancelled","先淡出后切换")
	advance(.17)
	check(s.guide.step=="cancelled" and not s.can_turn,"淡出时禁止提前操作手轮")
	advance(.11)
	check(s.guide.step=="restore" and game.busy(),"在遮挡处切换")
	advance(.30)
	await idle()
	check(not game.busy(),"淡入后解锁输入")
	expect("restore")
	check(s.observed_dark and s.theta==s.dark.theta and not s.restored,"手动复亮从示例暗点开始")
	var axis=game.instrument.axis_for("wheel")
	var start=game.camera.global_position+Vector3(.14,-.22,-.13)
	var rad=deg_to_rad((s.peak.theta-s.theta)*game.Config.COARSE_RATIO)
	for i in 11:
		var a=rad*i/10.
		var target=axis.to_global(Vector3(.15*sin(a),.15*cos(a),0.))
		if mock:
			if i==0:await hand("R",start,target)
			await hand("R",start,target,1.)
		else:
			var pixel=game.stage_rect.position+game.camera.unproject_position(target)
			if i==0:check(game.stage_rect.get_rect().has_point(pixel),"复亮轮缘在桌面视野内")
			mouse(pixel,true,i!=0)
			tick()
		check(s.hold.get("control")=="wheel" and not s.restored and s.guide.step=="restore","反转手轮，按住时不确认 "+str(i))
	check(s.signal_value>=99. and not s.restored,"先达到亮峰，再松手")
	if mock:await rest("R")
	else:mouse(Vector2.ZERO,false)
	await idle()
	expect("restored")
	check(not s.hold and not game.busy() and s.restored.get("intensity",0.)>=99.,"主动松开后确认复亮")
	check(game.panel.actions.map(func(i):return i.id)==["restartCrest","end"],"复亮后仅有再体验一次和结束试戴")
	check(game.panel.text_rects.any(func(item):return "试戴示例" in item.caption),"复亮页仍标明试戴示例")
	blocked("复亮")
	sessions+=1

func journey(first:bool):
	expect("launch")
	check(s.restored.is_empty() and not s.observed_dark and not s.return_started and not s.frozen,"初次或再次体验没有上次复亮状态")
	check(s.attempts.size()==2 and s.safety.on_count==1 and s.safety.off_count==0,"初始化独立的两次标记和安全状态")
	check(game.panel.text_rects.any(func(item):return "试戴示例" in item.caption),"第四步在头显内标明试戴示例")
	check(s.tour.caption(s)[0]=="跟随第二层的光波" and "示例亮峰" in s.tour.caption(s)[1],"直达明示为示例")
	blocked("入射预读")
	advance(6.)
	expect("launch")
	if first:
		await check_tools()
		for enabled in [false,true]:
			await secondary("L")
			await click("autoTurn")
			check(s.auto_turn==enabled and not game.panel.menu and s.tour.cue=="launch","舒适模式开关不跳过预读")
	advance(.4)
	check(s.tour.cue=="launch" and s.theta==s.peak.theta,"等待本人出发")
	await click("nextCue")
	expect("ride")
	var before=game.camera.global_transform
	advance(1.)
	check(game.camera.global_transform.is_equal_approx(before),"不强制改变头部姿态")
	if first:
		await click("skipRide")
		expect("aligned")
		advance(1.)
		check(s.tour.cue=="aligned" and s.theta==s.peak.theta,"跳过飞行后仍停在亮峰原理")
		await click("replaySweep")
		expect("ride")
	advance(11.1)
	expect("aligned")
	if first:await check_zoom()
	await cross_view("turn_ready")
	advance(12.)
	expect("turn_ready")
	if first:await check_zoom()
	await click("nextCue")
	expect("turn")
	if first:
		var top=game.instrument.observation.guided.overhead
		var bright=top.peaks.duplicate()
		advance(1.5)
		await click("pauseSweep")
		var halted=[s.tour.elapsed,s.tour.clock,s.reading()]
		var marks=top.peaks.duplicate()
		advance(.7)
		check(s.frozen and halted==[s.tour.elapsed,s.tour.clock,s.reading()],"暂停保留时刻、角度及光强")
		check(top.is_visible_in_tree() and top.peaks==marks and marks!=bright,"暂停时俯视波峰定格")
		await click("pauseSweep")
		advance(.3)
		check(not s.frozen and s.tour.elapsed>halted[0],"继续播放")
		await click("skipRide")
		expect("turn_hold")
		check(s.theta==s.dark.theta and not s.observed_dark and not s.tour.timed(),"跳过动画仍定格在个人暗点原理")
		await click("replaySweep")
		expect("turn")
		check(s.theta==s.peak.theta and top.peaks==bright,"转角重播从亮峰开始")
	advance(4.6)
	expect("turn")
	var half=s.reading()
	check(absf(s.signal_value-41.28104753)<.001 and absf(s.theta-(s.peak.theta+s.dark.theta)*.5)<1.e-7,"转到一半为约 41.28%")
	advance(1.8)
	check(s.reading()==half,"中途停留")
	advance(4.7)
	expect("turn_hold")
	await cross_view("look_ready")
	advance(5.)
	expect("look_ready")
	check(game.instrument.observation.guided.crest.is_visible_in_tree() and s.theta==s.dark.theta,"第三幕回到同一暗点第一人称")
	await click("nextCue")
	expect("look")
	advance(8.4)
	expect("opposed")
	check(s.theta==s.dark.theta and not s.observed_dark and not s.guide.allowed(s,"beginRestore"),"两波相消后不能提前复亮")
	if first:
		await click("replaySweep")
		expect("look")
		advance(10.5)
		expect("opposed")
	await click("nextCue")
	advance(12.)
	expect("pairs_ready")
	await click("nextCue")
	expect("pairs")
	advance(7.1)
	expect("collect")
	advance(3.5)
	expect("sum")
	check(s.observed_dark and s.signal_value==s.dark.intensity and s.signal_value>0.,"所有波合成后保留暗点残差")
	if first:
		await click("replaySweep")
		expect("pairs")
		check(not s.observed_dark,"重播八组相消后重新等待结论")
		advance(10.6)
		expect("sum")
	await restore()

func finish():
	var path=game.log_file.get_path_absolute()
	game.log_file.close()
	game.log_file=null
	var tagged=true
	var log_end=false
	var confirmed=0
	var replays=0
	for line in FileAccess.get_file_as_string(path).split("\n",false):
		var row=JSON.parse_string(line)
		if row==null:
			tagged=false
			continue
		log_events+=1
		tagged=tagged and row.get("example",false) and row.type!="report" and row.xr==mock and row.simulated==mock
		if row.type=="finish":log_end=row.guide=="restored" and row.restored.intensity>=99.
		if row.type=="confirm_front":confirmed+=1
		if row.type=="action" and row.id=="restartCrest":replays+=1
	check(log_events>10 and tagged,"全部日志都标示示例，不生成个人实验报告")
	check(confirmed==1 and replays==1 and log_end,"完成一次校准、一次重开、两次体验及结束")
	check(not game.saved_file and sessions==2 and not s.study.unlocked(),"试戴结束不解锁正式报告")
	var control=game.Lab.new()
	check(not control.crest_only and not control.preview_mode and not control.peak and not control.dark and not control.restored and not control.study.unlocked(),"新正式实验没有沿用示例")
	if mock:
		root.use_xr=false
		game.free()
		for t in [head,hands.L,hands.R]:XRServer.remove_tracker(t)
		XRServer.primary_interface=null
		XRServer.remove_interface(sim)
	var item={"engine":Engine.get_version_info().string,"input":"simulated XR" if mock else "desktop","headset":false,
		"sessions":sessions,"checks":checks,"failed":failed,"logEvents":log_events,"buttons":presses,"trace":trace}
	var file=FileAccess.open(out.path_join("四幕直达-模拟手柄.json" if mock else "四幕直达-桌面.json"),FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(item,"  ",true,true))
		file.close()
	else:check(false,"输出不可写")
	print("DIRECT_CREST ",item.input," checks=",checks," failures=",failed.size()," sessions=",sessions," buttons=",presses.size()," log_events=",log_events)
	if failed or not final_pending:quit(1)
	# 正常退出只能来自主程序的结束按钮。若再过帧仍运行，则返回失败。
	await process_frame
	await process_frame
	printerr("结束试戴未退出")
	quit(1)

func run():
	var args=OS.get_cmdline_user_args()
	var runtime=XRServer.find_interface("OpenXR")
	if args.size()<3 or args[0].begins_with("--") or "--simulate" not in args or "--crest" not in args or "--vr" in args or "--preview" in args or DisplayServer.get_name()!="headless" or XRServer.primary_interface or (runtime and runtime.is_initialized()):
		printerr("请使用 --headless --xr-mode off --script <脚本> -- <输出目录> --crest --simulate [--mock-headset]")
		quit(2)
		return
	mock="--mock-headset" in args
	out=args[0]
	DirAccess.make_dir_recursive_absolute(out)
	stamp=out.path_join("不应创建报告-"+str(OS.get_process_id()))
	await boot()
	if initial.is_empty():
		quit(1)
		return
	await journey(true)
	if s.guide.step!="restored":
		quit(1)
		return
	var previous=[s.tour,s.study,s.tasks,s.powder]
	game.instrument.observation.zoom_center(1.6)
	await click("restartCrest")
	check(s.tour!=previous[0] and s.study!=previous[1] and s.tasks!=previous[2] and s.powder!=previous[3],"重新开始创建独立教学、读数、探索及粉末状态")
	check(is_equal_approx(game.instrument.observation.factor,1.) and not game.busy() and not game.router.captures,"重新开始重置倍率并释放拖动")
	await journey(false)
	final_pending=true
	await click("end")
	await finish()
