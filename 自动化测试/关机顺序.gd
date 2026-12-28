extends SceneTree
## 对三次扫描分别在不同时间关机。检查提前关机不退样，完成扫描后才可安全取样。
const Lab=preload("res://experiment/Lab.gd")
const Preview=preload("res://experiment/Preview.gd")
var checks=0
var failures=[]
var cases=[]
var id=""
func _init():call_deferred("run")

func check(ok,label):
	checks+=1
	if not ok:
		printerr("FAIL ",id," ",label)
		failures.append(id+" "+label)

func run_case(interrupt_at:float):
	var s=Preview.session()
	var g=s.guide
	var p=s.powder
	var a=s.safety
	id="暂停于 %.2f s"%interrupt_at
	check(Preview.prepare(s,"powder") and g.powder_action(s,"powderStart"),"准备样品")
	var primary=s.first_run.duplicate(true)
	for i in 3:
		var index=[1,2,0][i]
		check(a.required_id==index and a.prepare_example(index),"按顺序装样")
		g.poll(s)
		check(p.phase=="scanning" and g.step=="powder" and a.powered,"开机自动扫描")
		s.advance_powder(interrupt_at)
		var before=[s.arm,p.progress,p.peaks.duplicate(true),p.scans.duplicate(true)]
		check(a.power(false),"提前关机")
		g.poll(s)
		check(not s.can_turn and not p.powered and g.step=="power","暂停")
		check(a.grasp_door("R") and a.slide_door("R",1.) and a.release_door("R",false),"按暂停状态开门")
		a.tick(1.)
		g.poll(s)
		check(a.opened() and a.seated and not a.take("L",index) and not a.power(true),"未扫完禁止退样和出束")
		s.advance_powder(20.)
		check(before==[s.arm,p.progress,p.peaks,p.scans],"保留扫描与峰位")
		check(a.grasp_door("R") and a.slide_door("R",0.) and a.release_door("R"),"确认关门")
		g.poll(s)
		check(a.power(true),"继续扫描")
		g.poll(s)
		check(p.phase=="scanning" and before==[s.arm,p.progress,p.peaks,p.scans],"从中断角度继续")
		s.advance_powder(p.SCAN_SECONDS)
		check(g.step=="power_off" and p.phase=="unload" and p.peaks.size()==[5,7,11][i],"完成后等待关机")
		check(not a.grasp_door("R") and a.power(false),"出束锁门")
		g.poll(s)
		check(g.step=="unlock" and not g.allowed(s,"saveReport"),"关机后等待卸样")
		check(a.grasp_door("R") and a.slide_door("R",.18) and a.release_door("R"),"小幅开门")
		a.tick(1.)
		g.poll(s)
		check(g.step=="unlock" and a.door==.18 and a.seated and not a.take("L",index),"未开到位不能取样")
		check(a.grasp_door("R") and a.slide_door("R",1.) and a.release_door("R"),"完全开门")
		g.poll(s)
		check(g.step=="remove" and not a.take("L",index),"托架移动中")
		a.tick(.9)
		check(a.take("L",index) and not a.grasp_door("R"),"持样不得关门")
		g.poll(s)
		check(g.step=="return" and a.drop("L","rack"),"归还原架")
		g.poll(s)
		if i<2:
			check(g.step=="pick" and a.opened() and not a.powered,"连续换样")
		else:
			check(g.step=="empty" and not g.allowed(s,"powderContinue"),"末轮空门未关闭")
			check(a.grasp_door("R") and a.slide_door("R",0.) and a.release_door("R"),"末轮关门")
			g.poll(s)
		check(p.scans.size()==i+1 and p.scans[i].interruptions==1,"记录对应扫描中断次数")
		var safety=g.safety_log.back()
		check(safety.returned and safety.shut==(i==2) and safety.on==2 and safety.off==2,"记录真实交接状态")
		check(s.first_run==primary and not g.finished,"保留实验一读数")
		cases.append({"sample":p.scans[i].sample,"powerOffAt":interrupt_at,"step":g.step,"completed":safety.returned})
	check(p.phase=="compare" and not a.powered and a.closed() and a.location=="rack","三次测量完成")

func run():
	for time in [.05,2.,7.5,12.,14.95]:run_case(time)
	var result={"checks":checks,"failures":failures,"cases":cases}
	var f=FileAccess.open(OS.get_cmdline_user_args()[0].path_join("关机顺序.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(result,"  "))
	f.close()
	print(JSON.stringify(result))
	quit(int(not failures.is_empty()))
