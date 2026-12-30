extends SceneTree
## 对三块编号样品逐步中断计算。只有核对后的关机允许退样。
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

func run_case(index:int,interrupt_at:int):
	var s=Preview.session()
	var guide=s.guide
	var q=s.tasks
	var a=s.safety
	id="U-0%d/%d"%[index+1,interrupt_at]
	check(Preview.prepare(s,"unknown") and guide.step=="open" and not a.take("L",index),"open first")
	var main=s.study.primary.duplicate(true)
	check(not main.is_empty() and a.prepare_example(index),"loaded")
	guide.poll(s)
	check(s.can_turn and q.loaded==index and a.powered,"power")
	var stages=["measure","arm","theta","estimate","answer"]
	for i in 5:
		check(q.calc==stages[i] and guide.step=="task","step "+stages[i])
		if i==interrupt_at and i<4:
			var before=[s.reading(),q.measured.duplicate(true),q.estimate,q.calc,q.records.size()]
			check(a.power(false),"off")
			guide.poll(s)
			check(guide.step=="power" and not s.can_turn and not q.visible_signal(),"pause")
			check(not guide.allowed(s,"do_check") and not q.act(s,"do_half") and not guide.allowed(s,"study"),"interrupted action")
			check(a.power(true),"resume")
			guide.poll(s)
			check(guide.step=="task" and before==[s.reading(),q.measured,q.estimate,q.calc,q.records.size()],"resume exact state")
		if i==0:s.adjust([21.51,20.49,19.56][index])
		if i<4:check(q.act(s,["do_peak","do_half","do_solve","do_check"][i]),"next")
	check(q.solutions.size()==1 and not q.completed.has("unknown"),"await cleanup")
	if interrupt_at==5:
		guide.conclude_unknown(s)
		check(guide.step=="power_off","explicit finish")
	check(a.power(false),"shutdown")
	guide.poll(s)
	check(guide.step=="unlock" and guide.resume_step=="" and not s.can_turn,"ready to unload")
	check(not guide.allowed(s,"study") and not guide.allowed(s,"mainReport"),"cabinet locked")
	check(a.grasp_door("R") and a.slide_door("R",.18) and a.release_door("R",true),"partly open")
	check(not a.tick(1.) and a.door==.18,"short motion stays in place")
	guide.poll(s)
	check(guide.step=="unlock" and a.seated and not a.take("L",index),"cannot remove early")
	check(a.grasp_door("R") and a.slide_door("R",1.) and a.release_door("R",true),"open")
	guide.poll(s)
	check(guide.step=="remove" and not a.take("L",index),"shuttle")
	a.tick(.9)
	check(a.take("L",index) and not a.grasp_door("R"),"cannot close while carrying")
	guide.poll(s)
	check(guide.step=="return" and not guide.allowed(s,"study"),"return required")
	check(a.drop("L","rack"),"return")
	guide.poll(s)
	check(guide.step=="empty" and not q.completed.has("unknown"),"require empty door")
	check(a.grasp_door("L") and a.slide_door("L",0.) and a.release_door("L"),"close empty")
	guide.poll(s)
	check(guide.step=="select" and q.completed.has("unknown") and not a.unknown and not a.powered and a.closed(),"safe exit")
	check(s.study.primary==main and q.solutions.size()==1,"records preserved")
	cases.append({"sample":index+1,"powerOffAt":stages[interrupt_at] if interrupt_at<5 else "finishUnknown","step":guide.step,"completed":q.completed.has("unknown")})

func run():
	for index in 3:
		for i in 6:run_case(index,i)
	var result={"checks":checks,"failures":failures,"cases":cases}
	var f=FileAccess.open(OS.get_cmdline_user_args()[0].path_join("关机顺序.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(result,"  "))
	f.close()
	print("SHUTDOWN ",checks," cases ",cases.size()," failures ",failures.size())
	quit(int(not failures.is_empty()))
