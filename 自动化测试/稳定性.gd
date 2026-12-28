extends SceneTree
## V1.9 双实验桌面墙钟长测。按帧计时，不加速采集、送样、穿梭或扫描。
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
var board_moves=0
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
var full_scans=0
var pauses=0
func phase_name():
	if lab.stage=="powder":return "powder_"+lab.powder.phase
	if lab.stage=="micro":return "tour_"+lab.tour.cue
	if lab.guide.step in lab.guide.PHYSICAL:return "cabinet"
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
	if not lab.safety.powered and lab.can_turn:verify(false,"angle without beam")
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
	verify(not condition.call(),"timeout "+note)
	await t.frames(4)

func await_page(id:String,max_seconds:float):
	await wait_change(func():return lab.tour.timed() and lab.tour.cue!=id,max_seconds,"teaching "+id)
	verify(lab.tour.cue==id,"stop at "+id+" instead of "+lab.tour.cue)

func powder_lesson():
	var p=lab.powder
	verify(lab.guide.step=="interlude" and not lab.guide.finished,"no early report")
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
		full_scans+=1
		verify(p.scans.size()==i+1 and not lab.safety.powered and (lab.safety.closed() if i==2 else lab.safety.opened()),"sample returned")
	verify(p.phase=="compare" and not p.found,"independent comparison")
	for id in ["powderContinue","powderQuartz","powderSubmit","powderCalcite","powderSubmit","powderContinue"]:
		await t.click(id)
	await wait_change(func():return p.phase=="identified" and p.elapsed<1.,4.,"overlap")
	await t.click("powderReport")
	verify(lab.guide.step=="report" and lab.guide.finished and lab.first_run==lab.first_run,"both experiments archived")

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
	verify(app.instrument.axis.global_transform==base and lab.guide.finished and lab.guide.stowed(lab),"closed & released")

func one_round():
	await primary()
	if t.failures or failures:return
	var original=lab.first_run.duplicate(true)
	await t.auxiliary("readings")
	await t.click("closeMenu")
	verify(lab.first_run==original and lab.guide.step=="report","report isolated")
	verify(lab.guide.safety_log.size()==4 and not lab.safety.powered and lab.safety.closed(),"A, quartz, calcite, X safely returned")
	verify(lab.guide.allowed(lab,"end") and not lab.guide.allowed(lab,"study"),"two-experiment final page")
	frozen_reports+=1
	await t.auxiliary("requestReset")
	await t.click("reset")
	verify(lab.guide.step=="safety" and not lab.guide.finished and lab.first_run.is_empty() and lab.powder.scans.is_empty() and lab.theta==18.,"restart")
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
	verify(frozen_reports==cycles and pauses==cycles and full_scans==cycles*3 and interruptions==cycles*5,"coverage of both experiments")
	verify(cycles>0 and completed_flights>0 and moves==cycles and board_moves==cycles and coverage.size()>=2,"full activities")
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
	"externalFocusResumes":t.focus_resumes,
	"viewResets":moves,"sites":coverage.keys(),"modelDrags":board_moves,
	"fullFlights":completed_flights,"skips":total_skips,"pauseReplays":pauses,"retainedReports":frozen_reports,
	"maxPhysicsErrorPP":worst,"limitsMs":LIMITS,"quantiles":"nearest rank, integer microseconds","fullScans":full_scans,
	"focusPauses":interruptions,
	"timings":stats_report(),"memorySamples":records}
	var f=FileAccess.open(path.path_join("stability.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(report,"  ",true,true))
	f.close()
	print(JSON.stringify({"checks":checks+t.checks,"failed":failures,"seconds":elapsed,"frames":frames_seen,"cycles":cycles,"worstError":worst}))
	app.queue_free()
	for i in 4:await process_frame
	quit(1 if failures else 0)

