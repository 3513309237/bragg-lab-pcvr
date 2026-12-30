extends SceneTree
## 通过 main.tscn 与桌面事件测试中断和重入。须使用隔离工程、--xr-mode off 和 --simulate。
const MainScene=preload("res://main.tscn")
const Research=preload("res://research_test.gd")
var baseline=Research.new()
var t=baseline.t
var g
var s
var q
var output=""
var stages=[]
var results={}
var keys=[]
var help_states=[]
var preserved=""
var preserved_hash=""
var main_record={}
var powder_record={}
var first_safety=[]

func _init():
	call_deferred("run")

func click(id):
	await t.click(id)
	t.check_ui(id)
	t.check(s.study.primary==main_record and s.powder.record()==powder_record,"两个实验的完整记录不变 "+id)
	t.check(s.guide.safety_log.slice(0,4)==first_safety,"四次安全记录均未被覆盖 "+id)
	keys.append(id)

func check_help(label:String,angle:bool,scrub:bool):
	# 读取实际已绘制的提示，不主动要求刷新。旧版本在同一步内锁定角度后仍会提示转轮。
	var text=g.help.text
	var wheel=text.contains("轮缘") or text.contains("← →") or text.contains("转动手轮")
	var slider=text.contains("滑轨") or text.contains("拖动时间")
	if s.safety.unknown:t.check(not text.contains("工具中可导出"),"编号样品收尾前不引导导出")
	t.check(s.can_turn==angle and s.guide.can_scrub(s)==scrub,label+" 输入权限")
	t.check(not text.is_empty() and wheel==angle and slider==scrub,label+" 底部提示与实际权限相符 "+text)
	help_states.append({"when":label,"can_turn":s.can_turn,"can_scrub":s.guide.can_scrub(s),"text":text})

func keypress(key):
	var e=InputEventKey.new()
	e.keycode=key
	e.pressed=true
	g._input(e)
	e.pressed=false
	g._input(e)

func focus_cycle():
	t.simulate_interruption=true
	g._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await t.frames(5)
	t.check(not g.focused and not g.busy(),"中断释放输入")
	g._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	t.simulate_interruption=false
	await t.frames(5)
	t.check(g.focused,"回到应用")

func auto_scan():
	await click("task_d")
	check_help("扫描基准",false,false)
	var run=q.comparison.current()
	t.check(not run.is_empty() and run.state=="run","A 组已开始")
	await focus_cycle()
	var n=run.points.size()
	var keep=s.reading()
	await t.frames(8)
	keypress(KEY_RIGHT)
	g.action("do_value_1")
	g.action("do_manual")
	t.check(run.state=="pause" and 0<n and n<1201 and n==run.points.size() and s.reading()==keep,"失焦暂停，不抢改条件或调角")
	await click("tools")
	await click("saveReport")
	preserved=g.saved_file
	t.check(preserved.get_base_dir()==OS.get_user_data_dir().path_join("测试报告") and FileAccess.file_exists(preserved),"中途导出只到测试目录")
	if not FileAccess.file_exists(preserved):return false
	preserved_hash=FileAccess.get_sha256(preserved)
	var saved=FileAccess.get_file_as_string(preserved)
	t.check(saved.contains("已暂停 | %d |"%n) and not saved.contains("**已确认的结论**"),"暂停报告保留当前点数且无结论")
	var csv=FileAccess.get_file_as_string(preserved.get_basename()+"-自动对照.csv").strip_edges().split("\n")
	t.check(csv.size()==n+1 and csv[-1].begins_with("1,pause,"),"暂停报告不补点")
	await click("closeMenu")
	await t.shot("01-扫描中断")
	await click("do_pause")
	await t.frames(7)
	t.check(run.state=="run" and run.points.size()>n,"继续接上本轮")
	await click("study")
	var stop_n=run.points.size()
	t.check(run.state=="stop" and stop_n<1201 and stop_n>n and s.guide.step=="select","切换任务只保留之前采的点")
	results["pause_points"]=n
	results["leave_points"]=stop_n
	await click("task_d")
	await baseline.advance(7.)
	t.check(run.points.size()==stop_n and q.comparison.runs.size()==2 and q.comparison_rows()[0].index==2,"重入重新扫描基准，旧记录仍独立")
	await click("do_model")
	check_help("调整晶面间距",false,false)
	if not q.model_active(s):return false
	var model=g.instrument.observation.guided.bragg
	var start=t.world(model.to_global(model.grip_center))
	var target=t.world(model.to_global(model.TRACKS.d[1]))
	var preview=s.reading()
	var baseline_run=q.comparison.current().duplicate(true)
	t.pointer(start,true)
	t.pointer(start.lerp(target,.8),true,true)
	await t.frames(3)
	t.check(g.knob_owner=="mouse" and q.model_dragging and s.d>.23 and s.theta==preview.theta,"调整间距期间仍固定测得角度")
	await focus_cycle()
	t.pointer(target,false)
	await t.frames(3)
	t.check(not q.model_dragging and not g.knob_owner and not g.busy() and s.reading()==preview,"失焦回滚拖动，迟到的释放无效")
	t.check(q.comparison.current()==baseline_run,"中断后原始扫描完整")
	await click("do_model_preset_1")
	await click("do_model_align")
	await click("tools")
	var model_reading=s.reading()
	await t.frames(8)
	t.check(q.model_aligning and model_reading==s.reading(),"打开菜单保留对齐进度")
	await click("closeMenu")
	await baseline.advance(3.)
	t.check(absf(s.theta-18.713)<.001 and absf(s.signal_value-100.)<1.e-7 and q.comparison.current()==baseline_run,"重新对齐，未自动增添扫描")
	await click("do_model_scan")
	await baseline.advance(7.)
	t.check(q.comparison.runs.size()==3 and q.comparison.current().points.size()==1201 and s.stage=="task" and s.d==.240,"从三维模型返回实验台另存一组扫描")
	await click("do_manual")
	check_help("切入手动",true,false)
	await t.turn_to(18.71)
	await click("plus")
	await click("minus")
	await click("do_peak")
	var m=q.manual_runs.back()
	t.check(m.peak and m.peak.sample_index==m.points.size()-1,"重复相同角度仍用实际标记序号")
	await click("readings")
	var angle=s.theta
	keypress(KEY_LEFT)
	g.action("do_auto")
	t.check(s.theta==angle and q.manual_mode,"查看数据时阻止调角和跳步")
	await click("closeMenu")
	await click("study")
	t.check(m.state=="stop" and m.peak and not m.dark and not q.manual_mode,"离开保留未完成的手测")
	results["manual_points"]=m.points.size()
	stages.append("自动与手动记录隔离")
	return true

func darks():
	await click("task_darks")
	await t.turn_to(24.15)
	await click("do_mark_0")
	await t.turn_to(25.67)
	await click("do_mark_1")
	var saved=q.marks.duplicate(true)
	var samples=q.bench_points.size()
	await click("do_look_0")
	check_help("首暗点光屏",false,true)
	var locked_reading=s.reading()
	t.check(s.point==2 and s.guide.can_scrub(s),"首次进入直达光屏")
	t.mouse_time(.64,422.,false)
	for u in [1.18,.78,.32,-.1,.43]:
		t.mouse_time(u,192.+u*660.,true)
		keypress(KEY_RIGHT)
		g.action("do_look_1")
		t.check(absf(s.time_cursor-clampf(u,0.,1.))<.00001 and g.scrub_owner=="mouse" and s.reading()==locked_reading and q.dark_index==0,"拖动独占，夹紧越界 "+str(u))
	await focus_cycle()
	t.check(not g.scrub_owner and not s.scrubbing and s.frozen and s.reading()==locked_reading,"拖动失焦立即释放")
	await t.shot("02-失焦定格")
	await click("slow")
	await click("freeze")
	t.check(s.slow and not s.frozen,"恢复慢速播放")
	await click("locations")
	await click("site_3")
	await click("zoomPlus")
	t.check(s.point==3 and g.instrument.observation.factor>1. and not s.guide.can_scrub(s) and s.reading()==locked_reading,"换观察位缩放不改实测")
	await click("zoomReset")
	await click("screenSite")
	await click("do_grow")
	check_help("展开第一圈",false,false)
	await baseline.advance(1.)
	await focus_cycle()
	var k=s.k
	await t.frames(9)
	t.check(k>2 and k<16 and s.k==k and not q.auto_layers and not s.guide.can_scrub(s),"逐层展开在中断处停止")
	await click("do_full")
	await click("do_look_1")
	check_help("第二暗点光屏",false,true)
	await click("do_grow")
	await baseline.advance(5.)
	await click("do_split")
	check_help("两组并排",false,false)
	await click("do_conclude")
	t.check(q.completed.has("darks") and s.split_loops and s.point==2,"两组比较完成")
	await click("study")
	await click("task_darks")
	t.check(q.marks==saved and q.bench_points.size()==samples and absf(s.theta-saved[1].theta)<.000001,"切换观察位、离开、重入不增加测量点")
	await click("study")
	results["interrupted_layers"]=k
	stages.append("光屏拖动与双暗点重入")
	return true

func sampling():
	await click("task_scan")
	await click("do_step_3")
	await click("do_run")
	await baseline.advance(.38)
	await focus_cycle()
	var grid=q.current()
	var n=grid.points.size()
	await t.frames(6)
	t.check(grid.state=="pause" and grid.points.size()==n and 1<n and n<901,"步长实验失焦不补点")
	await click("study")
	await click("task_scan")
	t.check(q.current().state=="stop" and q.current().points.size()==n,"离开时只保留已测网格")
	await click("do_step_0")
	await click("do_run")
	await baseline.advance(10.)
	await click("do_theory")
	await click("do_overlay")
	t.check(not q.overlay and q.current().points.size()==19 and grid.points.size()==n,"隐藏叠加不删旧网格")
	await click("do_overlay")
	await click("do_conclude")
	await click("study")
	results["grid_points"]=n
	stages.append("步长中断及重新采样")
	return true

func counting():
	await click("task_count")
	await click("do_place_2")
	check_help("选择计数位置",true,false)
	await click("do_lock")
	check_help("锁定计数位置",false,false)
	await click("do_time_2")
	await click("do_repeat")
	await baseline.advance(10.35)
	await focus_cycle()
	var angle=s.theta
	keypress(KEY_RIGHT)
	t.check(q.counts.size()==1 and not q.counting and s.theta==angle and q.position_locked,"长计数中断，未满第二次不写记录且保留位置锁")
	await t.shot("03-中断保留计数")
	await click("do_time_0")
	await click("do_once")
	await baseline.advance(1.)
	await click("do_conclude")
	await click("do_unlock")
	check_help("解锁计数位置",true,false)
	await click("plus")
	t.check(q.place==-1 and q.duration_groups(s)==0 and absf(s.theta-angle-.01)<.000001,"新角度不沿用旧统计")
	await click("study")
	await click("task_count")
	t.check(not q.position_locked and q.counts.size()==2 and q.duration_groups(s)==0 and absf(s.theta-angle-.01)<.000001,"重入保留旧计数和手动位置")
	await click("study")
	results["counts"]=q.counts.size()
	stages.append("计数中断及手动选位")
	return true

func unknown():
	await click("task_unknown")
	await t.prepare(1)
	await t.turn_to(20.49)
	await click("do_peak")
	check_help("标峰后反算",false,false)
	await click("do_half")
	var read=q.measured.duplicate(true)
	await t.tap(g.instrument.bay.power_off)
	t.check(s.guide.step=="power" and not q.visible_signal() and not s.can_turn and not g.board.visible,"断电隐藏信号")
	g.action("study")
	g.action("do_solve")
	g.action("saveReport")
	t.check(q.calc=="theta" and g.saved_file==preserved and q.measured==read and s.guide.step=="power","停机时不能计算或切换任务")
	await t.tap(g.instrument.bay.power_on)
	t.check(q.calc=="theta" and q.visible_signal() and q.measured==read and s.guide.step=="task","复电保留同编号和本次标记")
	await click("do_solve")
	check_help("复电后反算",false,false)
	await click("do_check")
	await t.tap(g.instrument.bay.power_off)
	t.check(s.guide.step=="unlock" and not q.completed.has("unknown") and not s.safety.powered,"直接关机不要求重开，仍须完成卸样")
	if s.guide.step!="unlock":return false
	await t.door(1.)
	await t.wait_seated(false)
	var bay=g.instrument.bay
	await t.move_item(bay.samples[1].global_position,bay.to_global(bay.rest(1)))
	t.check(s.guide.step=="empty" and not q.completed.has("unknown"),"空柜未关不算完成")
	await t.shot("04-归还待关门")
	await t.door(0.)
	t.check(s.guide.step=="select" and q.completed.has("unknown") and q.solutions.size()==1,"一次测量只写一行答案")
	t.check(s.guide.safety_log.size()==5 and s.guide.safety_log.slice(0,4)==first_safety and s.guide.safety_log[-1].sample=="U-02" and s.guide.safety_log[-1].on==2 and s.guide.safety_log[-1].off==2,"测量与安全日志一致")
	stages.append("未知样品断电重启及直接关机")
	return true

func run():
	var args=OS.get_cmdline_user_args()
	if not args.has("--simulate") or args.size()<2 or not args[-1].is_absolute_path() or DisplayServer.get_name()=="headless":
		printerr("请用桌面图形模式，--xr-mode off 和 -- --simulate <绝对输出目录>")
		quit(2)
		return
	output=args[-1]
	DirAccess.make_dir_recursive_absolute(output)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	g=MainScene.instantiate()
	root.add_child(g)
	g.audit_mode=true
	s=g.lab
	q=s.tasks
	t.main=g
	t.lab=s
	t.path=output
	baseline.g=g
	baseline.s=s
	baseline.q=q
	g.panel.capture_layout=true
	g.board.canvas.capture_layout=true
	await t.frames(12)
	await baseline.load_report()
	main_record=baseline.original
	if not main_record or t.failures:return finish()
	powder_record=s.powder.record().duplicate(true)
	first_safety=s.guide.safety_log.duplicate(true)
	t.check(first_safety.map(func(row):return row.sample)==["A","石英","方解石","X"] and powder_record.points==6801 and powder_record.scans.size()==3 and powder_record.scans.all(func(r):return r.points==6801),"两次实验均已收尾，粉末谱完整")
	await click("study")
	for method in [auto_scan,darks,sampling,counting,unknown]:
		var ok=await method.call()
		t.check(ok==true,"阶段执行到末尾 "+str(method.get_method()))
		if t.failures:return finish()
	await click("mainReport")
	await click("saveReport")
	t.check(FileAccess.file_exists(g.saved_file) and g.saved_file!=preserved and FileAccess.get_sha256(preserved)==preserved_hash,"二次保存不改写中途报告")
	var body=FileAccess.get_file_as_string(g.saved_file)
	t.check(body.count("## 实验一 · 布拉格衍射原理")==1 and body.count("## 实验二 · XRD 物相鉴别")==1 and body.contains("U-02"),"中断后统一报告包含两次实验和编号样品")
	for ext in ["-粉末衍射谱.svg","-粉末衍射谱.csv"]:
		var first=preserved.get_basename()+ext
		var now=g.saved_file.get_basename()+ext
		t.check(FileAccess.file_exists(now) and FileAccess.file_exists(first) and FileAccess.get_sha256(first)==FileAccess.get_sha256(now),"粉末谱完整且未被探索改写 "+ext)
	for ext in ["-粉末衍射谱.csv","-自动对照.csv","-手动复测.csv","-采样.csv","-计数.csv"]:
		var file=g.saved_file.get_basename()+ext
		t.check(FileAccess.file_exists(file) and FileAccess.get_file_as_bytes(file).slice(0,3).hex_encode()=="efbbbf","CSV 文件头 "+ext)
	stages.append("多次导出与隔离")
	finish()

func finish():
	var report={"help_states":help_states,"checks":t.checks,"failed":t.messages,"finished":stages,"focus_resumes":t.focus_resumes,"data":results,"actions":keys,"render":g.gpu_name,"engine":Engine.get_version_info().string}
	var f=FileAccess.open(output.path_join("研究中断与重入.json"),FileAccess.WRITE)
	if f:
		f.store_line(JSON.stringify(report,"  "))
		f.close()
	print(JSON.stringify(report))
	quit(int(t.failures>0 or stages.size()!=6 or f==null))
