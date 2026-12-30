extends SceneTree
## 独立复测实验一收尾、物相任务、意外断电和报告联锁。无需头显。
const Lab=preload("res://experiment/Lab.gd")
const P=preload("res://experiment/Powder.gd")
var s
var a
var g
var p
var checks=0
var errors=[]
var branch=""

func verify(ok:bool,what:String):
	checks+=1
	if not ok and errors.size()<40:
		var item="%s / %s / %s / %s / %s"%[branch,s.stage,g.step,p.phase,what]
		printerr(item)
		errors.append(item)

func _init():
	call_deferred("run")

func door(open:bool):
	verify(a.grasp_door("R"),"抓门")
	verify(a.slide_door("R",1. if open else 0.),"移门")
	verify(a.release_door("R"),"松门")
	g.poll(s)
	verify(a.opened() if open else a.closed(),"门到位")

func spin(on:bool):
	verify(a.power(on),"电源联锁")
	g.poll(s)
	verify(a.powered==on,"实际电源状态")

func return_sample():
	door(true)
	verify(g.step=="remove" and not a.take("R",a.sample_id),"退样中不能抢取")
	a.tick(1.)
	g.poll(s)
	verify(a.take("R",a.sample_id),"取出")
	g.poll(s)
	verify(g.step=="return","归还指引")
	verify(a.drop("R","rack"),"归还")
	g.poll(s)
	if s.stage=="powder" and p.phase=="load":
		verify(g.step=="pick" and not s.study.unlocked() and a.opened() and a.carrier_position==0. and not a.returned and not a.powered,"空门保持开启，交接后直接挑样")
		verify(not g.safety_log.back().shut and p.scans.back().safety==g.safety_log.back(),"中间两轮记录实际门位")
		if branch=="提前收尾":
			door(false)
			verify(g.step=="open" and not a.take("R",a.required_id),"主动关空门仍可重新打开")
		return
	verify(g.step=="empty" and not s.study.unlocked(),"关闭空柜前不解锁")
	door(false)

func phase_step(id:String,allowed=true):
	verify(g.allowed(s,id)==allowed,"动作许可 "+id)
	verify(g.powder_action(s,id)==allowed,"执行 "+id)
	g.poll(s)

func test(mode:String):
	branch=mode
	s=Lab.new()
	a=s.safety
	g=s.guide
	p=s.powder
	g.begin(s)
	g.go(s,"safety")
	g.go(s,"open")
	verify(a.prepare_example(),"样品 A 联锁装样")
	g.poll(s)
	verify(s.adjust(22.64211576533334) and g.mark(s,"peak"),"亮峰")
	g.go(s,"dark")
	verify(s.adjust(24.131814743964497) and g.mark(s,"dark"),"暗点")
	var origin=[s.peak.duplicate(true),s.dark.duplicate(true)]
	# 本组测试从实验一到达复亮后的电源开启状态开始，不替代沉浸演示测试。
	s.theta=22.620719887506542
	s.restored=s.reading()
	origin.append(s.restored.duplicate(true))
	s.stage="closing"
	g.go(s,"power_off")
	spin(false)
	return_sample()
	verify(g.step=="interlude" and not g.allowed(s,"saveReport") and not g.allowed(s,"study"),"第一次小结不解锁")
	verify(not g.allowed(s,"startPowder") and g.next_summary(s),"实验一两页小结")
	phase_step("startPowder")
	verify(s.stage=="powder" and p.phase=="intro" and s.sample=="石英" and g.powder_page(s)==0,"实验二初始化")
	phase_step("powderStart")
	for i in 3:
		var target=[1,2,0][i]
		verify(g.step==("pick" if i>0 and branch!="提前收尾" else "open") and g.powder_page(s)==i and s.sample==["石英","方解石","X"][i],"按顺序准备装样")
		verify(not a.power(true) and not a.next_specimen((target+1)%3,"错误"),"未装样不得出束或跨轮")
		if not a.opened():
			verify(not a.take("R",target),"关门不能装样")
			door(true)
		for wrong in 3:
			if wrong==target:continue
			verify(not a.take("R",wrong) and a.location=="rack" and a.sample_id==target and a.message.contains(s.sample),"拿错样品时提示正确名称")
		verify(a.take("R",target),"抓取当前样品")
		g.poll(s)
		verify(a.drop("R","slot"),"放入样品")
		g.poll(s)
		verify(not a.power(true) and not a.grasp_door("R"),"未关门不得出束，托架移动时不得关门")
		a.tick(1.)
		g.poll(s)
		door(false)
		spin(true)
		verify(p.phase=="scanning" and g.step=="powder" and g.powder_page(s)==i,"开机即扫")
		verify(not a.grasp_door("R") and not s.can_turn,"自动扫描期间不能手轮或开门")
		g.poll(s)
		s.advance_powder(2.)
		verify(s.arm>18. and s.theta*2.==s.arm and s.signal_value==p.signal_value and p.peaks.size()==[1,0,1][i],"读数与光斑")
		if mode=="中途停机":
			var angle=s.arm
			var saved=p.scans.duplicate(true)
			spin(false)
			s.advance_powder(30.)
			verify(g.step=="power" and s.arm==angle and not p.powered,"断电停扫")
			spin(true)
			verify(s.arm==angle and p.scans==saved,"续扫不丢数据")
		if mode=="提前收尾":
			phase_step("powderContinue",false)
			phase_step("powderReport",false)
		s.advance_powder(20.)
		verify(p.phase=="unload" and g.step=="power_off" and s.arm==52. and not g.allowed(s,"study"),"扫描完成后先关机")
		verify(p.peaks.size()==[5,7,11][i] and p.scans.size()==i,"本轮自动标峰")
		spin(false)
		verify(g.step=="unlock" and p.phase=="unload" and g.powder_page(s)==i,"安全收尾")
		return_sample()
		verify(p.scans.size()==i+1 and p.scans[i].rack==target and g.safety_log.size()==i+2,"单独保存联锁记录")
	verify(g.step=="powder" and p.phase=="compare" and g.powder_page(s)==3,"开启读谱")
	phase_step("powderReport",false)
	phase_step("powderContinue")
	verify(g.powder_page(s)==4,"鉴定")
	phase_step("powderQuartz")
	phase_step("powderSubmit")
	phase_step("powderReport",false)
	phase_step("powderCalcite")
	phase_step("powderSubmit")
	verify(not s.study.unlocked() and not g.allowed(s,"saveReport") and p.phase=="evidence","待确认总报告")
	phase_step("powderReport",false)
	phase_step("powderContinue")
	phase_step("powderReport",false)
	s.advance_powder(1.1)
	var item=g.safety_log.pop_back()
	phase_step("powderReport",false)
	g.safety_log.append(item)
	phase_step("powderReport")
	verify(s.study.unlocked() and g.finished and g.step=="report" and g.allowed(s,"study") and g.allowed(s,"saveReport"),"总报告后解锁")
	verify([s.peak,s.dark,s.restored]==origin and s.theta==origin[2].theta,"恢复第一次读数")
	verify(g.safety_log.size()==4 and g.safety_log[3].sample=="X","四次联锁记录")
	verify(s.powder.record().found.size()==2,"未知样品证据留存")
	g.to_menu(s)
	verify(g.task_start(s,"wavelength"),"开启探索")
	g.to_report(s)
	verify(g.step=="report" and [s.peak,s.dark,s.restored]==origin and s.powder.record().found.size()==2,"探索后恢复总报告")
	s.reset()
	verify(not s.study.unlocked() and s.first_run.is_empty() and s.powder.record().is_empty(),"重开时清空两次实验")

func run():
	for mode in ["正常","中途停机","提前收尾"]:test(mode)
	var args=OS.get_cmdline_user_args()
	var out=args[0] if args.size()>0 else "user://powder-test"
	DirAccess.make_dir_recursive_absolute(out)
	var f=FileAccess.open(out.path_join("联锁回归.json"),FileAccess.WRITE)
	var results={"checks":checks,"errors":errors,"ok":errors.is_empty()}
	f.store_string(JSON.stringify(results,"  "))
	f.close()
	print(JSON.stringify(results))
	quit(0 if errors.is_empty() else 1)
