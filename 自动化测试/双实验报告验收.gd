extends SceneTree
## 无头测试，传入隔离输出目录。按两组不同的手动标记复算报告，覆盖三轮自动标峰、断电续扫和判断重试。
const Lab=preload("res://experiment/Lab.gd")
const Report=preload("res://experiment/Report.gd")
const ANGLES=[[22.64211576533334,24.131814743964497,22.620719887506542],[22.647,24.166,22.659]]
var s
var a
var g
var p
var out=""
var phase=""
var checks=0
var errors=[]
var outputs=[]

func verify(valid:bool,message:String):
	checks+=1
	if not valid and errors.size()<30:
		var problem="%s / %s / %s / %s"%[phase,g.step,p.phase,message]
		errors.append(problem)
		printerr(problem)

func locked(location:String):
	var forbidden=out.path_join("未完成或预览不可写入")
	verify(not g.allowed(s,"saveReport") and not g.allowed(s,"study"),location+" 不解锁")
	verify(Report.text(s,"验收")=="" and Report.save(s,"验收",forbidden)=="",location+" 拒绝导出")
	verify(not DirAccess.dir_exists_absolute(forbidden),location+" 未建目录")

func equip():
	verify(g.step==("pick" if a.opened() else "open") and a.prepare_example(a.required_id),"依次开门装样、关门出束")
	g.poll(s)

func stow():
	verify(g.step=="power_off" and a.power(false),"关机")
	g.poll(s)
	verify(g.step=="unlock" and a.grasp_door("R") and a.slide_door("R",1.) and a.release_door("R"),"开门")
	a.tick(1.)
	g.poll(s)
	verify(g.step=="remove" and a.take("R",a.sample_id),"取样")
	g.poll(s)
	verify(a.drop("R","rack"),"归还")
	g.poll(s)
	locked("确认归还")
	if s.stage=="powder" and p.phase=="load":
		verify(g.step=="pick" and a.opened() and not g.safety_log[-1].shut,"直接换样")
		return
	verify(g.step=="empty" and a.grasp_door("R") and a.slide_door("R",0.) and a.release_door("R"),"关门")
	g.poll(s)

func run_a(values:Array):
	g.begin(s)
	locked("首次校准")
	g.go(s,"safety")
	g.go(s,"open")
	equip()
	verify(s.adjust(values[0]) and g.mark(s,"peak") and g.allowed(s,"findDark"),"亮峰")
	g.go(s,"dark")
	verify(s.adjust(values[1]) and g.mark(s,"dark") and s.enter(true),"暗点")
	g.go(s,"flight")
	s.arrive()
	for wait in ["intro","path_ready","bragg","space_ready","space_hold","lambda_ready","lambda_hold","angle_ready","angle_hold","return_lab","launch","aligned","turn_ready","turn_hold","look_ready","opposed","pairs_ready","sum"]:
		s.advance_sweep(40.)
		verify(s.tour.cue==wait,"需确认原理 "+wait)
		if wait=="return_lab":verify(s.begin_sweep(),"进入完整晶体")
		elif wait=="sum":verify(s.begin_restore(),"开始复亮")
		else:verify(s.tour.act(s,"nextCue"),"继续 "+wait)
	s.drive("grab","R",[0.,.15,0.])
	verify(s.adjust(values[2],"step"),"反向复亮")
	s.drive("release","R")
	g.poll(s)
	s.result()
	stow()
	verify(g.step=="interlude" and not s.first_run.is_empty() and not s.study.unlocked(),"只保留快照")
	locked("实验一完成")

func action(id:String):
	verify(g.powder_action(s,id),"执行 "+id)
	g.poll(s)

func run_x(interrupt:bool):
	verify(g.next_summary(s),"确认实验一小结")
	action("startPowder")
	action("powderStart")
	for i in 3:
		equip()
		verify(p.phase=="scanning" and p.round_index==i,"装样开机即扫")
		s.advance_powder(9.)
		locked("扫描中")
		if interrupt and i==1:
			var angle=p.arm
			verify(a.power(false),"中断方解石")
			g.poll(s)
			s.advance_powder(20.)
			verify(p.arm==angle and a.power(true),"重新开机")
			g.poll(s)
		s.advance_powder(9.)
		verify(p.phase=="unload" and p.peaks.size()==[5,7,11][i],"本轮所有峰")
		stow()
		locked("归还样品")
	verify(p.phase=="compare" and p.scans.size()==3,"三份图谱同时呈现")
	action("powderContinue")
	action("powderQuartz")
	action("powderSubmit")
	locked("单选错误")
	action("powderCalcite")
	action("powderSubmit")
	locked("四处证据")
	action("powderContinue")
	locked("重叠峰")
	s.advance_powder(1.1)
	action("powderReport")
	verify(s.study.unlocked() and g.finished and g.step=="report","两项完成")
	verify(g.safety_log.size()==4 and g.safety_log[3].sample=="X","收尾证据")

func optics(body:String,values:Array):
	var labels=["亮峰","首个高角暗点","手动复亮"]
	var events=["标记亮峰时","标记暗点时","复亮时"]
	for i in values.size():
		var theta=values[i]
		var delta=.4*sin(PI*theta/180.)
		var period=delta/.154-1.
		var expected=100.*pow(sin(16.*PI*period)/(16.*sin(PI*period)),2.)
		var other=fposmod(8.*360.*period,360.)
		var line="| %s | %.6f° | %.6f° | %.6f%% |"%[labels[i],theta,2.*theta,expected]
		verify(body.count("\n"+line+"\n")==1,"三条个人数据 "+line)
		var detail="| %s | %.8f nm | %.5f° | %.5f° |"%[events[i],delta,360.*period,minf(other,360.-other)]
		verify(body.count(detail)==1,"光程和相位 "+detail)
		if i==1:
			verify(body.contains("相对光强仍有 %.4f%%"%(100.*pow(cos(PI*period),2.))),"两层强度")
			verify(body.contains("合振幅只剩 %.6f"%(16.*sqrt(expected/100.))),"保留十六层残差")
	verify(body.contains("**%.6f°**"%(values[1]-values[0])),"个人晶体转角")

func exported(path:String,values:Array,interrupt:bool,explored:bool,complete:=false):
	verify(FileAccess.file_exists(path),"个人报告已写入")
	if not path:return
	var stem=path.get_basename()
	var body=FileAccess.get_file_as_string(path)
	verify(body.count("## 实验一 · 布拉格衍射原理\n")==1 and body.count("## 实验二 · XRD 物相鉴别\n")==1,"两节各一次")
	verify(not body.contains(out) and not body.contains("user://"),"无本机路径")
	verify(body.contains("0.15406 nm") and body.contains("0.154 nm") and body.contains("6801 个采样点"),"两组波长与点数")
	verify(body.contains("| 石英 | 26.65° | 20.85° |") and body.contains("| 方解石 | 23.02° | 29.41° | 自动标峰 |"),"两份已知样品的代表峰位")
	verify(body.contains("样品 X 同时含有石英和方解石") and body.contains("39.4°") and body.contains("质量分数"),"鉴别范围")
	verify(body.contains("| 1 | 石英 | 未通过 |") and body.contains("| 2 | 石英、方解石 | 通过 |"),"两次提交")
	verify(body.contains("### 实验二 · 自动标峰") and not body.contains("自主选峰"),"区分自动标峰和个人判断")
	for i in 3:
		var angles=PackedStringArray()
		for v in p.scans[i].peaks:angles.append("%.3f°"%v)
		var expected="| %d | %s | %d | %s | %d |"%[i+1,["石英","方解石","X"][i],[5,7,11][i],"、".join(angles),int(interrupt and i==1)]
		verify(body.count(expected)==1,"自动峰位、顺序、断电次数 "+str(i))
	optics(body,values)
	var digests={}
	for ext in ["-粉末衍射谱.csv","-粉末衍射谱.svg"]:
		var target=stem+ext
		verify(body.count("]("+target.get_file()+")")==1,"相对路径 "+ext)
		verify(FileAccess.file_exists(target),"同目录附件 "+ext)
		digests[ext]=FileAccess.get_sha256(target)
	var svg=FileAccess.get_file_as_string(stem+"-粉末衍射谱.svg")
	verify(svg.count("<polyline")==3 and svg.count("<circle")==23 and svg.contains("39.4°") and svg.strip_edges().ends_with("</svg>"),"三条谱的 SVG")
	for tag in ["20.85°","26.65°","23.02°","29.41°"]:verify(svg.count(">"+tag+"<")==1,"图中匹配 "+tag)
	var csv=FileAccess.open(stem+"-粉末衍射谱.csv",FileAccess.READ)
	verify(csv!=null and csv.get_buffer(3)==PackedByteArray([239,187,191]),"CSV BOM")
	if csv:
		var rows=csv.get_as_text().strip_edges().split("\n")
		csv.close()
		verify(rows.size()==6802 and rows[0].begins_with("two_theta_deg,quartz_reference,calcite_reference,sample_X_simulated"),"CSV 结构")
		verify(rows[1].begins_with("18.000,") and rows[-1].begins_with("52.000,"),"扫描两端")
		for i in range(1,rows.size()):
			var r=rows[i].split(",")
			verify(r.size()==4 and absf(float(r[0])-(18.+.005*(i-1)))<1.e-6,"逐点扫描坐标")
			verify(absf(.65*float(r[1])+.85*float(r[2])-float(r[3]))<=1.3e-6,"逐点混合强度")
	verify(body.contains("## 研究任务")==explored and FileAccess.file_exists(stem+"-自动对照.csv")==explored,"只导出已访问任务")
	if explored:
		verify(body.contains("0.168 nm") and body.contains("0.200 nm"),"保留新条件和初始条件")
		var rows=FileAccess.get_file_as_string(stem+"-自动对照.csv").strip_edges().split("\n").size()
		verify(rows==(1201*8+22+1 if complete else 2403),"导出完整对照与部分采集")
	outputs.append({"name":path.get_file(),"after_exploration":explored,"sha256":digests})

func task(id:String):
	verify(s.tasks.act(s,"do_"+id),"操作 "+id)

# 与 research_test 的七项顺序相同。用独立的数值时钟得到可复核的确定性报告。
func all_research(values:Array):
	var q=s.tasks
	for key in ["d","wavelength","n"]:
		verify(g.task_start(s,key),"开始 "+key)
		if key=="d":
			q.tick(s,.105)
			task("pause")
			task("stop")
			task("run")
		q.tick(s,7.)
		for j in ([1] if key=="d" else [0,2]):
			task("value_"+str(j))
			q.tick(s,7.)
			task("conclude")
		if key=="wavelength":
			verify(s.wavelength==.168,"波长已改变")
			optics(Report.text(s,"探索中"),values)
		if key=="n":
			task("manual")
			verify(s.adjust(20.01) and s.adjust(22.64),"复测亮峰")
			task("peak")
			verify(s.adjust(23.39),"复测暗点")
			task("dark")
			task("auto")
		g.to_menu(s)
	verify(g.task_start(s,"darks"),"双暗点")
	for i in 2:
		verify(s.adjust([24.15,25.67][i]),"调整到谷底")
		task("mark_"+str(i))
	for i in 2:
		task("look_"+str(i))
		task("grow")
		q.tick(s,6.)
	task("split")
	task("conclude")
	task("bench")
	g.to_menu(s)
	for i in 3:
		verify(g.task_start(s,"unknown"),"编号样品")
		verify(a.prepare_example(i),"装入编号样品")
		g.poll(s)
		verify(s.adjust([21.51,20.49,19.56][i]),"编号样品测量")
		for id in ["peak","half","solve","check"]:task(id)
		g.conclude_unknown(s)
		stow()
	verify(g.task_start(s,"scan"),"离散采样")
	task("run")
	q.tick(s,1.)
	task("pause")
	task("stop")
	for i in 4:
		task("step_"+str(i))
		task("run")
		q.tick(s,15.)
		task("theory")
	task("conclude")
	g.to_menu(s)
	verify(g.task_start(s,"count"),"计数")
	q.seed_source.seed=457144
	task("place_0")
	task("lock")
	for i in 3:
		task("time_"+str(i))
		task("repeat")
		q.tick(s,55.)
	task("conclude")
	for id in ["unlock","place_2","lock","time_0","repeat"]:task(id)
	q.tick(s,1.)
	g.to_menu(s)
	verify(q.completed.size()==7,"七项探索完成")

func test_case(i:int):
	phase="个人记录 %d"%(i+1)
	s=Lab.new()
	g=s.guide
	p=s.powder
	a=s.safety
	var values=ANGLES[i]
	var interrupt=i==1
	run_a(values)
	run_x(interrupt)
	var primary=s.study.primary.duplicate(true)
	var record=p.record()
	s.preview_mode=true
	verify(Report.text(s,"预览")=="" and Report.save(s,"预览",out.path_join("未完成或预览不可写入"))=="","完整示例也不可导出")
	s.preview_mode=false
	var path=Report.save(s,"自动验证 · "+phase,out)
	exported(path,values,interrupt,false)
	var saved_hash=FileAccess.get_sha256(path)
	var copy=out.path_join("异地副本 "+str(i+1))
	DirAccess.make_dir_recursive_absolute(copy)
	var target=copy.path_join("双手模拟主实验")
	preload("res://research_test.gd").copy_bundle(path,target,verify,false)
	var cloned=FileAccess.get_file_as_string(target+".md")
	for ext in ["-粉末衍射谱.svg","-粉末衍射谱.csv"]:
		verify(cloned.count("]("+target.get_file()+ext+")")==1 and not cloned.contains(path.get_file().get_basename()),"副本中的链接已改名 "+ext)
	g.to_menu(s)
	if i==1:all_research(values)
	else:
		verify(g.task_start(s,"wavelength"),"自由探索")
		s.tasks.tick(s,7.)
		verify(s.tasks.act(s,"do_value_2"),"选择波长")
		s.tasks.tick(s,7.)
		verify(s.wavelength==.168 and s.sample!="A","探索已切换条件")
		optics(Report.text(s,"探索中"),values)
	g.to_report(s)
	verify(s.study.primary==primary and p.record()==record and s.wavelength==.154,"恢复报告时两项实验原始记录不变")
	var later=Report.save(s,"自动验证 · "+phase,out)
	exported(later,values,interrupt,true,i==1)
	if i==1:preload("res://research_test.gd").copy_bundle(later,copy.path_join("自动验收"),verify)
	verify(path!=later and saved_hash==FileAccess.get_sha256(path),"二次导出不覆盖")
	if outputs.size()>=2:verify(outputs[-1].sha256==outputs[-2].sha256,"探索前后实验二附件逐字节相同")
	s.reset()
	locked("重开")

func _init():
	call_deferred("run")

func run():
	var inputs=OS.get_cmdline_user_args()
	if inputs.is_empty():
		quit(2)
		return
	out=inputs[0]
	DirAccess.make_dir_recursive_absolute(out)
	for i in ANGLES.size():test_case(i)
	var details={"ok":errors.is_empty(),"checks":checks,"errors":errors,"reports":outputs,"angles":ANGLES}
	var f=FileAccess.open(out.path_join("双实验报告验收.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(details,"  ")+"\n")
	f.close()
	print(JSON.stringify({"checks":checks,"errors":errors,"reports":outputs.size()}))
	quit(0 if errors.is_empty() else 1)
