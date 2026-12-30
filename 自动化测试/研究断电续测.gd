extends SceneTree
## Godot 4.7.2 --headless --xr-mode off --path 工程 --script <本脚本绝对路径> -- <已有输出目录>
## 隔离主实验记录，使用真实的引导、联锁及任务模块。重放 SampleBay 的关机与松门事件。
## 仅检查操作状态和数据，不模拟手柄追踪、射线命中或按钮外观。
const Preview=preload("res://experiment/Preview.gd")
const ACTIONS=["do_peak","do_half","do_solve","do_check"]
const STAGES=["measure","arm","theta","estimate","answer"]
const ANGLES=[21.51,20.49,19.56]
const SPACING=[.210,.220,.230]
var failed=[]
var checks=0
var rows=[]
var tag=""

func _init():
	call_deferred("run")

func check(value,where:String)->bool:
	checks+=1
	if not value:
		failed.append(tag+" "+where)
		if failed.size()<=8:printerr("FAIL ",failed[-1])
	return bool(value)

func seed_lab():
	var s=Preview.session()
	check(Preview.prepare(s,"report") and s.guide.finished and s.study.unlocked(),"双实验示例已完成")
	check(s.guide.safety_log.map(func(r):return r.sample)==["A","石英","方解石","X"],"两次实验已安全归还")
	s.guide.to_menu(s)
	return s

func power_off(s):
	check(s.safety.power(false),"按绿色关机键")
	s.release()
	s.tasks.interrupt(s)
	s.guide.poll(s)
	check(not s.safety.powered and not s.can_turn and not s.tasks.visible_signal(),"关机后立即禁转并停测")

func slide(s,end:float):
	var a=s.safety
	check(a.grasp_door("R"),"抓住把手")
	s.guide.poll(s)
	check(a.slide_door("R",end),"沿轨道移动柜门")
	s.guide.poll(s)
	# 对齐 SampleBay.release_active，仅在卸样步骤允许送出托架。
	check(a.release_door("R",s.guide.step in ["unlock","remove"]),"松开把手")
	s.guide.poll(s)
	a.tick(1.)
	s.guide.poll(s)

func pending(s,label:String):
	# 即使尝试直接离开，也不能越过关门或归还步骤。
	s.tasks.leave(s)
	check(s.tasks.code=="unknown" and s.tasks.loaded==s.safety.sample_id,label+" 仍绑定原编号")
	check(not s.tasks.completed.has("unknown") and s.guide.safety_log.map(func(r):return r.sample)==["A","石英","方解石","X"],label+" 未记为完成")
	check(not s.guide.allowed(s,"study") and not s.guide.allowed(s,"mainReport") and not s.guide.allowed(s,"saveReport"),label+" 不可切换或导出")

func return_sample(s,i:int,row:Dictionary):
	var a=s.safety
	var g=s.guide
	var q=s.tasks
	check(g.step=="unlock" and g.resume_step=="","进入退样流程")
	slide(s,1.)
	row["unload_step"]=g.step
	check(g.step=="remove" and a.opened() and a.carrier_position==0.,"完全开门后送至前侧")
	check(not a.take("L",(i+1)%3),"不能用其他样品编号卸样")
	check(a.take("L",i),"取出原样品")
	g.poll(s)
	pending(s,"样品在手中")
	check(not a.drop("L","invalid") and a.location=="slot" and not a.returned,"未对准原架时回槽")
	g.poll(s)
	pending(s,"误放恢复")
	check(a.take("R",i) and a.drop("R","rack"),"换手归还原架")
	g.poll(s)
	check(g.step=="empty" and a.returned and a.location=="rack" and a.opened(),"归还后仍需关闭空柜门")
	pending(s,"归还后柜门全开")
	slide(s,.82)
	check(g.step=="empty" and a.door==.82 and not a.closed(),"短距离松手保持原位")
	pending(s,"空柜门未关严")
	check(a.grasp_door("R") and a.slide_door("R",.05),"第二次抓取后推至卡扣")
	g.poll(s)
	check(a.door==0. and not a.closed(),"门已到位，尚未松手")
	pending(s,"空柜门到位未松手")
	check(a.release_door("R",false),"松开空柜门把手")
	g.poll(s)
	g.poll(s)
	check(g.step=="select" and q.code=="" and q.loaded==-1 and not a.unknown,"完成后返回探索目录")
	check(not a.powered and a.closed() and a.location=="rack" and not a.carrier,"机柜已关闭且为空")
	check(q.completed.get("unknown",false) and g.safety_log.size()==5,"只登记一次完成")
	var cycles=1 if row.calculator=="answer" else 2
	if g.safety_log:
		var history=g.safety_log[-1]
		row["safety"]=history.duplicate(true)
		check(history.on==cycles and history.off==cycles,"开关机次数正确，无多余重启")
		check(history.sample==row.sample and history.unknown and history.returned and history.shut,"安全记录与原编号一致")

func run_path(i:int,step:int):
	var s=seed_lab()
	var main=s.study.primary.duplicate(true)
	var powder=s.powder.record().duplicate(true)
	var history=s.guide.safety_log.duplicate(true)
	var a=s.safety
	var q=s.tasks
	var g=s.guide
	var stage=STAGES[step]
	var name="U-0%d"%(i+1)
	tag=name+" / "+stage
	var row={"sample":name,"calculator":stage,"resume_required":stage!="answer"}
	rows.append(row)
	check(g.task_start(s,"unknown") and g.step=="open" and not a.take("L",i),"进入鉴定任务先开门")
	check(a.prepare_example(i),"按联锁装样并上电")
	g.poll(s)
	check(q.loaded==i and a.sample_id==i and s.sample==name and s.d==SPACING[i],"样品身份一致")
	check(s.adjust(ANGLES[i]),"转至本人峰位")
	for j in step:check(q.act(s,ACTIONS[j]),"关机前 "+ACTIONS[j])
	var reading=s.reading()
	var solutions=q.solutions.duplicate(true)
	var measured=q.measured.duplicate(true)
	var estimate=q.estimate
	check(stage==q.calc,"到达指定计算阶段")
	power_off(s)
	row["off_step"]=g.step
	check(not q.act(s,"do_retry") and not q.act(s,"do_peak") and not s.step(1),"断电时不能重测、标峰或微调")
	check(not g.task_start(s,"scan") and not q.start(s,"d"),"断电时不能切换任务")
	pending(s,"刚断电")
	check(q.solutions==solutions and q.measured==measured and q.estimate==estimate and s.reading()==reading,"关机不改变记录")
	if stage=="answer":
		# 这里刻意不调用 conclude_unknown，直接按实体关机键就应能卸样。
		if not check(g.step=="unlock","核对后直接关机不应回到开机步骤"):return
	else:
		check(g.step=="power" and g.resume_step=="task","未核对时等待重新开机")
		slide(s,1.)
		row["interrupted_open_step"]=g.step
		check(g.step=="close" and a.seated and not a.take("L",i),"临时开门不送出或替换样品")
		check(not a.power(true),"门打开时不能出束")
		slide(s,0.)
		check(g.step=="power" and a.power(true),"关门恢复供电")
		g.poll(s)
		check(g.step=="task" and q.calc==stage and q.loaded==i and a.sample_id==i,"恢复原样品与计算步骤")
		check(q.visible_signal() and reading==s.reading() and q.measured==measured and q.estimate==estimate,"保留峰位、测量和估值")
		check(q.solutions==solutions,"重开不重复记账")
		for j in range(step,ACTIONS.size()):check(q.act(s,ACTIONS[j]),"续测 "+ACTIONS[j])
		pending(s,"核对完成尚未关机")
		g.conclude_unknown(s)
		check(g.step=="power_off","确认收尾后提示关机")
		power_off(s)
	check(q.solutions.size()==1 and q.solutions[0].sample==name and q.solutions[0].ok,"每轮只核对原编号一次")
	var verified=q.solutions.duplicate(true)
	return_sample(s,i,row)
	check(s.study.primary==main and q.solutions==verified,"收尾不改主实验或鉴定记录")
	var other=(i+1)%3
	check(g.task_start(s,"unknown") and a.prepare_example(other),"重新进入并装另一编号")
	g.poll(s)
	check(q.loaded==other and a.sample_id==other and s.sample=="U-0%d"%(other+1) and s.d==SPACING[other],"新编号与间距匹配")
	check(q.calc=="measure" and not q.measured and q.estimate==0. and s.theta==18.,"新编号的计算状态清空")
	check(q.solutions==verified and s.study.primary==main and s.powder.record()==powder and s.guide.safety_log.slice(0,4)==history,"重入保留两个实验与既有记录")
	row["next_sample"]=s.sample
	row["next_theta"]=s.theta
	row["solutions"]=q.solutions.size()

func run():
	var args=OS.get_cmdline_user_args()
	if args.is_empty() or not DirAccess.dir_exists_absolute(args[0]):
		printerr("请在 -- 后指定已存在的输出目录。")
		quit(2)
		return
	for i in 3:
		for step in STAGES.size():
			var before=failed.size()
			run_path(i,step)
			rows[-1]["pass"]=failed.size()==before
	var result={"engine":Engine.get_version_info().string,"paths":rows.size(),"checks":checks,
		"failed":failed,"rows":rows,"scope":"无头状态回归，主实验采用示例记录，不含真实设备追踪"}
	var file=FileAccess.open(args[0].path_join("研究断电续测.json"),FileAccess.WRITE)
	if not file:
		printerr("无法创建研究断电续测.json")
		quit(3)
		return
	var saved=file.store_string(JSON.stringify(result,"  ",true,true)+"\n")
	file.flush()
	saved=saved and file.get_error()==OK
	file.close()
	print(JSON.stringify({"paths":rows.size(),"checks":checks,"failed":failed.size(),"saved":saved}))
	quit(3 if not saved else int(not failed.is_empty()))
