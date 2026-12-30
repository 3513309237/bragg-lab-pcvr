extends SceneTree
## 从导入网格提取实际顶点，并核算每个角度的运动包络。
const Config=preload("res://config/Tuning.gd")
const Preview=preload("res://experiment/Preview.gd")
const P=preload("res://experiment/Powder.gd")
const MAIN_COUNT=1201
const RATIOS=[1000.,1500.]
var tests:=0
var failed=[]
var lower=INF
var rear=INF
var side=INF
var front=INF
var upper=INF
var narrowest_clearance=INF
var head_min=INF
var support_min=INF

func verify(ok:bool,note:String):
	tests+=1
	if not ok:
		if failed.size()<12:printerr("FAIL ",note)
		if failed.size()<128:failed.append(note)

func _init():call_deferred("run")

func vertices(root_node:Node3D)->PackedVector3Array:
	var out=PackedVector3Array()
	for m in root_node.find_children("*","MeshInstance3D",true,false):
		if m.mesh is ArrayMesh:
			for j in m.mesh.get_surface_count():
				var a=m.mesh.surface_get_arrays(j)[Mesh.ARRAY_VERTEX]
				out.append_array((root_node.global_transform.affine_inverse()*m.global_transform)*a)
	return out

func run():
	var lab=preload("res://experiment/Lab.gd").new()
	var inst=preload("res://scenes/World.tscn").instantiate()
	root.add_child(inst)
	inst.build(false)
	await process_frame
	lab.guide.begin(lab)
	lab.guide.go(lab,"pick")
	verify(lab.safety.prepare_example(),"start safety checked specimen")
	lab.guide.poll(lab)
	inst.refresh(lab,0.)
	var bay=inst.bay
	var sample=bay.samples[0]
	var source_ray=inst.bench.get_node("FixedBench/Incident/IncomingAxis")
	var base=inst.stand.global_transform
	var fine_stand=inst.fine_axis.get_node("FixedStand")
	var fine_pose=fine_stand.global_transform
	var door_pose=bay.lid.global_transform
	var case_node=inst.bench.get_node("Laboratory/Enclosure/Shield")
	var case_pose=case_node.global_transform
	var housing=inst.bench.get_node("FixedBench/FixedSource")
	var fixed=housing.global_transform
	var station=inst.bench.get_node("FixedBench/Bearing")
	var seat=station.global_transform
	var arm_pts=vertices(inst.arm)
	var sample_pts=vertices(inst.crystal)
	var cassette_pts=vertices(sample)
	sample_pts.append_array(cassette_pts)
	var wheel_pts=vertices(inst.wheel)
	var fine_pts=vertices(inst.fine)
	verify(arm_pts.size()>1000 and sample_pts.size()>300 and wheel_pts.size()>1000 and fine_pts.size()>500,"mesh data imported")
	var sample_max=0.
	var wheel_max=0.
	var fine_max=0.
	for p in sample_pts:sample_max=maxf(sample_max,Vector2(p.x,p.y).length())
	for p in arm_pts:
		support_min=minf(support_min,Vector2(p.x,p.y).length())
		if p.x>.37:head_min=minf(head_min,Vector2(p.x,p.y).length())
	for p in wheel_pts:wheel_max=maxf(wheel_max,Vector2(p.x,p.y).length())
	for p in fine_pts:fine_max=maxf(fine_max,Vector2(p.x,p.y).length())
	verify(wheel_max>.164 and wheel_max<.176 and fine_max>.054 and fine_max<.06,"wheel radius compatible with near grab")
	verify(support_min>sample_max+.001,"rotor separation "+str([sample_max,support_min]))
	# Z 为旋转轴。按每个子网格的包围盒计算机柜净空下界。
	var corners=PackedVector3Array()
	for m in inst.arm.find_children("*","MeshInstance3D",true,false):
		if not m.mesh is ArrayMesh:continue
		var local=inst.arm.global_transform.affine_inverse()*m.global_transform
		for k in 8:corners.append(local*m.get_aabb().get_endpoint(k))
	var zero=inst.arm.global_position
	var benchmarks=[]
	var brightest=0.
	var first_run={}
	# 两档微调均走完实验一的 15°～27°。实验二以 2θ 计，低端拓展到晶体 θ=9°。
	for run_index in RATIOS.size()+3:
		var powder=run_index>=RATIOS.size()
		var ri=run_index-RATIOS.size()
		var count=P.INTERVALS+1 if powder else MAIN_COUNT
		if powder and ri==0:
			verify(lab.safety.power(false),"A 断电")
			inst.refresh(lab,0.)
			verify(not inst.beam.visible and not bay.beacon.visible and not source_ray.is_visible_in_tree(),"A 全部光源关闭")
			lab=Preview.session()
			verify(Preview.prepare(lab,"powder"),"实验一收尾后进入实验二")
			first_run=lab.first_run.duplicate(true)
			verify(lab.guide.powder_action(lab,"powderStart"),"进入粉末实验")
		if powder:
			if ri>0:verify(Preview._close_example(lab),"上一轮安全归还")
			sample=bay.samples[P.RACK_IDS[ri]]
			verify(lab.powder.round_index==ri and lab.safety.prepare_example(P.RACK_IDS[ri]),"装入本轮样品并通过联锁")
			lab.guide.poll(lab)
			verify(lab.powder.phase=="scanning","开始自动扫描")
		else:
			lab.fine_ratio=RATIOS[run_index]
		side=INF
		rear=INF
		front=INF
		upper=INF
		lower=INF
		for i in count:
			if powder:
				if i>0:lab.advance_powder(P.SCAN_SECONDS/P.INTERVALS)
			else:
				lab.theta=15.+.01*i
				lab.revision+=1
			var a=lab.theta
			inst.refresh(lab,0.)
			var tag=(" sample="+lab.sample)+" theta="+str(a)
			if powder:
				var expected_arm=P.LO+i*P.STEP
				var expected_signal=lab.powder.values()[i]
				brightest=maxf(brightest,lab.signal_value)
				verify(absf(lab.arm-expected_arm)<1.e-7 and absf(a*2.-expected_arm)<1.e-7,"探测臂与采样角同步"+tag)
				verify(not lab.can_turn and lab.powder.powered and lab.safety.closed() and lab.safety.seated,"自动扫描不能转手轮"+tag)
				verify(absf(lab.signal_value-expected_signal)<1.e-6,"光斑亮度与粉末谱同步"+tag)
				verify(absf(inst.glow.scale.x-(.0045+.0075*sqrt(expected_signal/100.)))<1.e-6,"出射光晕随谱线变化"+tag)
				verify(bay.tabs[P.RACK_IDS[ri]].text==P.SAMPLES[ri] and bay.white_powders[P.RACK_IDS[ri]].is_visible_in_tree(),"封装粉末随晶体转动"+tag)
				for j in 3:
					if P.RACK_IDS[ri]==j:continue
					verify(bay.samples[j].position.is_equal_approx(bay.rest(j)) and bay.white_powders[j].is_visible_in_tree(),"参考粉末留在原位"+tag)
			else:
				verify(lab.can_turn and not bay.white_powders[0].visible,"A 手动测量状态"+tag)
				verify(inst.micro_fine.basis.is_equal_approx(inst.fine.basis) and inst.micro_wheel.basis.is_equal_approx(inst.wheel.basis),"两处手轮同步"+tag)
				verify(inst.fine_plaques.all(func(label):return str(int(lab.fine_ratio)) in label.text),"微调标牌与当前档位同步"+tag)
			verify(base==inst.stand.global_transform and fixed==housing.global_transform and seat==station.global_transform,"fixed"+tag)
			verify(fine_stand.global_transform==fine_pose and bay.lid.global_transform==door_pose and case_node.global_transform==case_pose,"supports or door moved"+tag)
			verify(source_ray.is_visible_in_tree() and inst.beam.visible and bay.beacon.visible and lab.safety.powered,"beam and interlock"+tag)
			verify((source_ray.global_basis.y.normalized()-Vector3.RIGHT).length()<.00002,"source propagation"+tag)
			verify(absf(housing.global_position.y-zero.y)<.00002 and absf(housing.global_position.z-zero.z)<.00002,"incident height"+tag)
			verify(sample.is_visible_in_tree() and sample.global_transform.is_equal_approx(inst.crystal.global_transform),"actual loaded cassette"+tag)
			verify(zero.is_equal_approx(inst.arm.global_position) and zero.is_equal_approx(inst.crystal.global_position),"coaxial"+tag)
			verify(absf(rad_to_deg(inst.arm.rotation.z)-2*a)<.0001 and absf(rad_to_deg(inst.crystal.rotation.z)-a)<.0001,"theta/2theta"+tag)
			verify(inst.wheel.basis.is_equal_approx(Basis(Vector3.FORWARD,deg_to_rad((a-18.)*Config.COARSE_RATIO))),"handwheel"+tag)
			verify(inst.fine.basis.is_equal_approx(Basis(Vector3.FORWARD,deg_to_rad((a-18.)*lab.fine_ratio))),"fine"+tag)
			var out=inst.arm.global_basis.x
			var in_dir=Vector3.RIGHT
			var normal=inst.crystal.global_basis.y
			verify(in_dir.bounce(normal).is_equal_approx(out),"specular law"+tag)
			var slit=inst.arm.to_global(Vector3(.478*.8,0,0))
			verify((slit-zero).normalized().is_equal_approx(out),"slit"+tag)
			verify(absf(out.z)<.00001 and out.y>0. and (out-inst.beam.global_basis.y.normalized()).length()<.00002,"vertical plane"+tag)
			for j in 2:
				var arc=inst.angle_arcs[j]
				var pts=arc.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
				var expected=inst.crystal.global_basis.x if j==0 else out
				verify(pts.size()==66 and pts[-1].normalized().is_equal_approx(expected),"arc "+str(j)+tag)
			for v in inst.arm.global_transform*corners:
				rear=minf(rear,v.z+1.885)
				front=minf(front,-.64-v.z)
				side=minf(side,.934-absf(v.x))
				lower=minf(lower,v.y-.923-Config.TABLE_LIFT)
				upper=minf(upper,2.010+Config.TABLE_LIFT-v.y)
			verify(minf(minf(rear,front),minf(side,minf(lower,upper)))>.003,"cabinet envelope"+tag)
			verify(inst.arm.to_global(Vector3(.478*.8,0,0)).x>0 and housing.global_position.x<-.5,"separate source and detector"+tag)
		benchmarks.append({"sample":lab.sample,"theta":[P.LO*.5,P.HI*.5] if powder else [15.,27.],
			"positions":count,"fineRatio":lab.fine_ratio,"clearance_m":[side,rear,front,upper,lower]})
	verify(lab.powder.phase=="unload" and lab.arm==P.HI and brightest>80.,"X 覆盖强峰和扫描终点")
	verify(lab.first_run==first_run and not lab.study.unlocked(),"机械扫描不改实验一报告，不提前解锁探索")
	verify(lab.guide.step=="power_off","扫描结束自动进入关机提示")
	verify(lab.safety.power(false),"cut power")
	lab.guide.poll(lab)
	verify(lab.guide.step=="unlock" and not lab.powder.powered and lab.signal_value==0.,"X 关机后停光，等待开门")
	inst.refresh(lab,0.)
	verify(not inst.beam.visible and not bay.beacon.visible and not source_ray.is_visible_in_tree(),"turn off all sources")
	var minimum=[]
	for j in 5:
		minimum.append(minf(benchmarks[0].clearance_m[j],minf(benchmarks[1].clearance_m[j],benchmarks[2].clearance_m[j])))
	var details={"axis":"+Z","plane":"XY","loadedCassetteVertices":cassette_pts.size(),"checks":tests,"failed":failed,"scanPositions":MAIN_COUNT,"powderPositions":P.INTERVALS+1,"checkedPositions":MAIN_COUNT*RATIOS.size()+(P.INTERVALS+1)*3,"benchmarks":benchmarks,"powderPeak":brightest,"armVertices":arm_pts.size(),"sampleVertices":sample_pts.size(),"sampleMaxRadius":sample_max,"detectorHeadMinRadius":head_min,"armMinRadius":support_min,"radiusGap":support_min-sample_max,"wheelRadius":wheel_max,"fineRadius":fine_max,"conservativeCabinetMargins_m":minimum,"cornerCount":corners.size(),"note":"XY vertical plane. Conservative clearance order in metres: side, rear, front, upper, lower. See separate Blender BVH verification for triangle surfaces."}
	print(JSON.stringify(details))
	var f=FileAccess.open(OS.get_cmdline_user_args()[0].path_join("mechanics.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(details,"  "))
	f.close()
	inst.queue_free()
	await process_frame
	quit(1 if failed else 0)

