extends SceneTree
## 正式入口内改变相机和控制台。关掉 XR，使用桌面手势及仿真跟踪数据。
var g
var s
var errors=[]
var checks=0
var transitions=0
var travel=0
var steps=0
var precision=0.
var worst_angle=0.
var report
func _init():call_deferred("run")
func check(state,msg):
	checks+=1
	if not state and errors.size()<25:
		errors.append(msg)
		printerr("FAIL ",msg)
func scene_data():
	return [s.reading(),s.k,s.snapshot.duplicate(),s.peak,s.dark,s.safety.powered,s.study.primary.duplicate(true),s.events.size(),s.guide.step]
func instruments():
	return [g.instrument.axis,g.instrument.fine_axis,g.instrument.stand,g.instrument.arm,g.instrument.micro_axis,g.instrument.micro_fine_axis,g.instrument.micro_rail,g.instrument.detector_surface]
func poses():
	return instruments().map(func(x):return x.global_transform)
func stable(before,start_height):
	# 实验室机构和光屏固定。微观手轮及其底架只应沿竖直方向同步校准眼高。
	var expected_height=clampf(g.Config.EYE_HEIGHT+g.nav.height_adjust,1.15,2.05)
	check(is_equal_approx(g.instrument.observation.eye_height,expected_height),"calibrated eye height")
	var after=poses()
	for j in before.size():
		var a=after[j]
		var b=before[j]
		if j in [4,5,6]:b.origin+=Vector3.UP*(expected_height-start_height)
		precision=maxf(precision,1000.*a.origin.distance_to(b.origin))
		worst_angle=maxf(worst_angle,rad_to_deg(a.basis.orthonormalized().get_rotation_quaternion().angle_to(b.basis.orthonormalized().get_rotation_quaternion())))
		check(a.is_equal_approx(b),"moved "+str(j)+" / "+str(s.point))
func act(id):
	g.action(id)
	g.refresh()
func pull(fraction:float):
	var a=s.safety
	check(a.grasp_door("R"),"抓住柜门")
	check(a.slide_door("R",fraction),"跟手推拉柜门")
	check(a.release_door("R"),"松开把手")
	a.tick(2.)
	g.sync()
	g.refresh()

func load_cabinet():
	var a=s.safety
	if s.guide.step=="open":
		check(a.closed() and not a.power(true),"空柜联锁")
		pull(.65)
	else:check(s.guide.step=="pick" and a.opened() and not a.power(true),"连续换样联锁")
	check(a.opened() and s.guide.step=="pick" and a.take("R",a.sample_id),"开门后取样")
	g.sync()
	check(s.guide.step=="load" and a.drop("R","slot"),"放入中央槽")
	a.tick(1.)
	g.sync()
	check(a.seated and not a.power(true),"未关门禁出束")
	pull(.4)
	check(s.guide.step=="power" and a.power(true),"关门后出束")
	g.sync()
	g.refresh()

func stow_cabinet():
	var a=s.safety
	check(s.guide.step=="power_off" and a.powered and not a.grasp_door("R"),"出束时禁止开门")
	check(a.power(false),"关机")
	g.sync()
	pull(.66)
	check(s.guide.step=="remove" and a.take("R",a.sample_id),"托架退回后取样")
	g.sync()
	check(s.guide.step=="return" and a.drop("R","rack"),"归还样品")
	g.sync()
	if s.guide.step=="pick":
		check(a.opened() and not a.powered and not s.study.unlocked(),"维持开门，不提前解锁")
		return
	pull(.37)
	check(a.closed() and not a.powered and (a.returned or s.guide.step=="open") and not s.study.unlocked(),"关门后仍未解锁报告")

func wait_cue(expected:String):
	s.advance_sweep(40.)
	g.sync()
	g.refresh()
	check(s.tour.cue==expected and not s.tour.timed() and not s.can_turn,"讲解必须等待确认 "+expected)
	var before=s.reading()
	s.advance_sweep(30.)
	check(s.tour.cue==expected and before==s.reading(),"不可自动越过 "+expected)

func both_experiments():
	act("confirmFront")
	act("acceptSafety")
	load_cabinet()
	check(s.adjust(22.642),"转动手轮到亮峰")
	act("peak")
	check(s.guide.step=="peak_reason" and not s.can_turn,"亮峰解释")
	act("findDark")
	check(s.adjust(24.132),"转动手轮到第一暗点")
	act("dark")
	var immutable=[s.peak.duplicate(true),s.dark.duplicate(true)]
	act("fly")
	act("skip")
	check(s.guide.step=="path" and s.point==1 and not g.board.visible,"截面模型不叠放辅助看板")
	check(not g.can_travel(),"主实验截面位固定")
	wait_cue("intro")
	for name in ["path_ready","bragg","space_ready","space_hold","lambda_ready","lambda_hold","angle_ready","angle_hold","return_lab"]:
		act("nextCue")
		wait_cue(name)
	act("screenSite")
	check(s.guide.step=="sweep" and s.point==2 and not g.board.visible,"16 层光屏不叠放辅助看板")
	check(not g.can_travel(),"主实验光屏位固定")
	wait_cue("launch")
	act("nextCue")
	act("skipRide")
	wait_cue("aligned")
	for name in ["turn_ready","turn_hold","look_ready","opposed","pairs_ready","sum"]:
		act("nextCue")
		if name in ["turn_ready","look_ready"]:
			check(g.busy(),"视角切换锁定输入 "+name)
			for frame in 32:g._process(1./60.)
			check(not g.busy() and s.tour.cue==name,"淡入后才可播放 "+name)
		wait_cue(name)
	check(immutable==[s.peak,s.dark] and s.observed_dark,"两次标记不受演示影响")
	act("beginRestore")
	for frame in 32:g._process(1./60.)
	check(s.drive("grab","R",[0.,.15,0.]) and s.adjust(22.65,"wheel"),"手动复亮")
	s.drive("release","R")
	g.sync()
	act("result")
	stow_cabinet()
	check(s.guide.step=="interlude" and g.board.visible,"实验一结束显示小结")
	var first=s.first_run.duplicate(true)
	act("nextSummary")
	act("startPowder")
	act("powderStart")
	var p=s.powder
	for i in 3:
		check(p.round_index==i and s.safety.sample_id==[1,2,0][i],"每轮单独选样")
		load_cabinet()
		check(p.phase=="scanning" and g.board.visible,"开机自动扫描")
		s.advance_powder(p.SCAN_SECONDS)
		g.sync()
		check(p.phase=="unload" and p.arm==52. and p.values().size()==6801 and p.peaks.size()==[5,7,11][i],"自动标峰")
		stow_cabinet()
		check(p.scans.size()==i+1 and s.guide.safety_log.size()==i+2,"安全归还后记录本轮")
	check(g.board.visible and p.phase=="compare" and not p.found,"仅展示三谱，等待判断")
	var initial=g.board.global_transform
	for id in ["powderContinue","powderQuartz","powderSubmit","powderCalcite","powderSubmit","powderContinue"]:act(id)
	check(p.phase=="identified" and p.submissions.size()==2 and initial.is_equal_approx(g.board.global_transform),"对照和重试期间看板不移动")
	s.advance_powder(1.1)
	g.sync()
	act("powderReport")
	check(s.study.unlocked() and s.study.primary==first and s.guide.step=="report" and not p.record().is_empty(),"双实验报告")
	act("study")
	act("task_darks")
	for j in 2:
		check(s.adjust([24.15,25.67][j]),"定位暗点 "+str(j))
		act("do_mark_"+str(j))
	act("do_look_0")
	act("do_full")

func run():
	report=OS.get_cmdline_user_args()[0]
	g=preload("res://main.tscn").instantiate()
	root.add_child(g)
	g.audit_mode=true
	s=g.lab
	await process_frame
	if not g.focused:g.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	both_experiments()
	if errors:
		g.queue_free()
		await process_frame
		quit(1)
		return
	check(s.stage=="inside_task" and s.point==2 and g.board.visible,"进入两个暗点")
	var board_before=g.board.global_transform
	check(g.board.proposed_pose(true).is_equal_approx(board_before),"桌面初始看板位置")
	act("tools")
	act("boardFold")
	check(g.board.folded,"桌面工具收起看板")
	act("tools")
	act("boardFold")
	check(not g.board.folded and g.board.global_transform.is_equal_approx(board_before),"桌面工具恢复看板")
	act("tools")
	act("boardReset")
	check(g.board.global_transform.is_equal_approx(board_before) and g.panel.menu=="","恢复布局不会改变站位")
	var data=scene_data()
	var console=g.recall_frame
	var screen=g.instrument.detector_surface.global_transform
	var layouts={}
	var zooms={}
	var rng=RandomNumberGenerator.new()
	rng.seed=230414
	for roundno in 8:
		for i in [0,1,2,3,4,2]:
			act("locations")
			act("site_"+str(i))
			g.refresh()
			check(s.point==i and g.recall_frame.origin==g.OBSERVERS[i],"visit "+str(i))
			check(screen==g.instrument.detector_surface.global_transform,"anchored optical screen")
			check(data==scene_data(),"visit cannot mutate")
			transitions+=1
			if layouts.has(i):
				check(g.board.global_transform.is_equal_approx(layouts[i]),"broken site memory")
				check(g.instrument.observation.optics.transform.is_equal_approx(zooms[i]),"broken zoom memory")
			var locals=poses()
			var start_height=clampf(g.Config.EYE_HEIGHT+g.nav.height_adjust,1.15,2.05)
			var frame=g.recall_frame
			for j in 12:
				g.camera.rotation=Vector3(rng.randf_range(-.67,.67),rng.randf_range(-2.,2.),0)
				g.set_height_adjust(rng.randf_range(-.37,.33))
				if j%3==0:
					act("tools")
					act("formula")
					act("closeMenu")
					act("review")
					act("closeMenu")
				if j%4==0:
					var calibrated=g.nav.height_adjust
					act("settings")
					act("nearPanel" if j==0 else "farPanel")
					act("tiltDown")
					act("defaults")
					check(calibrated==g.nav.height_adjust,"只恢复面板的距离和倾角")
					act("closeMenu")
				if i in [1,3,4]:
					var target=g.instrument.observation.optics.to_global(g.instrument.observation.CENTERS[i])
					var origin=g.OBSERVERS[i]+Vector3.UP*1.6
					g.instrument.observation.zoom_at(origin,(target-origin).normalized(),rng.randf_range(.73,1.3))
					check(g.instrument.observation.factor>=.5 and g.instrument.observation.factor<=4.,"zoom bounds")
				var angle=rng.randf_range(-1.65,.7)
				g.board.move_to(angle,rng.randf_range(.5,2.77))
				var ab=g.board.global_position-frame.origin
				check(absf(Vector2(ab.x,ab.z).length()-g.Config.BOARD_RADIUS)<.00001 and ab.y>=.8699 and ab.y<=2.2101,"cylinder")
				check(g.board.layouts[g.board.key].x<=g.board.right_limit()+.0001,"panel clearance")
				if i==2:
					var old=g.board.global_transform
					check(not g.relocate(g.OBSERVERS[i]+Vector3.RIGHT*1.71),"block distant landing")
					# 在可移动看板后侧取样。随机拖到最左边的看板会占用左侧落点。
					var landing=g.OBSERVERS[i]+Vector3(rng.randf_range(-1.2,1.2),0.,.68)
					check(g.relocate(landing),"valid landing "+str(landing))
					check(g.board.global_transform==old,"board follows preset only")
					g.recall_console()
					travel+=1
				else:check(not g.relocate(g.OBSERVERS[i]+Vector3.RIGHT*.2),"overhead fixed position")
				g.refresh()
				stable(locals,start_height)
				check(data==scene_data() and frame==g.recall_frame,"site data")
				steps+=1
			layouts[i]=g.board.global_transform
			zooms[i]=g.instrument.observation.optics.transform
			await process_frame
	check(g.recall_frame==console,"full cycle")
	check(precision<1 and worst_angle<.1,"threshold")
	var evidence={"main":s.study.primary.restored,"powder":s.powder.record(),"safety":s.guide.safety_log,"checks":checks,"failures":errors,"steps":steps,"freeTravel":travel,"views":transitions,"max_mm":precision,"compensated_y_only":[4,5,6],"max_deg":worst_angle}
	FileAccess.open(report.path_join("空间联测.json"),FileAccess.WRITE).store_string(JSON.stringify(evidence,"  "))
	print(JSON.stringify(evidence))
	g.queue_free()
	await process_frame
	quit(0 if not errors else 1)
