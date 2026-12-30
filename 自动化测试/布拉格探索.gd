extends SceneTree
## 从双实验示例报告进入。无窗口核对采样和中断，图形运行再走真实的桌面输入与手柄射线接口。
const Preview=preload("res://experiment/Preview.gd")
const Optics=preload("res://physics/diffraction.gd")
const Study=preload("res://experiment/Study.gd")
const Driver=preload("res://desktop_test.gd")
var t=Driver.new()
var s
var q
var g
var original=[]
var out:=""
var shots=[]
var results=[]

func _init():call_deferred("run")

func start_session(session)->bool:
	s=session
	q=s.tasks
	s.preview_mode=true
	if not Preview.prepare(s,"report"):return false
	s.guide.to_menu(s)
	original=[s.study.primary.duplicate(true),s.powder.found.duplicate(true),s.powder.phase]
	return s.stage=="select" and s.guide.step=="select"

func unchanged():
	t.check([s.study.primary,s.powder.found,s.powder.phase]==original,"both experiments preserved")
	t.check(not s.safety.powered and s.safety.returned and s.safety.closed(),"safe cabinet")

func state_checks()->bool:
	if not start_session(Preview.session()):return false
	for key in ["d","wavelength"]:
		t.check(s.guide.task_start(s,key),"enter "+key)
		t.check(not q.act(s,"do_model"),"no model while scanning")
		q.tick(s,1.)
		t.check(q.act(s,"do_pause") and not q.act(s,"do_model"),"no model while paused")
		t.check(q.act(s,"do_stop") and not q.act(s,"do_model"),"no missing points")
		t.check(q.act(s,"do_run"),"scan baseline")
		q.tick(s,7.)
		var baseline=q.comparison.current()
		var baseline_copy=baseline.duplicate(true)
		t.check(baseline.points.size()==1201 and baseline.state=="done","complete baseline")
		for next in ([.240] if key=="d" else [.135,.168]):
			var previous=q.selected
			var last=q.comparison.current()
			var previous_theta=s.theta
			var stored=q.comparison.runs.duplicate(true)
			var preset=Study.VALUES[key].find(next)
			t.check(q.act(s,"do_model"),"model available "+key)
			t.check(s.microscopic and s.stage=="bragg_task" and s.point==1 and s.k==2 and s.other_layer==2 and s.lesson=="pair","pair view")
			t.check(q.model_active(s) and s.tour.cue=="explore_"+key,"correct control")
			t.check(s.theta==last.best.theta and not s.can_turn and not s.adjust(18.),"start at measured peak")
			t.check(not q.act(s,"do_model_scan") and not q.act(s,"do_manual") and not q.act(s,"do_run"),"protect old scan")
			t.check(not q.model_value(s,INF) and not q.model_value(s,NAN) and not q.model_dragging,"invalid input")
			for endpoint in [-5.,2.]:
				t.check(q.model_value(s,endpoint) and q.model_dragging,"edge drag")
				t.check(s.get(key)==(Study.VALUES[key].front() if endpoint<0. else Study.VALUES[key].back()),"clamped track")
				t.check(q.model_release(s,false) and s.get(key)==previous,"rollback edge")
			t.check(q.model_value(s,next),"preview new preset")
			q.interrupt(s)
			t.check(not q.model_dragging and s.get(key)==previous and not q.model_release(s,true),"interrupted drag invalidated")
			var fixed=s.wavelength if key=="d" else s.d
			for i in 91:
				var value=lerpf(previous,next,i/100.)
				t.check(q.model_value(s,value),"continuous movement")
				t.check(absf(s.get(key)-value)<1.e-9 and s.theta==last.best.theta,"preview only one variable")
				t.check(fixed==(s.wavelength if key=="d" else s.d),"other value fixed")
				t.check(not q.act(s,"do_model_scan") and not q.act(s,"do_model_align"),"no scan or alignment while dragging")
			t.check(q.model_release(s,true) and q.model_preset==next and s.get(key)==next,"snap to nearest tick")
			t.check(q.selected==previous and q.comparison.runs==stored,"no write after release")
			t.check(q.act(s,"do_model_align"),"turn crystal")
			q.tick(s,.8)
			var partial=s.theta
			s.frozen=true
			q.tick(s,9.)
			t.check(s.theta==partial and q.model_aligning,"pause alignment")
			s.frozen=false
			t.check(q.model_value(s,next) and not q.model_aligning,"drag cancels alignment")
			q.model_release(s,false)
			t.check(q.act(s,"do_model_align"),"realign")
			var goal=rad_to_deg(asin(s.wavelength/(2.*s.d)))
			for i in 216:
				var before=s.theta
				q.tick(s,1./90.)
				t.check(absf(s.theta-goal)<=absf(before-goal)+1e-9,"smooth approach")
				t.check(s.get(key)==next and s.k==2,"only angle changes")
			q.tick(s,.01)
			t.check(not q.model_aligning and absf(goal-s.theta)<1e-10 and absf(s.signal_value-100.)<1e-8,"exact peak")
			t.check(q.act(s,"do_bench"),"exit without scan")
			t.check(s.stage=="task" and s.point==0 and s.tour.cue=="" and s.get(key)==previous and s.theta==previous_theta,"restore last bench frame")
			t.check(q.comparison.runs==stored,"unchanged samples")
			t.check(not q.model_value(s,next) and not q.model_release(s,true),"ignore late hand events")
			t.check(q.act(s,"do_model") and q.act(s,"do_model_preset_"+str(preset)) and q.act(s,"do_model_scan"),"select, return and scan")
			t.check(s.stage=="task" and not s.microscopic and s.theta==15. and s.get(key)==next and q.comparison.runs.size()==stored.size()+1,"separate acquisition")
			q.tick(s,7.)
			var run=q.comparison.current()
			t.check(run.points.size()==1201 and absf(run.best.theta-goal)<.00501,"scan agrees with model")
			t.check(q.act(s,"do_conclude") and q.completed[key],"conclusion saved")
			var conclusion=q.confirmed_at[key].duplicate(true)
			t.check(q.act(s,"do_manual") and not q.act(s,"do_model"),"manual scan separate")
			t.check(s.adjust(goal) and q.act(s,"do_peak"),"manual peak")
			t.check(s.adjust(Optics.dark_angle(s.d,s.wavelength,s.n)) and q.act(s,"do_dark"),"manual dark")
			t.check(q.act(s,"do_auto") and q.manual_runs.back().state=="done","return from manual")
			var manual=q.manual_runs.duplicate(true)
			t.check(q.act(s,"do_model") and q.model_value(s,previous),"preview after manual")
			q.interrupt(s)
			t.check(q.act(s,"do_bench") and q.manual_runs==manual and q.confirmed_at[key]==conclusion,"manual records and conclusion preserved")
			t.check(baseline==baseline_copy,"baseline immutable")
			results.append({"family":key,"condition_nm":next,"predicted":goal,"measured":run.best.theta,"manual":q.manual_runs.back().peak.theta,"dark":q.manual_runs.back().dark.theta})
			unchanged()
		t.check(q.act(s,"do_model") and q.model_value(s,q.BASE[key]),"interrupted exit")
		s.guide.to_menu(s)
		t.check(s.stage=="select" and not q.model_dragging and not q.model_aligning and not q.active(s),"switch task from model")
		unchanged()
	t.check(s.guide.task_start(s,"n"),"layer count available")
	q.tick(s,7.)
	t.check(not q.act(s,"do_model") and q.act(s,"do_value_2"),"layer count retains original controls")
	q.tick(s,7.)
	t.check(q.act(s,"do_conclude"),"layer count conclusion")
	s.guide.to_menu(s)
	unchanged()
	return results.size()==3

func shot(tag):
	await t.shot(tag)
	shots.append(tag)
	if q.model_active(s):
		var instrument=g.instrument
		var pair=instrument.observation.guided
		var lesson=pair.bragg
		var tilt=Basis(Vector3.RIGHT,deg_to_rad(lesson.TILT))
		var center:Vector3=lesson.TOP-tilt*Vector3.UP*(pair.PAIR_UNIT*10.*s.d)
		t.check(pair.paths[0].point.distance_to(lesson.TOP)<1.e-6,tag+" stationary first plane")
		t.check(pair.paths[1].point.distance_to(center)<1.e-6,tag+" parallel second plane")
		t.check(lesson.crest_points.is_empty() and lesson.reference_paths.is_empty(),tag+" no guided overlays on controls")
		t.check(lesson._ghost.multimesh.visible_instance_count==0,tag+" old outline cleared")
		t.check(is_equal_approx(instrument.detector.spatial_wavelength,s.wavelength),tag+" plotted wavelength")
		t.check(absf(instrument.detector.instants.pair_amp*.5-sqrt(Optics.intensity(s.theta,s.d,s.wavelength,2)*.01))<1.e-6,tag+" plotted amplitude")
		t.check(absf(instrument.detector.clock-g.wave_time)<1.e-6,tag+" shared animated phase")
	var rows=g.panel.text_rects
	for i in rows.size():
		t.check(rows[i].px>=21,tag+" small text "+rows[i].caption)
		for j in i:
			t.check(not rows[i].rect.grow(-2.).intersects(rows[j].rect.grow(-2.)),tag+" overlapping labels "+rows[i].caption+" and "+rows[j].caption)
	for a in g.panel.actions:
		t.check(s.guide.allowed(s,a.id),tag+" action "+a.id)

func graphics_checks()->bool:
	g=load("res://main.tscn").instantiate()
	root.add_child(g)
	g.set_process_input(false)
	g.audit_mode=true
	t.main=g
	t.lab=g.lab
	t.path=out
	g.panel.capture_layout=true
	g.board.canvas.capture_layout=true
	await t.frames(8)
	if not start_session(g.lab):return false
	g.panel.menu=""
	g.sync()
	g.refresh()
	await t.frames(5)
	for key in ["d","wavelength"]:
		await t.click("task_"+key)
		q.tick(s,8.)
		await t.frames(4)
		await shot(key+"-01-入口")
		await t.click("do_model")
		var rig=g.instrument.observation
		var lesson=rig.guided.bragg
		t.check(lesson.is_visible_in_tree() and rig.mode==1 and not g.board.visible and s.microscopic,"visible complete model")
		if not q.model_active(s):return false
		await shot(key+"-02-模型")
		var tr=lesson.TRACKS[key]
		var start=lesson.to_global(lesson.grip_center)
		var target=lesson.to_global(tr[1])
		var origin=g.camera.global_position
		var hit=g.knob_target(origin,origin.direction_to(start))
		t.check(not hit.is_empty() and hit.kind==key,"controller ray sees knob")
		t.check(not g.take_knob("L",hit) and g.take_knob("R",hit),"right hand only")
		var projected=g.turn_knob(origin,origin.direction_to(target))
		t.check(projected!=null and absf(s.get(key)-tr[3])<1e-7,"right hand preview "+key+" "+str(s.get(key)))
		t.check(q.model_dragging and q.selected!=s.get(key),"right hand continuous input")
		t.check(g.turn_knob(origin,Vector3.ZERO)==null,"controller signal lost")
		g.release("R",true)
		t.check(s.get(key)==q.selected and not g.busy(),"loss rolls back")
		await t.frames(3)
		var begin=t.world(start)
		var end=t.world(target)
		t.check(g.stage_rect.get_rect().has_point(begin) and g.stage_rect.get_rect().has_point(end),"mouse travel inside view")
		t.pointer(begin,true)
		t.check(g.knob_owner=="mouse","mouse capture")
		for i in range(1,13):
			t.pointer(begin.lerp(end,i/12.),true,true)
			await t.frames(1)
			t.check(q.model_dragging,"mouse preview")
			if i==7:await shot(key+"-03-预览")
		t.pointer(end,false)
		await t.frames(5)
		t.check(not g.busy() and not q.model_dragging and q.model_preset==tr[3] and s.get(key)==tr[3],"mouse release commits")
		await shot(key+"-04-失配")
		await t.click("do_model_align")
		q.tick(s,1.)
		await shot(key+"-05-转角")
		q.tick(s,2.)
		await shot(key+"-06-对齐")
		t.check(absf(s.signal_value-100.)<1e-7,"model aligned in scene")
		await t.click("do_model_scan")
		t.check(s.stage=="task" and q.comparison.busy() and not lesson.is_visible_in_tree(),"no model remains")
		q.tick(s,7.)
		await t.frames(4)
		await shot(key+"-07-对照")
		await t.click("do_conclude")
		t.check(q.completed.get(key,false),"register result")
		await t.click("do_model")
		await t.click("do_bench")
		t.check(s.stage=="task" and q.concluded,"model back button preserves result")
		await t.click("study")
		t.check(s.stage=="select","task menu")
		unchanged()
	return shots.size()==14

func run():
	if not OS.get_cmdline_user_args().is_empty():out=OS.get_cmdline_user_args()[0]
	var graphics=DisplayServer.get_name()!="headless"
	t.check(state_checks()==true,"complete model state test")
	if graphics:
		DirAccess.make_dir_recursive_absolute(out)
		t.check(await graphics_checks()==true,"desktop integration finished")
	var report={"checks":t.checks,"failed":t.messages,"graphics":graphics,"views":shots,"results":results}
	if out:
		var f=FileAccess.open(out.path_join("桌面交互.json" if graphics else "数值.json"),FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(report,"\t"))
			f.close()
	print(JSON.stringify(report))
	quit(int(t.failures>0))
