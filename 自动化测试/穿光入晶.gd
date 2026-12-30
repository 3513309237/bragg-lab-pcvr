extends SceneTree
## 测试实际三维过场的运动、光程、样品姿态和终态。不驱动真实头盔或串流。
const Lab=preload("res://experiment/Lab.gd")
const Config=preload("res://config/Tuning.gd")
var host
var ride
var s=Lab.new()
var cam:Camera3D
var render=false
var out=""
var checks=0
var failures=[]
var samples=[]
var start
var peak_speed=0.
var worst_gap=0.
var orientation=Basis(Vector3.UP,.48)*Basis(Vector3.RIGHT,.13)
func _init():call_deferred("run")
func check(ok,msg):
	checks+=1
	if not ok and failures.size()<40:
		failures.append(msg)
		printerr(msg)
func shot(tag):
	if not render:return
	for j in 4:await process_frame
	await RenderingServer.frame_post_draw
	var image=root.get_texture().get_image()
	check(image.save_png(out.path_join(tag+".png"))==OK,"输出 "+tag)
	image.resize(670,603,Image.INTERPOLATE_LANCZOS)
	image.save_jpg(out.path_join(tag+".jpg"),.97)
	var bright=0
	var total=0
	var avg=0.
	for y in range(0,image.get_height(),4):
		for x in range(0,image.get_width(),4):
			var b=image.get_pixel(x,y).get_luminance()
			avg+=b
			total+=1
			if b>.95:bright+=1
	samples.append({"name":tag,"mean_luma":avg/total,"white_ratio":float(bright)/total})
	if ride.visible:check(float(bright)/total<.025,"光束不过曝")
func setup(fly):
	s.reset()
	s.safety.prepare_example()
	s.stage="bench"
	s.theta=22.64
	s.peak=s.reading().duplicate(true)
	s.theta=24.15
	s.dark=s.reading().duplicate(true)
	s.revision+=1
	check(s.enter(fly),"进入过场")
	host.laboratory.set_cutaway(true)
	host.refresh(s,0.)
func frame(seconds):
	var u=clampf(seconds/Config.TRANSITION_SECONDS,0.,1.)
	host.flight_scene(s,u)
	if u<ride.START:
		var focus=host.spot.global_position
		var t=smoothstep(0.,ride.START,u)
		cam.position=start.lerp(focus+Vector3(.03,.128,.39),t)+Vector3.UP*.135*sin(PI*t)
		cam.look_at(focus)
	else:
		cam.position=Vector3(0,1.52,host.crossing_at(s,u))
		cam.rotation=Vector3.ZERO
	host.refresh(s,0.)
func endpoint(mode):
	setup(mode!="fade")
	var tag=s.snapshot.duplicate(true)
	var poses=[]
	for time in ([0.,.12,.17,.19,.27,.41,.5,.82,.94,1.] if mode=="full" else [.05,.22,.38] if mode=="skip" else [.03,.49,.98]):
		host.flight_scene(s,time)
		if mode=="fade":check(not host.flight.visible and not host.pulse.visible,"舒适模式不产生飞行")
		elif time>=ride.START:host.crossing_at(s,time)
		host.refresh(s,0.)
		poses.append(cam.global_transform)
	s.arrive()
	host.place(Vector3.ZERO)
	host.refresh(s,0.)
	check(not host.flight.visible and not ride.lab_plate.visible and not ride.pulse.visible and not host.pulse.visible,"收尾清理")
	check(s.point==0 and s.stage=="micro" and s.snapshot==tag,"到达入场位并保留原始暗点")
	return [s.snapshot,s.reading(),s.point,s.stage,s.k,s.time_cursor,host.micro_axis.global_transform,host.optical_model.global_transform,host.detector_surface.global_transform,host.observation.factor]
func study(theta,spacing,wavelength):
	s.theta=theta
	s.d=spacing
	s.wavelength=wavelength
	var dt=1./90.
	var previous=INF
	var prev_speed=0.
	var state=s.reading()
	cam.basis=orientation
	var initial=cam.global_transform
	var plane_spacing=s.d*10.
	var crossed=0
	for j in range(81,541):
		var u=j/540.
		host.flight_scene(s,u)
		var z=host.crossing_at(s,u)
		var normal=host.crossing.basis.x
		check(absf(normal.dot(Vector3.FORWARD)-sin(deg_to_rad(s.theta)))<.00001,"入射角")
		check(cam.global_transform==initial,"头部姿态不受过场节点驱动")
		check(state==s.reading(),"使用实测参数不改读数")
		check(absf(host.flight_sheets[1].position.x-host.flight_sheets[0].position.x-plane_spacing)<.00001,"层间距")
		check(z<=previous+1e-8,"运动无回跳")
		if is_finite(previous):
			var speed=(previous-z)/dt
			peak_speed=maxf(peak_speed,speed)
			check(absf(speed-prev_speed)<.38,"无速度突变")
			prev_speed=speed
		if previous>0. and z<=0.:crossed+=1
		if ride.frame.visible:
			for k in range(1,ride.beacons.size()):
				var gap=ride.beacons[k].position.z-ride.beacons[k-1].position.z
				worst_gap=maxf(worst_gap,absf(gap-wavelength*10.))
				check(absf(gap-wavelength*10.)<.00001,"波面间距")
			check(absf(ride.shell.material_override.get_shader_parameter("travelled")-ride.travelled)<1e-6,"共用波钟")
		if u>=ride.END:check(absf(normal.dot(Vector3(0.,0.,z))-plane_spacing*.5)<.00001,"停在两层正中")
		previous=z
	check(crossed==1,"仅穿过第一层")
	check(prev_speed<.0001,"末速度为零")
	var a=host.crossing_at(s,.44)
	var first=ride.beacons[1].global_transform
	var seed_time=ride.seeds.material_override.get_shader_parameter("travelled")
	for i in 100:
		check(host.crossing_at(s,.44)==a and first==ride.beacons[1].global_transform and seed_time==ride.seeds.material_override.get_shader_parameter("travelled"),"过场时钟暂停")
func run():
	out=OS.get_cmdline_user_args()[0].path_join("穿光入晶")
	DirAccess.make_dir_recursive_absolute(out)
	render=DisplayServer.get_name()!="headless"
	root.msaa_3d=Viewport.MSAA_2X
	host=preload("res://scenes/World.tscn").instantiate()
	root.add_child(host)
	host.build(false)
	ride=host.flight
	cam=Camera3D.new()
	cam.fov=69.
	cam.near=.025
	cam.far=95.
	root.add_child(cam)
	cam.current=true
	start=Vector3(.08,1.6,.1)
	check(Config.TRANSITION_SECONDS==6.,"默认六秒")
	setup(true)
	for index in 3:
		ride.qlevel=index
		study([24.15,15.,27.][index],[.2,.24,.2][index],[.154,.135,.168][index])
	ride.qlevel=1
	setup(true)
	for sec in [.0,.50,.72,1.18,1.53,2.,2.7,3.28,3.71,4.13,4.53,4.9,5.28,5.63]:
		frame(sec)
		await shot("%04dms"%roundi(sec*1000.))
	frame(2.7)
	cam.rotation.y=.99
	await shot("侧面波前")
	var all=endpoint("full")
	check(all==endpoint("fade"),"舒适模式终态")
	check(all==endpoint("skip"),"跳过终态")
	var data={"status":"simulated","checks":checks,"failed":failures,"seconds":Config.TRANSITION_SECONDS,"worst_spacing_error_mm":1000.*worst_gap,"peak_speed_m_s":peak_speed,"samples":samples}
	print(JSON.stringify(data))
	FileAccess.open(out.path_join("穿梭验收.json"),FileAccess.WRITE).store_string(JSON.stringify(data,"  "))
	host.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
