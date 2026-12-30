extends SceneTree
## 独立数学、交互与可选桌面画面验收。最后一个参数为图片输出目录。
const Travel=preload("res://interaction/Locomotion.gd")
const Wave=preload("res://physics/WaveFrame.gd")
const Optics=preload("res://physics/diffraction.gd")
const Preview=preload("res://experiment/Preview.gd")
const Bragg=preload("res://scenes/BraggWorld.gd")
var host
var s=Preview.session()
var eye:Camera3D
var g
var lesson
var checks:=0
var problems:=[]
var target_dir:=""
var render:=false
var frames:={}
var minimum_margin:=INF

func _init():call_deferred("run")

func verify(ok,why):
	checks+=1
	if not ok:
		problems.append(why)
		if problems.size()<13:printerr(why)

func validate_geometry():
	verify(g.mode==1 and lesson.visible and not g.crest.visible and not g.pair_marks.visible,"dedicated lesson")
	verify(g.paths.size()==2 and g.rays.multimesh.visible_instance_count==4,"two complete paths")
	var a=g.paths[0]
	var b=g.paths[1]
	var incoming=(a.point-a.start).normalized()
	var outgoing=(a.finish-a.point).normalized()
	var length=g.PAIR_UNIT*Wave.SCALE
	var expected=Optics.path_difference(s.theta,s.d)*length*.5
	verify(absf(a.point.distance_to(b.point)-length*s.d)<1e-6,"spacing")
	verify(absf(incoming.cross(outgoing).normalized().dot(Vector3.BACK)-cos(deg_to_rad(15.)))<1e-6,"tilt")
	verify(absf(asin(-lesson.plane_normal.dot(incoming))-deg_to_rad(s.theta))<1e-6,"glancing angle")
	var fixed=Basis(Vector3.RIGHT,deg_to_rad(Bragg.TILT))
	verify((fixed*Vector3.UP).distance_to(lesson.plane_normal)<1.e-6,"lattice never rotates")
	verify(a.point.distance_to(Bragg.TOP)<1.e-6,"first layer fixed")
	verify(b.point.distance_to(Bragg.TOP-fixed*Vector3.UP*length*s.d)<1.e-6,"lower layer moves along the normal only")
	verify(absf(lesson.plane_normal.dot(g.paths[1].point-g.paths[0].point)+length*s.d)<1e-6,"photometric normal")
	verify(absf((a.start-b.start).dot(incoming))<1e-6,"common entry")
	verify(absf((a.finish-b.finish).dot(outgoing))<1e-6,"common exit")
	verify(incoming.dot((b.point-b.start).normalized())>.99999,"parallel input")
	verify(outgoing.dot((b.finish-b.point).normalized())>.99999,"parallel output")
	verify(absf(incoming.angle_to(outgoing)-deg_to_rad(2.*s.theta))<1e-6,"2 theta")
	verify(absf((b.point.distance_to(b.start)-a.point.distance_to(a.start))-expected)<1e-6,"extra enter")
	verify(absf((b.point.distance_to(b.finish)-a.point.distance_to(a.finish))-expected)<1e-6,"extra exit")
	for segment in lesson.distances:
		verify(absf(segment[0].distance_to(segment[1])-expected)<1e-6,"golden length")
		verify(absf((segment[0]-segment[1]).dot(a.point-segment[1]))<1e-6,"orthogonal")
	verify(absf(lesson.wavelength_mark[0].distance_to(lesson.wavelength_mark[1])-length*s.wavelength)<1e-6,"wavelength")
	if lesson.match_bars.size()>=2:
		for i in 2:
			var bar=lesson.match_bars[i]
			verify(absf(bar[0].distance_to(bar[1])-expected)<1e-6,"no shortening during join")
		if lesson.match_bars.size()==3:
			var bar=lesson.match_bars[2]
			verify(absf(bar[0].distance_to(bar[1])-length*s.wavelength)<1e-6,"no shortening during lambda lift")
			if s.tour.u==1. or s.tour.cue!="join":
				verify(lesson.match_bars[0][0].distance_to(lesson.match_bars[1][0])<1e-6,"legs join")
	verify(g.atoms.multimesh.visible_instance_count==2*Bragg.COLS*Bragg.ROWS,"atom grid")
	var cue=s.tour.cue
	var labels=1 if cue in ["incident","exit"] else 2 if cue in ["triangles","join"] else 0
	verify(lesson.label_targets.size()==labels,"leader count "+cue)
	verify(lesson._written.has("InsideTheta")==bool(labels),"derive angle only in path construction")
	verify(lesson.reference_paths.size()==(2 if cue in Bragg.ANGLE else 0),"reference rays "+cue)
	if lesson.reference_paths:
		var ray=lesson.reference_paths[0]
		var angle=rad_to_deg(asin(-lesson.plane_normal.dot(ray[1].direction_to(ray[0]))))
		verify(absf(angle-15.)<.0001,"reference angle "+cue)
	if cue.begins_with("lambda"):
		verify(lesson.crest_points.size()==3,"three identifiable crests")
		verify(lesson.crest_points[0].distance_to(a.start+fixed*Vector3(sin(deg_to_rad(s.theta)),cos(deg_to_rad(s.theta)),0.)*.073)<1e-6,"stationary first crest")
		verify((lesson._ghost.multimesh.visible_instance_count>0)==(s.wavelength>Optics.LAMBDA+.000001),"old wavelength outline")
		for k in [1,2]:
			var run=s.wavelength*Wave.SCALE*k
			var blend=1.-smoothstep(0.,.36,Wave.ENTRY_LENGTH-run)
			var field=Vector3.UP.lerp(Vector3(-sin(deg_to_rad(s.theta)),cos(deg_to_rad(s.theta)),0.),blend).normalized()
			var dx=(lesson.crest_points[k]-a.start).dot(incoming)
			verify(absf(dx-run*g.PAIR_UNIT-field.x*.073)<.000001,"crest matches shader %d"%k)
	var panel=host.detector
	verify(is_equal_approx(panel.spatial_wavelength,s.wavelength),"lower plot wavelength")
	verify(absf(panel.cosines[0]-cos(PI*panel.PLOT_WIDTH/s.wavelength))<1.e-7,"constant spatial span")
	verify(lesson._written.size()<22,"too many labels")
	var phase=Optics.phase(s.theta,s.d,s.wavelength)
	var expected_pair=100.*pow(cos(.5*phase),2.)
	verify(absf(expected_pair-Optics.intensity(s.theta,s.d,s.wavelength,2))<1e-7,"pair relative intensity")
	verify(absf(host.detector.instants.pair_amp*.5-sqrt(expected_pair*.01))<1e-5,"matching graph")
	verify(g.to_local(host.detector_surface.global_position).distance_to(g.PAIR_GRAPH)<1e-5,"attached graph")
	if render:
		var coeff=g.rays.multimesh.get_instance_custom_data(3)
		verify(absf(coeff.r-b.entry)<1e-6 and absf(coeff.g-b.run)<1e-6,"shader segment")
		verify(absf(g.trace_material.get_shader_parameter("wave_number")*s.wavelength*Wave.SCALE-TAU)<1e-5,"shader wavenumber")
		var plane_pose=g.sheet.multimesh.get_instance_transform(1)
		var graph_y=g.PAIR_GRAPH.y+g.SCREEN_DIMENSIONS[1].y*.5
		for corner in 8:
			var edge=plane_pose*Vector3((corner&1)-.5,((corner>>1)&1)-.5,((corner>>2)&1)-.5)
			for ipd in [-.033,.033]:
				var local_eye=g.to_local(eye.global_position+eye.global_basis.x*ipd)
				var p=Plane(Vector3.BACK,0.).intersects_ray(local_eye,edge-local_eye)
				if p!=null:
					minimum_margin=minf(minimum_margin,p.y-graph_y)

func interactive():
	var ray=eye.global_position.direction_to(lesson.to_global(lesson.grip_center))
	var hit=lesson.handle_hit(eye.global_position,ray)
	verify(not hit.is_empty(),"can grab")
	if not hit:return
	for i in 13:
		var tr=Bragg.TRACKS[hit.kind]
		var target=lesson.to_global(tr[0].lerp(tr[1],i/12.))
		var val=lesson.handle_value(hit,eye.global_position,eye.global_position.direction_to(target))
		verify(val!=null and absf(val-lerpf(tr[2],tr[3],i/12.))<1e-5,"drag "+str(i))
	verify(lesson.handle_value(hit,eye.global_position,Vector3.ZERO)==null,"lost ray")
	verify(lesson.handle_hit(eye.global_position,Vector3.BACK).is_empty(),"reversed ray")

func feed(t:float):
	host.refresh(s,t)
	if g.mode==1:
		verify(lesson.active_cue==s.tour.cue,"missing cue "+s.tour.cue)
	elif g.mode==2:
		verify(g.crest.visible and not lesson.visible,"isolate sixteen-layer view")

func shot(id):
	frames[id]={"cue":s.tour.cue,"theta":s.theta,"d":s.d,"wavelength":s.wavelength,
		"path_nm":Optics.path_difference(s.theta,s.d),
		"relative_phase_deg":rad_to_deg(Optics.phase(s.theta,s.d,s.wavelength)),
		"pair_percent":Optics.intensity(s.theta,s.d,s.wavelength,2),
		"full_percent":Optics.intensity(s.theta,s.d,s.wavelength,16)}
	if not render:return
	for i in 5:await process_frame
	await RenderingServer.frame_post_draw
	var img=root.get_texture().get_image()
	verify(img.save_png(target_dir.path_join(id+".png"))==OK,"save image")

func check_lift():
	for start_at in [0.,1.23,5.24,19.3,79.8]:
		s.tour.set_cue(s,"join")
		var t=start_at+s.tour.TIMED["join"][0]*Bragg.LIFT_U
		s.tour.tick(s,s.tour.TIMED["join"][0]*Bragg.LIFT_U)
		feed(t)
		var a=g.paths[0]
		var forward=a.start.direction_to(a.point)
		for p in lesson.wavelength_mark:
			var run=(p-a.start).dot(forward)/g.PAIR_UNIT
			verify(run>=-.0001 and run<=Wave.ENTRY_LENGTH,"captured ruler inside beam")
			var phi=TAU*(run-Wave.SPEED*t)/(s.wavelength*Wave.SCALE)
			verify(cos(phi)>.999999,"ruler lifted from two crests")
		var keep=lesson.wavelength_mark.duplicate()
		s.frozen=true
		s.tour.tick(s,3.)
		feed(t)
		verify(lesson.wavelength_mark==keep,"paused ruler")
		s.frozen=false
		s.tour.tick(s,.75)
		feed(t+.75)
		verify(lesson.wavelength_mark[0].distance_to(keep[0])<.0001,"lifted ruler anchored")
	# 低帧率、慢放或两者叠加时，事件跨帧发生。按真实波时钟检验提取点。
	for wave_dt in [.06,.025,.015]:
		var before=1.826
		s.tour.set_cue(s,"join")
		s.tour.tick(s,s.tour.TIMED["join"][0]*Bragg.LIFT_U-.036)
		feed(before)
		s.tour.tick(s,.1)
		feed(before+wave_dt)
		var alpha=deg_to_rad(s.dark.theta)
		var forward=Basis(Vector3.RIGHT,deg_to_rad(Bragg.TILT))*Vector3(cos(alpha),-sin(alpha),0.)
		var origin=Bragg.TOP-forward*Wave.ENTRY_LENGTH*g.PAIR_UNIT
		var captured_time=before+.36*wave_dt
		for p in lesson.wavelength_mark:
			var run=(p-origin).dot(forward)/g.PAIR_UNIT
			var phi=TAU*(run-Wave.SPEED*captured_time)/(s.wavelength*Wave.SCALE)
			verify(cos(phi)>.99999999,"ruler drift between frames")

func in_view(point:Vector3,aspect:float)->bool:
	var p=eye.to_local(point)
	var h=-p.z*tan(deg_to_rad(eye.fov)*.5)
	return -p.z>=eye.near and -p.z<=eye.far and absf(p.x)<=h*aspect and absf(p.y)<=h

func visible_label(tag:Label3D,aspect:float=1420./960.)->bool:
	# 无窗口时 Godot 会创建不同宽高比的占位窗口。用给定宽高比和垂直视角，
	# 检查每只眼睛能否读到完整文字及描边，而非只检查文字中心点。
	var pixels=tag.font.get_string_size(tag.text,HORIZONTAL_ALIGNMENT_LEFT,-1,tag.font_size)
	var extents=(pixels*.5+Vector2.ONE*tag.outline_size)*tag.pixel_size
	for x in [-extents.x,extents.x]:
		for y in [-extents.y,extents.y]:
			if not in_view(tag.to_global(Vector3(x,y,0.)),aspect):return false
	return true

func check_stereo():
	# 只模拟双眼几何，不能用于判断佩戴舒适度或真实头显的光学清晰度。
	var pose=eye.transform
	var fov=eye.fov
	var rig=host.observation
	var eyes=rig.eye_height
	host.is_xr=true
	rig.use_guide(0)
	eye.fov=78.
	for height in [1.15,1.4,1.6,1.8,2.05]:
		host.place(Travel.SITES[1],0.,height)
		for id in s.tour.PAIR+["explore_d","explore_wavelength"]:
			s.tour.set_cue(s,id)
			feed(.12 if id.begins_with("explore_") else 0.)
			for ipd in [-.033,.033]:
				eye.transform=Transform3D(Basis(),Travel.SITES[1]+Vector3(ipd,height,0.))
				for key in lesson._written:
					verify(visible_label(lesson._words[key],1.),"stereo label "+key+" at "+str(height))
				for p in lesson.label_targets:
					verify(in_view(lesson.to_global(p),1.),"stereo path annotation")
				for x in [-.5,.5]:
					for y in [-.5,.5]:
						var edge=g.SCREEN_DIMENSIONS[1]*Vector2(x,y)
						verify(in_view(host.detector_surface.to_global(Vector3(edge.x,edge.y,0.)),1.),"stereo graph edge")
				var center=lesson.to_global(lesson.grip_center)
				var ray=eye.global_position.direction_to(center)
				if id.begins_with("explore_"):
					verify(in_view(center,1.),"stereo grip")
					interactive()
				else:
					verify(lesson.handle_hit(eye.global_position,ray).is_empty(),"no editing in guided lesson")
	eye.transform=pose
	eye.fov=fov
	host.is_xr=false
	rig.use_guide(0)
	host.place(Travel.SITES[1],0.,eyes)

func check_drag():
	var rig=host.observation
	var origin=eye.global_position
	var aim=origin.direction_to(g.global_position)
	var before=g.global_transform
	var tag=lesson._words["LayerOne"]
	var text_at=tag.global_position
	var screen_at=host.detector_surface.global_position
	var capture=lesson.handle_hit(origin,origin.direction_to(lesson.to_global(lesson.grip_center)))
	verify(not capture.is_empty(),"parameter capture before movement")
	verify(not rig.grab("R",origin,aim),"model drag belongs to left hand")
	verify(rig.grab("L",origin,aim),"can drag complete model")
	var delta=before.basis.x*.174+before.basis.y*.105
	verify(rig.drag_to("L",origin,origin.direction_to(before.origin+delta))!=null,"drag model")
	verify(tag.global_position.distance_to(text_at+delta)<1e-5,"label follows drag")
	verify(host.detector_surface.global_position.distance_to(screen_at+delta)<1e-5,"screen follows drag")
	verify(lesson.handle_value(capture,origin,aim)==null,"stale parameter capture rejected")
	rig.release("L")
	interactive()
	verify(rig.reset_zoom(),"reset view")
	verify(g.global_transform.is_equal_approx(before),"reset restores baseline")
	verify(tag.global_position.distance_to(text_at)<1e-5,"reset restores label")
	verify(host.detector_surface.global_position.distance_to(screen_at)<1e-5,"reset restores screen")

func check_lesson_path():
	s=Preview.session()
	verify(Preview.prepare(s,"pair"),"prepare independent walkthrough")
	var observed=[s.peak.duplicate(true),s.dark.duplicate(true),s.snapshot.duplicate(true),s.spans.duplicate(true)]
	verify(s.tour.cue=="intro" and not s.tour.timed(),"arrival at a static introduction")
	verify(s.guide.allowed(s,"nextCue") and s.tour.act(s,"nextCue"),"read introduction")
	var terms=[["path_ready","bragg"],["space_ready","space_hold"],
		["lambda_ready","lambda_hold"],["angle_ready","angle_hold"]]
	for item in terms:
		verify(s.tour.cue==item[0],"entry "+item[0])
		var pre=[s.tour.cue,s.tour.clock,s.tour.u,s.d,s.wavelength,s.theta]
		var copy=s.tour.caption(s)
		s.advance_sweep(60.)
		verify(pre==[s.tour.cue,s.tour.clock,s.tour.u,s.d,s.wavelength,s.theta],"wait before "+item[0])
		verify(s.tour.action_label()=="开始播放" and s.guide.allowed(s,"nextCue") and s.tour.act(s,"nextCue"),"start "+item[0])
		for visit in 2:
			while s.tour.timed():
				verify(not s.guide.allowed(s,"screenSite") and not s.guide.allowed(s,"nextCue"),"cannot skip "+s.tour.cue)
				verify(not s.can_turn,"no handwheel during "+s.tour.cue)
				if s.tour.cue=="triangles":
					feed(0.)
					verify(s.theta==s.dark.theta and lesson.label_targets.size()==2,"retain both path segments")
				verify(s.tour.caption(s)==copy,"preserve text while playing "+s.tour.cue)
				s.advance_sweep(.37)
				feed(0.)
				var paused=[s.tour.cue,s.tour.clock,s.tour.u,s.d,s.wavelength,s.theta]
				s.frozen=true
				s.advance_sweep(7.)
				verify(paused==[s.tour.cue,s.tour.clock,s.tour.u,s.d,s.wavelength,s.theta],"pause "+s.tour.cue)
				s.frozen=false
				if s.tour.cue=="angle":
					s.advance_sweep(3.6-s.tour.elapsed)
					verify(is_equal_approx(s.theta,Optics.peak_angle(.2,.154)),"cross theoretical peak")
					s.advance_sweep(.999)
					feed(0.)
					verify(is_equal_approx(s.signal_value,100.) and lesson._words.Relation.text.contains("一级亮峰"),"one second of visible alignment")
				s.advance_sweep(s.tour.TIMED[s.tour.cue][0]-s.tour.elapsed)
			feed(0.)
			verify(s.tour.cue==item[1],"stop at "+item[1])
			var post=[s.tour.cue,s.tour.clock,s.tour.u,s.d,s.wavelength,s.theta]
			s.advance_sweep(20.)
			verify(post==[s.tour.cue,s.tour.clock,s.tour.u,s.d,s.wavelength,s.theta],"wait for confirmation "+item[1])
			verify(s.guide.allowed(s,"replaySweep"),"allow replay")
			if visit==0:
				verify(s.tour.act(s,"replaySweep"),"replay "+item[1])
				verify(s.tour.cue==s.tour.RESTART[item[1]],"replay start "+item[1])
		verify(observed==[s.peak,s.dark,s.snapshot,s.spans],"preserve readings at "+item[1])
		match item[1]:
			"bragg":
				verify(s.theta==s.peak.theta,"return to personal peak")
			"space_hold":
				verify(is_equal_approx(s.d,.200) and is_equal_approx(s.wavelength,.154),"spacing restored")
				verify(s.theta==s.peak.theta,"spacing never rotates the model")
			"lambda_hold":
				verify(is_equal_approx(s.d,.200) and is_equal_approx(s.wavelength,.168),"lambda only")
				verify(s.theta==s.peak.theta,"angle held through lambda")
			"angle_hold":
				verify(s.theta==27. and s.d==.2 and s.wavelength==.154,"full angle range")
		verify(s.guide.allowed(s,"nextCue") and s.tour.act(s,"nextCue"),"continue from "+item[1])
	verify(s.tour.cue=="return_lab" and not s.tour.timed() and not s.guide.allowed(s,"replaySweep"),"static laboratory reminder")
	s.advance_sweep(20.)
	verify(s.theta==s.dark.theta and absf(s.signal_value-s.dark.intensity)<1e-8,"restore personal conditions")
	verify(s.guide.allowed(s,"screenSite") and not s.guide.allowed(s,"nextCue"),"explicit entry to full crystal")

func check_limits():
	for key in ["explore_d","explore_wavelength"]:
		s.tour.set_cue(s,key)
		var track=Bragg.TRACKS[key.trim_prefix("explore_")]
		var var_name=key.trim_prefix("explore_")
		for preset in track[4]:
			s.d=.2
			s.wavelength=.154
			s.set(var_name,preset)
			for angle in [15.,18.713,22.6437,24.8346,27.]:
				s.theta=angle
				s.revision+=1
				feed(.8)
				validate_geometry()
				interactive()
				var origin=eye.global_position
				for ipd in [-.033,.033]:
					eye.global_position=origin+eye.global_basis.x*ipd
					for id in lesson._written:
						var tag=lesson._words[id]
						verify(visible_label(tag),"outside frustum "+id)
					var center=lesson.to_global(lesson.grip_center)
					for x in [-.065,0.,.065]:
						var aim=eye.global_position.direction_to(center+Vector3.RIGHT*x)
						verify(not lesson.handle_hit(eye.global_position,aim).is_empty(),"handle tolerance")
				eye.global_position=origin
				if angle in [15.,27.] and preset==track[3]:await shot(key+str(int(angle)))

func run():
	render=DisplayServer.get_name()!="headless"
	if OS.get_cmdline_user_args().size():target_dir=OS.get_cmdline_user_args()[0]
	if target_dir=="" or not DirAccess.dir_exists_absolute(target_dir):render=false
	root.msaa_3d=Viewport.MSAA_2X
	host=preload("res://scenes/World.tscn").instantiate()
	root.add_child(host)
	host.build(false)
	g=host.observation.guided
	lesson=g.bragg
	eye=Camera3D.new()
	eye.fov=52.
	root.add_child(eye)
	eye.current=true
	await process_frame
	if not Preview.prepare(s,"pair"):
		printerr("无法准备第三步")
		quit(3)
		return
	eye.position=Travel.SITES[1]+Vector3.UP*1.54
	eye.look_at(eye.position+Basis(Vector3.UP,deg_to_rad(8.))*Vector3.FORWARD*2.1-Vector3.UP*.065)
	host.place(Travel.SITES[1])
	var baseline=[s.peak.duplicate(),s.dark.duplicate()]
	for id in s.tour.PAIR+["explore_d","explore_wavelength"]:
		s.tour.set_cue(s,id)
		if id=="explore_d":s.d=.222
		if id=="explore_wavelength":
			s.d=.2
			s.wavelength=.151
		var previous:float=s.d if id.begins_with("space") else s.wavelength if id=="lambda" else s.theta
		for i in 26:
			if s.tour.timed():s.tour.tick(s,s.tour.TIMED[id][0]/27.)
			feed(0. if not id.begins_with("explore_") else .8)
			validate_geometry()
			if id.begins_with("space"):
				verify(s.theta==s.peak.theta and s.wavelength==Optics.LAMBDA,"change spacing only "+id)
				if id=="space_peak":verify(s.d==.24,"hold maximum separation")
				if id=="space":verify(s.d>previous,"increasing spacing")
				if id=="space_back":verify(s.d<previous,"decreasing spacing")
				previous=s.d
			elif id=="lambda":
				verify(s.wavelength>previous and s.theta==s.peak.theta and s.d==.20,"lengthen wave only")
				verify(host.detector.clock==0. and absf(host.detector.instants.a-cos(TAU*Wave.REFERENCE_DISTANCE/(s.wavelength*Wave.SCALE)))<1.e-7,"phase fixed at source and synchronized at screen")
				previous=s.wavelength
			elif id=="angle":
				verify(s.theta>=previous and s.wavelength==.154 and s.d==.2,"monotonic angle only "+id)
				previous=s.theta
			if i==16 or (id=="join" and i in [3,10,24]):await shot(id if i==16 else id+str(i))
			if not s.tour.timed():
				await shot(id)
				break
		if id.begins_with("explore_"):
			interactive()
			var ray=eye.global_position.direction_to(g.global_position)
			for fac in [.5,2.,2.]:
				host.observation.zoom_at(eye.global_position,ray,fac)
				interactive()
			host.observation.reset_zoom()
			check_drag()
	check_lift()
	await check_limits()
	check_stereo()
	verify(s.peak==baseline[0] and s.dark==baseline[1],"measurements preserved")
	check_lesson_path()
	# 主实验和探索过程中更换显示模式，旧的十六层实例必须被完全替换。
	s.tour.set_cue(s,"return_lab")
	feed(1.)
	verify(s.begin_sweep(),"enter full crystal")
	feed(1.5)
	verify(g.mode==2 and g.paths.size()==16 and not lesson.visible,"whole crystal")
	s=Preview.session()
	verify(Preview.prepare(s,"pair"),"new session")
	feed(2.)
	validate_geometry()
	var begin=Time.get_ticks_usec()
	for i in 320:
		s.theta=lerpf(15.,27.,i/319.)
		s.revision+=1
		lesson.update_fields(s,i*.015)
	var ms=(Time.get_ticks_usec()-begin)/320000.
	print("Bragg frame: ",ms," ms/update")
	if render:
		print("Projected lower plate margin: ",minimum_margin," m")
		verify(is_finite(minimum_margin) and minimum_margin>.008,"lower crystal overlaps screen")
	if target_dir!="" and DirAccess.dir_exists_absolute(target_dir):
		var file=FileAccess.open(target_dir.path_join("图形.json" if render else "数值.json"),FileAccess.WRITE)
		if file:
			file.store_string(JSON.stringify({"render":render,"checks":checks,"errors":problems,"frames":frames,
				"update_ms":ms,"projected_margin_m":minimum_margin if render else null},"\t"))
			file.close()
	print("Bragg checks ",checks," failures ",problems.size())
	quit(0 if problems.is_empty() else 1)

