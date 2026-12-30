extends SceneTree
## 按报告状态、字段和原始字节验收。运行时请提供新的输出目录，避免旧数据干扰。
const Lab = preload("res://experiment/Lab.gd")
const Report = preload("res://experiment/Report.gd")
const TaskReport = preload("res://experiment/TaskReport.gd")
var s=Lab.new()
var q=s.tasks
var checks=0
var failed=[]
var output=""
func _init():call_deferred("run")
func check(ok,label):
	checks+=1
	if not ok:
		failed.append(label)
		printerr("FAIL ",label)
func model_comparison(key:String,index:int):
	var prior=q.comparison.current().duplicate(true)
	var record=s.study.primary.duplicate(true)
	var count=q.comparison.runs.size()
	var expected=Report.text(s,"验收").get_slice("## 研究任务",1)
	check(q.act(s,"do_model") and q.model_active(s) and q.code==key,"从实验台进入晶体 "+key)
	check(q.model_value(s,.234 if key=="d" else .161),"拖动设定条件 "+key)
	check(Report.text(s,"验收").get_slice("## 研究任务",1)==expected,"拖动过程不改写报告 "+key)
	check(q.model_release(s,false) and q.act(s,"do_model_preset_"+str(index)),"撤销拖动并设置刻度 "+key)
	check(q.act(s,"do_model_align"),"重新对齐 "+key)
	q.tick(s,1.)
	check(Report.text(s,"验收").get_slice("## 研究任务",1)==expected,"模型重新对齐过程不产生实测报告 "+key)
	q.tick(s,2.)
	var goal=s.theta
	check(q.comparison.current()==prior and q.comparison.runs.size()==count and record==s.study.primary,"确认扫描前，实测数据原封不动 "+key)
	check(Report.text(s,"验收").get_slice("## 研究任务",1)==expected,"理论峰不能作为实测数据 "+key)
	check(q.act(s,"do_model_scan"),"回到实验台采集 "+key)
	q.tick(s,6.)
	var measured=q.comparison.current()
	check(q.comparison.runs.size()==count+1 and measured.points.size()==1201 and absf(measured.best.theta-goal)<.00501,"从三维模型发起的扫描独立计入 "+key)

func exercise_auto():
	check(not Report.text(s,"验收"),"锁定")
	s.theta=22.64
	s.peak=s.reading()
	s.best=s.peak
	s.theta=24.15
	s.dark=s.reading()
	s.snapshot=s.dark
	s.theta=22.65
	s.restored=s.reading()
	s.entry="fly"
	s.stage="result"
	s.study.save_main(s)
	check(not Report.text(s,"验收").contains("## 研究任务"),"无任务")
	q.start(s,"d")
	q.tick(s,.43)
	q.interrupt(s)
	var body=Report.text(s,"验收")
	check(body.contains("自动对照") and body.contains("已暂停") and body.contains("87") and body.contains("15.86°"),"暂停状态与范围")
	check(not body.contains("移向小角度") and not body.contains("2.6513°"),"暂停不报结论与峰宽")
	check(not body.contains("### 采样步长") and not body.contains("### 未知样品"),"未访问任务不列")
	check(q.act(s,"do_stop"),"停止")
	check(q.act(s,"do_run"),"新轮")
	q.tick(s,6.)
	model_comparison("d",1)
	body=Report.text(s,"验收")
	check(body.contains("已停止") and body.contains("22.644°") and body.contains("22.64°") and body.contains("18.713°") and body.contains("18.71°") and body.contains("2.6513°"),"理论、网格、峰宽")
	check(not body.contains("移向小角度"),"未确认不报结论")
	check(q.act(s,"do_conclude"),"确认结论")
	check(Report.text(s,"验收").contains("移向小角度"),"已确认结论")
	return true
func exercise_csv():
	var stem=output.path_join("对照")
	check(TaskReport.write_csv(q,stem),"写入对照")
	var f=FileAccess.open(stem+"-自动对照.csv",FileAccess.READ)
	check(f!=null,"自动导出")
	if not f:return false
	var rows=f.get_as_text().trim_suffix("\n").split("\n")
	check(rows[0].trim_prefix("\ufeff")=="run,status,variable,preset,d_nm,wavelength_nm,N,sample_index,theta_deg,two_theta_deg,intensity_pct","自动列")
	check(rows.size()==2490,"自动采 87+1201+1201")
	check(rows[87].begins_with("1,stop,d,0.200,0.200,0.154,16,86,15.86,31.72,"),"部分末点")
	check(rows[88].begins_with("2,done,d,0.200,0.200,0.154,16,0,15.00,30.00,"),"下一轮首点")
	check(rows[-1].begins_with("3,done,d,0.240,0.240,0.154,16,1200,27.00,54.00,"),"末点")
	check(rows[-1].split(",")[-1].get_slice(".",1).length()==12,"强度 12 位")
	check(not FileAccess.file_exists(stem+"-手动复测.csv"),"无手动不导出")
	return true
func exercise_manual():
	q.start(s,"n")
	q.tick(s,6.)
	check(q.act(s,"do_value_2"),"设 32 层")
	q.tick(s,6.)
	check(q.act(s,"do_manual"),"转手动")
	check(not q.act(s,"do_peak"),"首点未通过标记")
	var angle=22.640012345678
	check(s.adjust(angle) and s.adjust(22.7) and s.adjust(angle) and q.act(s,"do_peak"),"回到相同角度标记")
	check(s.adjust(23.39) and q.act(s,"do_dark"),"首暗点")
	check(q.act(s,"do_auto") and q.act(s,"do_manual") and s.adjust(19.0123),"再测一轮")
	q.leave(s)
	var body=Report.text(s,"验收")
	check(body.contains("手动复测") and body.contains("22.640012°") and body.contains("23.390000°"),"手动标记详情")
	check(body.contains("未通过") and body.contains("标记尝试"),"保留失败尝试")
	check(not body.contains("主峰变窄"),"手动完成不能代替确认")
	var stem=output.path_join("复测")
	check(TaskReport.write_csv(q,stem),"写入手动")
	var f=FileAccess.open(stem+"-手动复测.csv",FileAccess.READ)
	check(f!=null,"手动导出")
	if not f:return false
	var rows=f.get_as_text().trim_suffix("\n").split("\n")
	check(rows[0].trim_prefix("\ufeff")=="run,status,variable,preset,d_nm,wavelength_nm,N,sample_index,theta_deg,two_theta_deg,intensity_pct,peak_mark,dark_mark","手动列")
	check(rows.size()==8,"七个样本")
	check(rows[2].contains("22.640012345678,45.280024691356") and rows[2].ends_with(",0,0"),"相同角度未标记")
	check(rows[4].contains("22.640012345678,45.280024691356") and rows[4].ends_with(",1,0"),"再次同角精确标记")
	check(rows[5].ends_with(",0,1") and rows[7].begins_with("2,stop,n,32,0.200,0.154,32,1,19.012300000000,"),"标暗且保留停止记录")
	return true
func exercise_darks():
	q.start(s,"darks")
	var before=Report.text(s,"验收")
	check(before.contains("暂未标记") and not before.contains("第二暗点每 8 层"),"未标记不能代写结论")
	check(s.adjust(24.15) and q.act(s,"do_mark_0"),"第一暗点")
	check(s.adjust(25.67) and q.act(s,"do_mark_1"),"第二暗点")
	check(not Report.text(s,"验收").contains("第二暗点每 8 层"),"未观察完不能代写结论")
	check(q.act(s,"do_look_0") and q.act(s,"do_full") and q.act(s,"do_look_1") and q.act(s,"do_split") and q.act(s,"do_conclude"),"确认暗点")
	var after=Report.text(s,"验收")
	check(after.contains("24.150000°") and after.contains("25.670000°") and after.contains("第二暗点每 8 层") and after.contains("两层"),"完成观察结论")
	var saved=Report.save(s,"重标前",output)
	check(not saved.is_empty(),"重标前留档")
	var original=FileAccess.get_sha256(saved)
	check(q.act(s,"do_bench") and not q.act(s,"do_mark_0") and q.completed.has("darks"),"失败的重标不影响结论")
	check(s.step(-1) and q.act(s,"do_mark_1") and not q.completed.has("darks"),"改变第二处标记后撤销确认")
	check(q.seen_loops==[true,false] and not Report.text(s,"验收").contains("第二暗点每 8 层"),"重标后不能用旧结论")
	q.leave(s)
	check(not Report.text(s,"验收").contains("第二暗点每 8 层") and q.start(s,"darks"),"回目录导出同样保留待确认状态")
	check(q.act(s,"do_look_0") and not q.act(s,"do_conclude"),"不能跳过变化的第二处")
	check(q.act(s,"do_look_1") and q.act(s,"do_split") and not Report.text(s,"验收").contains("第二暗点每 8 层"),"重看尚未确认")
	check(q.act(s,"do_conclude") and Report.text(s,"验收").contains("第二暗点每 8 层"),"重新确认生效")
	q.leave(s)
	check(q.start(s,"darks") and Report.text(s,"验收").contains("第二暗点每 8 层"),"原样重入不清除确认")
	check(FileAccess.get_sha256(saved)==original and FileAccess.get_file_as_string(saved).contains("25.670000°"),"保留已存报告原貌")
	q.leave(s)
	return true
## 仅此小节使用旧版数值夹具，隔离验证核对前隐藏样品真值。后续小节另用真实机柜联锁。
func exercise_unknown():
	for i in [0,1]:
		check(q.start(s,"unknown"),"开启测量")
		q.toggle_door(s)
		q.tick(s,.65)
		q.take(s,i)
		q.put_sample(s,true)
		q.toggle_door(s)
		q.tick(s,.65)
		check(s.adjust([21.51,20.49][i]),"调未知峰")
		q.act(s,"do_peak")
		q.act(s,"do_half")
		q.act(s,"do_solve")
		var before=Report.text(s,"验收")
		check(not before.contains(" %.3f |"%s.d) and not before.contains("%.3f nm"%s.d),"未核对不泄露指定真值")
		check(before.contains("待核对") and before.contains("U-0%d"%(i+1)),"待核对保留样品编号和已测角")
		if i==0:
			q.act(s,"do_check")
			var after=Report.text(s,"验收")
			check(after.contains(" 0.210 |") and after.contains("在容差内"),"核对后可见")
		q.leave(s)
	return true
func exercise_scan_count():
	check(q.start(s,"scan") and q.act(s,"do_run"),"采样")
	q.tick(s,2.0)
	q.act(s,"do_pause")
	check(Report.text(s,"验收").get_slice("### 采样步长",1).contains("已暂停"),"列出采样暂停状态")
	q.act(s,"do_stop")
	check(not Report.text(s,"验收").contains("错过峰顶"),"采样中止不报结论")
	check(q.act(s,"do_step_3") and q.act(s,"do_run"),"细步长")
	q.tick(s,9.)
	check(q.act(s,"do_theory") and q.act(s,"do_conclude"),"采样确认")
	check(Report.text(s,"验收").contains("错过峰顶"),"采样结论")
	check(q.act(s,"do_step_1") and q.act(s,"do_run") and q.act(s,"do_stop"),"更换步长后中止新一轮")
	check(Report.text(s,"验收").contains("最近一次确认时查看的是第 2 轮与理论线的对照"),"采样确认仍对应第二轮")
	q.leave(s)
	check(q.start(s,"count") and q.act(s,"do_place_1") and q.act(s,"do_lock"),"锁定下降段")
	for i in 2:
		check(q.act(s,"do_time_"+str(i)) and q.act(s,"do_repeat"),"开始计数")
		q.tick(s,6.)
	check(not Report.text(s,"验收").contains("通常会减小"),"未确认计数结论")
	check(q.act(s,"do_conclude"),"计数确认")
	check(Report.text(s,"验收").contains("通常会减小"),"计数结论")
	# 两条真实输入路径到达同一读数，物理计算保留未舍入角度，统计按摘要精度分组。
	check(q.act(s,"do_unlock") and s.step(1) and q.act(s,"do_lock") and q.act(s,"do_once"),"按钮微调后计数")
	q.tick(s,1.)
	check(q.act(s,"do_unlock") and q.act(s,"do_place_1"),"恢复下降段")
	var xyz=Vector3(.05*sin(deg_to_rad(10.)),.05*cos(deg_to_rad(10.)),0.)
	check(s.drive("grab","R",[0.,.05,0.],"fine") and s.drive("move","R",[xyz.x,xyz.y,xyz.z],"fine"),"微调轮转 10 度")
	s.drive("release","R")
	check(q.act(s,"do_lock") and q.act(s,"do_once"),"等角度复测")
	q.tick(s,1.)
	var plot=preload("res://ui/TaskPlot.gd").new()
	var dist=plot.distribution(q.counts,s.theta,s.signal_value*10.+10.)
	var summary=Report.text(s,"验收")
	check(q.duration_groups(s)==1 and dist.groups[1].size()==2,"看板与结论按同一位置计数")
	check(summary.count("| 23.510000° |")==1 and summary.contains("| 23.510000° | 1.0 | 2 | %.3f |"%(dist.sums[1]/2.)),"报告与看板的计数次数和均值相同")
	check(summary.contains("θ = 23.500000°，使用计数表中截至第 10 次测量") and not q.act(s,"do_conclude"),"新位置未确认，报告注明上次确认范围")
	check(q.act(s,"do_unlock") and s.step(1) and q.act(s,"do_lock") and q.duration_groups(s)==0,"不同角度不沿用旧计时")
	check(q.act(s,"do_once"),"新角度单独统计")
	q.tick(s,1.)
	check(Report.text(s,"验收").contains("| 23.520000° | 1.0 | 1 |"),"报告区分新角度")
	q.leave(s)
	var p=Report.save(s,"验收",output)
	check(not p.is_empty(),"写完整报告")
	for filename in ["-自动对照.csv","-手动复测.csv","-采样.csv","-计数.csv"]:
		var f=FileAccess.open(p.get_basename()+filename,FileAccess.READ)
		check(f!=null and f.get_buffer(3)==PackedByteArray([239,187,191]),filename+" BOM")
		if f:f.close()
	return true
func exercise_wavelength_and_cabinet():
	check(q.start(s,"wavelength"),"开始波长实验")
	q.tick(s,6.)
	for i in [0,2]:model_comparison("wavelength",i)
	check(q.act(s,"do_conclude"),"波长结论")
	var ref=q.comparison.current().index
	check(q.act(s,"do_value_0") and q.act(s,"do_stop"),"已确认后更换波长并中止")
	check(Report.text(s,"验收").contains("第 %d 轮基准与第 %d 轮对照"%[ref-2,ref]),"波长确认仍对应原完整对照")
	q.leave(s)
	var body=Report.text(s,"验收")
	check(body.contains("19.725°") and body.contains("19.72°") and body.contains("24.835°") and body.contains("24.83°") and body.contains("一级峰移向大角度"),"波长理论与网格")
	var g=s.guide
	var a=s.safety
	g.begin(s)
	g.go(s,"select")
	check(g.task_start(s,"unknown") and a.prepare_example(2),"装载未知样品")
	g.poll(s)
	check(s.adjust(19.56) and q.act(s,"do_peak"),"未知样品标峰")
	check(not Report.text(s,"验收").contains(" 0.230 |"),"未知样品核对前保密")
	check(q.act(s,"do_half") and q.act(s,"do_solve") and q.act(s,"do_check"),"核对未知样品")
	body=Report.text(s,"验收")
	check(body.contains(" 0.230 |") and not body.contains("就可以反算晶面间距"),"未收尾不确认")
	g.conclude_unknown(s)
	a.power(false)
	g.poll(s)
	check(a.grasp_door("L") and a.slide_door("L",1.) and a.release_door("L"),"开柜")
	a.tick(1.)
	g.poll(s)
	check(a.take("R",2) and a.drop("R","rack"),"取样归还")
	g.poll(s)
	check(a.grasp_door("L") and a.slide_door("L",0.) and a.release_door("L"),"关柜")
	g.poll(s)
	check(q.completed.has("unknown") and Report.text(s,"验收").contains("就可以反算晶面间距"),"收尾后确认")
	check(Report.text(s,"验收").contains("安全收尾对应第 2 条核对记录，样品 U-03"),"鉴定结论只引用安全收尾过的样品")
	check(not Report.save(s,"验收",output).is_empty(),"七项导出")
	return true
func run():
	var args=OS.get_cmdline_user_args()
	if not args or not DirAccess.dir_exists_absolute(args[0]):
		printerr("请在 -- 后指定已存在的输出目录。")
		quit(2)
		return
	output=args[0]
	q.seed_source.seed=693628
	check(exercise_auto()==true,"自动对照文字")
	check(exercise_csv()==true,"自动对照导出")
	check(exercise_manual()==true,"手动复测")
	check(exercise_darks()==true,"暗点报告")
	check(exercise_unknown()==true,"未知样品报告")
	check(exercise_scan_count()==true,"采样和计数报告")
	check(exercise_wavelength_and_cabinet()==true,"波长和联锁")
	var result={"checks":checks,"failed":failed,"engine":Engine.get_version_info().string}
	var f=FileAccess.open(output.path_join("研究报告验收.json"),FileAccess.WRITE)
	if not f:
		quit(3)
		return
	f.store_string(JSON.stringify(result,"  ")+"\n")
	f.close()
	print(JSON.stringify(result))
	quit(int(not failed.is_empty()))
