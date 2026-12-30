extends RefCounted
## 源码和独立成品都用真实输入事件完成菜单点击、快捷键和拖动。
const Preview=preload("res://experiment/Preview.gd")
const Router=preload("res://interaction/InteractionRouter.gd")
const Wave=preload("res://physics/WaveFrame.gd")
var g
var path=""
var checks=0
var messages=[]
var images=0
var focus_resumes=0

func check(ok,note:String):
	checks+=1
	if not ok:
		messages.append(note)
		printerr("CHECK FAILED ",note)

func frames(n:=3):
	for i in n:
		await g.get_tree().process_frame
		if not g.focused:
			focus_resumes+=1
			g.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)

func shot(name:String):
	await frames(3)
	await RenderingServer.frame_post_draw
	var image=g.get_viewport().get_texture().get_image()
	check(image.save_png(path.path_join("Godot-"+name+".png"))==OK,"截图 "+name)
	images+=1

func key(code):
	var e=InputEventKey.new()
	e.keycode=code
	e.pressed=true
	g._input(e)

func pointer(point:Vector2,pressed:bool,moving:=false):
	var e=InputEventMouseMotion.new() if moving else InputEventMouseButton.new()
	if not moving:
		e.button_index=MOUSE_BUTTON_LEFT
		e.pressed=pressed
	e.position=point
	g._input(e)

func click(id):
	await frames()
	var candidates=g.panel.actions.filter(func(b):return b.id==id)
	check(not candidates.is_empty(),"缺少按钮 "+id+" "+g.lab.guide.step)
	if candidates.is_empty():return
	var pos=g.screen.position+candidates[0].rect.get_center()*g.screen.size/Router.RES
	pointer(pos,true)
	pointer(pos,false)
	await frames()

func select(i:int):
	var point=g.selector.start_at+g.selector.hitboxes[i].get_center()*g.selector.scale_ui
	pointer(point,false,true)
	check(g.selector.hot==i,"菜单悬停 "+str(i))
	pointer(point,true)
	pointer(point,false)
	await frames(8)

func no_export(s,location:String):
	check(not s.guide.allowed(s,"saveReport"),"预览中拒绝保存指令 "+location)
	check(not g.panel.actions.any(func(a):return a.id=="saveReport"),"预览中隐藏导出按钮 "+location)
	check("导出" not in g.help.text,"预览中不提示导出 "+location)
	g.action("saveReport")
	check(g.saved_file=="" and g.panel.menu!="saved","直接请求不能写报告 "+location)

func menu_check(s):
	await click("tools")
	no_export(s,"工具")
	check(g.panel.actions.any(func(a):return a.id=="previewMenu"),"工具提供预览目录")
	await click("readings")
	no_export(s,"测量记录")
	check(g.panel.menu=="readings","可以查看示例记录")
	await click("closeMenu")
	await click("study")
	await click("task_d")
	no_export(s,"自动对照")
	check("示例数据" in g.help.text,"模拟对照显示示例提示")
	await click("study")
	await click("mainReport")
	check(s.guide.step=="report","回到示例报告")
	no_export(s,"报告")
	await click("previewMenu")
	check(g.selector.visible and g.lab!=s and g.saved_file=="","报告返回目录")
	await select(7)
	await click("tools")
	await click("previewMenu")
	check(g.selector.visible and not g.lab.study.unlocked(),"工具返回目录")

func check_pair(s):
	var initial=s.reading()
	var marks=[s.peak.duplicate(true),s.dark.duplicate(true)]
	await frames(5)
	check(s.tour.cue=="intro" and not s.tour.timed() and s.tour.clock==0.,"介绍页等待读板")
	await click("nextCue")
	await frames(5)
	check(s.tour.cue=="path_ready" and not s.tour.timed() and s.tour.clock==0.,"光程预读不自动播放")
	check(not g.panel.actions.any(func(a):return a.id=="pausePair"),"静止时不显示暂停")
	await click("nextCue")
	check(s.tour.cue=="incident" and s.tour.timed() and s.tour.clock>0.,"点击后开始演示入射光程")
	await click("pausePair")
	var time=s.tour.clock
	var elapsed=s.tour.elapsed
	var wave=g.wave_time
	await frames(5)
	check(s.frozen and s.tour.clock==time and s.tour.elapsed==elapsed and g.wave_time==wave and s.reading()==initial,"暂停光程动画并保持测量")
	await click("pausePair")
	check(not s.frozen and s.tour.clock>time and s.reading()==initial and [s.peak,s.dark]==marks,"恢复动画，保留两次标记")
	var p=g.camera.unproject_position(g.instrument.observation.guided.global_position)+g.stage_rect.position
	pointer(p,true)
	check(g.instrument.observation.holder=="mouse","拖动中切换示例")


func run(owner):
	g=owner
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	# 仅自动验收期间隔离窗口的实鼠输入。下方仍直接走完整 _input 命中逻辑。
	g.set_process_input(false)
	var args=OS.get_cmdline_user_args()
	path=args[args.find("--preview-test")+1]
	DirAccess.make_dir_recursive_absolute(path)
	await frames(10)
	var stages=["bench","pair","flight","micro","micro","inside_task","task","task","task","bench","bench","bench","micro","micro","closing","powder","powder","result"]
	var guides=["open","pair","flight","path","sweep","task","open","task","task","front","open","peak","path","restore","power_off","powder","powder","report"]
	check(g.preview_enabled and g.selector.visible and g.selector.hitboxes.size()==stages.size(),"显示全部 18 项")
	if g.selector.hitboxes.size()!=stages.size():
		g.get_tree().quit(1)
		return
	await shot("70-快速预览")
	for i in stages.size():
		var rect=g.selector.hitboxes[i]
		check(g.selector.pick(g.selector.start_at+rect.get_center()*g.selector.scale_ui)==i,"卡片命中 "+str(i))
		check(g.selector.glyph.get_string_size(Preview.CHOICES[i][1],HORIZONTAL_ALIGNMENT_LEFT,-1,21).x<rect.size.x-100,"副标题宽度 "+str(i))
		for j in i:check(not rect.intersects(g.selector.hitboxes[j]),"卡片间距 %d/%d"%[i,j])
		await select(i)
		var s=g.lab
		check(g.preview_index==i and s.preview_mode and not g.selector.visible,"选择 "+str(i))
		check(s.stage==stages[i] and s.guide.step==guides[i],"阶段 "+str(i)+" "+s.stage+" "+s.guide.step)
		check(g.mode.text.contains("示例数据"),"水印")
		no_export(s,g.preview_key)
		check(not g.board.folded and g.instrument.observation.factor==1.,"布局与倍率复位")
		await shot("%d-预览%s"%[71+i,g.preview_key])
		if i in [7,8]:
			var half=g.board.surface.mesh.size*.5
			for a in [-1.,1.]:
				for b in [-1.,1.]:
					var corner=g.camera.unproject_position(g.board.to_global(Vector3(a*half.x,b*half.y,0.)))+g.stage_rect.position
					check(g.stage_rect.get_rect().has_point(corner) and not g.badge.get_rect().has_point(corner),"桌面看板角点 "+str(corner))
		if i==0:check(g.nav.walking and g.nav.position.distance_to(Vector3(-1.84,0.,1.64))<.001,"漫游")
		if i==1:
			await click("demoDark")
			check(absf(s.signal_value-.00903864664)<1.e-7 and s.theta==s.dark.theta,"暗点")
			await click("demoPeak")
			check(s.signal_value>99. and s.theta==s.peak.theta,"亮峰")
			g.aim_camera()
			check(g.help.text.contains("看亮峰") and g.help.text.contains("看暗点") and g.help.text.contains("F2"),"缩放或转动后保留预览专属提示")
		if i==2:
			await click("skip")
			check(s.microscopic and s.guide.step=="path","穿梭跳过")
		if i in [3,4]:check(g.instrument.detector_surface.visible==(i==3) and not s.frozen and s.lesson==["pair","chain"][i-3],"光屏")
		if i==5:check(s.tasks.marks.size()==2 and s.tasks.marks[1].theta==25.67,"双暗点")
		if i in [6,7,8]:check(s.tasks.code==["unknown","scan","count"][i-6],"独立探索")
		if i==7:
			await click("do_step_3")
			await click("do_run")
			check(s.tasks.state=="run" and "可暂停" in g.help.text,"扫描中的提示")
			await click("do_pause")
			check(s.tasks.state=="pause" and "可继续" in g.help.text and "可暂停" not in g.help.text,"暂停后的提示")
			await click("do_stop")
			await menu_check(s)
			continue
		if i==8:
			await click("do_lock")
			check(not s.can_turn and "轮缘" not in g.help.text and "计数时间" in g.help.text,"计数锁定后的桌面提示")
			await click("do_unlock")
			check(s.can_turn and "轮缘" in g.help.text,"计数解锁后的桌面提示")
		if i==9:
			check(g.panel.menu=="orientation","正前方卡片")
			await click("confirmFront")
			check(s.guide.step=="safety","前方确认")
			await click("acceptSafety")
			check(s.guide.step=="open","安全须知")
		if i==12:
			check(s.point==1 and g.instrument.observation.mode==1,"自然平视")
			g.instrument.observation.zoom_center(2.)
			check(g.instrument.observation.factor==2.,"正视缩放")
			g.board.folded=true
		if i==13:check(s.can_turn and s.observed_dark and s.k==s.n,"手动复亮")
		if i==14:check(s.safety.powered and not s.study.unlocked(),"收尾联锁")
		if i==15:check(s.powder.phase=="intro" and not s.study.unlocked(),"粉末开场")
		if i==16:check(s.powder.phase=="compare" and g.board.visible and g.focused_board(),"实景图谱")
		if i==17:check(s.powder.phase=="identified" and g.focused_board() and s.guide.finished,"合并报告")
		if i==3:await check_pair(s)
		g.save_result()
		check(g.saved_file=="" and g.Report.text(s,"示例")=="","禁止导出")
		key(KEY_F2)
		await frames()
		check(g.selector.visible and g.lab!=s and not g.lab.study.unlocked() and g.lab.tasks.visits.is_empty(),"会话隔离")
		check(not g.busy() and not g.router.captures and not g.lab.scrubbing and not g.nav.walking,"释放拖动")
	for i in [0,1,2,3,4,5,6,7,8,3,2]:
		key(KEY_1+i)
		await frames(3)
		check(g.preview_index==i and g.lab.preview_mode,"数字键 "+str(i+1))
		if i==2:check(g.entry_pose.z>.3,"从主机前开始穿梭")
	var top=g.mode.get_global_rect().get_center()
	pointer(top,true)
	pointer(top,false)
	await frames()
	check(g.selector.visible,"点击水印返回目录")
	check(not g.Lab.new().study.unlocked() and not g.Lab.new().preview_mode,"学生初始状态")
	var result={"checks":checks,"failed":messages,"failures":messages.size(),"previewEntries":stages.size(),"screenshots":images,"focus_resumes":focus_resumes,"template":OS.has_feature("template")}
	var file=FileAccess.open(path.path_join("预览检查.json"),FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(result,"  "))
		file.close()
	print(JSON.stringify(result))
	g.get_tree().quit(int(not messages.is_empty()))
