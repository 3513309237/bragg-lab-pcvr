extends SceneTree
## V1.8.1 四项研究任务及晶面间距、波长模型回归。运行参数为 -- 已存在的输出目录。
## 沿用《任务数值》中的理论值、采样步长、三组样品、九组固定种子与容差。
## 三维模型从双实验示例进入。其他独立物理用例保留原数值夹具。
const Lab=preload("res://experiment/Lab.gd")
const D=preload("res://physics/Detection.gd")
const O=preload("res://physics/diffraction.gd")
const Report=preload("res://experiment/Report.gd")
var s=Lab.new()
var q=s.tasks
var checks=0
var failed=[]
var data={"poisson":[],"grid":[],"samples":[],"dark":[]}
func _init():call_deferred("run")
func test(v,n):
	checks+=1
	if not v:
		if failed.size()<15:printerr("FAIL ",n)
		failed.append(n)
func near(a,b,n,tol=1.e-7):test(absf(a-b)<tol,n)
func ideal(angle,d,n,wl=.154):
	var f=PI*(2.*d*sin(deg_to_rad(angle))/wl-1.)
	return 100. if absf(f)<1.e-10 else 100.*pow(sin(n*f)/(n*sin(f)),2.)
func model_physics():
	var preview=preload("res://experiment/Preview.gd")
	var lab=preview.session()
	var tasks=lab.tasks
	test(preview.prepare(lab,"report") and lab.study.unlocked(),"双实验示例报告")
	var original=lab.study.primary.duplicate(true)
	var powder=lab.powder.record().duplicate(true)
	data["model"]=[]
	for c in [["d",.240,18.713],["wavelength",.135,19.725],["wavelength",.168,24.835]]:
		var key=c[0]
		lab.guide.to_menu(lab)
		test(lab.guide.task_start(lab,key),"三维模型基准 "+key)
		tasks.tick(lab,7.)
		var saved=tasks.comparison.current().duplicate(true)
		test(tasks.act(lab,"do_model"),"三维模型入口 "+key)
		var a=lab.get(key)
		var theta=lab.theta
		for i in 121:
			var current=lerpf(a,c[1],i/120.)
			test(tasks.model_value(lab,current),"连续预览 "+key)
			near(lab.theta,theta,"角度保持不变")
			near(lab.d,current if key=="d" else .200,"晶面间距")
			near(lab.wavelength,current if key=="wavelength" else .154,"波长")
			var path=2.*lab.d*sin(PI*theta/180.)
			near(O.path_difference(theta,lab.d),path,"两段额外光程")
			near(O.intensity(theta,lab.d,lab.wavelength,2),100.*pow(cos(PI*(path/lab.wavelength-1.)),2.),"双层相干叠加")
			near(lab.signal_value,ideal(theta,lab.d,16,lab.wavelength),"十六层相干叠加")
		test(tasks.model_release(lab,true) and tasks.act(lab,"do_model_align"),"吸附刻度后重新对齐")
		var spacing=lab.d
		var wl=lab.wavelength
		var goal=180.*asin(wl/(2.*spacing))/PI
		near(goal,c[2],"一级峰位",.00051)
		for i in 144:
			var before=lab.theta
			tasks.tick(lab,1./60.)
			test((lab.theta-before)*(goal-theta)>=-1.e-9,"再对齐方向")
			near(lab.d,spacing,"重现峰位保持间距")
			near(lab.wavelength,wl,"重现峰位保持波长")
			near(lab.signal_value,ideal(lab.theta,spacing,16,wl),"重现过程的光强")
		tasks.tick(lab,.001)
		near(lab.theta,goal,"达到理论一级峰")
		near(lab.signal_value,100.,"模型恢复同相")
		test(tasks.comparison.current()==saved and tasks.act(lab,"do_model_scan"),"不改基准，另存扫描")
		tasks.tick(lab,7.)
		var run=tasks.comparison.current()
		near(run.best.theta,goal,"扫描网格与预测一致",.00501)
		test(run.points.size()==1201 and run.state=="done","完整采样")
		for pt in run.points:near(pt.intensity,ideal(pt.theta,spacing,16,wl),"逐点核对对照曲线")
		test(original==lab.study.primary and powder==lab.powder.record(),"两个实验均未被改动")
		data.model.append({"spacing_nm":spacing,"wavelength_nm":wl,"theory_theta":goal,"scan_theta":run.best.theta,"points":run.points.size()})

func run():
	var args=OS.get_cmdline_user_args()
	if args.is_empty() or not DirAccess.dir_exists_absolute(args[0]):
		printerr("请在 -- 后提供已存在的输出目录。")
		quit(2)
		return
	var out=args[0]
	model_physics()
	test(not q.start(s,"scan") and not s.study.unlocked(),"no early release")
	s.theta=22.64
	s.peak=s.reading()
	s.best=s.reading()
	s.theta=24.15
	s.dark=s.reading()
	s.snapshot=s.reading()
	s.record(18.,s.theta)
	s.theta=22.64
	s.restored=s.reading()
	s.stage="result"
	s.study.save_main(s)
	var baseline=s.study.primary.duplicate(true)
	test(s.menu_explore(),"unlocked")
	s.guide.begin(s)
	s.guide.go(s,"task")
	test(q.start(s,"darks"),"darks")
	test(not q.mark_dark(s,1),"cannot skip")
	for i in 2:
		var x=O.dark_angle(.2,.154,16,i+1)
		near(x,[24.145956,25.666045][i],"angle",.000001)
		var m=D.dark_metrics(x)
		data.dark.append(m)
		near(m.adjacent,[22.5,45.][i],"adjacent")
		near(m.pair,[180.,0.][i],"paired phase")
		near(m.pair_amp,[0.,2.][i],"paired amp")
		near(m.eight,[5.125830895,0.][i],"eight")
		near(m.all,0.,"sixteen")
		s.adjust(x+.125)
		test(not q.mark_dark(s,i),"reject far")
		s.adjust(x+.008)
		test(q.mark_dark(s,i),"human mark")
		if q.marks[i].is_empty():return finish(out)
		test(q.marks[i].metrics.all>.0001,"residual")
		near(q.marks[i].intensity,ideal(x+.008,.2,16),"measured dark intensity")
		near(q.marks[i].metrics.all,16.*sqrt(ideal(x+.008,.2,16)/100.),"measured dark residual")
		if i==0:test(not q.inspect(s,0),"both darks required before inspection")
	data["measuredDarks"]=q.marks.duplicate(true)
	for i in 2:
		test(q.inspect(s,i),"measured angle available")
		q.compare_view(s,"grow")
		for j in 16:q.tick(s,.3)
		test(s.k==16 and not q.auto_layers,"auto reveal")
		near(s.theta,q.marks[i].theta,"residual angle")
		q.compare_view(s,"split")
		test(s.split_loops and q.marks[i].intensity==s.signal_value,"split")
	q.return_bench(s)
	q.leave(s)
	test(s.study.primary==baseline,"darks isolation")
	for i in 3:
		test(q.start(s,"unknown"),"unknown %d"%i)
		s.safety.reset(true)
		test(not s.safety.power(true) and not s.adjust(20.) and not q.visible_signal(),"empty and locked")
		test(not s.safety.take("L",i),"closed door prevents pickup")
		test(not s.safety.drop("L","slot"),"closed door prevents insertion")
		test(s.safety.location=="rack" and not s.safety.carrier,"return rack")
		test(s.safety.prepare_example(i),"load and power")
		test(s.safety.powered and s.safety.seated and s.safety.sample_id==i,"identified and seated")
		test(not s.safety.grasp_door("R") and not s.safety.take("L",i),"cannot open under power")
		if not q.has_method("loaded_unknown"):
			test(false,"loaded_unknown interface unavailable")
			return finish(out)
		q.loaded_unknown(s,i)
		test(q.visible_signal() and s.can_turn and q.loaded==i and q.calc=="measure","power enables measurement")
		near(s.d,[.210,.220,.230][i],"sample spacing")
		test(s.safety.power(false) and not s.adjust(20.),"no motion while powered off")
		test(s.safety.power(true) and s.can_turn,"resume measurement")
		test(not q.unknown_peak(s),"reject off peak")
		var peak=O.peak_angle(q.C.UNKNOWN[i],.154)
		near(peak,[21.510188,20.487315,19.559319][i],"peak",.000001)
		s.adjust(peak+.011)
		test(q.unknown_peak(s) and q.calc=="arm","mark U")
		var pending=Report.text(s,"匿名")
		test(not pending.is_empty() and not pending.contains("%.3f nm"%s.d),"hidden until checked")
		q.calculate(s,"half")
		q.calculate(s,"solve")
		near(q.estimate,.154/(2.*sin(deg_to_rad(s.theta))),"equation")
		q.calculate(s,"check" if i<2 else "skip")
		test(q.solutions.size()==i+1,"solution added")
		if q.solutions.size()!=i+1:return finish(out)
		var sample=q.solutions[-1]
		test(sample.sample=="U-0%d"%(i+1) and sample.point.theta==s.theta,"sample identity and measured angle")
		near(sample.estimate,.154/(2.*sin(deg_to_rad(peak+.011))),"verified estimate")
		near(sample.error,absf(sample.estimate-[.210,.220,.230][i]),"absolute error")
		test(q.solutions[-1].ok and q.solutions[-1].skipped==(i==2),"verified")
		data.samples.append(q.solutions[-1])
		test(s.safety.power(false),"power off")
		test(s.safety.grasp_door("R") and s.safety.slide_door("R",1.) and s.safety.release_door("R"),"open cabinet")
		s.safety.tick(1.)
		test(s.safety.take("L",i) and s.safety.drop("L","rack") and s.safety.returned,"remove and return")
		test(s.safety.grasp_door("R") and s.safety.slide_door("R",0.) and s.safety.release_door("R"),"close empty cabinet")
		q.leave(s)
		s.safety.reset()
	test(s.study.primary==baseline,"unknown isolation")
	test(q.start(s,"scan"),"step scan")
	q.act(s,"do_run")
	if q.runs.is_empty():
		test(false,"scan start")
		return finish(out)
	q.tick(s,2.)
	q.act(s,"do_pause")
	var n=q.current().points.size()
	q.tick(s,20.)
	test(not s.step(1) and q.current().points.size()==n,"pause")
	q.act(s,"do_pause")
	q.tick(s,.6)
	q.interrupt(s)
	test(q.state=="pause","focus out")
	q.act(s,"do_stop")
	test(n<q.current().points.size() and q.current().points.size()<19 and q.state=="stop","partial")
	var partial=q.current().points.duplicate(true)
	for i in 4:
		q.act(s,"do_step_"+str(i))
		q.act(s,"do_run")
		test(not s.adjust(23.) and not s.drive("grab","R",[0.,.15,0.]),"scan lock")
		q.act(s,"do_step_1")
		test(q.scan_index==i,"step locked")
		for j in 303:q.tick(s,.03)
		var r=q.current()
		test(r.points.size()==[19,91,181,901][i] and q.state=="done","grid size")
		for k in r.points.size():
			var v=r.points[k]
			near(v.theta,18.+k*r.step,"grid")
			near(v.arm,v.theta*2.,"arm")
			near(v.intensity,ideal(v.theta,.2,32),"sinc")
		near(r.best.intensity,[88.393447,98.877579,99.976918,99.991758][i],"max",.000001)
		data.grid.append([r.step,r.points.size(),r.best])
	test(q.runs.size()==5 and q.runs[0].points==partial,"stopped scan remains unchanged")
	data["partialPoints"]=partial.size()
	q.leave(s)
	test(s.study.primary==baseline,"grid isolation")
	test(q.start(s,"count"),"count")
	q.seed_source.seed=1234513
	for loc in 3:
		if loc:q.act(s,"do_unlock")
		q.act(s,"do_repeat")
		test(not q.counting,"cannot count until position locked")
		q.act(s,"do_place_"+str(loc))
		near(s.theta,[22.6437402628851,23.5,24.14595611317658][loc],"count position")
		q.act(s,"do_lock")
		test(not s.step(1),"cannot adjust after position lock")
		q.act(s,"do_place_"+str((loc+1)%3))
		test(q.place==loc,"locked position")
		for j in 3:
			var t=q.C.TIMES[j]
			q.act(s,"do_time_"+str(j))
			var before=q.counts.size()
			q.act(s,"do_repeat")
			test(q.counting and q.repetitions==5,"repeat started")
			q.act(s,"do_time_"+str((j+1)%3))
			q.act(s,"do_unlock")
			test(q.time_index==j and not s.step(1),"count lock")
			q.tick(s,t*.95)
			test(q.repetitions==5 and q.counts.size()==before,"no partial")
			q.tick(s,t*4.05+.00001)
			test(not q.counting and q.counts.size()==before+5 and q.last_count.t==t,"5 acquired")
			var rng=RandomNumberGenerator.new()
			rng.seed=6352+loc*3+j
			var mu=(10.*ideal(s.theta,.2,16)+10.)*t
			var total=0.
			var squares=0.
			var nn=60000
			for k in nn:
				var draw=D.poisson(mu,rng)
				total+=draw
				squares+=(draw-mu)*(draw-mu)
			var mean=total/nn
			var variance=squares/nn-pow(mean-mu,2)
			test(absf(mean-mu)<5.*sqrt(mu/nn),"mean")
			test(absf(variance-mu)<5.*sqrt((mu+2.*mu*mu)/nn),"variance")
			data.poisson.append({"place":loc,"t":t,"mean":mean,"variance":variance,"mu":mu,"n":nn})
	for item in q.counts:test(D.count_at(item.intensity,item.t,item.seed)==item.counts,"seed replay")
	test(q.counts.size()==45,"counts")
	q.act(s,"do_once")
	test(q.counting and q.repetitions==1,"start single count")
	q.tick(s,3.)
	q.interrupt(s)
	test(q.counts.size()==45 and not q.counting,"stop count")
	q.leave(s)
	test(s.study.primary==baseline,"count isolation")
	var report=Report.save(s,"测试",out.path_join("任务样例"))
	test(report!="" and FileAccess.file_exists(report),"report")
	if not report:return finish(out)
	data["report"]=report.get_file()
	data["csv"]={}
	check_scan_csv(report.get_basename()+"-采样.csv")
	check_count_csv(report.get_basename()+"-计数.csv")
	s.preview_mode=true
	test(Report.save(s,"示例",out)=="" and Report.text(s,"示例")=="","preview cannot write")
	test(not s.study.groups,"independent")
	s.reset()
	test(not s.study.primary and s.tasks.runs.is_empty() and s.tasks.counts.is_empty(),"reset")
	finish(out)

func read_csv(path:String,header:String):
	var f=FileAccess.open(path,FileAccess.READ)
	var rows=[]
	test(f!=null,"open "+path)
	if not f:return rows
	# Godot 会自动移除文本开头的 BOM，直接读字节才能检查实际编码。
	test(f.get_buffer(3)==PackedByteArray([0xef,0xbb,0xbf]),"UTF-8 BOM "+path)
	var fields=f.get_csv_line()
	test(",".join(fields)==header,"header "+path)
	var width=header.split(",").size()
	while not f.eof_reached():
		var row=f.get_csv_line()
		if row.size()==1 and row[0]=="" and f.eof_reached():break
		test(row.size()==width,"columns %s #%d"%[path.get_file(),rows.size()+1])
		if row.size()==width:rows.append(row)
	f.close()
	data.csv[path.get_file()]={"rows":rows.size(),"sha256":FileAccess.get_sha256(path)}
	return rows

func check_scan_csv(path:String):
	var rows=read_csv(path,"run,status,step_theta_deg,N,sample_index,theta_deg,two_theta_deg,intensity_pct")
	test(rows.size()==1192+data.partialPoints,"CSV only acquired points")
	var row_index=0
	var expected_steps=[.50,.50,.10,.05,.01]
	for j in 5:
		var step=expected_steps[j]
		var count=[data.partialPoints,19,91,181,901][j]
		for i in count:
			if row_index>=rows.size():return
			var row=rows[row_index]
			var where="scan CSV %d #%d "%[j+1,i]
			test(row[0]==str(j+1) and row[1]==("stop" if j==0 else "done"),where+"run and state")
			test(row[3]=="32" and row[4]==str(i),where+"layers and index")
			test(row[2].is_valid_float() and row[5].is_valid_float() and row[6].is_valid_float() and row[7].is_valid_float(),where+"numeric fields")
			near(float(row[2]),step,where+"step")
			var theta=18.+i*step
			near(float(row[5]),theta,where+"theta")
			near(float(row[6]),2.*theta,where+"arm")
			near(float(row[7]),ideal(theta,.2,32),where+"normalized intensity",1.e-9)
			row_index+=1
	test(row_index==rows.size(),"scan CSV end")

func check_count_csv(path:String):
	var rows=read_csv(path,"measurement,position,theta_deg,two_theta_deg,ideal_pct,duration_s,expected_counts,counts,rate_per_s,seed")
	test(rows.size()==45 and q.counts.size()==45,"CSV only complete counts")
	var seeds={}
	var sum=0
	for i in mini(45,mini(rows.size(),q.counts.size())):
		var row=rows[i]
		var where="count CSV #%d "%[i+1]
		var place=floori(i/15.)
		var t=[.1,1.,10.][floori(i/5.)%3]
		var theta=[22.6437402628851,23.5,24.14595611317658][place]
		var level=ideal(theta,.2,16)
		test(row[0]==str(i+1) and row[1]==["亮峰","下降段","暗点"][place],where+"position")
		for j in range(2,10):test(row[j].is_valid_float(),where+"numeric field "+str(j))
		near(float(row[2]),theta,where+"theta")
		near(float(row[3]),2.*theta,where+"arm")
		near(float(row[4]),level,where+"ideal intensity")
		near(float(row[5]),t,where+"duration")
		near(float(row[6]),(10.*level+10.)*t,where+"expected counts")
		var amount=int(row[7])
		test(row[7].is_valid_int() and amount>=0 and amount==q.counts[i].counts,where+"recorded counts")
		near(float(row[8]),amount/t,where+"rate")
		var seed_value=int(row[9])
		test(row[9].is_valid_int() and seed_value>=0 and seed_value<4294967296 and seed_value==q.counts[i].seed,where+"u32 seed")
		test(not seeds.has(seed_value),where+"seed repeated in fixed stream")
		seeds[seed_value]=true
		test(D.count_at(level,t,seed_value)==amount,where+"analytic replay")
		test(D.count_at(float(row[4]),t,seed_value)==amount,where+"serialized replay")
		sum+=amount
	data["seedReplay"]={"records":rows.size(),"seeds":seeds.size(),"sum":sum}

func finish(out):
	var total=0
	for row in data.poisson:total+=row.n
	test(total==540000,"9 groups x 60000 Poisson samples")
	data["draws"]=total
	data["engine"]=Engine.get_version_info().string
	data["checks"]=checks
	data["failed"]=failed
	var file=FileAccess.open(out.path_join("研究物理回归.json"),FileAccess.WRITE)
	if not file:
		printerr("无法写入研究物理回归结果。")
		quit(3)
		return
	file.store_string(JSON.stringify(data,"  ",true,true))
	file.close()
	print(JSON.stringify({"checks":checks,"failed":failed.slice(0,12),"samples":total}))
	quit(int(not failed.is_empty()))
