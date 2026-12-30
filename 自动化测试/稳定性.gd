extends SceneTree
## V1.8.1 双实验桌面墙钟长测。按帧计时，不加速采集、送样、穿梭或计数。
var app
var lab
var path
var duration=1800
var start_us=0
var last_us=0
var deadline=0
var next_sample=0
var records=[]
var cycles=0
var checks=0
var frames_seen=0
var buckets={}
var failures=[]
var interruptions=0
var moves=0
var passes=0
var completed_flights=0
var started_at=""
var cycle_log
var physics_ref=preload("res://physics/diffraction.gd")
var worst=0.
var total_skips=0
var main_scene=preload("res://main.tscn")
var t=preload("res://desktop_test.gd").new()
var faded=0
var measured_frames=0
var initial_index=0
var coverage={}
var frozen_reports=0
var partial_runs=0
var board_moves=0
var recovered_counts=0
var recovered_scans=0
var armed=false
func _init():call_deferred("run")
func verify(ok,label):
	checks+=1
	if not ok:
		if failures.size()<32:
			printerr("FAIL ",label)
			failures.append(label)
const LIMITS={"over90":1000./90.,"over72":1000./72.,"over90Relaxed":1100./90.,"over72Relaxed":1100./72.,"over50":50.}
var ticks_file
var previous_label=""
var frame_buffer=""
var task_rounds=0
var full_scans=0
var scan_points=0
var counts=0
var layer_restarts=0
var pauses=0
func phase_name():
	if lab.stage=="powder":return "powder_"+lab.powder.phase
	if lab.stage=="micro":return "tour_"+lab.tour.cue
	if lab.guide.step in lab.guide.PHYSICAL:return "cabinet"
	if lab.tasks.active(lab):return lab.tasks.code+("_micro" if lab.microscopic else "")
	return lab.guide.step
func stats_new():
	var b={"frames":0,"sum":0.,"max":0.,"samples":[],"longest":{},"streak":{}}
	for key in LIMITS:
		b[key]=0
		b.longest[key]=0
		b.streak[key]=0
	return b
func add_sample(label,value):
	if not buckets.has(label):buckets[label]=stats_new()
	var b=buckets[label]
	b.frames+=1
	b.sum+=value
	b.max=maxf(b.max,value)
	b.samples.append(value)
	for key in LIMITS:
		if value>LIMITS[key]:
			b[key]+=1
			b.streak[key]+=1
			b.longest[key]=maxi(b.streak[key],b.longest[key])
		else:b.streak[key]=0
func stats_report():
	var output={}
	for label in buckets:
		var b=buckets[label]
		var stats=b.duplicate()
		stats.erase("samples")
		stats.erase("streak")
		stats.mean=stats.sum/stats.frames
		stats.erase("sum")
		b.samples.sort()
		for fraction in [50,95,99]:
			stats["p"+str(fraction)]=b.samples[ceili(b.frames*fraction/100.)-1]
		output[label]=stats
	return output
func take_sample():
	var row={"elapsed":(Time.get_ticks_usec()-start_us)/1e6,"cycles":cycles,"frames":frames_seen,"stage":lab.stage,
	"staticMiB":Performance.get_monitor(Performance.MEMORY_STATIC)/1048576.,
	"objects":int(Performance.get_monitor(Performance.OBJECT_COUNT)),
	"nodes":int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
	"orphans":int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
	"videoMiB":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.,
	"resources":int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
	"fps":Engine.get_frames_per_second(),"failures":failures.size(),"read":lab.reading()}
	records.append(row)
	cycle_log.store_line(JSON.stringify(row))
	cycle_log.flush()
func probe():
	var stamp=Time.get_ticks_usec()
	if not armed:return
	if not t.simulate_interruption and not app.focused:t.maintain_test_focus()
	if lab.safety.powered and not lab.safety.can_power():verify(false,"unsafe cabinet")
	if lab.guide.step!="task" and not lab.safety.powered and lab.can_turn:verify(false,"angle without beam")
	if lab.can_turn and lab.guide.can_scrub(lab):verify(false,"two unlocked variables")
	if lab.microscopic and lab.stage!="flight":coverage[str(lab.point)]=true
	if last_us>0:
		var value=(stamp-last_us)/1000.
		var phase=phase_name()
		if phase!=previous_label and previous_label in buckets:
			for key in LIMITS:buckets[previous_label].streak[key]=0
		previous_label=phase
		frame_buffer+="%d,%d,%d,%s,%d\n"%[frames_seen+1,stamp-start_us,stamp-last_us,phase,cycles+1]
		if frames_seen%256==255:
			ticks_file.store_string(frame_buffer)
			frame_buffer=""
		add_sample(phase,value)
		add_sample("total",value)
		frames_seen+=1
	last_us=stamp
	if stamp>=next_sample:
		take_sample()
		next_sample=stamp+15000000
	if frames_seen%45==0:
		if lab.stage=="powder":
			var p=lab.powder
			verify(lab.arm>=p.LO and lab.arm<=p.HI and absf(lab.theta*2.-lab.arm)<1.e-8,"powder arm and 2θ")
			verify(absf(lab.signal_value-(p.intensity(lab.arm) if p.powered else 0.))<1e-8,"powder detector follows arm")
			return
		var u=TAU*lab.d*sin(deg_to_rad(lab.theta))/lab.wavelength
		var ref=100. if absf(sin(u))<1.e-11 else 100.*pow(sin(lab.n*u)/(lab.n*sin(u)),2)
		var delta=absf(ref-lab.signal_value)
		worst=maxf(worst,delta)
		verify(lab.theta>=15. and lab.theta<=27. and delta<1e-8 and lab.k<=lab.n,"live physics "+str(frames_seen))

func hold_time(seconds):
	var end=Time.get_ticks_usec()+int(seconds*1e6)
	while Time.get_ticks_usec()<end:await process_frame

func interrupt():
	t.simulate_interruption=true
	var reading=lab.reading()
	var u=app.flight_u
	app.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await t.frames(8)
	verify(not app.busy() and not app.focused and reading==lab.reading(),"input released and acquisition held")
	if lab.stage=="flight":verify(absf(u-app.flight_u)<.003,"flight paused")
	app.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	t.simulate_interruption=false
	interruptions+=1
	await t.frames(3)

func wait_change(condition:Callable,timeout:float,note:String):
	var until=Time.get_ticks_msec()+int(timeout*1000.)
	while condition.call() and Time.get_ticks_msec()<until:
		await process_frame
		var q=lab.tasks
		if note=="comparison" and q.comparison.current().state=="pause" or note=="stepped scan" and q.state=="pause":
			var active=q.comparison.current() if note=="comparison" else q.current()
			var acquired=active.points.size()
			await t.frames(5)
			verify(active.points.size()==acquired,"paused after external focus change")
			await t.click("do_pause")
			recovered_scans+=1
	verify(not condition.call(),"timeout "+note)
	await t.frames(4)

func await_page(id:String,max_seconds:float):
	await wait_change(func():return lab.tour.timed() and lab.tour.cue!=id,max_seconds,"teaching "+id)
	verify(lab.tour.cue==id,"stop at "+id+" instead of "+lab.tour.cue)

func powder_lesson():
	var p=lab.powder
	verify(lab.guide.step=="interlude" and not lab.study.unlocked(),"no early report")
	await t.click("nextSummary")
	await t.click("startPowder")
	await t.click("powderStart")
	for i in 3:
		var rack=[1,2,0][i]
		await t.prepare(rack)
		if t.failures or failures:return
		await hold_time(1.)
		await interrupt()
		await wait_change(func():return p.phase=="scanning",24.,"powder scan")
		verify(p.arm==52. and p.phase=="unload" and not lab.can_turn and p.peaks.size()==[5,7,11][i],"record all powder lines")
		await t.finish(rack)
		verify(p.scans.size()==i+1 and not lab.safety.powered and (lab.safety.closed() if i==2 else lab.safety.opened()),"sample returned")
	verify(p.phase=="compare" and not p.found,"independent comparison")
	for id in ["powderContinue","powderQuartz","powderSubmit","powderCalcite","powderSubmit","powderContinue"]:
		await t.click(id)
	await wait_change(func():return p.phase=="identified" and p.elapsed<1.,4.,"overlap")
	await t.click("powderReport")
	verify(lab.guide.step=="report" and lab.study.unlocked() and lab.study.primary==lab.first_run,"both experiments archived")

func primary():
	if lab.guide.step=="front":await t.click("confirmFront")
	await t.click("acceptSafety")
	var base=app.instrument.axis.global_transform
	await t.prepare()
	if t.failures:return
	await t.turn_to(22.28)
	await t.turn_to(22.64,"fine")
	await t.click("peak")
	await t.click("findDark")
	await t.turn_to(24.15)
	await t.click("dark")
	var keep=lab.reading()
	verify(lab.guide.step=="pair" and lab.safety.powered,"main marks")
	if t.failures or failures:return
	await t.auxiliary("review")
	await t.click("closeMenu")
	await t.click("fly")
	await hold_time(.59)
	await interrupt()
	if cycles%2:
		await t.click("skip")
		total_skips+=1
	else:
		await t.wait_u(1.)
		completed_flights+=1
	await t.frames(6)
	t.step("path")
	verify(lab.point==1 and lab.reading()==keep,"arrival")
	var rig=app.instrument.observation
	await await_page("intro",2.)
	await t.click("nextCue")
	await await_page("path_ready",2.)
	await t.click("nextCue")
	await t.click("pausePair")
	var clock=app.wave_time
	var center=rig.guided.global_position
	await t.move_item(center,center+Vector3(.1,.08,0))
	verify(rig.guided.global_position.distance_to(center)>.05 and clock==app.wave_time and lab.reading()==keep,"drag independent of paused field")
	board_moves+=1
	await t.auxiliary("zoomPlus")
	verify(rig.factor>1. and lab.reading()==keep,"zoom independent of physics")
	await t.keyboard(KEY_HOME)
	verify(rig.factor==1. and rig.guided.global_position.is_equal_approx(center),"model reset")
	moves+=1
	if t.failures or failures:return
	await t.click("pausePair")
	for page in ["bragg","space_ready","space_hold","lambda_ready","lambda_hold","angle_ready","angle_hold","return_lab"]:
		await await_page(page,22.)
		if t.failures or failures:return
		if page!="return_lab":await t.click("nextCue")
	await t.click("screenSite")
	t.step("sweep")
	await await_page("launch",8.)
	await t.click("nextCue")
	await await_page("aligned",15.)
	await t.click("nextCue")
	await await_page("turn_ready",2.)
	await t.click("nextCue")
	verify(lab.tour.cue=="turn","angle replay")
	var top=rig.guided.overhead
	verify(top.is_visible_in_tree() and not app.instrument.detector_surface.is_visible_in_tree(),"overhead without front monitor")
	var pose=app.camera.global_transform
	var saved=lab.events.duplicate(true)
	await hold_time(.66)
	await interrupt()
	await t.click("pauseSweep")
	var position=lab.sweep_seconds
	await hold_time(.2)
	verify(lab.frozen and position==lab.sweep_seconds,"slow playback held")
	pauses+=1
	await t.click("replaySweep")
	for page in ["turn_hold","look_ready","opposed","pairs_ready","sum"]:
		await await_page(page,18.)
		if t.failures or failures:return
		if page!="sum":await t.click("nextCue")
	await t.frames(4)
	verify(lab.events==saved and lab.reading()==keep and lab.guide.step=="cancelled","replay does not write samples")
	verify(lab.observed_dark and lab.k==lab.n and not lab.restored,"true dark residual")
	await t.click("beginRestore")
	verify(pose.origin==app.camera.global_position and not top.is_visible_in_tree() and app.instrument.detector_surface.is_visible_in_tree() and rig.mode==3,"outside restoration station")
	await t.turn_to(22.65)
	verify(lab.signal_value>=99. and lab.restored and lab.guide.step=="restored","manual return")
	if t.failures or failures:return
	await t.click("result")
	await t.finish()
	await powder_lesson()
	verify(app.instrument.axis.global_transform==base and lab.guide.finished and lab.study.unlocked(),"closed & released")

func comparisons(q):
	for key in ["d","wavelength","n"]:
		await t.click("task_"+key)
		if t.failures or not q.comparison.current():return
		if key=="d":
			await hold_time(.2)
			await interrupt()
			var n=q.comparison.current().points.size()
			await hold_time(.14)
			verify(q.comparison.current().state=="pause" and q.comparison.current().points.size()==n,"paused comparison")
			await t.click("do_stop")
			verify(q.comparison.current().state=="stop" and n>0 and n<1201,"partial baseline retained")
			partial_runs+=1
			await t.click("do_run")
		for i in 2:
			if i==1:await t.click("do_value_"+str(1 if key=="d" else 0 if cycles%2 else 2))
			verify(not lab.can_turn and q.comparison.busy(),"comparison started")
			await wait_change(func():return q.comparison.busy(),12.,"comparison")
			var run=q.comparison.current()
			verify(run.state=="done" and run.points.size()==1201 and run.width2theta>0. and lab.theta==27.,"full scan "+key)
			passes+=1
			scan_points+=run.points.size()
		await t.click("do_conclude")
		if key=="n":
			await t.click("do_manual")
			await t.turn_to(22.64)
			await t.click("do_peak")
			await t.turn_to(physics_ref.dark_angle(lab.d,lab.wavelength,lab.n))
			await t.click("do_dark")
			verify(q.manual_runs and q.manual_runs.back().state=="done","manual repeat")
			await t.click("do_auto")
		await t.click("study")
		if t.failures or failures:return

func two_darks(q):
	await t.click("task_darks")
	for i in 2:
		await t.turn_to([24.15,25.67][i])
		await t.click("do_mark_"+str(i))
	for i in 2:
		await t.click("do_look_"+str(i))
		var previous_focus=t.focus_resumes
		var reference=lab.reading()
		await t.click("do_grow")
		if i==1 and cycles==0:
			await hold_time(.68)
			await interrupt()
		await wait_change(func():return q.auto_layers,8.,"two rings")
		var retries=0
		while lab.k<16 and retries<4 and (t.focus_resumes>previous_focus or (i==1 and cycles==0 and retries==0)):
			verify(not q.auto_layers and q.note.begins_with("展开已暂停") and reference==lab.reading(),"paused at exact measured angle")
			var held_layers=lab.k
			await t.frames(15)
			verify(lab.k==held_layers,"hold layers until requested")
			previous_focus=t.focus_resumes
			await t.click("do_grow")
			layer_restarts+=1
			retries+=1
			await wait_change(func():return q.auto_layers,8.,"two rings")
		verify(lab.k==16 and q.seen_loops[i] and lab.theta==q.marks[i].theta,"measured minimum "+str(i))
	await t.click("do_split")
	verify(lab.split_loops and lab.k==16,"group display")
	await t.click("do_conclude")
	await t.click("do_bench")
	await t.click("study")

func identify(q):
	var index=cycles%3
	await t.click("task_unknown")
	verify(not app.board.visible and not lab.can_turn and not lab.safety.powered,"unknown cold")
	await t.prepare(index)
	if t.failures:return
	verify(q.loaded==index and q.calc=="measure","specimen")
	await t.turn_to([21.51,20.49,19.56][index])
	for action in ["do_peak","do_half","do_solve","do_check"]:
		await t.click(action)
	verify(q.solutions.size()==1 and q.solutions[0].error<=.001,"inverse spacing")
	var direct_off=cycles%2==1
	if not direct_off:await t.click("finishUnknown")
	await t.finish(index,false,direct_off)
	verify(not lab.safety.unknown and q.completed.has("unknown"),"unloaded")

func acquisition(q):
	await t.click("task_scan")
	var idx=cycles%4
	await t.click("do_step_"+str(idx))
	await t.click("do_run")
	await hold_time(.56)
	await interrupt()
	var c=q.current().points.size()
	await t.frames(10)
	verify(q.state=="pause" and q.current().points.size()==c,"interrupted scan")
	await t.click("do_pause")
	await wait_change(func():return q.state in ["run","pause"],15.,"stepped scan")
	verify(q.state=="done" and q.current().points.size()==[19,91,181,901][idx],"fixed grid")
	verify(absf(q.current().best.intensity-[88.393,98.878,99.977,99.992][idx])<.001,"measured maximum")
	full_scans+=1
	scan_points+=q.current().points.size()
	await t.click("do_theory")
	await t.click("do_conclude")
	await t.click("study")
	await t.click("task_count")
	q.seed_source.seed=41000+cycles
	await t.click("do_place_"+str(cycles%3))
	await t.click("do_lock")
	await t.click("do_time_2")
	await t.click("do_once")
	await interrupt()
	verify(q.counts.size()==0 and not q.counting,"cancel unfinished count")
	for j in 2:
		await t.click("do_time_"+str(j))
		var external=t.focus_resumes
		await t.click("do_repeat")
		await wait_change(func():return q.counting,9.,"repeat counts")
		# 额外窗口抢焦点时，正式应用会丢弃单个未完成的计时。显式按“采集 1 次”补测。
		var retry=0
		while q.counts.size()<5*(j+1) and t.focus_resumes>external and retry<8:
			var existing=q.counts.duplicate(true)
			await t.click("do_once")
			await wait_change(func():return q.counting,3.,"finish interrupted count")
			verify(q.counts.slice(0,existing.size())==existing,"completed counts unchanged")
			retry+=1
			recovered_counts+=1
		verify(q.counts.size()==5*(j+1),"count sets")
	for r in q.counts:
		verify(r.counts==q.D.count_at(r.intensity,r.t,r.seed),"seeded detector")
	counts+=q.counts.size()
	await t.click("do_conclude")
	await t.click("study")

func one_round():
	await primary()
	if t.failures or failures:return
	var original=lab.study.primary.duplicate(true)
	var q=lab.tasks
	await t.click("study")
	await comparisons(q)
	if t.failures or failures:return
	await two_darks(q)
	if t.failures or failures:return
	await identify(q)
	if t.failures or failures:return
	await acquisition(q)
	if t.failures or failures:return
	await t.click("mainReport")
	verify(lab.study.primary==original and lab.guide.step=="report" and q.completed.size()==7,"report isolated")
	verify(lab.guide.safety_log.size()==5 and not lab.safety.powered and lab.safety.closed(),"A, quartz, calcite, X and numbered sample safely returned")
	frozen_reports+=1
	task_rounds+=1
	await t.auxiliary("requestReset")
	await t.click("reset")
	verify(lab.guide.step=="safety" and not lab.study.unlocked() and lab.tasks.counts.is_empty() and lab.theta==18.,"restart")
	cycles+=1
	take_sample()
	print("CYCLE ",cycles," frames ",frames_seen," checks ",checks+t.checks," wall ",snappedf((Time.get_ticks_usec()-start_us)/1e6,.01))

func run():
	var args=OS.get_cmdline_user_args()
	if args.size()<2 or DisplayServer.get_name()=="headless" or XRServer.primary_interface!=null:
		printerr("FAIL desktop graphics only, specify report folder and duration")
		quit(1)
		return
	path=args[0]
	duration=clampi(int(args[1]),1,10800)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps=120
	app=main_scene.instantiate()
	root.add_child(app)
	app.set_process_input(false)
	lab=app.lab
	t.main=app
	t.lab=lab
	app.audit_mode=true
	await t.frames(48)
	cycle_log=FileAccess.open(path.path_join("samples.jsonl"),FileAccess.WRITE)
	ticks_file=FileAccess.open(path.path_join("frames.csv"),FileAccess.WRITE)
	if not cycle_log or not ticks_file:
		printerr("FAIL output")
		quit(1)
		return
	ticks_file.store_line("frame,elapsed_us,interval_us,stage,round")
	started_at=Time.get_datetime_string_from_system(true)
	start_us=Time.get_ticks_usec()
	deadline=start_us+duration*1000000
	initial_index=Engine.get_process_frames()
	armed=true
	probe()
	process_frame.connect(probe)
	while Time.get_ticks_usec()<deadline and not failures and not t.failures:
		await one_round()
	armed=false
	process_frame.disconnect(probe)
	var elapsed=(last_us-start_us)/1e6
	measured_frames=Engine.get_process_frames()-initial_index
	take_sample()
	cycle_log.close()
	ticks_file.store_string(frame_buffer)
	ticks_file.close()
	verify(measured_frames==frames_seen,"continuous raw frames")
	verify(not t.failures,"driver "+str(t.messages))
	verify(task_rounds==cycles and counts==cycles*10 and pauses==cycles and full_scans==cycles and interruptions>=cycles*4,"research coverage")
	verify(cycles>0 and completed_flights>0 and moves==cycles and passes==cycles*6 and partial_runs==cycles and coverage.size()>=2,"full activities")
	verify(elapsed>=duration,"duration")
	if duration>=1800:
		# 增加 3 个变量、4 幕、15 秒粉末扫描与读谱示范，均严格按墙钟播放。
		verify(cycles>=2 and frames_seen>54000 and total_skips>0 and cycles==board_moves,"real 30-minute run with all 11 steps")
		verify(records[-1].orphans<=records[0].orphans and records[-1].nodes<=records[0].nodes+6,"steady nodes")
		verify(records[-1].staticMiB<records[0].staticMiB+80.,"engine memory")
	var report={"type":"wall-clock desktop, no headset or compositor, real-time scripted mouse inputs, default audio",
	"checks":checks+t.checks,"driverChecks":t.checks,"failed":failures,"driverFailures":t.messages,
	"targetSeconds":duration,"elapsedSeconds":elapsed,"startedUtc":started_at,"endedUtc":Time.get_datetime_string_from_system(true),
	"gpu":app.gpu_name,"renderer":RenderingServer.get_current_rendering_method(),"resolution":str(DisplayServer.window_get_size()),
	"cycles":cycles,"frames":frames_seen,"engineFrames":measured_frames,"limitFps":Engine.max_fps,
	"externalFocusResumes":t.focus_resumes,"countRecoveryClicks":recovered_counts,"scanRecoveryClicks":recovered_scans,
	"viewResets":moves,"sites":coverage.keys(),"modelDrags":board_moves,
	"fullFlights":completed_flights,"skips":total_skips,"pauseReplays":pauses,"layerRestarts":layer_restarts,"variableRuns":passes,"partialRuns":partial_runs,"retainedReports":frozen_reports,
	"maxPhysicsErrorPP":worst,"limitsMs":LIMITS,"quantiles":"nearest rank, integer microseconds","fullScans":full_scans,
	"tasksPerKind":task_rounds,"samplePoints":scan_points,"countEvents":counts,"focusPauses":interruptions,
	"timings":stats_report(),"memorySamples":records}
	var f=FileAccess.open(path.path_join("stability.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(report,"  ",true,true))
	f.close()
	print(JSON.stringify({"checks":checks+t.checks,"failed":failures,"seconds":elapsed,"frames":frames_seen,"cycles":cycles,"worstError":worst}))
	app.queue_free()
	for i in 4:await process_frame
	quit(1 if failures else 0)

