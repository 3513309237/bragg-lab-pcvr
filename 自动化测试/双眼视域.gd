extends SceneTree
## 用实装屏幕、支架与交互路由检查双眼投影，滑轨属于自由探索中的两个暗点。
const Board=preload("res://interaction/MovableBoard.gd")
const Router=preload("res://interaction/InteractionRouter.gd")
const Config=preload("res://config/Tuning.gd")
const Instrument=preload("res://scenes/Instrument.gd")
const Lab=preload("res://experiment/Lab.gd")
class Timeline:
	func hit(px:Vector2):
		return "timeline" if Rect2(36,410,648,158).has_point(px) else ""
var rows=[]
var errors=[]
var checks=0
var projection_count=0
var scrub_count=0
var max_error=0.
var worst=INF
var overlap=[]
var zero_checks=0
func _init():call_deferred("run")
func check(ok,name):
	checks+=1
	if not ok:errors.append(name)
func extent(node,size,eye):
	var limits=Vector2(INF,-INF)
	for x in [-.5,.5]:
		for y in [-.5,.5]:
			var ray=node.to_global(Vector3(size.x*x,size.y*y,0.))-eye
			var angle=rad_to_deg(atan2(ray.x,-ray.z))
			limits.x=minf(limits.x,angle)
			limits.y=maxf(limits.y,angle)
	return limits
func sweep(board,screen,item):
	var low=INF
	var high=-INF
	var pos={}
	for ipd in [.058,.064,.072]:
		for eye in [-ipd*.5,ipd*.5]:
			var from=board.anchor*Vector3(eye,1.60,0.)
			var left=extent(screen,Config.PANEL_SIZE,from)
			var right=extent(board,board.dimensions,from)
			var gap=left.x-right.y
			high=maxf(high,gap)
			projection_count+=1
			if gap<low:
				low=gap
				pos={"eye":eye,"leftEdge":left.x,"rightEdge":right.y}
	worst=minf(worst,low)
	rows.append(item.merged({"worstGapDeg":low,"bestGapDeg":high,"worst":pos,"width":board.dimensions.x,"azimuth":rad_to_deg(board.layouts[board.key].x)}))
	check(low>2.,"edge "+str([item,low]))
func ray_test(screen):
	var ui=Timeline.new()
	for height in [.77,.96,1.12,1.31]:
		for x in [-.31,-.15,.16,.30]:
			var start=Vector3(x,height,-.2)
			for y in [40.,411.,475.,565.,890.]:
				for raw in [-.26,-.02,.0,.17,.42,.90,1.,1.02,1.18]:
					var px=68.+584.*raw
					var goal=screen.to_global(Vector3((px/720.-.5)*Config.PANEL_SIZE.x,(.5-y/1000.)*Config.PANEL_SIZE.y,0.))
					var dir=start.direction_to(goal)
					var hit=Router.hit(screen,Config.PANEL_SIZE,ui,start,dir,false)
					var expect=px>=36. and px<684. and y>=410. and y<568.
					check((not hit.is_empty())==expect,"valid target "+str([start,raw,y]))
					var dragging=Router.hit(screen,Config.PANEL_SIZE,ui,start,dir,true)
					var expected=clampf(raw,0.,1.)
					var diff=absf(Router.scrub_fraction(dragging.pixel)-expected)
					max_error=maxf(max_error,diff)
					check(diff<.00001,"projected time "+str([start,raw,y]))
					var dot=screen.to_local(dragging.pos)
					check(absf(dot.y-(.5-.489)*Config.PANEL_SIZE.y)<.0001 and absf(dot.x)<=.41*Config.PANEL_SIZE.x,"retained dot")
					scrub_count+=1

func projection_risk(board,screen,reach,tilt,layout):
	# 只测眼点到目标的线段，同时检查屏框、支架与背面遮挡。
	var basis=Basis.from_euler(Vector3(-.35,-.32,0.))
	for mode in [[.058,1.45],[.064,1.60],[.072,1.80]]:
		for dx in [0.,.13,.20,.35]:
			for signum in [-1.,1.]:
				var eye=Vector3(dx,mode[1],.04 if dx else 0.)+basis*Vector3(signum*mode[0]*.5,0.,0.)
				var conflicts=[]
				for i in 101:
					var pixel=Vector2(68.+584.*i/100.,475.)
					var target=screen.to_global(Vector3((pixel.x/720.-.5)*Config.PANEL_SIZE.x,(.5-pixel.y/1000.)*Config.PANEL_SIZE.y,0.))
					if not board.console_clear(eye,target):conflicts.append(i)
				zero_checks+=1
				overlap.append({"layout":layout,"reach":reach,"tilt":tilt,"ipd":mode[0],"height":mode[1],"shiftRight":dx,"eye":"L" if signum<0. else "R","overlapPercentMarks":conflicts})
				if dx<=.20:check(not conflicts,"slide centre visibility "+str([mode,dx,signum,reach,tilt,layout,conflicts]))
func run():
	var host=Instrument.new()
	root.add_child(host)
	var board=Board.new()
	host.add_child(board)
	board.build(host)
	var quad=QuadMesh.new()
	quad.size=Config.PANEL_SIZE
	var screen=host.obj(host,Vector3.ZERO,quad,StandardMaterial3D.new())
	board.attach_console(screen)
	board.show_console_stand(true)
	var s=Lab.new()
	s.guide.begin(s)
	for reach in [.84,1.,1.22]:
		for tilt in [-.35,0.,.44]:
			for zone in ["lab","task","result","micro2"]:
				var micro=zone=="micro2"
				var frame=Transform3D(Basis.IDENTITY,Vector3.ZERO if micro else Vector3(0,0,Config.WORK_DISTANCE-.47))
				board.dock_console(frame,micro,1.60,reach,tilt)
				var yaw=screen.rotation.y
				s.stage="inside_task" if micro else "bench"
				s.point=2 if micro else 0
				s.guide.go(s,"task" if micro else "peak")
				board.set_site(zone,frame)
				board.reset_layout()
				board.present(s,0.,true)
				check(board.visible and board.dimensions.x>.55 and not board.surface.material_override.no_depth_test,"board "+zone)
				sweep(board,screen,{"layout":"default","zone":zone,"reach":reach,"tilt":tilt,"panelYaw":yaw})
				if micro:projection_risk(board,screen,reach,tilt,"default")
				board.move_to(PI*.5,1.36)
				sweep(board,screen,{"layout":"rightmost","zone":zone,"reach":reach,"tilt":tilt,"panelYaw":yaw})
				if micro:
					board.move_to(PI*.5,1.16)
					projection_risk(board,screen,reach,tilt,"rightmostRaised")
			# 循环结束时屏幕位于晶体坐标。滑轨只会在共同光屏场景开放。
			ray_test(screen)
	var result={"mode":"headless geometry audit, no optical distortion or headset","checks":checks,"errors":errors,"projections":projection_count,"scrubs":scrub_count,"maxSliderError":max_error,"minimumAngularGap":worst,"samples":rows}
	var file=FileAccess.open(OS.get_cmdline_user_args()[0].path_join("双眼视域.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify(result,"  ",true,true))
	file.close()
	var manual=FileAccess.open(OS.get_cmdline_user_args()[0].path_join("侧身滑轨投影.json"),FileAccess.WRITE)
	manual.store_string(JSON.stringify({"method":"Eye-to-target segments for all 101 slider marks, including screen housings and stands.","eyes":zero_checks,"rays":zero_checks*101,"samples":overlap},"  ",true,true))
	manual.close()
	print("PROJECTIONS ",projection_count," DRAG ",scrub_count," GAP ",worst," ERROR ",max_error," FAILURES ",errors.size())
	if errors:printerr("FAIL ",errors[0])
	host.free()
	quit(int(not errors.is_empty()))
