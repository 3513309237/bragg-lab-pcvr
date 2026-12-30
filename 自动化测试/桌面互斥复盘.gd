extends SceneTree
## 无图形窗口的桌面输入测试。仅在各项起点准备预览数据，之后使用真实按键和鼠标投影。
## --headless --xr-mode off --fixed-fps 90 --path 工程 --script <本文件> -- <输出目录> --simulate
const Preview=preload("res://experiment/Preview.gd")
var g
var s
var b
var a
var q
var steps=0
var errors=[]
var cases=[]
var test=""
func _init():call_deferred("run")
func wait(n=3):
	for i in n:await process_frame
func ensure(ok,detail):
	steps+=1
	if ok:return
	var data={"test":test,"detail":detail,"step":q.step,"location":a.location,"angle":s.theta,"power":a.powered,"menu":g.panel.menu,"drag":g.drag.duplicate(true),"owner":s.hold.duplicate(true)}
	errors.append(data)
	if errors.size()<12:printerr(JSON.stringify(data))
func key(code):
	var e=InputEventKey.new()
	e.keycode=code
	e.pressed=true
	g._input(e)
func mouse(pt,press,move=false):
	var e=InputEventMouseMotion.new() if move else InputEventMouseButton.new()
	if not move:
		e.button_index=MOUSE_BUTTON_LEFT
		e.pressed=press
	e.position=pt
	g._input(e)
func pt(node):return g.camera.unproject_position(node.global_position)+g.stage_rect.position
func button(name):
	for item in g.panel.actions:
		if item.id==name:return item.rect.get_center()*g.screen.size/Vector2(720,1000)+g.screen.position
	return null
func click(name):
	var point=button(name)
	ensure(point!=null,"可见 "+name)
	if point:
		mouse(point,true)
		mouse(point,false)
		await wait(4)
func setup(tag):
	Preview.reset_data(g)
	s=g.lab
	b=g.instrument.bay
	a=s.safety
	q=s.guide
	ensure(Preview.prepare(s,tag),"前置 "+tag)
	g.sync()
	g.refresh()
	await wait(6)
func board_point(pixel:Vector2)->Vector2:
	var uv=(pixel/Vector2(1200.,680.)-Vector2(.5,.5))*g.board.dimensions
	var world=g.board.to_global(Vector3(uv.x,-uv.y,0.))
	var point=g.camera.unproject_position(world)+g.stage_rect.position
	ensure(g.stage_rect.get_rect().has_point(point),"读谱落点在桌面视野内")
	return point

func facts():
	var p=s.powder
	return [a.powered,a.location,a.door,a.carrier,a.door_owner,s.theta,q.step,s.k,s.time_cursor,s.attempts.size(),s.study.unlocked(),
		p.phase,p.powered,p.arm,p.progress,p.found.duplicate(),p.scans.duplicate(true),p.submissions.size(),p.quartz_selected,p.calcite_selected]
# 测试设置、帮助和诊断页打开期间的快捷键与实体仪器互斥。
func overlay(tag,code):
	test=tag+"/"+str(code)
	await setup(tag)
	if tag=="chain":
		await click("nextCue")
		await click("pauseSweep")
		ensure(s.frozen,"暂停慢放后核验辅助页不会改变读数")
	var before=facts()
	var first=g.camera.global_transform
	key(code)
	await wait(4)
	ensure(g.panel.menu!="" or g.panel.diagnostic,"辅助页已打开")
	for k in [KEY_LEFT,KEY_RIGHT,KEY_L,KEY_HOME,KEY_F,KEY_C,KEY_M,KEY_T]:
		key(k)
		await wait(2)
		ensure(before==facts() and not g.nav.walking and first.is_equal_approx(g.camera.global_transform),"快捷键 "+str(k))
	for node in [b.power_off,b.power_on,b.handle,b.samples[0],g.instrument.axis_for("wheel"),g.instrument.axis_for("fine")]:
		var p=pt(node)
		if node==g.instrument.axis_for("wheel") or node==g.instrument.axis_for("fine"):
			p=g.camera.unproject_position(node.to_global(Vector3(0,.155 if node==g.instrument.axis_for("wheel") else .047,.025)))+g.stage_rect.position
		if not g.stage_rect.get_rect().has_point(p):continue
		mouse(p,true)
		mouse(p+Vector2(25,20),true,true)
		ensure(not g.busy() and g.drag.is_empty() and g.router.captures.is_empty() and before==facts(),"辅助页阻拦 "+str(node.name))
		mouse(p+Vector2(25,20),false)
		await wait(2)
	if tag=="match":
		mouse(board_point(Vector2(540,460)),true)
		mouse(board_point(Vector2(545,215)),true,true)
		mouse(board_point(Vector2(545,215)),false)
		await wait(2)
		ensure(before==facts() and not g.busy(),"辅助页中不能拖动参考谱")
	key(KEY_ESCAPE)
	await wait(3)
	ensure(g.panel.menu=="" and not g.panel.diagnostic and before==facts(),"关闭辅助页回到原步骤")
	cases.append({"scene":tag,"type":"overlay","key":code})
# 操作中断时保持门的位置，取消样品放置，不响应迟到的松手事件。
func interruption(tag,kind):
	test=tag+"/"+kind
	await setup(tag)
	if tag=="load":
		var handle=pt(b.handle)
		mouse(pt(b.samples[0]),true)
		mouse(pt(b.samples[0]),false)
		ensure(q.step=="open" and not g.busy() and a.location=="rack","开门前不能取样")
		var end=g.camera.unproject_position(b.handle.global_position+Vector3.RIGHT*b.TRAVEL*.36)+g.stage_rect.position
		mouse(handle,true)
		mouse(end,true,true)
		mouse(end,false)
		ensure(a.door_moving() and q.step=="open","鼠标松手自动开门")
		await wait(50)
		ensure(a.opened() and q.step=="pick","完全开启后才能抓样")
	var initial=facts()
	var start=pt(b.samples[0])
	var target=pt(b.slot)
	if tag=="vertical":
		var axis=g.instrument.axis_for("wheel")
		start=g.camera.unproject_position(axis.to_global(Vector3(0,.155,.025)))+g.stage_rect.position
		target=g.camera.unproject_position(axis.to_global(Vector3(.105,.11,.025)))+g.stage_rect.position
	if tag=="pair":
		start=pt(g.instrument.observation.guided)
		target=start+Vector2(125.,55.)
	if tag=="closing":
		var off=pt(b.power_off)
		mouse(off,true)
		mouse(off,false)
		await wait(3)
		ensure(q.step=="unlock","进入关机收尾")
		start=pt(b.handle)
		target=g.camera.unproject_position(b.handle.global_position+Vector3.RIGHT*b.TRAVEL*.53)+g.stage_rect.position
	mouse(start,true)
	mouse(target,true,true)
	await wait(3)
	ensure(g.busy() and not g.router.captures.is_empty(),"拖动已捕获")
	key(KEY_F1)
	key(KEY_F3)
	key(KEY_M)
	key(KEY_LEFT)
	key(KEY_T)
	await wait(3)
	ensure(g.panel.menu=="" and not g.panel.diagnostic and g.busy(),"拖动中隐藏快捷键")
	if kind=="focus":
		g.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		mouse(target,false)
		key(KEY_LEFT)
		g.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	else:key(KEY_ESCAPE)
	await wait(4)
	ensure(not g.busy() and g.router.captures.is_empty() and g.drag.is_empty(),"取消释放")
	if tag=="load":ensure(facts()==initial,"样品回架")
	if tag=="closing":ensure(absf(a.door-.53)<.001 and q.step=="unlock","半开停位")
	var current=facts()
	mouse(start,true,true)
	mouse(target,false)
	await wait(4)
	ensure(current==facts() and not g.busy(),"迟到松手不提交")
	if tag=="closing":start=pt(b.handle)
	mouse(start,true)
	ensure(g.busy(),"重新按下可重抓")
	mouse(start,false)
	await wait(4)
	cases.append({"scene":tag,"type":"interruption","reason":kind})

func compare_powder():
	test="三谱对照与回答"
	await setup("match")
	var p=s.powder
	var first=s.first_run.duplicate(true)
	ensure(q.stowed(s) and p.phase=="compare" and q.safety_log.size()==4 and not s.study.unlocked(),"四次安全收尾仍需完成读谱")
	var initial=facts()
	for point in [Vector2(355,150),Vector2(240,298),Vector2(441,488)]:
		mouse(board_point(point),true)
		mouse(board_point(point+Vector2(70,20)),true,true)
		mouse(board_point(point+Vector2(70,20)),false)
		await wait(2)
		ensure(initial==facts() and not g.busy() and not g.router.captures,"三份图谱只读")
	await click("powderContinue")
	await click("powderQuartz")
	for code in [KEY_M,KEY_F1,KEY_F3]:
		var held=facts()
		key(code)
		await wait(4)
		g.action("powderSubmit")
		g.action("powderCalcite")
		await wait(5)
		ensure(held==facts() and p.phase=="answer","辅助页不能代答 "+str(code))
		key(KEY_ESCAPE)
		await wait(3)
	await click("powderSubmit")
	ensure(p.phase=="answer" and p.found.is_empty() and not s.study.unlocked() and not q.allowed(s,"powderReport"),"不完整答案不解锁")
	await click("powderCalcite")
	await click("powderSubmit")
	ensure(p.phase=="evidence" and not s.study.unlocked() and first==s.first_run,"正确提交后等待查看重叠峰")
	await click("powderContinue")
	key(KEY_F1)
	var stop=p.elapsed
	await wait(120)
	ensure(p.elapsed==stop and not q.allowed(s,"powderReport"),"菜单暂停放大，不能提前解锁")
	key(KEY_ESCAPE)
	await wait(100)
	await click("powderReport")
	ensure(q.step=="report" and q.finished and s.study.unlocked() and s.study.primary==first,"双实验合并报告解锁")
	ensure(p.record().get("points")==6801 and p.scans.size()==3 and p.submissions.size()==2,"保留三份谱和重试过程")
	cases.append({"scene":"match","type":"powder_comparison","submissions":p.submissions,"scans":p.scans,"final":q.step})

func run():
	var args=OS.get_cmdline_user_args()
	var runtime=XRServer.find_interface("OpenXR")
	if args.size()!=2 or not args.has("--simulate") or DisplayServer.get_name()!="headless" or XRServer.primary_interface or (runtime and runtime.is_initialized()):
		printerr("请指定输出目录与 --simulate。")
		quit(1)
		return
	root.size=Vector2i(1440,900)
	g=load("res://main.tscn").instantiate()
	root.add_child(g)
	await wait(6)
	g.action("confirmFront")
	await wait(4)
	for tag in ["load","vertical","peak","pair","overview","chain","restore","closing","powder","match","report","unknown","count","scan"]:
		for code in [KEY_M,KEY_F1,KEY_F3]:
			await overlay(tag,code)
	for tag in ["load","vertical","pair","closing"]:
		for kind in ["focus","escape"]:await interruption(tag,kind)
	await compare_powder()
	var f=FileAccess.open(args[0].path_join("桌面互斥复盘.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify({"checks":steps,"failed":errors,"cases":cases,"type":"headless desktop mouse keyboard routing"},"  "))
	f.close()
	print("desktop ",steps," failed ",errors.size()," cases ",cases.size())
	g.queue_free()
	await wait(4)
	quit(int(not errors.is_empty()))

