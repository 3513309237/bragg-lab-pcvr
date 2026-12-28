extends RefCounted
## 独立程序使用 -- --self-test <证据目录> 执行同样的桌面测试。没有 XR 设备时不冒充实机。
var main
var lab
var path
var failures=0
var checks=0
var messages=[]
var focus_resumes=0
var simulate_interruption=false

func maintain_test_focus():
	# 只用于后台桌面回归。其他并行窗口可能移走系统焦点，明确模拟恢复并逐次记录。
	if not simulate_interruption and not main.focused:
		focus_resumes+=1
		print("TEST FOCUS RESUME ",focus_resumes," ",main.lab.guide.step)
		main.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
func check(ok,note):
	checks+=1
	if not ok:
		failures+=1
		messages.append(note)
		printerr("CHECK FAILED ",note)

func frames(n=3):
	for i in n:
		await main.get_tree().process_frame
		maintain_test_focus()

func shot(name):
	await frames(4)
	await RenderingServer.frame_post_draw
	var image=main.get_viewport().get_texture().get_image()
	var err=image.save_png(path.path_join("Godot-"+name+".png"))
	check(err==OK,"png "+name)
	check(image.get_width()>=1080 and image.get_height()>=690,"render size "+name)
	check_ui(name)

func check_ui(note):
	var actions=main.panel.actions
	for i in actions.size():
		var a=actions[i]
		check(Rect2(0,0,720,1000).encloses(a.rect),note+" outside "+a.id)
		check(main.panel.hit(a.rect.get_center())==a.id,note+" inaccessible "+a.id)
		for j in i:check(not a.rect.intersects(actions[j].rect),note+" overlaps "+a.id+" "+actions[j].id)
	for ui in [main.panel,main.board.canvas]:
		if ui==main.board.canvas and not main.board.visible:continue
		for field in ui.text_rects:
			check(Rect2(Vector2(-2,-2),ui.size+Vector2(4,4)).encloses(field.rect),note+" text "+field.caption+" at "+str(field.rect))

func world(pos):
	return main.camera.unproject_position(pos)+main.stage_rect.position

func tap(obj):
	var pt=world(obj.global_position)
	check(main.stage_rect.get_rect().has_point(pt),"visible "+str(obj.name))
	pointer(pt,true)
	pointer(pt,false)
	await frames()

func move_item(from:Vector3,to:Vector3,steps:=10):
	var start=world(from)
	var end=world(to)
	check(main.stage_rect.get_rect().has_point(start),"source visible "+str(start))
	check(main.stage_rect.get_rect().has_point(end),"target visible "+str(end))
	pointer(start,true)
	if main.instrument.bay.carrier=="mouse":step("return" if lab.safety.off_count and lab.safety.carrier_position==0. and lab.safety._eject else "load")
	for j in range(1,steps+1):
		pointer(start.lerp(end,float(j)/steps),true,true)
		await frames(1)
	pointer(end,false)
	await frames()

func step(expected):
	check(lab.guide.step==expected,"expected "+expected+", actual "+lab.guide.step+" safety "+lab.safety.message)
	print("STEP ",lab.guide.step," / ",lab.safety.location," / ",lab.safety.door," / ",lab.theta)

func wait_u(u):
	var start=Time.get_ticks_msec()
	while main.lab.stage=="flight" and main.flight_u<u and Time.get_ticks_msec()-start<8500:await frames(1)

func wait_seated(on:bool):
	var start=Time.get_ticks_msec()
	while Time.get_ticks_msec()-start<1600:
		if (lab.safety.seated if on else lab.safety.carrier_position==0.):break
		await frames(1)
	await frames(3)
	check(lab.safety.seated if on else lab.safety.carrier_position==0.,"shuttle reached destination")

func door(fraction):
	var b=main.instrument.bay
	var pos=b.handle.global_position
	await move_item(pos,pos+Vector3.RIGHT*b.TRAVEL*(fraction-lab.safety.door))
	for i in 120:
		if not lab.safety.door_moving():break
		await frames(1)
	check(absf(lab.safety.door-fraction)<.002,"door "+str(fraction)+" got "+str(lab.safety.door))

func prepare(index:=0,detailed:=false):
	var b=main.instrument.bay
	step("pick" if lab.safety.opened() else "open")
	if detailed:
		await shot("03-拉开柜门")
		await tap(b.power_on)
		check(not lab.safety.powered and lab.guide.failed_attempt,"empty slot denied")
		await tap(b.samples[index])
		check(lab.safety.location=="rack","closed door forbids taking")
		await door(.18)
		await shot("04-短拉柜门")
		await tap(b.power_on)
		check(not lab.safety.powered,"part-open denied")
	if not lab.safety.opened():await door(1.)
	step("pick")
	if detailed:
		await shot("05-取样")
		var begin=world(b.samples[index].global_position)
		pointer(begin,true)
		main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		check(lab.safety.location=="rack","interrupted pick rolls back")
		await frames()
	await move_item(b.samples[index].global_position,b.slot.global_position)
	step("close")
	await wait_seated(true)
	if detailed:
		await tap(b.power_on)
		check(not lab.safety.powered,"open slot denied")
	await door(0.)
	step("power")
	if detailed:await shot("06-准备开机")
	elif lab.stage=="powder" and lab.powder.round_index==0 and "--self-test" in OS.get_cmdline_user_args():await shot("25d-准备扫描石英")
	await tap(b.power_on)
	step("powder" if lab.stage=="powder" else "peak")
	check(lab.safety.powered and b.beacon.visible,"power and warnings")
	if detailed:
		await tap(b.handle)
		check(lab.safety.powered and lab.safety.closed() and lab.guide.failed_attempt,"power locks door")
		await tap(b.power_off)
		step("power")
		check(not lab.can_turn,"early shutdown holds angle")
		await tap(b.power_on)
		step("peak")

func finish(index:=0,detailed:=false):
	var b=main.instrument.bay
	step("power_off")
	if detailed:
		await shot("24-关闭射线")
		check(not lab.guide.finished,"report before shutdown locked")
	await tap(b.power_off)
	step("unlock")
	check(not lab.safety.powered and not b.beacon.visible,"warning off")
	await door(1.)
	step("remove")
	await wait_seated(false)
	if detailed:await shot("25-卸样")
	await move_item(b.samples[index].global_position,b.to_global(b.rest(index)))
	if lab.stage=="powder" and lab.powder.phase=="load":
		step("pick")
		check(lab.safety.opened() and not lab.safety.powered and not lab.safety.returned and lab.safety.carrier_position==0. and lab.powder.scans[-1].rack==index,"safe handover with door open")
		if "--self-test" in OS.get_cmdline_user_args():await shot("25f2-直接取方解石" if index==1 else "25h2-直接取样品X")
		return
	step("empty")
	check(not lab.guide.finished,"return without closing locked")
	await door(0.)
	step("powder" if lab.stage=="powder" else "interlude")
	check(not lab.guide.finished and lab.safety.closed() and not lab.safety.powered and lab.safety.location=="rack","safe return, report gated")

func pointer(point:Vector2,pressed,move=false):
	var e=InputEventMouseMotion.new() if move else InputEventMouseButton.new()
	if not move:
		e.button_index=MOUSE_BUTTON_LEFT
		e.pressed=pressed
	e.position=point
	main._input(e)

func drag(control,angles,release_at_end:=true):
	var axis=main.instrument.axis_for(control)
	var r=.155 if control=="wheel" else .047
	var last
	for i in angles.size():
		var a=deg_to_rad(angles[i])
		last=main.camera.unproject_position(axis.to_global(Vector3(r*sin(a),r*cos(a),0)))+main.stage_rect.position
		check(main.stage_rect.get_rect().has_point(last),"control visible "+control)
		pointer(last,true,i>0)
	if release_at_end:pointer(last,false)

func turn_to(target,control="wheel"):
	var sweep=(target-lab.theta)*(25. if control=="wheel" else lab.fine_ratio)
	var steps=maxi(1,ceili(absf(sweep)/20.))
	var angles=[]
	for i in steps+1:angles.append(sweep*i/steps)
	drag(control,angles)
	await frames(3)
	check(absf(lab.theta-target)<.001,"mouse turn "+control+" to "+str(target)+" got "+str(lab.theta))

func point_to(i):
	var marker=main.instrument.tiles[i-1].node
	var loc=main.camera.unproject_position(marker.global_position)+main.stage_rect.position
	check(main.stage_rect.get_rect().has_point(loc),"visible tile "+str(i))
	pointer(loc,false,true)
	await frames()
	check(lab.hover==(i if i<=lab.k else 0),"hover "+str(i))

func mouse_time(u:float,y:float,held:bool):
	var pos=main.screen.position+Vector2(68.+584.*u,y)*main.screen.size/Vector2(720,1000)
	pointer(pos,true,held)
	return pos

func snapshot():
	return [lab.reading(),lab.snapshot.duplicate(),lab.spans.duplicate(true),lab.events.size(),lab.k,lab.point,main.camera.global_transform]

func click(id):
	await frames()
	var candidates=main.panel.actions.filter(func(b):return b.id==id)
	check(candidates.size()>0,"missing button "+id+" stage "+lab.stage)
	if candidates.is_empty():return
	var pos=main.screen.position+candidates[0].rect.get_center()*main.screen.size/Vector2(720,1000)
	var crossing=id=="nextCue" and lab.tour.cue in ["aligned","turn_hold"]
	pointer(pos,true)
	pointer(pos,false)
	if id=="beginRestore" or crossing:
		var deadline=Time.get_ticks_msec()+2700
		while main.restore_fade>=0. and Time.get_ticks_msec()<deadline:await frames(1)
		check(main.restore_fade<0. and lab.guide.step==("sweep" if crossing else "restore"),"finish transition before next action")
	await frames()

func keyboard(code):
	var event=InputEventKey.new()
	event.keycode=code
	event.pressed=true
	main._input(event)
	await frames()

func auxiliary(id):
	await keyboard(KEY_F1)
	check(main.panel.menu=="tools","open auxiliary menu")
	await click(id)

func wait_sweep(to_fraction:=1.):
	var start=Time.get_ticks_msec()
	while lab.guide.step=="sweep" and lab.sweep_fraction<to_fraction and Time.get_ticks_msec()-start<21000:
		await frames(1)
	check(lab.sweep_fraction>=to_fraction,"slow playback reaches "+str(to_fraction))

func cue(id:String):
	var seen=[]
	for i in 30:
		if lab.tour.cue==id:break
		if not lab.tour.timed() or lab.frozen:break
		seen.append(lab.tour.cue)
		lab.advance_sweep(maxf(.001,lab.tour.TIMED[lab.tour.cue][0]-lab.tour.elapsed))
		await frames(3)
	check(lab.tour.cue==id,"cue "+id+" got "+lab.tour.cue+" via "+str(seen))

func bragg(detailed:=true):
	if lab.tour.cue=="intro":
		await click("nextCue")
		await cue("path_ready")
		await click("nextCue")
	await cue("exit")
	if detailed:await shot("15b-出射多走")
	await cue("triangles")
	if detailed:await shot("15b2-两段光程")
	await cue("join")
	if detailed:
		lab.advance_sweep(maxf(0.,.79-lab.tour.elapsed))
		await shot("15b3-两段拼接中")
		lab.advance_sweep(maxf(0.,2.5-lab.tour.elapsed))
		await shot("15c-光程拼接")
	await cue("bragg")
	if detailed:await shot("15d-布拉格方程")
	check(not lab.can_turn and not lab.guide.allowed(lab,"screenSite"),"must acknowledge Bragg")
	await click("nextCue")
	await cue("space_ready")
	await click("nextCue")
	await cue("space_peak")
	check(lab.theta==lab.peak.theta and lab.d==.24 and lab.wavelength==.154,"spacing only")
	if detailed:await shot("15e-拉开晶面")
	await cue("space_hold")
	check(lab.theta==lab.peak.theta and lab.d==.2,"restore spacing only")
	if detailed:await shot("15f-间距对照")
	await click("nextCue")
	await cue("lambda_ready")
	await click("nextCue")
	if detailed:
		lab.advance_sweep(3.1)
		await shot("15g-波峰拉开")
	await cue("lambda_hold")
	check(lab.theta==lab.peak.theta and lab.wavelength==.168 and lab.d==.2,"wavelength only")
	if detailed:await shot("15h-波长对照")
	await click("nextCue")
	await cue("angle_ready")
	check(lab.theta==15. and lab.wavelength==.154,"angle at 15")
	await click("nextCue")
	if detailed:
		lab.advance_sweep(3.8)
		await shot("15h2-光线转向")
	await cue("angle_hold")
	check(lab.theta==27. and lab.d==.2 and lab.wavelength==.154,"angle at 27")
	if detailed:await shot("15h3-角度对照")
	await click("nextCue")
	await cue("return_lab")
	check(lab.reading().theta==lab.dark.theta and lab.d==.2 and lab.wavelength==.154,"restore original dark")
	if detailed:await shot("15i-回到刚才的实验")
	await click("screenSite")

func side_view(title:String):
	await keyboard(KEY_SPACE)
	check(not main.crest_side_view and absf(main.camera.rotation.y)<.0001,"explicit center from guided or manual glance")
	var before=main.camera.global_transform
	var u=lab.tour.u
	var measured=lab.reading()
	await keyboard(KEY_L)
	check(main.crest_side_view and main.camera.global_position.is_equal_approx(before.origin) and main.camera.global_basis.z.x>.4,"look left from reference crest")
	await shot(title)
	await keyboard(KEY_L)
	check(main.camera.global_transform.is_equal_approx(before) and not main.crest_side_view and u==lab.tour.u and measured==lab.reading(),"return to exact heading without changing results")

func fly_wave(detailed:=true):
	await cue("launch")
	if detailed:await shot("17b-跟随波峰")
	await click("nextCue")
	if detailed:
		lab.advance_sweep(1.8)
		await shot("17c-随波飞行")
		await click("pauseSweep")
		var u=lab.tour.u
		await frames(8)
		check(lab.frozen and u==lab.tour.u,"pause mid-flight")
		await side_view("17c2-向左看晶面")
		await keyboard(KEY_R)
		check(main.crest_yaw<0. and main.crest_side_view,"look right to first layer")
		await shot("17c3-右侧第一层")
		await keyboard(KEY_DOWN)
		check(main.camera.rotation.x<deg_to_rad(-78.) and lab.tour.u==u,"look down at the reference ring")
		await keyboard(KEY_SPACE)
		check(not main.crest_side_view and lab.tour.u==u,"center without advancing")
		await click("replaySweep")
		check(not main.crest_manual_front and not lab.frozen and lab.tour.elapsed<1.,"replay after looking around restores guided desktop glance")
		lab.advance_sweep(5.18-lab.tour.elapsed)
		lab.frozen=true
		main.aim_camera()
		check(main.camera.rotation.x<deg_to_rad(-67.),"guided desktop glance at the scattering point")
		await shot("17c4-散射转向")
		await click("pauseSweep")
		await cue("aligned")
		await shot("17d-多走一个波长")
		await keyboard(KEY_R)
		await shot("17d2-光程截面")
		await keyboard(KEY_SPACE)
		await click("replaySweep")
		check(lab.tour.cue=="ride","can replay ride")
	await click("skipRide")
	check(lab.tour.cue=="aligned" and not lab.frozen and not lab.guide.allowed(lab,"beginRestore"),"ride skip retains explanation")
	await click("nextCue")
	await cue("turn_ready")
	if detailed:
		await shot("18a-俯视亮峰")
		var before=main.camera.global_transform
		var measured=lab.reading()
		for code in [KEY_L,KEY_R,KEY_DOWN,KEY_SPACE]:
			await keyboard(code)
			check(main.camera.global_transform.is_equal_approx(before) and not main.crest_side_view,"fixed overhead view ignores first-person shortcuts")
		check(lab.tour.cue=="turn_ready" and lab.theta==lab.peak.theta and measured==lab.reading(),"reading at personal peak before starting")
	await click("nextCue")
	check(lab.tour.cue=="turn","start measured angle replay")

func pairs(detailed:=true):
	await cue("turn_hold")
	if detailed:await shot("18b-暗点定格")
	await click("nextCue")
	await cue("look_ready")
	check(not main.instrument.observation.guided.overhead.is_visible_in_tree() and main.instrument.observation.guided.crest.is_visible_in_tree() and lab.theta==lab.dark.theta,"return at personal dark angle")
	await click("nextCue")
	await cue("look")
	if detailed:
		lab.advance_sweep(maxf(0.,1.72-lab.tour.elapsed))
		await shot("19a-观察第十层")
		lab.advance_sweep(maxf(0.,3.55-lab.tour.elapsed))
		await shot("19b-横向移近")
	await cue("opposed")
	if detailed:
		await shot("19c-两波相消")
		await side_view("19c2-左侧波峰与波谷")
	check(not lab.guide.allowed(lab,"beginRestore"),"must show all eight pairs")
	await click("nextCue")
	await cue("pairs_ready")
	await click("nextCue")
	if detailed:
		lab.advance_sweep(3.)
		await shot("19d-前三组")
		lab.advance_sweep(2.6)
		await shot("19e-八组相消")
	await cue("collect")
	if detailed:
		lab.advance_sweep(1.6)
		await shot("19f-汇成总波")
	await cue("sum")

func powder_run(detailed:=true):
	var p=lab.powder
	step("interlude")
	check(lab.first_run and not lab.guide.finished and not lab.guide.finished,"two-part report stays locked")
	var prior=[lab.peak.duplicate(),lab.dark.duplicate(),lab.restored.duplicate()]
	if detailed:await shot("25a-实验一小结")
	check(not lab.guide.allowed(lab,"startPowder"),"first review page required")
	await click("nextSummary")
	if detailed:await shot("25a2-实验一复亮小结")
	await click("startPowder")
	check(lab.stage=="powder" and p.phase=="intro","experiment two intro")
	if detailed:await shot("25b-粉末任务")
	await click("powderStart")
	if detailed:await shot("25c-三份白色粉末")
	for i in 3:
		var sample=[1,2,0][i]
		check(p.round_index==i and p.rack_id()==sample and lab.safety.sample_id==sample,"designated rack")
		await prepare(sample)
		check(p.sample_name() in main.badge.text,"desktop badge names active sample "+p.sample_name())
		check(p.phase=="scanning" and not lab.can_turn and p.powered and p.progress<1.,"power starts scan "+str(i))
		if detailed and i==0:
			lab.advance_powder(1.)
			await frames()
			await tap(main.instrument.bay.power_off)
			var arm=lab.arm
			check(not lab.safety.powered and not p.powered and p.phase=="load" and lab.guide.step=="power","cut power stops scan")
			lab.advance_powder(5.)
			check(lab.arm==arm,"no signal while off")
			await tap(main.instrument.bay.power_on)
			check(p.phase=="scanning" and lab.arm>=arm,"resume from same point")
			await keyboard(KEY_F1)
			var stop=lab.arm
			await frames()
			check(stop==lab.arm,"menu holds powder scan")
			await click("closeMenu")
		if detailed:
			lab.frozen=true
			var at=[26.65,29.405646,29.405646][i]
			lab.advance_powder((at-lab.arm)*p.SCAN_SECONDS/(p.HI-p.LO))
			await shot(["25e-石英扫描中","25g-方解石扫描中","25i-未知样品扫描中"][i])
			check(absf(lab.arm-at)<.00001,"capture actual peak")
			lab.frozen=false
		lab.advance_powder(16.)
		await frames()
		check(p.phase=="unload" and lab.arm==52. and lab.safety.powered and p.peaks.size()==[5,7,11][i],"complete auto labels")
		check(main.board.key=="unload" and main.board.visible and p.progress==1.,"powder chart remains available")
		if detailed:await shot(["25f-石英自动标峰","25h-方解石自动标峰","25j-未知样品自动标峰"][i])
		await finish(sample)
		check(p.scans.size()==i+1 and p.scans[i].sample==p.SAMPLES[i] and p.scans[i].peaks.size()==[5,7,11][i],"independent safe scans")
	check(p.phase=="compare" and main.board.visible and main.board.key=="lab" and lab.guide.powder_page(lab)==3,"compare only after safe return")
	check("三份样品" in main.badge.text,"all samples returned before comparison")
	if detailed:await shot("25k-三谱独立对照")
	await click("powderContinue")
	if detailed:await shot("25m-多选判断")
	await click("powderQuartz")
	if detailed:
		await click("powderSubmit")
		check(not lab.guide.finished and p.phase=="answer" and p.quartz_selected and not p.found,"wrong submission preserves progress")
		await shot("25m2-判断重试")
	await click("powderCalcite")
	await click("powderSubmit")
	check(p.phase=="evidence" and not lab.guide.finished,"final review required")
	if detailed:await shot("25n-鉴别结果")
	await click("powderContinue")
	lab.advance_powder(1.1)
	await frames()
	check(p.phase=="identified" and not lab.guide.finished,"overlap before report")
	if detailed:await shot("25l-重叠峰")
	await click("powderReport")
	step("report")
	check(lab.guide.finished and lab.guide.finished and lab.guide.safety_log.size()==4 and prior==[lab.peak,lab.dark,lab.restored],"four returns and combined report")

func run(owner):
	main=owner
	main.set_process_input(false)
	lab=main.lab
	var args=OS.get_cmdline_user_args()
	path=args[args.find("--self-test")+1] if args.size()>1 else OS.get_user_data_dir()
	DirAccess.make_dir_recursive_absolute(path)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	await frames(5)
	if not main.focused:main.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	main.panel.capture_layout=true
	main.board.canvas.capture_layout=true
	print("Desktop rendering ",main.gpu_name)
	await frames(12)
	await shot("01-正前方")
	await click("confirmFront")
	step("safety")
	await shot("02-安全须知")
	await click("acceptSafety")
	var fixed=main.instrument.stand.global_transform
	var base=main.instrument.axis.global_transform
	await prepare(0,true)
	await shot("07-竖直测角仪")
	await auxiliary("cutaway")
	check(not main.instrument.beam.visible,"shielded view")
	await shot("08-科研机柜")
	await auxiliary("cutaway")
	check(main.instrument.beam.visible,"teaching view")
	await auxiliary("settings")
	await shot("09-设置")
	await click("diag")
	await shot("10-诊断")
	await click("diag")
	main.action("peak")
	check(not lab.peak and lab.guide.failed_attempt,"early peak denied")
	await turn_to(22.)
	await turn_to(22.01,"fine")
	await auxiliary("fineRatio")
	check(lab.fine_ratio==1500.,"fine transmission toggle")
	await turn_to(22.37,"fine")
	await auxiliary("fineRatio")
	check(lab.fine_ratio==1000.,"fine transmission restored")
	await turn_to(22.64)
	check(lab.guide.step=="peak" and not lab.peak,"no auto mark")
	await turn_to(22.6470636306876,"fine")
	await click("peak")
	step("peak_reason")
	check(not lab.can_turn and not lab.dark,"held phenomenon")
	await shot("11-亮峰")
	await click("findDark")
	step("dark")
	main.action("dark")
	check(not lab.dark and lab.guide.failed_attempt,"early dark denied")
	await turn_to(24.131367776084)
	check(lab.guide.step=="dark" and not lab.dark,"no auto mark at dark")
	await click("dark")
	step("pair")
	if not lab.dark:return end()
	var keep=lab.reading()
	await auxiliary("review")
	await click("reviewPrev")
	await shot("12-回看")
	await click("closeMenu")
	check(lab.reading()==keep and lab.safety.powered,"read-only review")
	await shot("13-两次测量")
	await click("fly")
	step("flight")
	simulate_interruption=true
	var before=main.flight_u
	main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(6)
	check(absf(main.flight_u-before)<.005,"paused in transition")
	main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	simulate_interruption=false
	await wait_u(.465)
	await shot("14-光束之中")
	await wait_u(1.)
	await frames()
	step("path")
	var rig=main.instrument.observation
	check(lab.point==1 and rig.mode==1 and not main.board.visible and lab.k==2,"front section, no second board")
	await shot("15-波形截面")
	await cue("intro")
	await frames(8)
	check(not lab.tour.timed() and lab.tour.clock==0.,"wait for Bragg intro")
	await click("nextCue")
	await cue("path_ready")
	await shot("15a-两段光程预读")
	await click("nextCue")
	await cue("incident")
	lab.advance_sweep(maxf(0.,.54-lab.tour.elapsed))
	await shot("15a2-入射多走")
	var grab=world(rig.guided.global_position)
	var before_drag=lab.tour.elapsed
	pointer(grab,true)
	await frames(4)
	check(rig.holder=="mouse" and lab.tour.elapsed==before_drag and not lab.frozen,"grab holds lesson")
	pointer(grab,false)
	await frames(3)
	check(rig.holder=="" and lab.tour.elapsed>before_drag and lab.reading()==keep,"release resumes lesson")
	await click("pausePair")
	var t=main.wave_time
	await frames(5)
	check(lab.frozen and main.wave_time==t and lab.reading()==keep,"pause two waves")
	var p=rig.guided.global_position
	await move_item(p,p+Vector3(.16,.14,0))
	check(rig.guided.global_position.distance_to(p)>.1 and lab.reading()==keep and lab.frozen and main.wave_time==t,"drag while paused")
	await auxiliary("zoomPlus")
	check(rig.factor>1. and lab.reading()==keep,"zoom")
	await shot("16-移动缩放")
	await keyboard(KEY_HOME)
	check("波形截面" in main.badge.text,"reset preserves lesson title")
	check(rig.factor==1. and rig.guided.global_position.is_equal_approx(p) and lab.reading()==keep,"reset model")
	await click("pausePair")
	await bragg()
	step("sweep")
	if lab.guide.step!="sweep":return end()
	check(not lab.can_turn and lab.point==2 and rig.mode==2 and lab.k==16,"all layers together")
	var pose=main.camera.global_transform
	var record=[lab.events.size(),lab.spans.duplicate(true),lab.attempts.duplicate(true)]
	await shot("17-慢放开始")
	await fly_wave()
	await wait_sweep(.5)
	await click("pauseSweep")
	var stopped=snapshot()
	t=main.wave_time
	await frames(6)
	check(lab.frozen and t==main.wave_time and stopped==snapshot(),"pause angle and time")
	await shot("18-俯视半程")
	var overhead=rig.guided.overhead
	check(overhead.is_visible_in_tree() and not rig.guided.crest.is_visible_in_tree() and not main.instrument.detector_surface.is_visible_in_tree(),"overhead replaces first-person scene and plot")
	var at=overhead.global_transform
	var peaks=overhead.peaks.duplicate()
	await move_item(at.origin,at.origin+Vector3(.12,.08,0.))
	check(overhead.global_position.distance_to(at.origin)>.08,"drag overhead by its center")
	await auxiliary("zoomPlus")
	check(rig.factor>1. and lab.frozen and stopped==snapshot(),"zoom overhead while paused")
	await keyboard(KEY_HOME)
	check(rig.factor==1. and overhead.global_transform.is_equal_approx(at) and peaks==overhead.peaks and stopped==snapshot(),"restore overhead without changing phase")
	await click("pauseSweep")
	await keyboard(KEY_F1)
	stopped=snapshot()
	await frames(6)
	check(stopped==snapshot(),"menu stops angle")
	await click("closeMenu")
	await click("replaySweep")
	check(lab.sweep_fraction<.25,"replay from peak")
	await wait_sweep()
	await pairs()
	await frames()
	check([lab.events.size(),lab.spans,lab.attempts]==record,"replay does not modify data")
	step("cancelled")
	check(lab.k==16 and lab.observed_dark and lab.reading()==keep,"retain residual")
	await shot("20-相消")
	await click("beginRestore")
	step("restore")
	check(rig.mode==3 and not rig.guided.crest.visible and rig.guided.bragg.visible and main.camera.global_position==pose.origin,"dedicated exterior view for restore")
	main.action("result")
	check(lab.stage=="micro" and not lab.guide.finished,"reject premature result")
	await shot("21-手动复亮")
	var delta_deg=(22.645976333832-lab.theta)*25.
	drag("wheel",[0.,delta_deg*.5,delta_deg],false)
	check(lab.hold and lab.signal_value>=99. and not lab.restored,"peak before release is provisional")
	var provisional=lab.reading()
	main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await frames()
	check(lab.guide.step=="restore" and not lab.hold and not lab.restored and lab.reading()==provisional,"focus loss never confirms restore")
	check("重新抓住" in lab.guide.current(lab)[2],"retry prompt")
	drag("wheel",[0.])
	await frames()
	check(lab.reading()==provisional,"release again preserves restored angle")
	step("restored")
	await shot("22-亮峰恢复")
	check(rig.mode==3 and rig.guided.paths.size()==2,"two paths remain above restored 16-layer graph")
	check(lab.restored and lab.signal_value>=99.,"manual restore")
	await click("result")
	await finish(0,true)
	await powder_run()
	check(fixed==main.instrument.stand.global_transform and base==main.instrument.axis.global_transform,"fixed station")
	await shot("26-实验报告")
	await click("saveReport")
	check(main.saved_file!="" and FileAccess.file_exists(main.saved_file),"save report")
	if main.saved_file:
		var saved=FileAccess.get_file_as_string(main.saved_file)
		check(saved.contains("手动复亮") and saved.contains("未通过"),"report complete")
		var old=main.saved_file
		await click("closeMenu")
		await click("saveReport")
		check(main.saved_file!=old and FileAccess.get_file_as_string(old)==saved,"report unique")
	await click("closeMenu")
	check(lab.guide.step=="report" and lab.guide.allowed(lab,"end"),"report is the final page")
	check(main.panel.actions.any(func(item):return item.id=="end"),"exit button is visible")
	for id in ["study","task_d","mainReport"]:
		check(not lab.guide.allowed(lab,id) and not main.panel.actions.any(func(item):return item.id==id),"retired action "+id)
		main.action(id)
		check(lab.guide.step=="report" and lab.stage=="result" and FileAccess.file_exists(main.saved_file),"retired action blocked "+id)
	await auxiliary("requestReset")
	await click("reset")
	check(not lab.guide.finished and not lab.attempts and lab.theta==18. and lab.guide.step=="safety","clean restart")
	end()

func end():
	var summary=JSON.stringify({"checks":checks,"failures":failures,"messages":messages,"renderer":main.gpu_name,"type":"desktop render only","focus_resumes":focus_resumes,"engine":Engine.get_version_info().string})
	print(summary)
	var f=FileAccess.open(path.path_join("godot-render.json"),FileAccess.WRITE)
	if f:
		f.store_line(summary)
		f.close()
	main.get_tree().quit(0 if failures==0 else 1)
