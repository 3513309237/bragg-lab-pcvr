extends SceneTree
## 桌面图形与无窗口共用的四幕回归。仿真相机不会要求启动 OpenXR。
const Travel=preload("res://interaction/Locomotion.gd")
const Wave=preload("res://physics/WaveFrame.gd")
const Optics=preload("res://physics/diffraction.gd")
const Preview=preload("res://experiment/Preview.gd")
const F=preload("res://scenes/CrestFrame.gd")
const Plot=preload("res://ui/CrestPlot.gd")
var host
var s=Preview.session()
var eye:Camera3D
var rig
var g
var w
var checks:=0
var problems:=[]
var folder:=""
var render:=false
var baseline:=[]
var poses:=[]
var report:={}
var performance:={}
var view:SubViewport

func _init():call_deferred("run")

func verify(ok,why):
	checks+=1
	if not ok:
		problems.append(why)
		if problems.size()<13:printerr(why)

const J=F.J

func overhead_fields(name:String):
	var m=g.overhead
	var cue=s.tour.cue
	verify(g.mode==2 and m.is_visible_in_tree() and not w.is_visible_in_tree() and not g.bragg.is_visible_in_tree(),"仅保留俯视模型 "+name)
	verify(not host.detector_surface.is_visible_in_tree() and not host.lesson3d.visible and not g.rays.visible and not g.sheet.visible and not g.atoms.visible,"俯视时隐藏旧屏和微缩光路 "+name)
	verify(m.global_basis.orthonormalized().is_equal_approx(Basis.IDENTITY) and m.outgoing==Vector3.UP,"反射方向朝上")
	verify(m.peaks.size()==16 and m.sources.size()==16 and m.starts.size()==16,"每层有独立的散射点和波峰")
	var angle=deg_to_rad(s.theta)
	var phi=TAU*(2.*s.d*sin(angle)/s.wavelength-1.)
	var j=J.of(s)
	verify(j.visible_turn==0. and absf(m.relative-phi)<1.e-9,"真实相位且取消远景转向")
	verify(absf(m.tangent.angle_to(m.outgoing)-angle)<.00001 and absf(m.incident.angle_to(m.outgoing)-2.*angle)<.00001,"晶面与入射方向随真实角度转动")
	verify(m.ring.is_visible_in_tree() and m.ring.position.distance_to(m.peaks[1])<.00001,"第 2 层定位环落在波峰")
	for bank in [m.marks,m.scatterers,m.waves,m.incoming]:
		verify(bank.is_visible_in_tree() and bank.multimesh.instance_count==16 and bank.multimesh.visible_instance_count in [-1,16],"16 组可见实例 "+bank.name)
	verify(m.atoms.is_visible_in_tree() and m.atoms.multimesh.instance_count==16*m.ROWS,"完整原子阵列")
	var x=0.
	var y=0.
	for i in 16:
		var peak=m.peaks[i]
		var c=m.sources[i]
		var cycles=(m.peaks[1].y-peak.y)/m.period
		verify(absf(cycles-(i-1)*phi/TAU)<.000001,"纵向位置未折回其他周期，第 "+str(i+1)+" 层")
		verify(m.starts[i].direction_to(c).is_equal_approx(m.incident),"入射到对应散射点")
		verify(peak.y>c.y+.073 and peak.y<m.TOP and absf(peak.x-c.x-m.AMPLITUDE)<1.e-6,"标记位于反射波波峰")
		if i>0:
			verify(peak.x<m.peaks[i-1].x and c.x<m.sources[i-1].x,"16 至 1 层从左至右排列")
			verify(absf((m.sources[i-1]-c).cross(m.tangent).length()-m.CELL)<.000001,"实际法向层距保持不变")
		x+=cos(TAU*cycles)
		y+=sin(TAU*cycles)
		if not render:continue
		var point=m.scatterers.multimesh.get_instance_transform(i).origin
		var emitted=m.waves.multimesh.get_instance_transform(i)
		var entering=m.incoming.multimesh.get_instance_transform(i)
		var params=m.waves.multimesh.get_instance_custom_data(i)
		var marker=m.marks.multimesh.get_instance_transform(i).origin
		verify(c.distance_to(point)<1.e-5 and c.distance_to(emitted.origin)<1.e-5 and c.distance_to(entering.origin)<1.e-5,"显卡反射折点")
		verify((entering*(Vector3.UP*m.ENTRY)).distance_to(m.starts[i])<1.e-5,"显卡入射光路方向")
		verify(absf(params.r-m.period)<1.e-6 and absf(params.a+c.y-m.TOP)<1.e-6 and params.b>0.,"反射波周期、振幅和长度")
		var crest=emitted*Vector3(params.b,params.g,0.)
		verify(crest.distance_to(marker)<1.e-5 and marker.distance_to(peak)<1.e-5,"实际绘制的波峰与标记重合")
		for row in m.ROWS:
			var atom=m.atoms.multimesh.get_instance_transform(i*m.ROWS+row).origin
			verify(atom.direction_to(point).is_equal_approx(m.tangent),"每层原子与本层散射点共线")
	var disparity=(m.peaks[1].y-m.peaks[9].y)/m.period
	verify(absf(s.signal_value-100.*(x*x+y*y)/256.)<.0001,"从 16 个可见波峰独立复算光强")
	if cue=="turn" and s.tour.elapsed>=4.5 and s.tour.elapsed<=6.5:
		verify(m.focus>.999 and absf(disparity-.25)<.01,"中点高亮二、十层，接近四分之一周期")
		if render:
			for i in [1,9]:
				verify(m.waves.multimesh.get_instance_color(i).a>m.waves.multimesh.get_instance_color(5).a,"中途两列波更醒目")
	if cue=="turn_hold":verify(m.focus==0. and absf(disparity-.5)<.01 and m.peaks[1].y-m.peaks[9].y>.22,"暗点错开近半周期，明显倾斜")
	report[name]={"cue":cue,"theta":s.theta,"intensity":s.signal_value,"layers":m.peaks.size(),"focus":m.focus,"turn_deg":rad_to_deg(j.visible_turn),"offsetCycles":disparity,"period":m.period}

func check_fields(name:String):
	verify(s.peak==baseline[0] and s.dark==baseline[1],"个人记录改变 "+name)
	if s.tour.is_overhead():
		overhead_fields(name)
		return
	verify(not g.overhead.is_visible_in_tree(),"其他幕无俯视模型 "+name)
	verify(g.visible and g.mode==2 and w.visible and not g.bragg.visible and not host.lesson3d.visible,"单一可见模式 "+name)
	verify(g.paths.size()==16 and s.k==16 and w.active_layers.size()==2,"两条实景光路，16 条物理光路 "+name)
	verify(host.detector.guided_mode==2 and host.detector.row_phases.size()==16,"16 个相位 "+name)
	verify(host.detector_surface.global_transform.is_equal_approx(g.global_transform),"光屏随动 "+name)
	verify(host.detector_surface.visible==(w.cue not in ["launch","ride"]),"到达后才出现前屏")
	verify(g.global_basis.is_equal_approx(Basis.IDENTITY),"正对观察者")
	verify(not g.rays.visible and not g.sheet.visible and not g.atoms.visible,"删除下方微缩模型")
	verify(w.active_layers[0]==1 and w.active_layers[1] in [0,9],"第二层在全程保留")
	var j=w.journey
	verify(w.station.distance_to(Vector3(0.,J.LEVEL,0.))<.00001 and w.ring.position.distance_to(w.station)<.007,"人在参考峰正上方")
	verify(absf(rad_to_deg(j.incident.angle_to(j.outgoing))-2.*s.theta)<.00002,"真实转角")
	var phi=TAU*(2.*s.d*sin(deg_to_rad(s.theta))/s.wavelength-1.)
	var real=0.
	var imaginary=0.
	for i in 16:
		var phase=(i-1)*phi
		verify(absf(phase-host.detector.row_phases[i])<1e-6,"统一相位 "+str(i+1))
		real+=cos(phase)
		imaginary+=sin(phase)
		var p=j.path(i)
		var expect=J.LEG+(i-1)*s.d*J.SCALE*sin(deg_to_rad(s.theta))
		verify(absf(p.start.distance_to(p.point)-expect)<.00001 and absf(p.point.distance_to(p.finish)-expect)<.00001,"两段传播距离")
		verify(absf(p.start.y-J.LEVEL)<1e-6 and absf(p.finish.y-J.LEVEL)<1e-6 and absf(p.point.y-J.LEVEL)<1e-6,"三点在水平面")
		if i!=9 or j.squeeze==0.:
			var path=j.path(1)
			verify(absf((p.start-path.start).dot(j.relative_pose*j.incident))<.00001,"同一入射波面")
			verify(absf((p.finish-path.finish).dot(j.relative_pose*j.outgoing))<.00001,"同一出射截面")
		if not j.incoming_view and j.distance>=J.LEG:
			var pt=Plot.overhead(s,i,0.,phi)
			verify(absf(pt.y-Plot.REF-w.peaks[i].z*Plot.SCALE)<.002,"俯视图和三维波峰纵向同步")
			verify((i==1 and absf(pt.y-Plot.REF)<.001) or (i!=1 and signf(pt.x-Plot.overhead(s,1,0.,phi).x)==signf(1-i)),"层号由左至右递减")
	var magnitude=sqrt(real*real+imaginary*imaginary)
	verify(absf(w.all_residual-magnitude)<1e-8 and absf(host.detector.total_fraction-magnitude/16.)<1e-8,"振幅与前屏同步")
	verify(absf(s.signal_value-100.*magnitude*magnitude/256.)<1e-7 and absf(host.detector.meter_fraction-s.signal_value*.01)<.000001,"光强取合振幅平方")
	verify(absf(w.pair_residual-2.*absf(cos(4.*phi)))<1e-8,"第 2 与 10 层真实差值")
	if j.contrast:
		verify(absf(j.section(9).x-j.section(1).x+J.CLOSE_GAP)<.00001,"只压缩横向距离")
		verify(absf(j.section(9,true).z-j.section(1,true).z)<.00001,"相同截面")
		verify(j.section(9,true).x<j.section(9).x and j.section(1,true).x>j.section(1).x,"峰谷相反")
	if w.cue=="aligned":
		verify(absf(w.follower.z)<.001 and absf(w.first_dot.z+2.*j.half_extra)<.00001,"前一峰领先，后一峰接近对齐")
		verify(w.extension.visible and w.ref_glass.visible and w.diamond.visible,"观察截面、虚线和菱形均可见")
	if w.cue=="opposed":
		verify(w.arrows[0][1].visible and w.arrows[1][1].visible and w.ref_line.visible,"两箭头与参考线")
		verify(w.arrows[0][1].basis.y.dot(w.arrows[1][1].basis.y)<-.99999,"振动箭头方向相反")
		verify(not w.diamond.visible and w.tags.trough.visible,"第一层完全淡出")
	if render:
		for slot in 2:
			var i=w.active_layers[slot]
			var center=w.scatterers.multimesh.get_instance_transform(slot).origin
			var plate=w.lattices.multimesh.get_instance_transform(slot)
			verify(plate.basis.y.normalized().dot(Vector3.UP)>.99999 and plate.origin.distance_to(center)<.00001,"晶面竖直且穿过散射点")
			for leg in 2:
				var pos=w.ribbon.multimesh.get_instance_transform(2*slot+leg)
				var data=w.ribbon.multimesh.get_instance_custom_data(2*slot+leg)
				var direction=j.relative_pose*(j.incident if leg==0 else j.outgoing)
				verify(pos.origin.distance_to(center)<.00001 and pos.basis.x.dot(direction)>.99999,"显卡光路同一折点")
				verify(pos.basis.y.y==0. and absf(absf(plate.basis.z.dot(pos.basis.x))-sin(j.angle))<.00001,"显卡水平起伏与真实角度")
				verify(absf(data.g-TAU*(j.offset(i)-j.distance)/j.period)<.00001 and data.b>0. and signf(data.r)==(-1 if leg==0 else 1),"两条波使用同一时钟")
			var mark=w.marks.multimesh.get_instance_transform(slot).origin
			var q=j.distance+(j.offset(i) if i==9 else -j.offset(i))
			verify(mark.distance_to(j.position_at(i,q,true))<.00001,"实际标记与波形同位")
			if i==0:verify(w.diamond.position.distance_to(j.position_at(i,q-j.period,true))<.00001,"菱形波峰在后一周期")
	report[name]={"cue":w.cue,"theta":s.theta,"intensity":s.signal_value,"pairs":w.active_pairs,"distance":j.distance,"layers":w.active_layers,"squeeze":j.squeeze,"residual":w.all_residual,"turn_deg":rad_to_deg(j.visible_turn)}

func physics():
	var readings=[[22.677,99.83769658209376],[23.430,36.69294817586786],[24.183,.05791926953982629],
		[22.64211576533334,99.99961245742253],[23.38696525464892,41.28104752824292],[24.131814743964497,.009038646641955158],
		[22.641,99.99889727290446],[23.401,39.76782808272591],[24.161,.009843903772887762]]
	for row in readings:
		var phi=TAU*(.4*sin(deg_to_rad(row[0]))/.154-1.)
		var power=100.*pow(sin(8.*phi)/(16.*sin(phi*.5)),2.)
		verify(absf(power-row[1])<1e-7 and absf(power-Optics.intensity(row[0]))<1e-7,"三组独立验收基准 "+str(row[0]))
		if row[0]==24.183:
			verify(absf(absf(wrapf(8.*rad_to_deg(phi),-180.,180.))-175.587358887)<1e-6,"实测暗点最小夹角")
			verify(absf(100.*pow(cos(phi*.5),2.)-96.007636372)<1e-6,"相邻两层强度")
		verify(F.PAIR_ORDER==[1,0,2,3,4,5,6,7],"顺序从第 2＋10 组开始")
		var sum_x=0.
		var sum_y=0.
		for i in F.PAIR_ORDER:
			var a=F.pair_argument(i,phi)
			var m=F.pair_magnitude(phi)
			var x=cos((i-1)*phi)+cos((i+7)*phi)
			var y=sin((i-1)*phi)+sin((i+7)*phi)
			verify(absf(m*cos(a)-x)<1e-8 and absf(m*sin(a)-y)<1e-8,"实际成对矢量相加")
			sum_x+=x
			sum_y+=y
		verify(absf(100.*(sum_x*sum_x+sum_y*sum_y)/256.-power)<1e-7,"八组合成场强")
	var flight=Preview.session()
	verify(Preview.prepare(flight,"chain") and flight.tour.act(flight,"nextCue"),"从预读出发")
	var last=-J.LEG
	var first_hit=-1.
	var origin_hit=-1.
	for n in 1101:
		if n:flight.advance_sweep(.01)
		var j=J.of(flight)
		verify(j.distance>=last-1e-7 and j.distance-last<.016,"平滑等速随动")
		last=j.distance
		verify(j.simultaneous(1).distance_to(Vector3.UP*J.LEVEL)<1e-6,"参考峰不变")
		verify(j.path(0).entry/j.period>4.5 and j.path(1).run/j.period>4.5,"两条腿均留足波长")
		for i in [0,1]:
			var q=j.distance-j.offset(i)
			verify(absf(j.path(i).entry+q-j.progress)<1e-6,"同时出发且速度相同")
			if q>=-1e-8:
				if i==0 and first_hit<0.:first_hit=n*.01
				if i==1 and origin_hit<0.:origin_hit=n*.01
		if n==0:verify(absf(j.simultaneous(0).z)<1e-5 and j.simultaneous(0).x>0.,"同发峰在右侧")
		if n>=490 and n<=610:verify(absf(j.distance)<1e-7,"散射驻留")
		if n>=490 and n<=570:verify(j.fade<.000001 and j.incoming_view,"先观察 0.8 秒")
		if n==590:verify(j.fade>.999,"在完全遮挡时切换")
		if n>=610:verify(not j.incoming_view and j.fade<.000001,"出射时恢复清晰")
	verify(first_hit>0. and first_hit<origin_hit and absf(origin_hit-4.9)<.011 and flight.tour.cue=="aligned","先散射第 1 层，11 秒停在结论")
	report["benchmarks"]=readings
	report["scatter_seconds"]=[first_hit,origin_hit]

func personal_turn():
	# 重新输入截图读数走主流程，不借用直达示例的角度、相位或光强。
	var probe=Preview.session()
	verify(Preview.prepare(probe,"vertical"),"准备个人角度回归")
	probe.preview_mode=false
	verify(probe.adjust(22.641) and probe.guide.mark(probe,"peak"),"亮峰 22.641°")
	probe.guide.go(probe,"dark")
	verify(probe.adjust(24.161) and probe.guide.mark(probe,"dark"),"暗点 24.161°")
	var marked=probe.attempts.duplicate(true)
	verify(probe.enter(true),"测量后进入微观")
	probe.guide.go(probe,"flight")
	probe.arrive()
	probe.tour.set_cue(probe,"return_lab")
	verify(probe.begin_sweep(),"使用个人数据")
	probe.tour.set_cue(probe,"turn_ready")
	host.refresh(probe,0.)
	var m=g.overhead
	var origin=m.global_transform
	var source=m.sources.duplicate()
	var prev=m.peaks.duplicate()
	var ring=m.peaks[1]
	var samples=[]
	verify(probe.tour.act(probe,"nextCue"),"个人转角开始")
	for frame in 661:
		if frame:probe.advance_sweep(1./60.)
		host.refresh(probe,frame/60.)
		var phi=TAU*(.4*sin(deg_to_rad(probe.theta))/.154-1.)
		verify(m.is_visible_in_tree() and origin==m.global_transform and m.peaks[1]==ring,"不旋转镜头或移动参考波峰")
		for i in 16:
			var cycles=(m.peaks[1].y-m.peaks[i].y)/m.period
			verify(absf(cycles-(i-1)*phi/TAU)<1.e-6 and absf(prev[i].y-m.peaks[i].y)<m.period*.004,"逐帧真实相位，无波峰跳变")
			verify(absf(m.sources[i].distance_to(m.sources[1])-source[i].distance_to(source[1]))<.00001,"晶格刚性转动")
		if frame>270 and frame<=390:verify(prev==m.peaks and m.focus>.999,"中点停顿 120 帧，不发生传播")
		prev=m.peaks.duplicate()
		if frame in [0,270,660]:
			var index=[0,270,660].find(frame)
			var offset=(m.peaks[1].y-m.peaks[9].y)/m.period
			verify(absf(probe.theta-[22.641,23.401,24.161][index])<1.e-7,"截图实际角度")
			verify(absf(offset-[-.0009172033,.2527565385,.5049782537][index])<1.e-6,"截图实测相位差")
			verify(absf(probe.signal_value-[99.9988972729,39.7678280827,.0098439038][index])<1.e-7,"截图实测相对光强")
			samples.append({"time":frame/60.,"theta":probe.theta,"intensity":probe.signal_value,"offsetCycles":offset})
	verify(probe.tour.cue=="turn_hold" and probe.attempts==marked and probe.theta==probe.dark.theta,"11 秒完整转角不改测量记录")
	verify(m.sources[15].distance_to(source[15])>.02 and m.sources[1]==source[1],"晶格绕第 2 层散射点转动")
	report["personalTurn"]=samples
	host.refresh(s,s.tour.clock)

func shot(name:String):
	if not render:return
	for i in 4:await process_frame
	await RenderingServer.frame_post_draw
	var im=view.get_texture().get_image()
	if s.tour.is_overhead():check_wave_pixels(im,name)
	verify(im.save_png(folder.path_join(name+".png"))==OK,"写入截图 "+name)
	im.resize(980,roundi(980.*im.get_height()/im.get_width()),Image.INTERPOLATE_LANCZOS)
	im.save_jpg(folder.path_join(name+".jpg"),.96)

func check_wave_pixels(im:Image,name:String):
	# 对真实渲染帧逐点取样，避免只验证 CPU 缓存而漏掉材质或投影问题。
	var top=g.overhead
	var min_peak=1.
	var min_signal=1.
	var tested=0
	for i in 16:
		var p=top.peaks[i]
		var center=Vector2i(eye.unproject_position(top.to_global(p)))
		if not Rect2i(Vector2i.ZERO,im.get_size()).has_point(center):
			verify(false,"波峰投影在画面之外 "+str(i+1))
			continue
		min_peak=minf(min_peak,im.get_pixelv(center).get_luminance())
		for cycles in [-.25,.25,.5,.75,1.]:
			var x=top.sources[i].x+top.AMPLITUDE*cos(TAU*cycles)
			var y=p.y+cycles*top.period
			if y>top.TOP-.09 or y<top.sources[i].y+.09:continue
			var q=Vector2i(eye.unproject_position(top.to_global(Vector3(x,y,0.))))
			var brightest=0.
			for dx in [-1,0,1]:
				for dy in [-1,0,1]:
					var pos=q+Vector2i(dx,dy)
					if Rect2i(Vector2i.ZERO,im.get_size()).has_point(pos):
						brightest=maxf(brightest,im.get_pixelv(pos).get_luminance())
			min_signal=minf(min_signal,brightest)
			tested+=1
	verify(min_peak>.52 and min_signal>.21 and tested>=32,"截图实际显示全部波峰与波形 "+name+" "+str([min_peak,min_signal,tested]))
	report[name]["pixels"]={"minPeak":min_peak,"minSignal":min_signal,"samples":tested}

func draw_at(name:String,dt:=0.):
	if dt>0.:s.tour.tick(s,dt)
	host.refresh(s,s.tour.clock)
	host.refresh(s,s.tour.clock+.025)
	check_fields(name)
	verify(eye.global_transform==poses[0] and host.micro_axis.global_transform==poses[1],"飞行保持相机和手轮稳定 "+name)
	await shot(name)

func controls():
	var start=eye.global_position
	var focus=g.global_position
	var station=w.global_transform
	var ray=start.direction_to(focus)
	var hit=rig.hit(start,ray)
	verify(hit!=null,"射线命中")
	if hit==null:return
	var entry=g.to_local(hit)
	var old=g.global_transform
	var intensity=s.signal_value
	verify(rig.zoom_at(start,ray,1.24),"缩放")
	verify(hit.distance_to(g.to_global(entry))<.0001,"缩放锚点")
	verify(rig.grab("L",start,ray),"左手抓住")
	var delta=Vector3(-.08,.08,0)
	verify(rig.drag_to("L",start,start.direction_to(hit+delta))!=null,"整组拖动")
	verify(not g.global_transform.is_equal_approx(old),"视图有变化")
	verify(host.detector_surface.global_transform.is_equal_approx(g.global_transform),"光屏整体移动")
	verify(station==w.global_transform,"缩放拖动前屏不牵动身边波场")
	rig.release("L")
	verify(rig.reset_zoom() and g.global_transform.is_equal_approx(old),"复位")
	verify(s.peak==baseline[0] and s.dark==baseline[1] and intensity==s.signal_value,"辅助操作保留记录")

func wide_range():
	# 贯穿调节范围，包括越过峰顶和绕回到等价波峰。保持手轮按下时不能提前确认。
	var probe=Preview.session()
	verify(Preview.prepare(probe,"restore"),"完整调节范围")
	verify(probe.drive("grab","R",[0.,.15,0.]),"手柄抓取粗调手轮")
	var started=Time.get_ticks_usec()
	for j in 241:
		var angle=27.-j*.05
		probe.adjust(angle)
		host.refresh(probe,0.)
		verify(absf(host.detector.total_fraction-sqrt(probe.signal_value*.01))<1e-6,"整个量程合振幅")
		verify(not probe.restored and probe.guide.step=="restore","按住期间不记录")
		for i in 16:
			var phi=Optics.phase(probe.theta,probe.d,probe.wavelength)
			var pt=Plot.overhead(probe,i,0.,phi)
			var peak=(Plot.REF-pt.y)/Plot.SCALE
			verify(pt.y>=Plot.TOP and pt.y<=Plot.BOTTOM and pt.x>100. and pt.x<1420.,"实际图内峰位")
			var phase=TAU*peak/F.PERIOD+(i-1)*phi
			verify(absf(cos(phase)-1.)<.0001,"等价波峰与真实相位")
	performance["sweep_with_assertions_ms"]=(Time.get_ticks_usec()-started)/241000.
	probe.adjust(probe.peak.theta)
	probe.drive("lost","R")
	probe.guide.poll(probe)
	verify(not probe.restored and probe.guide.step=="restore","追踪丢失不确认")
	verify(probe.drive("grab","R",[0.,.15,0.]),"恢复抓取")
	probe.drive("release","R")
	probe.guide.poll(probe)
	verify(probe.restored and probe.guide.step=="restored","主动松开手轮确认")
	verify(probe.peak==baseline[0] and probe.dark==baseline[1],"极限调节不改原始记录")
	host.refresh(s,s.tour.clock)
	var flight=Preview.session()
	verify(Preview.prepare(flight,"chain"),"飞行耗时")
	flight.tour.set_cue(flight,"ride")
	host.refresh(flight,0.)
	started=Time.get_ticks_usec()
	for j in 240:
		flight.tour.tick(flight,J.RIDE_SECONDS/241.)
		host.refresh(flight,flight.tour.clock)
	performance["ride_cpu_ms"]=(Time.get_ticks_usec()-started)/240000.
	host.refresh(s,s.tour.clock)

func turn_view(name,angle,pitch):
	var original=eye.global_transform
	eye.rotation=Vector3(deg_to_rad(pitch),deg_to_rad(angle),0.)
	await shot(name)
	eye.global_transform=original

func advance(target):
	verify(s.tour.act(s,"nextCue") and s.tour.cue==target,"进入 "+target)

func run():
	var args=OS.get_cmdline_user_args()
	if "capture" in args:
		await capture_app(args)
		return
	render=DisplayServer.get_name()!="headless"
	if OS.get_cmdline_user_args().size():folder=OS.get_cmdline_user_args()[0]
	if not folder:render=false
	if render:
		DirAccess.make_dir_recursive_absolute(folder)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	view=SubViewport.new()
	view.size=Vector2i(1920,1160)
	view.msaa_3d=Viewport.MSAA_2X
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	host=preload("res://scenes/World.tscn").instantiate()
	view.add_child(host)
	host.build(false)
	rig=host.observation
	g=rig.guided
	w=g.crest
	eye=Camera3D.new()
	eye.fov=53.
	eye.near=.035
	view.add_child(eye)
	eye.current=true
	await process_frame
	if not Preview.prepare(s,"pair"):
		printerr("无法准备第三步")
		quit(3)
		return
	host.place(Travel.SITES[1])
	host.refresh(s,.5)
	verify(g.paths.size()==2 and g.bragg.visible and not w.visible,"推导模式")
	baseline=[s.peak.duplicate(true),s.dark.duplicate(true)]
	physics()
	s.tour.set_cue(s,"return_lab")
	verify(s.begin_sweep(),"静态过渡后进入第四步")
	host.place(Travel.SITES[2])
	eye.position=Travel.SITES[2]+Vector3.UP*1.6
	eye.fov=70.
	eye.rotation=Vector3.ZERO
	host.refresh(s,0.)
	poses=[eye.global_transform,host.micro_axis.global_transform]
	await draw_at("launch",20.)
	verify(w.cue=="launch" and rig.hit(eye.position,Vector3.FORWARD)==null,"预读停住且未出现光屏")
	rig.reset_zoom()
	advance("ride")
	await draw_at("entry",2.)
	await turn_view("dot",-69.,-54.)
	await draw_at("early-scatter",2.2)
	verify(w.first_dot.x>0. and w.journey.distance<0. and w.journey.distance>w.journey.offset(0),"右侧圆点先转弯")
	await draw_at("scatter",1.1)
	await turn_view("bend",-27.,-68.)
	verify(w.tags.bend.visible and w.journey.incoming_view and w.journey.fade<.001,"到达后先看出射方向")
	await draw_at("faded",.6)
	verify(w.journey.fade>.999,"淡出遮挡换向")
	await draw_at("exit",.38)
	verify(not w.journey.incoming_view and w.tags.extra.visible,"换向后亮出第二段")
	await draw_at("arrival",4.82)
	verify(w.cue=="aligned" and absf(w.first_dot.distance_to(w.follower)-F.PERIOD)<1e-5,"相邻波峰同波长")
	await turn_view("lead",-69.,-56.)
	controls()
	advance("turn_ready")
	await draw_at("ready",7.)
	var top=g.overhead
	var reference=top.peaks[1]
	var initial=top.sources.duplicate()
	verify(s.theta==s.peak.theta and s.tour.cue=="turn_ready","俯视预读停在亮峰")
	advance("turn")
	await draw_at("mid",4.5)
	var locked=[s.reading(),top.global_transform,top.peaks.duplicate(),top.sources.duplicate(),top.incident,top.tangent,top.focus]
	verify(absf(s.signal_value-41.28104753)<.000001,"直达半程独立基准")
	verify(reference==top.peaks[1] and initial!=top.sources,"第 2 层保持不动，晶格转动")
	await draw_at("mid-hold",2.)
	verify(locked==[s.reading(),top.global_transform,top.peaks,top.sources,top.incident,top.tangent,top.focus],"半程定格两秒")
	s.auto_turn=false
	host.refresh(s,0.)
	verify(J.of(s).visible_turn==0. and locked==[s.reading(),top.global_transform,top.peaks,top.sources,top.incident,top.tangent,top.focus],"舒适开关不改变俯视光路")
	s.auto_turn=true
	await draw_at("dark",4.5)
	verify(s.tour.cue=="turn_hold" and s.theta==s.dark.theta and top.peaks[1]==reference,"暗点完全定格")
	personal_turn()
	advance("look_ready")
	await draw_at("locate",6.)
	advance("look")
	await draw_at("fade-one",.77)
	verify(w.active_layers==[1,0] and w.journey.opacity<.5,"第 1 层先淡出")
	await draw_at("far",1.03)
	await turn_view("far-left",86.,-11.)
	verify(w.active_layers==[1,9] and w.journey.opacity>.99 and w.journey.squeeze==0.,"第 10 层原位出现")
	var distant=w.journey.path(9)
	var stationary=w.journey.path(1)
	var before=[s.reading(),w.all_residual,w.pair_residual,w.station]
	for i in 60:
		s.advance_sweep(2./60.)
		host.refresh(s,0.)
		var near=w.journey.path(9)
		var shift=near.point-distant.point
		verify(shift.x>0. and absf(shift.z)<1e-5 and absf(shift.y)<1e-5,"横向平移")
		verify(shift.distance_to(near.start-distant.start)<.00001 and shift.distance_to(near.finish-distant.finish)<.00001,"第十层刚体平移")
		verify(stationary==w.journey.path(1) and before==[s.reading(),w.all_residual,w.pair_residual,w.station],"显示压缩不改物理结果和本人位置")
	await draw_at("near",.001)
	var initial_z=w.sources[1].z
	await draw_at("following",2.)
	verify(w.sources[1].z>initial_z+.5 and w.station==before[3],"晶面掠过，峰谷同行")
	await draw_at("opposed",2.5)
	await turn_view("left",89.,-56.)
	verify(w.cue=="opposed" and w.pair_residual>.001 and w.pair_residual<.05,"保留实测残幅")
	controls()
	advance("pairs_ready")
	await draw_at("groups",12.)
	advance("pairs")
	for sample in [[1.,1],[1.4,2],[1.4,3],[1.5,8]]:
		await draw_at("pair"+str(sample[1]),sample[0])
		verify(w.active_pairs==sample[1],"先逐对呈现三组，再呈现其余五组")
	await draw_at("collect",3.3)
	verify(w.aggregate>0. and w.aggregate<1.,"八组合波汇聚")
	await draw_at("sum",2.)
	verify(w.cue=="sum" and w.aggregate==1. and w.active_pairs==8 and w.all_residual>.001 and absf(s.signal_value-.0090386466)<1e-7,"全部相消后仍保留残余光强")
	verify(s.begin_restore(),"手动复亮")
	for n in 4:
		host.console_tick=Time.get_ticks_msec()-100
		host.refresh(s,0.)
	verify(rig.mode==3 and g.bragg.visible and not w.visible and g.paths.size()==2 and host.micro_axis.visible,"外部独立操作台")
	eye.rotation=Vector3(deg_to_rad(-11.7),0.,0.)
	await shot("restore")
	verify(s.adjust(s.peak.theta,"step") and not s.restored,"键盘微调不能越过主动松手")
	verify(s.drive("grab","R",[0.,.15,0.]),"复亮重新抓轮")
	s.drive("release","R")
	s.guide.poll(s)
	host.refresh(s,0.)
	verify(s.guide.step=="restored" and s.restored and s.restored.intensity>99.,"有效释放记录")
	await shot("restored")
	wide_range()
	print("CPU ms/update ",performance)
	var result={"method":"Godot simulated desktop camera, XR off","checks":checks,"problems":problems,"frames":report,"averages_ms":performance}
	if render:FileAccess.open(folder.path_join("四幕空间.json"),FileAccess.WRITE).store_string(JSON.stringify(result,"  "))
	print("Crest checks ",checks," failures ",problems.size())
	view.queue_free()
	await process_frame
	quit(0 if problems.is_empty() else 1)


# --xr-mode off --resolution 1600x900 --script <本脚本> -- <目录> capture [帧率] --crest --simulate
# 在主程序场景中按相同顺序播放，不依赖桌面焦点。只旋转演示相机，实际头显始终由玩家控制。
func capture_app(args):
	if DisplayServer.get_name()=="headless" or not "--crest" in args or not "--simulate" in args:
		printerr("录制需要有图形输出并传入 --crest --simulate")
		quit(2)
		return
	folder=args[0]
	DirAccess.make_dir_recursive_absolute(folder)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS,true)
	var fps=int(args[2]) if args.size()>2 and args[2].is_valid_int() else 0
	var game=load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.set_process_input(false)
	game.muted=true
	game.apply_preferences()
	for _n in 3:await process_frame
	game.focused=true
	game.action("confirmFront")
	game.sync()
	game.refresh()
	for _n in 4:await process_frame
	s=game.lab
	verify(s.tour.cue=="launch" and not game.in_vr,"从主程序进入第四步")
	# 使用实际桌面相机。定格时用相同的自由环视角度回看近处，播放时由正式代码跟随。
	var poses_list=[
		["launch",4.4,"entry"],["ride",11.,"ride"],["aligned",4.2,"aligned"],["aligned",3.6,"front"],
		["turn_ready",3.8,"turn-ready"],["turn",11.,"mid"],["turn_hold",3.8,"turn-hold"],
		["look_ready",4.1,"look-ready"],["look",8.3,"look"],["opposed",4.4,"opposed-left"],
		["opposed",3.6,"opposed"],["pairs_ready",3.8,"pairs-ready"],["pairs",7.,"pairs"],
		["collect",3.4,"collect"],["sum",4.8,"sum"],["restore",2.5,"restore"],
		["restore",4.2,"coarse"],["restore",3.8,"fine"],["restored",4.4,"restored"]]
	var frame=0
	var timeline=[]
	for segment in poses_list:
		game.focused=true
		var label=segment[2]
		var step=segment[0]
		if s.tour.cue!=step:
			game.action("beginRestore" if step=="restore" else "nextCue")
		var matching=s.tour.cue==step or (label in ["turn-ready","look-ready","restore"] and game.restore_fade>=0.)
		verify(matching,"录制步骤 "+label+"，当前 "+s.tour.cue)
		if not matching:break
		var steps=maxi(1,roundi(segment[1]*maxi(fps,10)))
		var dt=segment[1]/float(steps)
		var moving=label in ["coarse","fine"]
		var radius=.15 if label=="coarse" else .051
		var target=s.peak.theta+(.144 if label=="coarse" else .002)
		var start=s.theta
		if moving:verify(s.drive("grab","R",[0.,radius,0.],"wheel" if label=="coarse" else "fine"),"演示抓取手轮")
		timeline.append({"first_frame":frame,"frames":steps if fps else 1,"name":label,"cue":step,"seconds":segment[1]})
		for j in steps:
			game.focused=true
			var u=float(j+1)/steps
			if moving:
				var a=deg_to_rad((target-start)*s.hold.ratio*smoothstep(.03,.96,u))
				s.drive("move","R",[radius*sin(a),radius*cos(a),0.])
			game.instrument.console_tick=Time.get_ticks_msec()-roundi(1000.*dt)
			game._process(dt)
			if label in ["aligned","opposed-left"]:
				var right=label=="aligned"
				var turn=smoothstep(.01,.32,u)*(1.-smoothstep(.70,.997,u))
				game.camera.fov=rad_to_deg(2.*atan(lerpf(.63,1.04,turn)))
				game.camera.rotation=Vector3(deg_to_rad(-56.*turn),deg_to_rad((-69. if right else 89.)*turn),0.)
			var snapshot=j==roundi(steps*(.81 if label=="pairs" else .5))
			if not snapshot and not fps:continue
			if snapshot and label in ["turn-ready","mid","turn-hold","look-ready"]:
				var guided=game.instrument.observation.guided
				verify(game.restore_fade<0. and s.tour.cue==step and guided.overhead.is_visible_in_tree()==(label!="look-ready"),"录制使用切换完成后的视角 "+label)
				verify(game.instrument.detector_surface.is_visible_in_tree()==(label=="look-ready"),"第二幕录像不显示前屏 "+label)
			game.panel.invalidate()
			game.refresh()
			await process_frame
			await RenderingServer.frame_post_draw
			var image=root.get_texture().get_image()
			if fps:verify(image.save_jpg(folder.path_join("frame-%05d.jpg"%frame),.968)==OK,"导出画面")
			if snapshot:verify(image.save_jpg(folder.path_join(label+".jpg"),.975)==OK,"主程序摄像机 "+label)
			frame+=1
		if moving:
			s.drive("release","R")
			s.guide.poll(s)
			game.sync()
			game.refresh()
		print("Captured ",label," ",frame)
	verify(s.guide.step=="restored" and s.signal_value>=99.,"主动复亮")
	var result={"version":ProjectSettings.get_setting("application/config/version"),"method":"Main desktop scene, simulated head turns and wheel input, no XR","fps":fps,"frames":frame,"timeline":timeline,"problems":problems}
	FileAccess.open(folder.path_join("capture.json"),FileAccess.WRITE).store_string(JSON.stringify(result,"  "))
	game.queue_free()
	await process_frame
	quit(0 if problems.is_empty() else 1)
