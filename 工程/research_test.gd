extends RefCounted
## 可从导出成品执行。复用本版桌面真实命中路径。长采样的统计时钟按批前进，保留实际步长。
const Driver=preload("res://desktop_test.gd")
var t=Driver.new()
var g
var s
var q
var original
var exported=""
var fixture=false

func click(id):
	await t.click(id)
	t.check_ui(id)
	t.check(s.study.primary==original,"main report isolated "+id)
	if s.guide.step=="task" and not g.nav.walking and not g.panel.menu:
		t.check(("轮缘" in g.help.text)==s.can_turn,"手轮提示与实际权限同步 "+id)
		t.check(("滑轨" in g.help.text)==s.guide.can_scrub(s),"时间提示与实际权限同步 "+id)

func advance(seconds):
	q.tick(s,seconds)
	await t.frames(4)

func load_report():
	await t.click("confirmFront")
	await t.click("acceptSafety")
	await t.prepare()
	await t.turn_to(22.64)
	await t.click("peak")
	await t.click("findDark")
	await t.turn_to(24.15)
	await t.click("dark")
	await t.click("fly")
	await t.click("skip")
	await t.bragg(false)
	await t.fly_wave(false)
	await t.pairs(false)
	await t.frames()
	await t.click("beginRestore")
	await t.turn_to(22.65)
	await t.click("result")
	await t.finish()
	await t.powder_run(false)
	original=s.study.primary.duplicate(true)
	t.check(s.guide.finished and not original.is_empty(),"complete baseline by mouse")

func comparisons():
	for key in ["d","wavelength","n"]:
		await click("task_"+key)
		t.check(q.code==key and not s.can_turn and not s.safety.powered and s.safety.location=="rack","simulated "+key)
		if key=="d":
			await click("do_pause")
			var points=q.comparison.current().points.size()
			await advance(2.)
			t.check(q.comparison.current().points.size()==points,"no change while paused")
			await click("do_stop")
			t.check(q.comparison.current().state=="stop" and points<1201,"partial only")
			await click("do_run")
		await advance(7.)
		t.check(q.comparison.current().points.size()==1201 and s.theta==27.,"base scan "+key)
		for i in ([1] if key=="d" else [0,2]):
			await click("do_value_"+str(i))
			t.check(not s.can_turn and not s.adjust(19.),"lock scan "+key)
			await advance(7.)
			t.check(q.comparison.current().points.size()==1201 and q.comparison_rows().size()==2,"sample "+key)
			await click("do_conclude")
			t.check(q.completed.has(key),"confirmed "+key)
			await t.shot("4"+str(["d","wavelength","n"].find(key))+"-"+key+str(i))
		if key=="n":
			await click("do_manual")
			await t.turn_to(22.64)
			await click("do_peak")
			await t.turn_to(23.39)
			await click("do_dark")
			t.check(q.manual_runs.back().state=="done","manual measurement")
			await t.shot("43-手动复测")
			await click("do_auto")
		await click("study")

func darks():
	await click("task_darks")
	await t.turn_to(24.15)
	await click("do_mark_0")
	await t.turn_to(25.67)
	await click("do_mark_1")
	await t.shot("51-两个谷底")
	await click("do_look_0")
	await t.shot("52-第一暗点")
	await click("do_grow")
	await advance(4.5)
	await t.shot("53-第一圈")
	await click("do_look_1")
	await t.shot("54-第二暗点")
	await click("do_grow")
	await advance(4.5)
	await t.shot("55-两圈")
	await click("do_split")
	t.check(s.split_loops and g.instrument.lesson3d.segments.size()==16 and s.theta==q.marks[1].theta,"two groups")
	await t.shot("56-两组并排")
	await click("do_conclude")
	await click("do_bench")
	await click("study")

func unknown():
	for i in 3:
		await click("task_unknown")
		t.check(not g.instrument.beam.visible and not s.can_turn and not q.visible_signal() and not g.board.visible,"cold cabinet")
		if i==0:await t.shot("57-样品架")
		await t.prepare(i)
		t.check(q.loaded==i and s.can_turn and q.calc=="measure","load U"+str(i))
		g.action("study")
		t.check(q.code=="unknown" and s.safety.powered,"block exit")
		await t.turn_to([21.51,20.49,19.56][i])
		await click("do_peak")
		t.check(not s.can_turn and q.calc=="arm","lock calculator")
		if i==1:
			var measured=q.measured.duplicate(true)
			await t.tap(g.instrument.bay.power_off)
			t.check(s.guide.step=="power" and not s.safety.powered and not s.can_turn,"temporary shutdown in conversion")
			await t.tap(g.instrument.bay.power_on)
			t.check(s.guide.step=="task" and s.safety.powered and q.calc=="arm" and q.measured==measured,"resume exact conversion")
		await click("do_half")
		await click("do_solve")
		if not i:await t.shot("58-反算")
		await click("do_check")
		t.check(q.calc=="answer" and q.solutions.size()==i+1 and q.solutions[-1].error<=.001,"unknown answer")
		await t.shot("59-U0"+str(i+1))
		var direct_off=i==2
		if not direct_off:await click("finishUnknown")
		await t.finish(i,false,direct_off)
		t.check(s.study.primary==original and not s.safety.unknown,"no report overwrite")

func grid():
	await click("task_scan")
	await click("do_run")
	await click("do_pause")
	await click("do_stop")
	t.check(q.current().points.size()<19 and q.state=="stop","stopped grid")
	for i in 4:
		await click("do_step_"+str(i))
		await click("do_run")
		await advance(15.)
		await click("do_theory")
		if i==0:await t.shot("63-粗步长")
		t.check(q.current().points.size()==[19,91,181,901][i] and q.theoretical,"grid "+str(i))
		t.check(absf(q.current().best.intensity-[88.393,98.878,99.977,99.992][i])<.001,"peak "+str(i))
	await click("do_conclude")
	await t.shot("64-细步长")
	await click("study")

func counts():
	await click("task_count")
	await click("do_place_0")
	await click("do_lock")
	q.seed_source.seed=457144
	for j in 3:
		await click("do_time_"+str(j))
		await click("do_repeat")
		await advance(55.)
		t.check(q.counts.size()==5*(j+1),"five repeats "+str(j))
	await click("do_conclude")
	await t.shot("65-峰顶统计")
	await click("do_unlock")
	await click("do_place_2")
	await click("do_lock")
	await click("do_time_0")
	await click("do_repeat")
	await advance(1.)
	await t.shot("66-暗点计数")
	await click("study")

func run(main):
	g=main
	g.set_process_input(false)
	t.main=g
	g.audit_mode=true
	s=g.lab
	q=s.tasks
	t.lab=s
	var args=OS.get_cmdline_user_args()
	var i=args.find("--research-test")+1
	if i==0 or i>=args.size() or not args[i].is_absolute_path():
		printerr("请在 --research-test 后提供独立的绝对输出目录。")
		g.get_tree().quit(2)
		return
	t.path=args[i]
	DirAccess.make_dir_recursive_absolute(t.path)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	g.panel.capture_layout=true
	g.board.canvas.capture_layout=true
	await t.frames(12)
	if not g.focused:g.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await load_report()
	if not original:return complete()
	await click("study")
	await t.shot("50-七项探索")
	await comparisons()
	if t.failures:return complete()
	await darks()
	if t.failures:return complete()
	await unknown()
	if t.failures:return complete()
	await grid()
	await counts()
	await click("mainReport")
	await click("saveReport")
	t.check(s.study.primary==original and FileAccess.file_exists(g.saved_file),"primary preserved")
	t.check(q.completed.size()==7,"all seven tasks")
	exported=g.saved_file
	copy_bundle(exported,t.path.path_join("自动验收"),t.check)
	complete()

# 桌面和双手模拟统一使用固定的证据文件名，同时改写副本中两条相对链接。原报告保持原样。
static func copy_bundle(source_md:String,target_stem:String,check_file:Callable,full:=true):
	var stem=source_md.get_basename()
	var text=FileAccess.get_file_as_string(source_md)
	var parts=["-粉末衍射谱.svg","-粉末衍射谱.csv"]
	if full:parts.append_array(["-计数.csv","-采样.csv","-自动对照.csv","-手动复测.csv"])
	for ext in parts:
		var dst=target_stem+ext
		var src=stem+ext
		if not FileAccess.file_exists(src):
			check_file.call(false,"missing export "+ext)
			return
		if ext.begins_with("-粉末"):
			var old="]("+src.get_file()+")"
			check_file.call(text.count(old)==1,"relative link "+ext)
			text=text.replace(old,"]("+dst.get_file()+")")
		check_file.call(DirAccess.copy_absolute(src,dst)==OK and FileAccess.get_sha256(src)==FileAccess.get_sha256(dst),"copy "+ext)
	var f=FileAccess.open(target_stem+".md",FileAccess.WRITE)
	check_file.call(f!=null and f.store_string(text),"copy .md")
	if f:f.close()

func complete():
	var result={"checks":t.checks,"failures":t.failures,"failed":t.messages,"template":OS.has_feature("template"),"counts":q.counts.size(),"runs":q.runs.size(),"samples":q.solutions.size(),"focus_resumes":t.focus_resumes,"groups":q.comparison.runs.size(),"completed":q.completed.keys()}
	var f=FileAccess.open(t.path.path_join("research.json"),FileAccess.WRITE)
	if f:
		f.store_line(JSON.stringify(result,"  "))
		f.close()
	print(JSON.stringify(result))
	g.get_tree().quit(int(t.failures>0))
