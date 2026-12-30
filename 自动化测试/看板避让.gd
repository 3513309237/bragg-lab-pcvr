extends SceneTree
## 加载实际场景。使用屏框和支架各零件的世界包围盒作为保守边界，连同门的完整平移范围一起检查。
const Config=preload("res://config/Tuning.gd")
const Lab=preload("res://experiment/Lab.gd")
const Travel=preload("res://interaction/Locomotion.gd")
const Board=preload("res://interaction/MovableBoard.gd")
var board
var host
var panel
var checks=0
var failed=[]
var solids=[]
var frame=Transform3D(Basis.IDENTITY,Vector3(0,0,Config.WORK_DISTANCE-.47))
var min_gap=180.
var s=Lab.new()
var foot=Vector3.ZERO
var rack_rays=0
var rack_hidden=0

func _init():call_deferred("run")

func verify(ok,name):
	checks+=1
	if not ok and failed.size()<24 and name not in failed:failed.append(name)

func extents(node):
	return node.global_transform*node.get_aabb()

func register_parts():
	# 包含被教学模式临时隐藏的玻璃。操作手柄从关闭到打开的整个扫掠区只需要求两个端点并集。
	for part in host.bench.find_children("*","MeshInstance3D",true,false):
		if not part.mesh or not part.mesh is ArrayMesh:continue
		if host.laboratory.get_node("Room").is_ancestor_of(part):continue
		var bounds=extents(part)
		if host.bay.lid.is_ancestor_of(part):
			var other=bounds
			other.position.x+=host.bay.TRAVEL
			bounds=bounds.merge(other)
		if bounds.end.z>-.58:solids.append([bounds,part.name])

func clear_hardware(node):
	var parts=node.find_children("*","MeshInstance3D",true,false)
	if node is MeshInstance3D:parts.append(node)
	for part in parts:
		var box=extents(part)
		for body in solids:
			verify(not box.intersects(body[0]),"%s / %s 与 %s 相交"%[node.name,part.name,body[1]])

func floor_test(stand):
	verify(absf(extents(stand.foot).position.y)<.00001,"底座离地")
	verify(stand.column.global_basis.y.is_equal_approx(Vector3.UP),"立柱倾斜")
	verify(not board.clear_foot(stand.foot.global_position),"底座可作为落点")

func edge_angle(pose,dimensions,eye,right):
	var value=-PI if right else PI
	for sx in [-.5,.5]:
		for sy in [-.5,.5]:
			var c=pose*Vector3(dimensions.x*sx,dimensions.y*sy,0.)-eye
			var a=atan2(c.x,-c.z)
			value=maxf(value,a) if right else minf(value,a)
	return value

func eye_test(eyes,lab):
	for eye_x in [-.036,0.,.036]:
		var head=frame*Vector3(eye_x,eyes,0.)
		var a=edge_angle(panel.global_transform,Config.PANEL_SIZE,head,false)
		if board.visible:
			var b=edge_angle(board.global_transform,board.dimensions,head,true)
			var gap=rad_to_deg(a-b)
			verify(gap>2.,"双屏遮挡 "+board.key)
			min_gap=minf(min_gap,gap)
			verify(board.blocks_ray(head,head.direction_to(board.global_position)),"看板中间能点穿")
		verify(board.console_clear(head,panel.global_position),"屏幕正面不可点")
		verify(board.blocks_ray(head,head.direction_to(panel.global_position)),"面板中间能点穿")
		if not lab:continue
		for i in 11:
			var pt=host.bay.handle.global_position+Vector3(i*.052,0,0)
			verify(not board.blocks_ray(head,head.direction_to(pt),head.distance_to(pt)),"驱动门把手被挡")
		for wheel in [host.axis,host.fine_axis]:
			for i in 24:
				var pt=wheel.global_position+Vector3(cos(i*PI/12.),sin(i*PI/12.),0.)*(.179 if wheel==host.axis else .071)
				verify(not board.blocks_ray(head,head.direction_to(pt),head.distance_to(pt)),"手轮视线被挡 "+str(wheel.name))

func lab_checks():
	register_parts()
	verify(solids.size()>15,"未加载实验室模型")
	board.set_site("lab",frame)
	board.present(s,0.,true)
	verify(board.visible,"测量时未显示")
	for eyes in [1.15,1.42,1.60,1.8,2.05]:
		board.reset_layout()
		for distance in [.84,1.,1.22]:
			for tilt in [-.35,0.,.44]:
				board.dock_console(frame,false,eyes,distance,tilt)
				board.show_console_stand(true)
				board.reset_layout()
				verify(absf(board.position.y-eyes+.12)<.0001 and absf(panel.position.y-eyes+.12)<.0001,"屏幕未按眼高定位")
				floor_test(board.right_stand)
				clear_hardware(panel)
				for angle in [-PI,PI]:
					for height in [.22,1.45,3.2]:
						board.move_to(angle,height)
						verify(board.clear_foot(frame.origin),"占用操作位")
						floor_test(board.stand)
						clear_hardware(board)
						eye_test(eyes,true)
	var before=board.global_transform
	board.move_to(NAN,1.45)
	board.move_to(-.3,INF)
	verify(before==board.global_transform,"非法位置")
	for site in ["task","result","lab"]:
		board.set_site(site,frame)
		verify(before.is_equal_approx(board.global_transform),"任务或报告板改变位置")
	board.move_to(deg_to_rad(-60.),1.43)
	before=board.global_transform
	board.set_site("micro1",Transform3D(Basis.IDENTITY,Travel.SITES[1]))
	board.set_site("result",frame)
	verify(before.is_equal_approx(board.global_transform),"经晶体空间返回报告页后左屏未保留位置")
	var head=frame*Vector3(0,1.65,0)
	var handle=board.handle.global_position
	verify(board.grab("L",head,head.direction_to(handle)),"左手抓取")
	verify(not board.grab("R",head,head.direction_to(handle)),"右手抢占")
	board.present(s,0.,false)
	verify(not board.holder and not board.visible,"隐藏取消抓取")
	board.present(s,0.,true)
	var back=panel.global_position-panel.global_basis.z*.15
	verify(not board.console_clear(back,panel.global_position),"面板背面可点")
	verify(not board.console_clear(Vector3(0,1.4,-2.43),panel.global_position),"可透过机柜点按")
	foot=board.proposed_pose(true).origin
	foot.y=0.
	verify(not board.can_deploy(foot,true),"看板可在人身上展开")
	board.head_floor=func():return foot
	board.move_to(board.defaults().x,1.65)
	verify(before.is_equal_approx(board.global_transform),"拖动未避开人")
	foot=frame.origin
	board.reset_layout()
	verify(not board.surface.material_override.no_depth_test and not board.handle.material_override.no_depth_test,"看板跳过深度测试")

func powder_return_checks():
	# 保留完整图谱时，退样手势和低眼高的双眼视线都必须能到达样品 X 的原架位。
	s.stage="powder"
	s.powder.reset()
	s.powder.phase="unload"
	s.powder.progress=1.
	s.guide.go(s,"return")
	board.set_site("unload",frame)
	board.present(s,0.,true)
	verify(board.visible,"归还样品时应该保留扫描谱")
	var slot=host.bay.to_global(host.bay.rest(0))
	for height in [1.15,1.25,1.35,1.45,1.6,1.8,2.05]:
		board.dock_console(frame,false,height,1.,0.)
		board.reset_layout()
		for which in [0,1,2]:
			if which==1:board.move_to(PI,1.0)
			elif which==2:board.move_to(-PI,1.98)
			clear_hardware(board)
			floor_test(board.stand)
			for x in [-.18,0.,.18]:
				for z in [-.16,0.,.16]:
					for eye in [-.036,.036]:
						var head=frame*Vector3(x+eye,height,z)
						for dx in [-.055,0.,.055]:
							for dy in [-.038,0.,.024]:
								var end=slot+Vector3(dx,dy,.021)
								var hit=board.stand.blocks(head,end)
								rack_rays+=1
								if hit:rack_hidden+=1
								verify(not hit,"粉末退样看不清架位 "+str([height,x,z,eye,dx,dy]))
					for hx in [.065,.21]:
						var ray=frame*Vector3(x+hx,maxf(.93,height-.37),z-.18)
						var hit=board.stand.blocks(ray,slot)
						rack_rays+=1
						if hit:rack_hidden+=1
						verify(not hit,"粉末退样右手指不到架位 "+str([height,x,z,hx]))
	board.set_site("lab",frame)
	board.reset_layout()
	s.stage="bench"
	s.guide.go(s,"peak")

func micro_checks():
	for site in range(5):
		frame=Transform3D(Basis.IDENTITY,Travel.SITES[site])
		host.place(frame.origin)
		foot=frame.origin
		s.stage="micro"
		s.point=site
		s.guide.go(s,"path" if site!=2 else "sweep")
		board.set_site("micro"+str(site),frame)
		board.present(s,0.,true)
		verify(board.visible==(site not in [1,2]),"主线看板重复显示")
		s.stage="inside_task"
		s.revision+=1
		board.present(s,0.,true)
		verify(board.visible,"探索看板不可见")
		board.move_to(PI,1.35)
		for distance in [.84,1.,1.22]:
			for tilt in [-.35,0.,.44]:
				for eyes in [1.15,1.4,1.6,1.95]:
					board.dock_console(frame,true,eyes,distance,tilt)
					for node in [host.micro_rail,host.micro_axis,host.micro_fine_axis]:
						for part in node.find_children("*","MeshInstance3D",true,false):
							if not part.mesh:continue
							var bounds=extents(part)
							for pos in panel.find_children("*","MeshInstance3D",true,false):
								verify(not extents(pos).intersects(bounds),"微观屏与 "+str(node.name)+" 相交 "+str([eyes,distance,tilt]))
				board.dock_console(frame,true,1.6,distance,tilt)
				floor_test(board.right_stand)
				floor_test(board.stand)
				eye_test(1.6,false)
				verify(board.clear_foot(frame.origin),"微观站位被占用")
		board.reset_layout()

func desktop_checks():
	s.stage="bench"
	s.guide.go(s,"peak")
	frame=Transform3D(Basis.IDENTITY,Vector3(0,0,Config.WORK_DISTANCE-.47))
	foot=frame.origin
	board.desktop=true
	board.set_site("lab",frame)
	board.reset_layout()
	board.present(s,0.,true)
	clear_hardware(board)
	floor_test(board.stand)
	for aspect in [1.0,1.16,1.4,1.6,2.]:
		var focus=Vector3(-.15,1.34,-1.04)
		var origin=focus+maxf(2.78,3.65/aspect)*Vector3(0,sin(.155),cos(.155))
		var pose=Transform3D(Basis.looking_at(focus-origin),origin)
		for wheel in [host.axis,host.fine_axis]:
			for i in 24:
				var pt=wheel.global_position+Vector3(cos(i*PI/12.),sin(i*PI/12.),0.)*(.179 if wheel==host.axis else .071)
				verify(not board.stand.blocks(origin,pt),"桌面手轮视线被挡 "+str(wheel.name)+" "+str(aspect))
		for sign_x in [-.5,.5]:
			for sign_y in [-.5,.5]:
				var corner=board.global_transform*Vector3(board.dimensions.x*sign_x,board.dimensions.y*sign_y,0.)
				var view=pose.affine_inverse()*corner
				var half_height=-view.z*tan(deg_to_rad(22.5))
				verify(absf(view.x)<half_height*aspect and absf(view.y)<half_height,"桌面看板出画 "+str(aspect))

func run():
	host=preload("res://scenes/World.tscn").instantiate()
	root.add_child(host)
	host.build(true)
	board=Board.new()
	root.add_child(board)
	board.build(host)
	var quad=QuadMesh.new()
	quad.size=Config.PANEL_SIZE
	panel=host.obj(root,Vector3.ZERO,quad,StandardMaterial3D.new())
	panel.name="ControlPanel"
	board.attach_console(panel)
	s.guide.begin(s)
	s.safety.prepare_example()
	s.guide.go(s,"peak")
	var reading=s.reading()
	lab_checks()
	verify(reading==s.reading(),"改位置改变测量结果")
	powder_return_checks()
	micro_checks()
	desktop_checks()
	var result={"checks":checks,"failed":failed,"min_clearance_deg":min_gap,"solid_meshes":solids.size(),"rack_rays":rack_rays,"rack_hidden":rack_hidden}
	print(JSON.stringify(result))
	if OS.get_cmdline_user_args().size():
		var out=OS.get_cmdline_user_args()[0].path_join("光学视线")
		DirAccess.make_dir_recursive_absolute(out)
		FileAccess.open(out.path_join("可移动看板.json"),FileAccess.WRITE).store_string(JSON.stringify(result,"  "))
	board.queue_free()
	panel.queue_free()
	host.queue_free()
	await process_frame
	quit(0 if failed.is_empty() else 1)
