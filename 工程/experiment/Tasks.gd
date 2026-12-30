extends RefCounted
## 七项探索共用测角轴，各自保留采集记录。切换任务时不补扫，也不覆盖主实验。
const C=preload("res://config/Tasks.gd")
const D=preload("res://physics/Detection.gd")
const O=preload("res://physics/diffraction.gd")
const Study=preload("res://experiment/Study.gd")
const ComparisonScan=preload("res://experiment/ComparisonScan.gd")
const BASE={"d":O.SPACING,"wavelength":O.LAMBDA,"n":float(O.N)}
var comparison=ComparisonScan.new()
var selected=0.
var manual_mode=false
var manual_points=[]
var manual_runs=[]
# 模型里的连续预览与实验台的离散扫描分开，松手前不会改写任何采样。
const MODEL_SECONDS:=2.4
var model_dragging:=false
var model_preset:=0.
var model_aligning:=false
var _model_from:=0.
var _model_elapsed:=0.
var _bench_theta:=0.
var _bench_note:=""
var completed={}
# 只在学生确认时记录依据。随后重扫、换位置或重进任务不改写原轮次。
var confirmed_at={}
var concluded=false
var code=""
var sessions={}
var bench_points=[]
var marks=[{},{}]
var seen_loops=[false,false]
var dark_index=0
var pending_dark=0
var auto_layers=false
var layer_elapsed=0.
var loaded=-1
var cabinet=null
var position_locked=false
var carrying=-1
var door_open=false
var door=0.
var calc="pick"
var measured={}
var estimate=0.
var solutions=[]
var scan_index=0
var runs=[]
var state="idle"
var progress=0.
var theoretical=false
var overlay=true
var time_index=0
var place=0
var counting=false
var remaining=0.
var repetitions=0
var counts=[]
var acquisition={}
var seed_source=RandomNumberGenerator.new()
var last_count={}
var cue=""
var revision=0
var visits={}
var records=[]
var note=""

func _init():
	seed_source.randomize()

func active(s)->bool:
	return s.stage in ["task","inside_task","bragg_task"] and code in C.CODES

func locked()->bool:
	if code in Study.FAMILIES:return not manual_mode or manual_runs.back().state=="done"
	if code=="unknown":return not visible_signal() or calc!="measure"
	if code=="scan":return true
	if code=="count":return position_locked or counting
	return code!="darks"

func moving()->bool:
	return absf(door-(1. if door_open else 0.))>.00001

func closed()->bool:
	return not moving() and not door_open

func visible_signal()->bool:
	if code!="unknown":return true
	if cabinet:return loaded>=0 and cabinet.powered and cabinet.can_power() and cabinet.sample_id==loaded
	return closed() and loaded>=0

func mark_text(s,text:String):
	note=text
	s.say(text)

func save_stage(s):
	if not active(s) or s.stage=="inside_task" or code in Study.FAMILIES:return
	sessions[s.sample]={"theta":s.theta,"best":s.best,"events":s.events,"attempts":s.attempts,"history":s.history,"points":bench_points}

func configure(s,key:String,d:float,n:int,initial:float):
	s.sample=key
	s.d=d
	s.n=n
	s.wavelength=O.LAMBDA
	s.theta=initial
	s.best=s.reading()
	bench_points=[s.best]
	s.events=[]
	s.attempts=[]
	s.history=-1
	if not s.spans.has(key):s.spans[key]=[[initial,initial]]
	if sessions.has(key):
		var data=sessions[key]
		s.theta=data.theta
		s.best=data.best
		s.events=data.events
		s.attempts=data.attempts
		s.history=data.history
		bench_points=data.points

func start(s,kind:String)->bool:
	if kind not in C.CODES or not s.study.unlocked() or s.hold or s.scrubbing:return false
	if code=="unknown" and s.guide.active and s.safety.unknown:return false
	if active(s):leave(s)
	if not s.study.restore(s):return false
	code=kind
	visits[kind]=true
	concluded=false
	s.stage="task"
	s.reset_lesson()
	s.k=2
	s.snapshot={}
	s.frozen=false
	s.slow=false
	s.compare9=false
	s.point=0
	s.hover=0
	s.ghost=false
	s.show_planes=true
	s.highlight_symbol=""
	carrying=-1
	door_open=false
	door=0.
	cue=""
	match code:
		"d","wavelength","n":
			return _begin_compare(s,BASE[code])
		"darks":
			configure(s,"D",.2,16,22.)
			pending_dark=0 if not marks[0] else 1
			mark_text(s,"越过亮峰，从小角一侧依次标出两个谷底。")
		"unknown":
			loaded=-1
			cabinet=s.safety if s.guide.active else null
			calc="pick"
			measured={}
			configure(s,"空槽",.2,16,18.)
			mark_text(s,"向右拉开柜门，取出编号样品装入中央槽。")
		"scan":
			configure(s,"GRID",.2,32,18.)
			mark_text(s,"选择晶面角步长，再启动扫描。只记录采样点。")
		"count":
			position_locked=false
			configure(s,"COUNT",.2,16,O.peak_angle(.2,.154))
			mark_text(s,"先用手轮或预设角度选位置，再锁定。")
	return true

func comparison_rows()->Array:
	if code not in Study.FAMILIES:return []
	var rows=[]
	var ref=comparison.latest(code,BASE[code])
	if ref:rows.append(ref)
	if selected!=BASE[code]:
		var other=comparison.latest(code,selected)
		if other:rows.append(other)
	return rows

func _begin_compare(s,value:float)->bool:
	if not comparison.begin(code,value):return false
	selected=value
	concluded=false
	var run=comparison.current()
	s.sample="AUTO_"+Study.code(code,value)
	s.d=run.settings.d
	s.n=run.settings.n
	s.wavelength=run.settings.wavelength
	s.theta=run.points[0].theta
	s.spans[s.sample]=[]
	s.attempts=[]
	s.events=[]
	s.history=-1
	s.best=run.best
	cue="collect"
	mark_text(s,"正在扫描基准样品 A。" if value==BASE[code] else "保持其余条件不变，正在扫描对照组。")
	return true

func model_active(s)->bool:
	return s.stage=="bragg_task" and code in ["d","wavelength"] and s.tour.cue=="explore_"+code

func _enter_model(s)->bool:
	if s.stage!="task" or code not in ["d","wavelength"] or manual_mode:return false
	var run=comparison.current()
	if not run or run.family!=code or run.state!="done":return false
	_bench_theta=s.theta
	_bench_note=note
	model_dragging=false
	model_aligning=false
	model_preset=selected
	s.reset_lesson()
	s.stage="bragg_task"
	s.point=1
	s.k=2
	s.compare9=false
	s.hover=0
	s.slow=false
	s.theta=run.best.theta
	s.tour.set_cue(s,"explore_"+code)
	mark_text(s,"拖动左侧绿色圆点，改变晶面间距。" if code=="d" else "拖动上方绿色圆点，改变波长。")
	return true

func model_value(s,value:float)->bool:
	if not model_active(s) or not is_finite(value) or s.hold or s.scrubbing:return false
	var options=Study.VALUES[code]
	var target=clampf(value,options.front(),options.back())
	if model_dragging and target==s.get(code):return true
	model_dragging=true
	model_aligning=false
	s.set(code,target)
	s.revision+=1
	return true

func model_release(s,commit:bool)->bool:
	if not model_active(s) or not model_dragging:return false
	if commit:
		var value:float=s.get(code)
		for preset in Study.VALUES[code]:
			if absf(value-preset)+1e-9<absf(value-model_preset):model_preset=preset
	s.set(code,model_preset)
	model_dragging=false
	s.revision+=1
	return true

func model_peak(s)->float:
	return O.peak_angle(s.d,s.wavelength)

func _align_model(s,dt:float):
	if not model_aligning or s.frozen:return
	_model_elapsed=minf(MODEL_SECONDS,_model_elapsed+dt)
	s.theta=lerpf(_model_from,model_peak(s),smoothstep(0.,MODEL_SECONDS,_model_elapsed))
	if _model_elapsed>=MODEL_SECONDS:
		s.theta=model_peak(s)
		model_aligning=false
	s.revision+=1

func _exit_model(s):
	model_dragging=false
	model_aligning=false
	model_preset=selected
	s.set(code,selected)
	s.theta=_bench_theta
	s.stage="task"
	s.point=0
	s.frozen=false
	s.reset_lesson()
	mark_text(s,_bench_note)

func _model_action(s,id:String)->bool:
	if not model_active(s) or model_dragging:return false
	if id=="do_bench":
		_exit_model(s)
		return true
	if model_aligning:return false
	if id=="do_model_align":
		if absf(s.theta-model_peak(s))<1e-8:return false
		model_aligning=true
		_model_elapsed=0.
		_model_from=s.theta
		s.revision+=1
		return true
	if id=="do_model_scan" and model_preset!=selected:
		var target=model_preset
		_exit_model(s)
		return _begin_compare(s,target)
	for i in Study.VALUES[code].size():
		if id=="do_model_preset_"+str(i):
			return model_value(s,Study.VALUES[code][i]) and model_release(s,true)
	return false

func _start_manual(s):
	var auto=comparison.current()
	manual_mode=true
	s.sample="MANUAL_"+Study.code(code,selected)
	s.theta=ComparisonScan.START
	s.spans[s.sample]=[[s.theta,s.theta]]
	s.events=[]
	s.attempts=[]
	s.best=s.reading()
	manual_points=[s.best]
	manual_runs.append({"index":manual_runs.size()+1,"family":code,"preset":selected,
		"settings":auto.settings,"state":"measure","points":manual_points,"best":s.best,
		"peak":{},"dark":{},"attempts":s.attempts})
	mark_text(s,"转动手轮重新找峰，强度达到 99% 后标记。")

func _end_manual(s):
	var record=manual_runs.back()
	if record.state!="done":record.state="stop"
	manual_mode=false
	manual_points=[]
	var auto=comparison.current()
	s.sample="AUTO_"+Study.code(code,selected)
	s.theta=auto.points.back().theta
	s.best=auto.best
	s.events=[]
	s.attempts=[]
	mark_text(s,"手动复测已单独保存。可继续更换条件。")

func _manual_action(s,id:String)->bool:
	if id=="do_auto":
		_end_manual(s)
		return true
	var record=manual_runs.back()
	if record.state=="done":return false
	var bright=record.state=="measure"
	if id!=("do_peak" if bright else "do_dark"):return false
	var item=s.reading()
	var ok=item.intensity>=99. if bright else (item.intensity<=.1 and absf(item.theta-O.dark_angle(s.d,s.wavelength,s.n))<=.04)
	item.merge({"kind":"peak" if bright else "dark","ok":ok,"sample_index":manual_points.size()-1})
	item.make_read_only()
	record.attempts.append(item)
	if not ok:
		mark_text(s,"还没到峰顶，反向微调到 99% 以上。" if bright else "沿增角方向找到峰右侧第一个谷底。")
		return false
	record[item.kind]=item
	record.state="peak" if bright else "done"
	cue="mark"
	mark_text(s,"亮峰已标记。增大角度，找右侧第一暗点。" if bright else "已完成复测。对比本人峰位和自动采样峰位。")
	return true

func _compare_action(s,id:String)->bool:
	if s.stage=="bragg_task":return _model_action(s,id)
	if manual_mode:return _manual_action(s,id)
	var run=comparison.current()
	if id=="do_pause" and comparison.busy():
		if run.state=="pause":
			comparison.resume()
			mark_text(s,"继续扫描，保留暂停前的采样点。")
		else:
			comparison.pause()
			mark_text(s,"扫描已暂停。继续采集或保留已测点。")
		return true
	if id=="do_stop" and comparison.stop():
		mark_text(s,"已停止。仅保留 %d 个点，重新扫描会另存一轮。"%run.points.size())
		return true
	if comparison.busy():return false
	if id=="do_run":return _begin_compare(s,selected)
	if run.state!="done":return false
	if id=="do_model":return _enter_model(s)
	if id=="do_manual":
		_start_manual(s)
		return true
	if id=="do_conclude" and selected!=BASE[code] and not concluded:
		concluded=true
		completed[code]=true
		confirmed_at[code]={"base":comparison.latest(code,BASE[code],true).index,"run":run.index}
		mark_text(s,{"d":"晶面间距增大，一级峰移向小角度。","wavelength":"波长越长，一级峰移向越大的角度。","n":"晶面层数增加，峰位不变，主峰变窄。"}[code])
		return true
	for i in Study.VALUES[code].size():
		if id=="do_value_"+str(i):
			return _begin_compare(s,Study.VALUES[code][i])
	return false

func leave(s):
	if not active(s):return
	if model_active(s):_exit_model(s)
	if code=="unknown" and cabinet and s.guide.active:
		if cabinet.powered or not cabinet.returned or not cabinet.closed():return
		if calc=="answer" and solutions:
			completed[code]=true
			confirmed_at[code]={"sample":solutions.back().sample,"row":solutions.size()}
	cabinet=null
	save_stage(s)
	if manual_mode:_end_manual(s)
	comparison.stop()
	if state in ["run","pause"]:stop_scan(s)
	counting=false
	remaining=0.
	repetitions=0
	auto_layers=false
	carrying=-1
	door_open=false
	door=0.
	loaded=-1
	code=""
	s.reset_lesson()
	s.study.restore(s)

func interrupt(s):
	if not active(s):return
	if model_active(s):
		model_release(s,false)
		return
	if comparison.pause():mark_text(s,"扫描已暂停。确认后继续，或保留已测点。")
	if carrying>=0:
		carrying=-1
		mark_text(s,"抓取中断，样品已回架。")
	if state=="run":
		state="pause"
		current().state="pause"
		mark_text(s,"扫描已暂停。确认后继续，或保留已测点并停止。")
	if counting:
		counting=false
		repetitions=0
		remaining=0.
		mark_text(s,"计数中断，未完成的那一次没有写入记录。")
	if auto_layers:
		auto_layers=false
		mark_text(s,"展开已暂停。点「重新展开」再观察一次。")

func adjusted(s):
	if manual_mode:
		var item=s.reading()
		manual_points.append(item)
		s.record(manual_points[-2].theta,s.theta)
		if item.intensity>s.best.intensity:
			s.best=item
			manual_runs.back().best=item
		mark_text(s,"右侧第一个谷底接近零时标记。" if manual_runs.back().peak else "已到峰顶，松开手轮后标记。" if item.intensity>=99. else "比较强度和已测最高值，微调到 99% 以上。")
		return
	if code in ["darks","unknown"]:bench_points.append(s.reading())
	if code=="darks":mark_text(s,"寻找第 %d 个高角侧谷底，再按下标记。"%(pending_dark+1))
	elif code=="unknown":mark_text(s,"峰顶达到 99% 后标记，计算器会读取本次 2θ。")
	elif code=="count":
		place=-1
		concluded=false
		mark_text(s,"已手动选定角度。锁定后再调计数时间。")
	elif code=="scan":mark_text(s,"手动调角仅作观察。启动后将回到 θ = 18°。")

func mark_dark(s,index:int)->bool:
	if code!="darks" or s.stage!="task" or s.hold or index not in [0,1] or (index==1 and not marks[0]):return false
	var actual=s.reading()
	var ref=O.dark_angle(.2,.154,16,index+1)
	var ok=absf(s.theta-ref)<=.04 and s.signal_value<=.1
	actual.merge({"kind":"dark","ok":ok,"order":index+1})
	s.attempts.append(actual)
	records.append(actual)
	if not ok:
		mark_text(s,"还未到第 %d 个谷底。继续微调，观察附近最低读数。"%(index+1))
		return false
	actual["metrics"]=D.dark_metrics(s.theta)
	# 两个暗点只展示当前一对标记，替换成功后要重新观察并确认。
	completed.erase("darks")
	marks[index]=actual
	seen_loops[index]=false
	concluded=false
	pending_dark=1
	dark_index=index
	cue="mark"
	mark_text(s,"两次读数已保存，进入晶体对照。" if marks[1] else "第一暗点已存。继续增角，越过小峰再找下个谷底。")
	return true

func can_scrub(s)->bool:
	return s.stage=="inside_task" and code=="darks" and s.lesson=="pair"

func inspect(s,index:int)->bool:
	if code!="darks" or index not in [0,1] or not marks[0] or not marks[1] or not active(s) or s.hold or s.scrubbing:return false
	if s.stage=="task":s.point=2
	save_stage(s)
	dark_index=index
	s.snapshot=marks[index].duplicate(true)
	s.theta=s.snapshot.theta
	s.stage="inside_task"
	s.reset_lesson()
	s.k=2
	s.hover=0
	s.compare9=true
	s.frozen=false
	s.slow=false
	auto_layers=false
	mark_text(s,"看第 1、9 层，再让所有箭头接起来。")
	return true

func compare_view(s,mode:String):
	if code!="darks" or s.stage!="inside_task" or s.scrubbing or mode not in ["pair","grow","eight","full","split"]:return
	if mode in ["full","split"]:seen_loops[dark_index]=true
	s.theta=marks[dark_index].theta
	s.hover=0
	s.split_loops=mode=="split"
	s.lesson="pair" if mode=="pair" else "chain"
	auto_layers=mode=="grow"
	layer_elapsed=0.
	s.k=2 if mode in ["pair","grow"] else 8 if mode=="eight" else 16
	if mode=="pair":s.compare9=true
	mark_text(s,"从同一点比较两组八层的方向。" if s.split_loops else "每次切换都使用你实际标记的角度。")

func return_bench(s):
	if s.stage!="inside_task":return
	auto_layers=false
	s.stage="task"
	s.reset_lesson()
	s.k=2
	s.hover=0
	s.point=0
	s.compare9=false
	s.frozen=false
	s.theta=sessions.D.theta
	mark_text(s,"转轮可以重新标记。比较时保留实测残差。")

func loaded_unknown(s,index:int)->bool:
	# 由主流程在红键出束成功后调用。任务只读机柜，不模拟开门或上电。
	if code!="unknown" or s.stage!="task" or index not in [0,1,2] or loaded>=0:return false
	var a=s.safety
	if not a.unknown or not a.powered or not a.can_power() or a.sample_id!=index:return false
	cabinet=a
	loaded=index
	calc="measure"
	measured={}
	estimate=0.
	configure(s,"U-0%d"%(index+1),C.UNKNOWN[index],16,18.)
	cue="sample"
	mark_text(s,"已装载 "+s.sample+"，用手轮找一级亮峰。")
	return true

# 仅供旧数值测试使用。采用真实机柜时，禁用旧版演示舱。
func toggle_door(s):
	if cabinet or s.guide.active:return
	if moving() or carrying>=0 or s.hold or counting or state in ["run","pause"] or code!="unknown":return
	if door_open and loaded<0:
		mark_text(s,"先放入样品，再锁闭舱门。")
		return
	door_open=not door_open
	if door_open:
		save_stage(s)
		loaded=-1
		calc="pick"
		measured={}
		configure(s,"空槽",.2,16,18.)
		mark_text(s,"联锁已断开。将样品拖入金色槽后再关舱。")
	else:mark_text(s,"正在关舱。锁闭后才可测量。")
	cue="door"

func take(s,index:int)->bool:
	if cabinet or s.guide.active:return false
	if code!="unknown" or index not in [0,1,2] or moving() or not door_open or carrying>=0 or loaded>=0:return false
	carrying=index
	mark_text(s,"拿到 U-0%d。指向金色样品槽后松手。"%(index+1))
	return true

func put_sample(s,valid:bool)->bool:
	if cabinet or s.guide.active:return false
	if carrying<0:return false
	var id=carrying
	carrying=-1
	if not valid or code!="unknown" or not door_open or moving():
		mark_text(s,"样品已回架。请在金色槽内松手。")
		return false
	loaded=id
	configure(s,"U-0%d"%(id+1),C.UNKNOWN[id],16,18.)
	calc="measure"
	cue="sample"
	mark_text(s,"已装载 "+s.sample+"。关舱后可转动手轮。")
	return true

func unknown_peak(s)->bool:
	if code!="unknown" or s.stage!="task" or s.hold or not visible_signal() or calc!="measure":return false
	var item=s.reading()
	var ok=s.signal_value>=99.
	item.merge({"kind":"peak","ok":ok})
	s.attempts.append(item)
	records.append(item)
	if not ok:
		mark_text(s,"还没到峰顶。越过最大值，再反向微调至 99%。")
		return false
	measured=item
	calc="arm"
	cue="mark"
	mark_text(s,"仪器给出探测臂角。先把它换成晶面角。")
	return true

func calculate(s,step):
	if code!="unknown" or not measured or not visible_signal() or s.hold:return
	if step=="half" and calc=="arm":
		calc="theta"
		mark_text(s,"已得到晶面角。按一级布拉格条件反算间距。")
	elif step=="solve" and calc=="theta":
		estimate=D.spacing(measured.arm)
		calc="estimate"
		mark_text(s,"已得到估计值。核对后才显示样品真值。")
	elif (step=="check" and calc=="estimate") or (step=="skip" and calc in ["arm","theta","estimate"]):
		estimate=D.spacing(measured.arm)
		var error=absf(C.UNKNOWN[loaded]-estimate)
		var row={"sample":s.sample,"point":measured,"estimate":estimate,"true_d":C.UNKNOWN[loaded],"error":error,"skipped":step=="skip","ok":error<=C.MAX_ERROR}
		solutions.append(row)
		calc="answer"
		cue="mark"
		mark_text(s,"已展示换算过程，可重测或更换样品。" if row.skipped else "间距测定成功，误差不超过 0.001 nm。" if row.ok else "误差略大。试着更精细地找峰。")
	elif step=="retry":
		calc="measure"
		measured={}
		mark_text(s,"重新微调并标峰。之前核对过的结果仍保留。")

func current()->Dictionary:
	return runs[-1] if runs else {}

func begin_scan(s):
	if code!="scan" or state in ["run","pause"] or s.hold:return
	var step=C.STEPS[scan_index]
	runs.append({"index":runs.size()+1,"step":step,"points":[],"best":{},"state":"run","size":D.grid_count(step)})
	state="run"
	concluded=false
	progress=0.
	theoretical=false
	cue="collect"
	take_point(s,0)
	mark_text(s,"正在采集。测角仪已锁定，暂停后可继续。")

func take_point(s,index:int):
	var run=current()
	var point=D.grid_point(run.step,index)
	run.points.append(point)
	if not run.best or point.intensity>run.best.intensity:run.best=point
	s.theta=point.theta
	s.best=run.best
	s.revision+=1

func stop_scan(s):
	if state not in ["run","pause"]:return
	state="stop"
	current().state=state
	mark_text(s,"扫描已停止。保留前 %d 个点，没有补齐后续角度。"%current().points.size())

func locate(s,i:int):
	if code!="count" or counting or position_locked or i not in [0,1,2]:return
	concluded=false
	place=i
	s.theta=[O.peak_angle(.2,.154),23.5,O.dark_angle(.2,.154,16)][i]
	mark_text(s,"已定位到%s。可以重复测量，也能用手轮换角。"%C.COUNT_PLACES[i])

func begin_count(s,times:int):
	if code!="count" or counting or s.hold or not position_locked or times not in [1,5]:return
	concluded=false
	counting=true
	repetitions=times
	remaining=C.TIMES[time_index]
	acquisition={"theta":s.theta,"arm":s.arm,"intensity":s.signal_value,"place":place,"t":remaining}
	cue="collect"
	mark_text(s,"计数时锁定角度与计时条件。仅保存完成的测量。")

func finish_count(s):
	var row=acquisition.duplicate()
	row["seed"]=seed_source.randi()
	row["expected"]=D.expected(row.intensity,row.t)
	row["counts"]=D.count_at(row.intensity,row.t,row.seed)
	row["rate"]=row.counts/row.t
	counts.append(row)
	last_count=row
	repetitions-=1
	if repetitions>0:remaining+=row.t
	else:
		counting=false
		remaining=0.
		cue="mark"
		mark_text(s,"看同一位置的计数率分布，试着换一个计数时间。")
	s.revision+=1

func tick(s,dt:float):
	if not active(s) or not is_finite(dt) or dt<=0.:return
	if model_active(s):
		_align_model(s,dt)
		return
	if code in Study.FAMILIES:
		if comparison.tick(dt):
			var run=comparison.current()
			s.theta=run.points.back().theta
			s.best=run.best
			s.revision+=1
			if run.state=="done":
				cue="mark"
				mark_text(s,"基准已测完。选择一个不同的条件。" if selected==BASE[code] else "对照已完成。比较两组曲线。")
		return
	if moving():
		door=move_toward(door,1. if door_open else 0.,dt/C.SLIDE_SECONDS)
		if closed():mark_text(s,"联锁已闭合。转轮寻找亮峰，标记后反算间距。")
		elif not moving():mark_text(s,"舱门已开启。把编号样品拖入金色槽。")
		s.revision+=1
	if auto_layers and s.stage=="inside_task":
		layer_elapsed+=dt
		while auto_layers and layer_elapsed>=.295:
			layer_elapsed-=.295
			s.k=mini(s.k+1,16)
			s.revision+=1
			if s.k==16:
				auto_layers=false
				seen_loops[dark_index]=true
				mark_text(s,"换到八层分组，分开看两圈的贡献。" if dark_index else "全部 16 层才接近闭合，留意实际误差。")
	elif state=="run" and code=="scan":
		progress=minf(1.,progress+dt/C.SCAN_SECONDS)
		var run=current()
		var target=floori(progress*(run.size-1)+.0000001)
		while run.points.size()<=target:take_point(s,run.points.size())
		if run.points.size()==run.size:
			state="done"
			run.state=state
			cue="mark"
			mark_text(s,"采集完成。叠加理论曲线，看看漏掉了多少峰高。")
	elif counting and code=="count":
		var last_step=ceili(remaining*10.)
		remaining-=dt
		while counting and remaining<=.00000001:finish_count(s)
		if last_step!=ceili(remaining*10.):s.revision+=1

func _dark_action(s,id:String)->bool:
	if id in ["do_look_0","do_look_1"]:return inspect(s,int(id.right(1)))
	if s.stage=="task":
		if id in ["do_mark_0","do_mark_1"]:return mark_dark(s,int(id.right(1)))
		return false
	if id=="do_bench":
		return_bench(s)
		return true
	if id in ["do_pair","do_grow","do_eight","do_full","do_split"]:
		compare_view(s,id.trim_prefix("do_"))
		return true
	if id=="do_conclude" and seen_loops[0] and seen_loops[1] and not concluded:
		concluded=true
		completed[code]=true
		mark_text(s,"两层可以同相，全部 16 层仍可能相消。")
		return true
	return false

func _grid_action(s,id:String)->bool:
	if state in ["run","pause"]:
		if id=="do_stop":
			stop_scan(s)
			return true
		if id!="do_pause":return false
		state="run" if state=="pause" else "pause"
		current().state=state
		mark_text(s,"扫描暂停，未采集的位置保持空白。" if state=="pause" else "继续采集。")
		return true
	if id=="do_run":
		begin_scan(s)
		return true
	for i in C.STEPS.size():
		if id=="do_step_"+str(i):
			scan_index=i
			concluded=false
			mark_text(s,"步长 %.2f°。开始后将采集 %d 点。"%[C.STEPS[i],D.grid_count(C.STEPS[i])])
			return true
	if id=="do_theory" and state=="done":
		theoretical=not theoretical
		mark_text(s,"比较彩点与灰线峰顶的差异。" if theoretical else "已隐藏理论线，彩点都是实际采样。")
		return true
	if id=="do_overlay" and runs.size()>1:
		overlay=not overlay
		s.revision+=1
		return true
	if id=="do_conclude" and state=="done" and theoretical and not concluded:
		concluded=true
		completed[code]=true
		confirmed_at[code]={"run":current().index}
		mark_text(s,"步长过大可能错过峰顶，低估峰高。")
		return true
	return false

func duration_groups(s)->int:
	var groups={}
	var position=C.count_position(s.theta)
	for r in counts:
		if C.count_position(r.theta)==position:groups[r.t]=true
	return groups.size()

func _count_action(s,id:String)->bool:
	if counting:
		if id!="do_stop":return false
		interrupt(s)
		return true
	if not position_locked:
		for i in C.COUNT_PLACES.size():
			if id=="do_place_"+str(i):
				locate(s,i)
				return true
		if id!="do_lock":return false
		position_locked=true
		concluded=false
		mark_text(s,"已锁定 θ %.3f°。只改变计数时间。"%s.theta)
		return true
	if id=="do_unlock":
		position_locked=false
		concluded=false
		mark_text(s,"重新选择测量位置，原记录仍保留。")
		return true
	for i in C.TIMES.size():
		if id=="do_time_"+str(i):
			time_index=i
			concluded=false
			mark_text(s,"每次计数 %.1f 秒。重复测量，观察分布。"%C.TIMES[i])
			return true
	if id in ["do_once","do_repeat"]:
		begin_count(s,1 if id=="do_once" else 5)
		return true
	if id=="do_conclude" and not concluded and duration_groups(s)>=2:
		completed[code]=true
		confirmed_at[code]={"theta":s.theta,"through":counts.size()}
		concluded=true
		mark_text(s,"延长计数时间通常会减小相对统计波动。")
		return true
	return false

func act(s,id:String)->bool:
	if id.begins_with("task_"):return start(s,id.trim_prefix("task_"))
	if not active(s) or s.hold or s.scrubbing:return false
	if code in Study.FAMILIES:return _compare_action(s,id)
	var op=id.trim_prefix("do_")
	if not id.begins_with("do_"):return false
	match code:
		"darks":return _dark_action(s,id)
		"unknown":
			if not visible_signal():return false
			if id=="do_peak":return unknown_peak(s)
			if id not in ["do_half","do_solve","do_check","do_retry"]:return false
			var before=calc
			calculate(s,op)
			return before!=calc
		"scan":return _grid_action(s,id)
		"count":return _count_action(s,id)
	return false
