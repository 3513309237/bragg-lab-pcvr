extends SceneTree
## 复现学生通过七个入口、操作区和手轮执行的流程。测试目录应与个人报告分开。
const Lab=preload("res://experiment/Lab.gd")
const Report=preload("res://experiment/Report.gd")
var s=Lab.new()
var q=s.tasks
var passed=0
var errors=[]
var main_record={}
var output=""
var report_path=""
var auto_sizes=[]
var csv_totals={}

func _init():
	call_deferred("run")

func check(ok,why):
	if ok:
		passed+=1
	else:
		errors.append(why)
		printerr("FAIL ",why)

func near(a,b,why,tol=1.e-6):
	check(absf(a-b)<tol,why)

func run():
	if OS.get_cmdline_user_args().is_empty():
		printerr("请在 -- 后提供独立输出目录")
		quit(2)
		return
	output=OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(output)
	check(Report.save(s,"未解锁验收",output).is_empty(),"主实验未完成时不得写入报告")
	for kind in ["d","wavelength","n","darks","unknown","scan","count"]:
		check(not q.start(s,kind),"安全收尾前禁止进入 "+kind)
	# 按主流程的交接约定建立已完成的主实验记录，不依赖头显和场景。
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
	main_record=s.study.primary.duplicate(true)
	check(not q.start(s,"invalid"),"拒绝未知任务")
	if not q.start(s,"d"):
		check(false,"能从七项目录启动晶面间距自动对照")
		finish()
		return
	check(s.stage=="task" and q.code=="d","进入单变量任务")
	check(not s.can_turn and not s.step(1),"自动扫描禁转")
	near(s.theta,15.,"从 θ=15° 开始")
	q.tick(s,7.)
	near(s.theta,27.,"结束于 θ=27°")
	check(q.comparison_rows().size()==1 and q.comparison_rows()[0].points.size()==1201,"基准共 1201 点")
	check(q.act(s,"do_value_1"),"选择 0.240 nm")
	q.tick(s,7.)
	var rows=q.comparison_rows()
	check(rows.size()==2,"同时看到两条实测曲线")
	near(rows[0].best.theta,22.64,"基准最高点")
	near(rows[1].best.theta,18.71,"对照最高点")
	check(s.study.primary==main_record,"基准和对照不改主记录")
	check(q.act(s,"do_run"),"重扫当前条件")
	q.tick(s,.43)
	var partial=q.comparison.current()
	check(partial.points.size()==87,"按实际运行时间采样")
	q.interrupt(s)
	q.tick(s,5.)
	check(partial.state=="pause" and partial.points.size()==87,"丢失焦点后不补采")
	check(not q.act(s,"do_value_0") and not q.act(s,"do_manual") and not q.act(s,"do_run"),"暂停时不切换条件或重启")
	check(q.act(s,"do_pause"),"主动续扫")
	q.tick(s,.01)
	check(q.act(s,"do_stop"),"保存部分测量")
	check(partial.state=="stop" and partial.points.size()==89 and partial.width2theta<0.,"停止不补曲线或半高宽")
	check(not q.act(s,"do_pause") and not q.act(s,"do_conclude"),"部分采集不能伪装成结论")
	check(q.act(s,"do_run"),"主动重扫")
	q.tick(s,.1)
	var left=q.comparison.current()
	check(q.start(s,"wavelength"),"切换到波长")
	check(left.state=="stop" and left.points.size()==21,"离开时保留已采点")
	check(not q.act(s,"do_value_0"),"扫描时禁止抢改参数")
	q.tick(s,7.)
	near(s.d,.2,"波长恢复基准间距")
	check(q.act(s,"do_value_0"),"切换短波长")
	q.tick(s,7.)
	near(q.comparison.current().best.theta,19.72,"短波长网格峰角")
	check(q.act(s,"do_conclude") and q.completed.has("wavelength"),"观察后主动得出结论")
	check(q.act(s,"do_value_2"),"切换长波长")
	q.tick(s,7.)
	near(q.comparison.current().best.theta,24.83,"长波长网格峰角")
	check(q.start(s,"n"),"切换到晶面层数")
	q.tick(s,7.)
	near(s.wavelength,.154,"层数实验恢复基准波长")
	near(q.comparison.current().width2theta,2.651316,"基准半高宽",.000005)
	for j in [0,2]:
		check(q.act(s,"do_value_"+str(j)),"切换晶面层数")
		q.tick(s,7.)
		near(q.comparison.current().width2theta,5.330280 if j==0 else 1.323964,"层数半高宽",.000005)
	check(not q.act(s,"do_value_x") and not q.act(s,"do_value_3"),"拒绝非法下标")
	check(q.act(s,"do_conclude") and q.completed.has("n"),"保留层数实验结论")
	check(q.act(s,"do_manual") and s.can_turn,"进入独立手动复测")
	var auto_count=q.comparison.current().points.size()
	check(not q.act(s,"do_value_0") and not q.act(s,"do_run"),"复测期间只准调角")
	check(not q.act(s,"do_dark"),"不能跳过标峰")
	check(s.adjust(22.64) and q.act(s,"do_peak"),"手动标峰")
	check(s.adjust(23.39) and q.act(s,"do_dark"),"手动标记 32 层首暗点")
	check(q.manual_runs.back().state=="done" and not s.can_turn,"复测完成后锁定这组角度")
	check(q.manual_runs.back().points.size()==3 and q.comparison.current().points.size()==auto_count,"手动只存实际停点")
	check(q.act(s,"do_auto") and not s.can_turn,"退出手动复测")
	near(s.theta,27.,"恢复自动扫描末点")
	check(q.act(s,"do_manual") and s.adjust(22.1),"再次手动复测")
	q.leave(s)
	check(q.manual_runs.size()==2 and q.manual_runs[0].state=="done" and q.manual_runs[1].state=="stop","切换保留完整与部分复测")
	check(s.study.primary==main_record and s.study.groups.is_empty(),"复测与主实验测量本隔离")
	check(q.manual_runs[0].peak.get("sample_index",-1)==1 and q.manual_runs[0].dark.get("sample_index",-1)==2,"标记关联本人采样序号")
	check(q.start(s,"darks"),"双暗点")
	check(not q.act(s,"do_mark_1") and not q.act(s,"do_look_0") and not q.act(s,"do_mark_x"),"不能跳过标记或伪造按钮")
	s.adjust(24.15)
	check(q.act(s,"do_mark_0") and not q.act(s,"do_look_0"),"仅一处暗点不能开始比较")
	s.adjust(25.67)
	check(q.act(s,"do_mark_1"),"标第二暗点")
	check(q.act(s,"do_look_0") and s.point==2 and s.stage=="inside_task" and not s.can_turn,"从共同光屏观察")
	check(q.can_scrub(s) and s.compare9 and s.other_layer==9,"对照第 1 和第 9 层")
	s.point=4
	check(q.act(s,"do_grow") and not q.can_scrub(s),"仅两层时可拖时间")
	q.tick(s,6.)
	check(s.k==16 and not q.auto_layers and not s.split_loops,"低帧率逐层揭示全部")
	check(q.act(s,"do_look_1") and s.point==4,"换实测点不移动观察位")
	check(q.act(s,"do_split") and s.split_loops and s.k==16,"分两组八层")
	check(q.marks[0].metrics.all>0. and q.marks[1].metrics.all>0.,"保留本人实测残差")
	check(q.act(s,"do_conclude") and q.completed.has("darks"),"确认两圈结论")
	check(q.act(s,"do_bench") and s.stage=="task" and not q.can_scrub(s),"回到手动测量")
	check(q.bench_points.size()==3 and s.theta==25.67,"只记录手轮采样")
	q.leave(s)
	var guide=s.guide
	var cabinet=s.safety
	guide.begin(s)
	guide.go(s,"select")
	check(guide.task_start(s,"unknown"),"未知样品纳入真实联锁")
	check(not s.can_turn and not q.visible_signal() and q.loaded<0,"空槽禁止采集")
	check(not q.act(s,"do_door") and not q.act(s,"do_take_0") and not q.act(s,"do_put"),"拒绝旧版装样指令")
	check(not q.loaded_unknown(s,0) and not q.act(s,"do_peak"),"未上电不得伪装为已装样")
	check(not q.start(s,"n"),"编号样品未归还不得切换任务")
	check(cabinet.prepare_example(1),"双手装样入槽并开机")
	guide.poll(s)
	check(q.loaded==1 and q.calc=="measure" and q.visible_signal() and s.can_turn,"开机后准予测量")
	check(not q.loaded_unknown(s,2),"出束时不能偷换样品")
	check(not q.act(s,"do_peak") and not q.act(s,"do_solve"),"未到峰顶不进入计算器")
	s.adjust(20.49)
	check(q.act(s,"do_peak") and not s.can_turn,"标峰后固定测量")
	check(not q.act(s,"do_solve") and not q.act(s,"do_check"),"只可按步骤换算")
	check(cabinet.power(false),"测量中可以关机")
	guide.poll(s)
	check(not q.visible_signal() and not q.act(s,"do_half") and q.calc=="arm","断电保留测量，禁止计算指令")
	check(cabinet.power(true),"重新开机")
	guide.poll(s)
	check(q.act(s,"do_half") and q.act(s,"do_solve") and q.act(s,"do_check"),"根据实测峰反求间距")
	check(q.solutions.size()==1 and q.solutions.back().ok and q.solutions.back().true_d==.220,"按实际装载样品核对")
	check(not q.act(s,"do_check") and not q.act(s,"do_skip"),"不重复写入核对结果")
	guide.conclude_unknown(s)
	cabinet.power(false)
	guide.poll(s)
	check(cabinet.grasp_door("R") and cabinet.slide_door("R",1.) and cabinet.release_door("R"),"手拉开门")
	cabinet.tick(1.)
	guide.poll(s)
	check(cabinet.take("L",1) and cabinet.drop("L","rack"),"安全卸样归还")
	guide.poll(s)
	check(cabinet.grasp_door("L") and cabinet.slide_door("L",0.) and cabinet.release_door("L"),"关闭空柜")
	guide.poll(s)
	check(s.stage=="select" and q.completed.has("unknown") and not cabinet.powered and cabinet.closed(),"收尾后回到目录")
	check(s.study.primary==main_record,"未知样品不影响主记录")
	check(guide.task_start(s,"scan") and not s.can_turn,"步长任务只能选步长")
	check(not q.act(s,"do_step_bad") and not q.act(s,"do_theory") and not q.act(s,"do_stop"),"错误步长与越级操作无效")
	check(q.act(s,"do_run"),"离散采样")
	q.tick(s,2.)
	check(q.act(s,"do_pause") and not q.act(s,"do_step_3"),"暂停锁定步长")
	q.tick(s,1.)
	check(q.act(s,"do_stop") and q.current().points.size()==5,"停止时只保留有效点")
	for i in [0,3]:
		check(q.act(s,"do_step_"+str(i)) and q.act(s,"do_run"),"选择步长")
		q.tick(s,9.)
		check(q.current().points.size()==[19,91,181,901][i],"步长实际点数")
		check(q.act(s,"do_theory"),"已采集后查看理论线")
	check(q.act(s,"do_conclude") and q.completed.has("scan"),"确认采样结论")
	guide.to_menu(s)
	check(guide.task_start(s,"count") and s.can_turn,"可先调测量位置")
	q.seed_source.seed=457144
	check(not q.act(s,"do_repeat") and not q.act(s,"do_time_2"),"未锁定时不得计数或变更计时")
	check(q.act(s,"do_place_1") and q.act(s,"do_lock"),"锁定在下降段")
	check(not s.can_turn and not q.act(s,"do_place_0") and not q.act(s,"do_lock"),"锁定位置后禁转")
	for i in [0,1]:
		check(q.act(s,"do_time_"+str(i)) and q.act(s,"do_repeat"),"每组 5 次")
		check(not q.act(s,"do_time_2") and not q.act(s,"do_unlock"),"计数时锁住全部变量")
		q.tick(s,6.)
		check(q.counts.size()==5*(i+1),"只保存完成的计数")
	check(q.act(s,"do_conclude") and q.completed.has("count"),"比较同一位置两组数据")
	check(q.act(s,"do_unlock") and s.can_turn and s.adjust(25.0),"解锁后支持手动调角")
	check(q.act(s,"do_lock") and not q.act(s,"do_conclude"),"不同角度不混组")
	check(q.act(s,"do_time_2") and q.act(s,"do_repeat"),"长计时")
	q.tick(s,13.)
	q.interrupt(s)
	check(not q.counting and q.counts.size()==11 and q.last_count.place==-1,"中断不写入未完成计数")
	guide.to_menu(s)
	check(s.study.primary==main_record and s.study.unlocked(),"七项任务不覆盖主实验")
	check_export()
	finish()

func check_export():
	for run in q.comparison.runs:auto_sizes.append(run.points.size())
	check(auto_sizes==[1201,1201,89,21,1201,1201,1201,1201,1201,1201],"自动对照两次中断和八组完整采集")
	var before=DirAccess.get_files_at(output)
	s.preview_mode=true
	check(Report.text(s,"预览").is_empty() and Report.save(s,"预览",output).is_empty(),"预览不生成报告")
	check(DirAccess.get_files_at(output)==before,"预览不写出任何 CSV")
	s.preview_mode=false
	report_path=Report.save(s,"自动验证 · 七项独立复测",output)
	check(not report_path.is_empty() and FileAccess.file_exists(report_path),"实际保存 Markdown")
	if report_path.is_empty():return
	var body=FileAccess.get_file_as_string(report_path)
	for title in ["主实验","自动对照","晶面间距","X 射线波长","晶面层数","手动复测","两个暗点","未知样品鉴定","采样步长","计数时间","标记记录"]:
		check(body.contains("# "+title+"\n"),"报告含 "+title)
	check(body.contains("已停止 | 89 | 15.88°") and body.contains("已停止 | 21 | 15.20°"),"保留最后一个实采角")
	check(body.contains("尚未确认观察结论") and body.count("**已确认的结论**")==6,"未主动确认间距时只列出另六项结论")
	check(body.contains("| U-02 | 40.980000° | 20.490000°") and body.contains("在容差内"),"未知样品反算结果保留")
	check(body.contains("22.644° | 22.64°") and body.contains("19.725° | 19.72°"),"理论角和采样网格角分别列出")
	var expected={"自动对照":9718,"手动复测":5,"采样":925,"计数":11}
	for kind in expected:
		var path=report_path.get_basename()+"-"+kind+".csv"
		var data=FileAccess.open(path,FileAccess.READ)
		check(data!=null,kind+" CSV 实际写入")
		if not data:continue
		check(data.get_buffer(3)==PackedByteArray([239,187,191]),kind+" UTF-8 BOM")
		var lines=data.get_as_text().strip_edges().split("\n")
		data.close()
		csv_totals[kind]=lines.size()-1
		check(csv_totals[kind]==expected[kind],kind+" 行数与记录一致，实际 "+str(csv_totals[kind]))
		if kind=="手动复测" and lines.size()==6:
			check(lines[2].strip_edges().ends_with(",1,0") and lines[3].strip_edges().ends_with(",0,1"),"复测标记落在本人指定点号")
			check(lines[4].begins_with("2,stop,") and lines[5].begins_with("2,stop,"),"第二次手动复测保留未完成状态")
	check(s.study.primary==main_record,"保存四份 CSV 后主实验不变")

func finish():
	var summary={"passed":passed,"failed":errors,"report":report_path.get_file(),"automatic_points":auto_sizes,"csv_rows":csv_totals}
	var f=FileAccess.open(output.path_join("流程验收.json"),FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(summary,"  "))
		f.close()
	print(JSON.stringify(summary))
	quit(0 if errors.is_empty() else 1)

