extends SceneTree
## 分离主实验与自由观察，覆盖 3D 路径、场的相位、头显命中和模型复位。
const Lab=preload("res://experiment/Lab.gd")
const Travel=preload("res://interaction/Locomotion.gd")
const Wave=preload("res://physics/WaveFrame.gd")
const Optics=preload("res://physics/diffraction.gd")
var host
var s=Lab.new()
var eye:Camera3D
var g
var rig
var checks:=0
var failures:=[]
var out_dir:=""
var render:=false
func _init():call_deferred("run")

func check(ok,why):
	checks+=1
	if not ok:
		failures.append(why)
		if failures.size()<10:printerr(why)

func setup_state(site:int,step:String,theta:float):
	s.stage="micro"
	s.guide.active=true
	s.guide.step=step
	# 此组刻意覆盖第一幕末尾的截面屏与两条实景光路。第二幕无前屏，另测 16 条俯视光路。
	s.tour.cue="aligned" if step=="sweep" else "intro" if step=="path" else step
	s.point=site
	s.theta=theta
	s.lesson="pair" if site==1 else "chain"
	s.k=2 if site==1 else 16
	s.revision+=1
	eye.position=Travel.SITES[site]+Vector3.UP*1.6
	host.place(Travel.SITES[site])
	host.refresh(s,1.5)

func check_paths(site:int):
	check(g.visible and host.detector_surface.visible and not host.optical_model.visible and not host.lesson3d.visible,"one model")
	check(not g.overhead.is_visible_in_tree(),"overhead hidden in first-person or Bragg view")
	check(g.paths.size()==s.k,"one physical path per layer")
	if site==1:
		check(g.rays.is_visible_in_tree() and g.rays.multimesh.visible_instance_count==4 and not g.crest.visible,"only two Bragg rays")
	else:
		check(g.crest.is_visible_in_tree() and g.crest.active_layers==[1,0],"two full-scale paths, 16 physical contributions")
		for bank in [g.rays,g.sheet,g.dots,g.atoms]:check(not bank.visible,"removed miniature geometry")
		check(g.crest.global_position.is_equal_approx(eye.position),"reference crest at calibrated eye")
	check(host.detector_view.size==g.PIXELS[site],"screen resolution")
	check(host.detector.guided_mode==site and host.detector.row_phases.size()==s.k,"matching graph and model")
	check(absf(host.detector.meter_fraction-s.signal_value*.01)<.00001,"photometer")
	if site==2:
		var j=g.crest.journey
		var x=0.
		var y=0.
		var base=g.paths[1]
		var beam=base.point.direction_to(base.finish)
		var inc=base.start.direction_to(base.point)
		for i in 16:
			var p=g.paths[i]
			var phi=(p.start.distance_to(p.point)+p.point.distance_to(p.finish)-2.*j.LEG)*TAU/j.period
			var expected=(i-1)*Optics.phase(s.theta,s.d,s.wavelength)
			check(absf(wrapf(phi-expected,-PI,PI))<.00006,"entry + exit phase")
			check(absf(host.detector.row_phases[i]-expected)<.000002,"screen and scene use layer 2")
			check(inc.dot(p.start.direction_to(p.point))>.99999 and beam.dot(p.point.direction_to(p.finish))>.99999,"parallel rays")
			check(absf((p.finish-base.finish).dot(beam))<.00001 and absf((p.start-base.start).dot(inc))<.00001,"common input and output fronts")
			check(g.to_global(p.point).distance_to(g.crest.to_global(g.crest.sources[i]))<.00001,"actual scatter point")
			check(absf(p.point.distance_to(base.point)-absi(i-1)*s.d*j.SCALE)<.00001,"lattice separation")
			x+=cos(phi)
			y+=sin(phi)
		check((g.global_basis*beam).normalized().dot(Vector3.FORWARD)>.9999,"beam parallel to viewing axis")
		check(absf(100.*(x*x+y*y)/256.-s.signal_value)<.001,"detector from independent geometry")
		check(absf(sqrt(x*x+y*y)-g.crest.all_residual)<.00012,"16-layer residual")
		return
	var length=g.PAIR_UNIT
	var base=g.paths[0]
	var incoming=(base.point-base.start).normalized()
	var outgoing=(base.finish-base.point).normalized()
	var delta=Optics.path_difference(s.theta,s.d)
	var sum=Vector2.ZERO
	var rel=Wave.measure(s,1.5,Wave.REFERENCE_DISTANCE)
	var joint=g.trace_material.get_shader_parameter("joint_axis")
	var sizes=g.trace_material.get_shader_parameter("joint_size")
	for i in g.paths.size():
		var path=g.paths[i]
		var leg1=(path.point-path.start)
		var leg2=(path.finish-path.point)
		check(incoming.dot(leg1.normalized())>.99999,"parallel input")
		check(outgoing.dot(leg2.normalized())>.99999,"parallel output")
		check(absf(leg1.length()/length-Wave.ENTRY_LENGTH-.5*i*delta*Wave.SCALE)<.00002,"input distance")
		check(absf(leg2.length()/length-Wave.EXIT_LENGTH-.5*i*delta*Wave.SCALE)<.00002,"output distance")
		check(absf((path.point-base.point).length()/length-i*s.d*Wave.SCALE)<.00002,"spacing")
		check(absf((path.finish-base.finish).dot(outgoing))<.00001,"common exit")
		check(absf((path.start-base.start).dot(incoming))<.00001,"common entry")
		check((path.finish-path.point).length()>.01,"ray length")
		# 无渲染后端的空 MultiMesh 无法回读显卡实例数据，此时从实际端点重建光程。
		var params=g.rays.multimesh.get_instance_custom_data(i*2+1) if render and site==1 else Color(leg1.length()/length,leg2.length()/length,0)
		if render and site==1:
			var before=g.rays.multimesh.get_instance_custom_data(i*2)
			var in_pose=g.rays.multimesh.get_instance_transform(i*2)
			var out_pose=g.rays.multimesh.get_instance_transform(i*2+1)
			check(absf(before.r+before.g-params.r)<.00001,"no phase step")
			for turn in 8:
				var phase_at_joint=TAU*((before.r+before.g)/(s.wavelength*Wave.SCALE)-turn/8.)
				var dy=sizes.x*cos(phase_at_joint)
				var n=Vector2(sizes.x*sin(phase_at_joint)*TAU/(s.wavelength*Wave.SCALE),length).normalized()
				for j in g.SIDES:
					var radial=cos(TAU*j/g.SIDES)*sizes.y
					var depth=sin(TAU*j/g.SIDES)*sizes.y
					var v=n*radial+Vector2(0.,dy)
					var in_cap=Vector3(before.g*length+joint.y*v.x+joint.x*v.y,joint.y*v.y-joint.x*v.x,depth)
					var out_cap=Vector3(joint.y*v.x-joint.x*v.y,joint.y*v.y+joint.x*v.x,depth)
					check((in_pose*in_cap).distance_to(out_pose*out_cap)<.00001,"wave ring continuity")
		var phase=(params.r+params.g-Wave.REFERENCE_DISTANCE)*TAU/(Wave.SCALE*s.wavelength)
		check(absf(wrapf(phase-rel.relative*i,-PI,PI))<.0001,"field phase")
		check(absf(wrapf(phase+rel.phase-host.detector.row_phases[i],-PI,PI))<.0001,"3D field and graph agree")
		sum+=Vector2(cos(phase),sin(phase))
		check(absf(incoming.cross(outgoing).normalized().dot(Vector3.BACK)-cos(deg_to_rad(15.)))<.0001,"tilt preserves section and 3D depth")
	check(absf(sum.length()-rel.pair_amp)<.0001,"pair signal")

func controls():
	var origin=eye.position
	var ray=(g.global_position-origin).normalized()
	var p=rig.hit(origin,ray)
	check(p!=null,"hit")
	if p==null:return
	var old=g.global_transform
	var screen=host.detector_surface.global_transform
	var wheel=host.micro_axis.global_transform
	var station=g.crest.global_transform
	var at=g.to_local(p)
	var reading=s.reading()
	for scale in [2.,3.,.15,.5,1.5,2.]:
		var f=rig.factor
		rig.zoom_at(origin,ray,scale)
		check(is_equal_approx(rig.factor,clampf(f*scale,.5,4.)),"zoom limit")
		check(g.to_global(at).distance_to(p)<.0001,"fixed zoom anchor")
		if g.mode==2:check(g.crest.global_transform.is_equal_approx(station),"left waves independent of screen zoom")
	check(not rig.grab("R",origin,ray),"right trigger unaffected")
	check(rig.grab("L",origin,ray),"left grab")
	check(rig.drag_to("R",origin,ray)==null,"drag ownership")
	var shift=Vector3(.12,.08,0)
	var moved=rig.drag_to("L",origin,(p+shift-origin).normalized())
	check(moved!=null and g.to_global(at).distance_to(moved)<.0001,"drag retains anchor")
	check(not rig.zoom_at(origin,ray,2.),"mutual exclusion")
	rig.release("L")
	check(rig.holder=="","release")
	check(host.detector_surface.global_transform!=screen,"screen moved")
	var shifted=g.to_local(host.detector_surface.global_position)
	check(shifted.distance_to(g.graph_offset())<.0001,"attached screen")
	check(rig.reset_zoom(),"reset")
	check(old==g.global_transform and screen==host.detector_surface.global_transform,"exact pose reset")
	check(wheel==host.micro_axis.global_transform and reading==s.reading(),"fixed controls and data")
	check(rig.hit(origin,Vector3.UP)==null and not rig.zoom_center(INF),"invalid ray")
	if g.mode==2:
		check(g.crest.global_transform.is_equal_approx(station),"station retained")
		for x in [-1.,0.,1.]:
			for y in [-.5,0.,.5]:
				var aim=g.to_global(Vector3(x,y,0))
				var found=rig.hit(origin,(aim-origin).normalized())
				check(found!=null and aim.distance_to(found)<.0002,"front chart selectable")
		check(rig.hit(origin,Vector3.LEFT)==null,"turning left cannot drag the reference frame")

func overhead_controls():
	var before=s.reading()
	var station=eye.global_transform
	var board=host.detector_surface
	s.tour.cue="turn_hold"
	s.peak={"theta":22.64211576533334}
	s.dark=s.reading()
	s.revision+=1
	host.refresh(s,1.5)
	var model=g.overhead
	var base=model.global_transform
	check(not board.is_visible_in_tree() and model.is_visible_in_tree() and not g.crest.is_visible_in_tree(),"standalone overhead at dark angle")
	var origin=eye.global_position
	var center=base.origin
	var ray=origin.direction_to(center)
	var points=model.peaks.duplicate()
	for item in [model.peaks,model.sources,model.starts]:
		check(item.size()==16,"complete overhead projection")
		for p in item:
			var target=model.to_global(p)
			check(rig.hit(origin,origin.direction_to(target))!=null,"all incoming, outgoing and scattering points selectable")
	for x in [-.365,.365]:
		for y in [-.36,.36]:
			var local=Vector3(x*model.SIZE.x,y*model.SIZE.y,0.)
			var aimed=model.to_global(local)
			var direction=origin.direction_to(aimed)
			var picked=rig.hit(origin,direction)
			check(picked!=null and aimed.distance_to(picked)<.0002,"overhead anchor")
			check(rig.zoom_at(origin,direction,4.) and model.to_global(local).distance_to(aimed)<.0003,"zoom in around chosen point")
			check(rig.zoom_at(origin,direction,.1) and rig.factor==.5 and model.to_global(local).distance_to(aimed)<.0003,"zoom out around same point")
			check(rig.reset_zoom() and base.is_equal_approx(model.global_transform),"reset overhead pose")
	check(not rig.grab("R",origin,ray) and rig.grab("L",origin,ray),"only left controller grabs overhead")
	var delta=Vector3(-.14,.085,0.)
	check(rig.drag_to("R",origin,ray)==null and not rig.zoom_at(origin,ray,2.),"drag owner and zoom mutex")
	check(rig.drag_to("L",origin,origin.direction_to(center+delta))!=null and model.global_position.distance_to(center+delta)<.0002,"drag standalone model")
	check(rig.reset_zoom() and not rig.holder and base.is_equal_approx(model.global_transform),"reset releases model")
	check(points==model.peaks and before==s.reading() and station==eye.global_transform and not board.visible,"view operations do not change phase or camera")
	check(rig.zoom_center(2.) and rig.grab("L",origin,ray),"prepare mode change with pending input")
	s.tour.cue="look_ready"
	s.revision+=1
	host.refresh(s,2.)
	check(not rig.holder and rig.factor==1. and not model.is_visible_in_tree() and g.crest.is_visible_in_tree() and board.visible,"release, recenter, and restore first-person screen")
	check(s.reading()==before,"dark angle preserved when leaving overhead")

func check_clearance():
	# 对比双眼到光屏的视线和粗调轮的圆柱包围体，整个金色波形、光柱和数字均需可见。
	var camera_default=eye.position
	var original=host.detector_surface.global_transform
	for height in [1.15,1.35,1.4,1.5,1.6,1.75,1.85,2.05]:
		host.place(Travel.SITES[2],0.,height)
		var calibrated=host.detector_surface.global_transform
		check(absf(host.micro_axis.global_position.y-(height-.54+host.Config.TABLE_LIFT))<.0001,"wheel height")
		var overlap=0
		var missed=0
		for shift in [-.18,0.,.18]:
			for ipd in [-.033,.033]:
				eye.position=Travel.SITES[2]+Vector3(shift+ipd,height,0.)
				for col in 21:
					var edge=host.detector_surface.to_global(Vector3(1.47*(col/20.-.5),-.392,0.))
					if not eye.is_position_in_frustum(edge):missed+=1
					for wheel in [host.micro_axis,host.micro_fine_axis]:
						var p=wheel.to_local(eye.position)
						var q=wheel.to_local(edge)
						var radius=.195 if wheel==host.micro_axis else .075
						for z in [-.088,0.,.024]:
							var pt=Plane(Vector3.BACK,z).intersects_segment(p,q)
							if pt!=null and Vector2(pt.x,pt.y).length()<radius:
								overlap+=1
								break
		print("height ",height," screen edge, wheel overlap ",overlap," omitted ",missed)
		check(missed==0,"screen in view")
		check(overlap==0,"wheel clear at "+str(height))
		check(host.detector_surface.global_transform==calibrated,"screen fixed during head motion")
	eye.position=camera_default
	host.place(Travel.SITES[2])
	check(host.detector_surface.global_transform.is_equal_approx(original),"recalibration")

func check_panel():
	# 只替换布局标志，不向 OpenXR 请求设备。复用实际屏壳、立柱和支架的分段遮挡判断。
	var board=preload("res://interaction/MovableBoard.gd").new()
	root.add_child(board)
	board.build(host)
	var plane=PlaneMesh.new()
	plane.size=host.Config.PANEL_SIZE
	plane.orientation=PlaneMesh.FACE_Z
	var panel=host.obj(root,Vector3.ZERO,plane,StandardMaterial3D.new())
	board.attach_console(panel)
	board.show_console_stand(true)
	host.is_xr=true
	for site in [1,2]:
		setup_state(site,"path" if site==1 else "restore",24.13136777608403)
		for j in 3:
			host.console_tick=Time.get_ticks_msec()-110
			host.refresh(s,1.5)
		check(host.micro_axis.visible==(site==2),"wheels only during angle adjustment")
		var targets=[]
		for i in 21:
			for signum in [-1.,1.]:
				var corner=.5*g.SCREEN_DIMENSIONS[g.mode]
				targets.append(host.detector_surface.to_global(Vector3(corner.x*signum,corner.y*(i/10.-1.),0.)))
				targets.append(host.detector_surface.to_global(Vector3(corner.x*(i/10.-1.),corner.y*signum,0.)))
		for path in g.paths:
			for field in ["start","point","finish"]:targets.append(g.to_global(path[field]))
		for label in g.labels:
			if not label.is_visible_in_tree():continue
			targets.append(label.global_position)
			var px=label.font.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.font_size)
			var bounds=(.5*px+Vector2.ONE*label.outline_size)*label.pixel_size
			for x in [-bounds.x,bounds.x]:
				for y in [-bounds.y,bounds.y]:targets.append(label.to_global(Vector3(x,y,0.)))
		for reach in [.84,1.,1.22]:
			for tilt in [-.35,0.,.44]:
				board.dock_console(Transform3D(Basis(),Travel.SITES[site]),true,1.60,reach,tilt,false,site==2)
				var covered=[0,0,0]
				for i in 3:
					for ipd in [-.033,.033]:
						var origin=eye.position+Vector3.RIGHT*((i-1)*.18+ipd)
						for target in targets:
							if board.right_stand.blocks(origin,target):
								covered[i]+=1
								if covered[i]==1:printerr("covered at ",g.to_local(target)," index ",targets.find(target)," from ",origin)
				print("site ",site," reach ",reach," tilt ",tilt," blocked ",covered)
				check(covered==[0,0,0],"panel obscures target")
		board.dock_console(Transform3D(Basis(),Travel.SITES[site]),true,1.60,1.,0.,false,site==2)
		await shot("panel"+str(site))
		if site==2:
			setup_state(2,"sweep",24.13136777608403)
			var baseline=g.crest.global_transform
			for corner in [Vector3.ZERO,Vector3(-.98,-.51,0.),Vector3(.98,.51,0.)]:
				var anchor=g.to_global(corner)
				check(rig.zoom_at(eye.position,eye.position.direction_to(anchor),4.),"zoom front corner")
				check(g.crest.global_transform.is_equal_approx(baseline),"zoom keeps second crest")
				check(g.to_global(corner).distance_to(anchor)<.0001,"retained point")
				check(absf((eye.position-g.global_position).dot(g.global_basis.z.normalized())-2.55)<.0001,"screen depth independent of zoom")
				rig.reset_zoom()
			check_zoom_depth()
	host.is_xr=false
	panel.queue_free()
	board.queue_free()

func check_zoom_depth():
	var base=g.global_transform
	var normal=base.basis.z
	var start=eye.position
	var screen=host.detector_surface.global_transform
	var ray=start.direction_to(g.global_position)
	# 模拟读入旧版超出边界的布局，在同一射线上夹住屏幕纵深。正常缩放不会改变深度。
	for depth in [rig.NEAR_SCREEN-.18,rig.FAR_SCREEN+.18]:
		g.global_transform=base
		g.global_position+=normal*(2.55-depth)
		g.align_screen()
		ray=start.direction_to(g.to_global(Vector3(.48,-.20,0)))
		var at=g.to_local(rig.hit(start,ray))
		check(rig.zoom_at(start,ray,3.),"clamp invalid depth")
		check(is_equal_approx(normal.dot(start-g.global_position),clampf(depth,rig.NEAR_SCREEN,rig.FAR_SCREEN)),"recover safe depth")
		check(start.direction_to(g.to_global(at)).dot(ray)>.99999,"same anchor when clamped")
		rig.reset_zoom()
	ray=start.direction_to(g.global_position)
	rig.zoom_at(start,ray,4.)
	check(rig.grab("L",start,ray),"grab maximum zoom")
	var point=g.global_position+base.basis.y*2.38
	check(rig.drag_to("L",start,start.direction_to(point))!=null,"drag maximum zoom")
	check(is_equal_approx(normal.dot(start-g.global_position),2.55),"no depth drift on drag")
	check(rig.reset_zoom() and rig.holder=="" and g.global_transform==base and host.detector_surface.global_transform==screen,"full scene restored")

func shot(label):
	if not render:return
	for i in 5:await process_frame
	await RenderingServer.frame_post_draw
	var im=root.get_texture().get_image()
	check(im.save_png(out_dir.path_join(label+".png"))==OK,"capture")
	im.resize(960,roundi(im.get_height()*960./im.get_width()),Image.INTERPOLATE_LANCZOS)
	im.save_jpg(out_dir.path_join(label+".jpg"),.96)

func run():
	render=DisplayServer.get_name()!="headless"
	if OS.get_cmdline_user_args().size():out_dir=OS.get_cmdline_user_args()[0]
	root.msaa_3d=Viewport.MSAA_2X
	host=preload("res://scenes/World.tscn").instantiate()
	root.add_child(host)
	host.build(false)
	rig=host.observation
	g=rig.guided
	eye=Camera3D.new()
	eye.fov=68.
	root.add_child(eye)
	eye.current=true
	await process_frame
	s.safety.prepare_example()
	setup_state(1,"path",24.13136777608403)
	check_paths(1)
	controls()
	await shot("path")
	for angle in [15.,22.647063630687647,24.13136777608403,27.]:
		setup_state(2,"sweep",angle)
		check_paths(2)
		controls()
		if angle>22. and angle<25.:await shot("array"+str(roundi(angle)))
	setup_state(2,"sweep",24.13136777608403)
	overhead_controls()
	setup_state(2,"restore",24.13136777608403)
	for j in 5:host.refresh(s,1.5+j*.01)
	await shot("restore")
	check_clearance()
	eye.position.y=1.35
	host.place(Travel.SITES[2],0.,1.35)
	await shot("low")
	eye.position.y=1.6
	host.place(Travel.SITES[2])
	rig.zoom_at(eye.position,eye.position.direction_to(g.global_position),4.)
	await shot("zoom")
	rig.reset_zoom()
	var begin=Time.get_ticks_usec()
	for j in 180:
		s.theta=lerpf(22.64,24.14,j/180.)
		s.revision+=1
		host.refresh(s,2.+j*.01)
	print("CPU refresh, angle changes, ms/frame ",(Time.get_ticks_usec()-begin)/180000.)
	await check_panel()
	s.stage="inside_task"
	s.guide.step="task"
	s.revision+=1
	host.refresh(s,1.5)
	check(not g.visible and host.optical_model.visible and host.lesson3d.visible and host.detector_surface.transform==host.main_screen_pose,"return to exploration")
	check(host.detector_view.size==g.PIXELS[0],"restore screen dimensions")
	print("Optical scene checks ",checks," failures ",failures.size())
	quit(0 if failures.is_empty() else 1)
