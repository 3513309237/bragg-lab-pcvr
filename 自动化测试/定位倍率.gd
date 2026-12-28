extends SceneTree
const Lab=preload("res://experiment/Lab.gd")
const Anchor=preload("res://interaction/SpatialAnchor.gd")
const Cal=preload("res://interaction/ControllerCalibration.gd")
var failures=[]
var checks=0
func check(ok,n):
	checks+=1
	if not ok:failures.append(n)
func _init():call_deferred("run")
func run():
	var out=OS.get_cmdline_user_args()[0]
	var g=preload("res://main.tscn").instantiate()
	root.add_child(g)
	await process_frame
	check(g.panel.menu=="orientation","front required")
	g.action("confirmFront")
	g.action("acceptSafety")
	check(g.lab.safety.prepare_example(),"test cabinet")
	g.sync()
	check(g.lab.guide.step=="peak","replay enabled")
	var previous_state=g.lab.reading()
	g.lab.stage="micro"
	g.lab.point=1
	g.sync()
	for destination in [0,2,3,4]:
		g.visit_site(destination)
		check(g.lab.point==1 and g.lab.reading()==previous_state,"guided view fixed "+str(destination))
	g.lab.point=0
	g.lab.stage="bench"
	g.sync()
	var a=Anchor.new()
	for i in range(-175,180,5):
		var head=Transform3D(Basis.from_euler(Vector3(.26,deg_to_rad(i),.12)),Vector3(.18,1.74,.36))
		check(a.confirm(head),"valid pitch")
		var tr=a.origin_for(Vector3.ZERO,.071,head.origin)*head
		check(tr.origin.distance_to(Vector3(0,1.811,0))<.00001 and absf(Anchor.yaw_of(tr))<.00001,"alignment")
		var before=a.reference
		a.system_change()
		check(before==a.reference,"no double alignment")
	var c=Cal.new()
	c.persist=false
	c.change("hand_add0")
	check(c.local_pose("L")==Transform3D.IDENTITY and c.local_pose("R")!=Transform3D.IDENTITY,"visual separation")
	var applied=0
	var files=0
	var site_changes=0
	var sessions=FileAccess.open(get_script().resource_path.get_base_dir().path_join("定位序列.json"),FileAccess.READ)
	var data=JSON.parse_string(sessions.get_as_text())
	var base=g.instrument.axis.global_transform
	var max_mm=0.
	var max_deg=0.
	var controls=[g.instrument.stand,g.instrument.fine_axis,g.instrument.axis]
	for sequence in data:
		files+=1
		for e in sequence:
			var previous=g.recall_frame
			var fixed=controls.map(func(o):return o.global_transform)
			var orientation=g.anchor.generation
			g.camera.rotation.y=deg_to_rad(sin(applied*2.6)*75.)
			match str(e[0]):
				"height":g.action("height")
				"move":
					var origin=g.lab.point
					var saved=g.lab.reading()
					var destination=clampi(int(e[1]),0,4)
					g.visit_site(destination)
					check(g.lab.stage=="micro" and g.lab.point==origin and g.lab.reading()==saved and previous.is_equal_approx(g.recall_frame),"讲解时锁定位置与读数")
					site_changes+=1
				"recall":g.recall_console()
				"align":
					g.action("align")
					check(orientation==g.anchor.generation,"align needs confirmation")
					g.action("confirmFront")
					check(g.anchor.generation==orientation+1,"affirmed reorientation")
				"system":g.system_reference_changed()
				"stage":
					g.lab.stage="micro" if e[1]=="micro" else "bench"
					g.lab.point=1 if g.lab.stage=="micro" else 0
					g.sync()
				"focus":g.cancel()
				_:g.panel.invalidate()
			if e[0] not in ["move","stage"]:
				check(previous.is_equal_approx(g.recall_frame),"station stable "+str(e))
			if e[0]!="align":check(orientation==g.anchor.generation,"no unexpected recenter")
			for j in controls.size():
				max_mm=maxf(max_mm,fixed[j].origin.distance_to(controls[j].global_position)*1000.)
				max_deg=maxf(max_deg,rad_to_deg(fixed[j].basis.get_rotation_quaternion().angle_to(controls[j].global_basis.get_rotation_quaternion())))
			applied+=1
	check(base==g.instrument.axis.global_transform and max_mm<1 and max_deg<.1,"pose tolerance")
	var lab=Lab.new()
	for hand in ["L","R","mouse"]:
		for control in ["fine","wheel"]:
			for signum in [1,-1]:
				lab.theta=20.
				var r=.046 if control=="fine" else .145
				var degrees=360 if control=="fine" else 50
				check(lab.drive("grab",hand,[0.,r,0.],control),"grab")
				for j in range(1,degrees+1):
					var t=deg_to_rad(j*signum)
					check(lab.drive("move",hand,[r*sin(t),r*cos(t),0.],control),"move")
					check(absf(lab.theta-20.-j*signum/(1000. if control=="fine" else 25.))<.000001,"ratio")
				lab.drive("release",hand)
	for ratio in [1000.,1500.]:
		lab.fine_ratio=ratio
		for hand in ["L","R","mouse"]:
			lab.theta=20.
			check(lab.drive("grab",hand,[0.,.046,0.],"fine"),"fine grab")
			for xy in [[.001,0.,0.],[0.,0.,.002],[0.,-.015,0.],[0.,-.046,0.],[0.,.046,0.]]:
				lab.drive("move",hand,xy,"fine")
				check(lab.hold.get("hand")==hand and lab.theta==20.,"cross fine hub, stable")
			check(lab.drive("move",hand,[.046,0.,0.],"fine") and absf(lab.theta-20.-90./ratio)<1e-10,"alternate precision")
			lab.drive("lost",hand)
			check(not lab.hold,"tracking loss")
	var restoring=preload("res://experiment/Preview.gd").session()
	check(preload("res://experiment/Preview.gd").prepare(restoring,"restore"),"prepare restoration")
	check(restoring.drive("grab","R",[0.,.046,0.],"fine") and restoring.adjust(22.645,"fine"),"reverse at fine wheel")
	restoring.drive("move","R",[0.,0.,0.],"fine")
	restoring.drive("lost","R")
	restoring.guide.poll(restoring)
	check(not restoring.restored and restoring.guide.step=="restore" and not restoring.hold,"loss never confirms")
	var report={"checks":checks,"failures":failures,"logFiles":files,"events":applied,"viewLockChecks":site_changes,"maxFixedMm":max_mm,"maxFixedDegrees":max_deg,"ratio":lab.Config.FINE_RATIO}
	FileAccess.open(out.path_join("定位倍率.json"),FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
	print(JSON.stringify(report))
	g.queue_free()
	await process_frame
	quit(0 if not failures else 1)
