extends RefCounted
## 预览专用会话。每项从空机柜重新执行引导与联锁，不向学生报告写数据。
const Lab=preload("res://experiment/Lab.gd")
const Wave=preload("res://physics/WaveFrame.gd")
# 保留 V1.3 的 1～9 快捷键。菜单的分组顺序由 PreviewMenu 单独定义。
const CHOICES=[
	["实验室漫游","走近仪器，环顾工作台","room"],
	["亮峰与暗点","切换两次读数，比较亮度","peak"],
	["沿光束穿入","跟随波前，穿过第一层晶面","fly"],
	["布拉格方程","观察间距、波长和角度","pair"],
	["跟随波峰","跟随第 2 层，观察八组相消","chain"],
	["两个暗点","比较一圈和两圈怎样闭合","darks"],
	["未知样品","装样、标峰，反求晶面间距","unknown"],
	["自动扫描","改变步长，寻找遗漏的峰顶","scan"],
	["探测器计数","重复计数，比较计数率波动","count"],
	["定位与校准","确认正前方，阅读安全须知","front"],
	["柜门与装样","拉开防护门，直接装入样品","load"],
	["竖直测角仪","转动手轮，观察 θ 和 2θ","vertical"],
	["拼出方程","对照总光程差和一个波长","overview"],
	["手动复亮","反转手轮，让信号恢复至 99%","restore"],
	["安全收尾","关机、卸样，关好空柜门","closing"],
	["三轮测量","依次装入石英、方解石和 X","powder"],
	["对照峰位","比较三份图谱，独立判断晶相","match"],
	["双实验报告","查看两次实验的示例结果","report"]]

static func session()->RefCounted:
	var s=Lab.new()
	s.preview_mode=true
	s.guide.begin(s)
	return s

# 预览里的探索任务也从一次完整的示例测量进入。真实状态检查先于每一次转换。
static func _close_example(s)->bool:
	var bay=s.safety
	if not bay.power(false):return false
	s.guide.poll(s)
	if not bay.grasp_door("R") or not bay.slide_door("R",1.) or not bay.release_door("R"):return false
	bay.tick(1.)
	s.guide.poll(s)
	if not bay.take("L",bay.sample_id):return false
	s.guide.poll(s)
	if not bay.drop("L","rack"):return false
	var exchanged=s.stage=="powder" and s.powder.round_index<2
	s.guide.poll(s)
	if exchanged:return bay.opened() and s.guide.step=="pick" and not bay.powered and not bay.returned
	if not bay.grasp_door("R") or not bay.slide_door("R",0.) or not bay.release_door("R"):return false
	s.guide.poll(s)
	return bay.closed() and (bay.returned or (s.stage=="powder" and s.guide.step=="open")) and not bay.powered and not s.study.unlocked()

static func powder_example(s,key:String)->bool:
	if not s.preview_mode or s.guide.step!="interlude":return false
	var g=s.guide
	var p=s.powder
	if g.summary_page==0 and not g.next_summary(s):return false
	if not g.powder_action(s,"startPowder"):return false
	if key=="powder":return p.phase=="intro"
	if not g.powder_action(s,"powderStart"):return false
	for i in 3:
		if p.round_index!=i or not s.safety.prepare_example(p.rack_id()):return false
		g.poll(s)
		if p.phase!="scanning":return false
		s.advance_powder(p.SCAN_SECONDS)
		if p.phase!="unload" or not _close_example(s):return false
	if key=="match":return p.phase=="compare"
	for id in ["powderContinue","powderQuartz","powderCalcite","powderSubmit","powderContinue"]:
		if not g.powder_action(s,id):return false
	s.advance_powder(1.1)
	if not g.powder_action(s,"powderReport"):return false
	return s.study.unlocked() and g.finished and g.step=="report"

static func prepare(s,key:String)->bool:
	if not s.preview_mode or not s.guide.active or s.guide.step!="front":return false
	if not CHOICES.any(func(row):return row[2]==key):return false
	if key=="front":return true
	var guide=s.guide
	guide.go(s,"safety")
	guide.go(s,"open")
	if key in ["room","load"]:return true
	if not s.safety.prepare_example():return false
	guide.poll(s)
	if key=="vertical":return guide.step=="peak"
	if not s.adjust(22.64211576533334) or not guide.mark(s,"peak"):return false
	guide.go(s,"dark")
	if not s.adjust(24.131814743964497) or not guide.mark(s,"dark"):return false
	if key=="peak":
		s.theta=s.peak.theta
		s.say("点亮峰和暗点，交替比较两次光斑。")
		return true
	if not s.enter(true):return false
	guide.go(s,"flight")
	if key=="fly":return true
	s.arrive()
	guide.poll(s)
	if key=="overview":s.tour.set_cue(s,"bragg")
	if key in ["overview","pair"]:return guide.step=="path"
	s.tour.set_cue(s,"return_lab")
	if not s.begin_sweep():return false
	if key=="chain":return true
	s.tour.set_cue(s,"sum")
	if not s.begin_restore():return false
	if key=="restore":return true
	if not s.drive("grab","R",[0.,.15,0.]):return false
	if not s.adjust(22.620719887506542,"wheel"):return false
	s.drive("release","R")
	guide.poll(s)
	s.result()
	if key=="closing":return s.stage=="closing" and guide.step=="power_off"
	if not _close_example(s) or not powder_example(s,key):return false
	if key in ["powder","match","report"]:return true
	guide.to_menu(s)
	if not guide.task_start(s,key):return false
	if key=="darks":
		for i in 2:
			if not s.adjust([24.15,25.67][i]) or not s.tasks.mark_dark(s,i):return false
		if not s.tasks.inspect(s,0):return false
		s.tasks.compare_view(s,"full")
	elif key=="count":s.tasks.seed_source.seed=571142
	return true

static func reset_data(g):
	g.cancel()
	g.lab=session()
	g.panel.s=g.lab
	g.panel.compact=true
	g.panel.menu=""
	g.panel.hot=""
	g.panel.cutaway=true
	g.panel.diagnostic=false
	g.panel.explain=false
	g.panel.review_index=0
	g.panel.export_note=""
	g.instrument.laboratory.set_cutaway(true)
	g.instrument.observation.reset_all()
	g.instrument.last_revision=-1
	g.instrument.wave_world._revision=-1
	g.instrument.detector.last_revision=-1
	g.board.layouts.clear()
	g.board.key=""
	g.board.folded=false
	g.nav.walking=false
	g.nav.stop()
	g.last_stage=""
	g.last_step=""
	g.last_point=-1
	g.last_safety_state=""
	g.fixed_zone=""
	g.orientation_card=false
	g.wave_time=0.
	g.flight_start=0
	g.flight_u=0.
	g.flight_paused_ms=0
	g.flight_paused_at=-1
	g.ray_fade_until=0
	g.saved_file=""
	g.preview_key=""
	g.preview_index=-1

static func load_example(g,index:int):
	if not g.lab.preview_mode or index<0 or index>=CHOICES.size():return
	reset_data(g)
	var s=g.lab
	var key=CHOICES[index][2]
	if not prepare(s,key):
		push_error("无法准备示例 "+key)
		open_menu(g)
		return
	g.preview_index=index
	g.preview_key=key
	g.selector.visible=false
	g.mode.text="示例数据   ·   F2 返回目录"
	g.mode.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	if key=="fly":
		# 若用数字键从其他晶体观察位切入，先回到主机前，避免穿梭从旧观察位起飞。
		g.home()
		g.flight_start=Time.get_ticks_msec()
	if s.time_cursor>=0.:
		g.wave_time=Wave.seek(s.time_cursor,Wave.REFERENCE_DISTANCE,s.wavelength)
	g.sync()
	if key=="front":g.panel.menu="orientation"
	if key=="room":
		g.set_walk(true)
		g.relocate(Vector3(-1.84,0.,1.64))
		g.ray_fade_until=0 # 直接从漫游视角开场。
		g.nav.pitch=-.18
		g.nav.yaw=-.48
		g.aim_camera()
	s.revision+=1
	g.panel.invalidate()
	g.refresh()
	g.report_event("preview",{"example":key})

static func open_menu(g):
	if not g.lab.preview_mode:return
	reset_data(g)
	g.sync()
	g.selector.hot=-1
	g.selector.visible=true
	g.selector.queue_redraw()
	g.panel.invalidate()
	g.refresh()
