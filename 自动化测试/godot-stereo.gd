extends SceneTree
## 只在这个桌面测试进程内注册临时 XRInterfaceExtension。独立包不包含此脚本。
## 使用正常 XRCamera3D、XRController3D、双层渲染纹理。不会加载或调用系统 VR 运行时。
class LabScene extends "res://main.gd":
	func experiment_interface()->XRInterface:
		return XRServer.primary_interface

class LocalEyes extends XRInterfaceExtension:
	signal session_focussed
	signal session_visible
	signal session_begun
	var focused=true
	var head=Transform3D(Basis(Vector3.UP,.63),Vector3(.37,1.62,-.32))
	var rendered=0
	var rt=RID()
	var eye_count=[0,0]
	var eye_transforms=[Transform3D(),Transform3D()]
	var sz=2160
	var ipd=.064
	func _get_name()->StringName:return &"ComputerStereoTest"
	func _get_capabilities()->int:return XRInterface.XR_STEREO
	func _is_initialized()->bool:return true
	func _initialize()->bool:return true
	func _uninitialize()->void:pass
	func _get_render_target_size()->Vector2:return Vector2(sz,sz)
	func _get_view_count()->int:return 2
	func _get_camera_transform()->Transform3D:return head
	func _get_transform_for_view(view:int,base:Transform3D)->Transform3D:
		var tf=base*head*Transform3D(Basis.IDENTITY,Vector3((view-.5)*ipd,0,0))
		eye_count[view]+=1
		eye_transforms[view]=tf
		return tf
	func _get_projection_for_view(_view:int,aspect:float,near:float,far:float)->PackedFloat64Array:
		var proj=Projection.create_perspective(94.,aspect,near,far)
		var arr=PackedFloat64Array()
		for col in 4:
			for row in 4:arr.append(proj[col][row])
		return arr
	func _pre_draw_viewport(_target:RID)->bool:return true
	func _post_draw_viewport(target:RID,rect:Rect2)->void:
		rt=get_render_target_texture(target)
		rendered+=1
		for i in 2:
			var width=floori(rect.size.x*.5)
			add_blit(target,Rect2(0,0,1,1),Rect2i(i*width,0,width,int(rect.size.y)),true,i,false,Vector2.ZERO,0,0,1,1)
	func get_session_state():
		return OpenXRInterface.SESSION_STATE_FOCUSED if focused else OpenXRInterface.SESSION_STATE_VISIBLE
	func get_display_refresh_rate():return 0.

var sim=LocalEyes.new()
var game
var head=XRPositionalTracker.new()
var hand=XRControllerTracker.new()
var tests=[]
var errors=[]
var output=""
var origin=Transform3D()
var table=[]
var captures=[]
var quick=false
var core_only=false
var raw_samples=[]
var motion_samples=0
var confidence=XRPose.XR_TRACKING_CONFIDENCE_HIGH
func _init():
	call_deferred("run")
func check(ok,label):
	tests.append(label)
	if not ok:
		errors.append(label)
		printerr("FAIL ",label)
		if game and game.in_vr and game.camera:
			var context={"frame":sim.rendered,"timeMs":Time.get_ticks_msec(),"focused":game.focused,"xrFocused":game.allow_xr_input,"headTracked":game.head_tracking,"menu":game.panel.menu,"targeting":game.nav.targeting,"canTurn":game.lab.can_turn,"hold":game.lab.hold,"stage":game.lab.stage,"lastRay":game.latest_target}
			for id in game.controls:
				var h=game.controls[id]
				context[id]={"blocked":h.blocked,"down":h.down,"trigger":h.trigger,"grip":h.grip_ok,"aim":h.aim_ok,"position":str(h.grip.global_position)}
			print("CONTEXT ",JSON.stringify(context))
func frames(n=3):
	for i in n:await process_frame
func pose(t,level=XRPose.XR_TRACKING_CONFIDENCE_HIGH):
	sim.head=t
	head.set_pose("default",t,Vector3.ZERO,Vector3.ZERO,level)
func capture(tag):
	if "--compact" in OS.get_cmdline_user_args() and tag not in ["00-晶面之间","01-总览俯视","02-共同光屏","03-入射俯视","04-出射俯视"]:
		# 路径复核保留完整交互和五个关键位置，省略其他截图的纹理回读和编码时间。
		await frames(7)
		return
	await frames(6)
	await RenderingServer.frame_post_draw
	var rd=RenderingServer.get_rendering_device()
	if not sim.rt.is_valid():
		check(false,"missing target");return
	var fmt=rd.texture_get_format(sim.rt)
	print("stereo size ",fmt.width,"x",fmt.height," x ",fmt.array_layers," fmt ",fmt.format)
	check(fmt.array_layers==2 and fmt.width==sim.sz and fmt.height==sim.sz,"layers "+tag)
	if fmt.array_layers!=2:return
	var full=Image.create_empty(sim.sz*2,sim.sz,false,Image.FORMAT_RGBA8)
	var halves=[]
	for i in 2:
		var data=rd.texture_get_data(sim.rt,i)
		if data.size()!=sim.sz*sim.sz*4:
			check(false,"texture size "+str(data.size()));return
		var eye=Image.create_from_data(sim.sz,sim.sz,false,Image.FORMAT_RGBA8,data)
		if fmt.format in [RenderingDevice.DATA_FORMAT_B8G8R8A8_UNORM,RenderingDevice.DATA_FORMAT_B8G8R8A8_SRGB]:
			for j in range(0,data.size(),4):
				var b=data[j]
				data[j]=data[j+2]
				data[j+2]=b
			eye.set_data(sim.sz,sim.sz,false,Image.FORMAT_RGBA8,data)
		full.blit_rect(eye,Rect2i(0,0,sim.sz,sim.sz),Vector2i(i*sim.sz,0))
		halves.append(eye)
	if has_method("inspect_panel_pixels") and (tag in ["转头读安全须知","转头看装样提示","转头看低手位拖动","手柄外观校准","侧身-低手位滑轨起点"] or tag.begins_with("闭门-")):
		call("inspect_panel_pixels",tag,halves)
	var diff=0
	var edges=[0,0]
	for y in range(1,sim.sz-1,3):
		for x in range(1,sim.sz-1,3):
			if absf(halves[0].get_pixel(x,y).r-halves[1].get_pixel(x,y).r)>.06:diff+=1
			for i in 2:
				if absf(halves[i].get_pixel(x,y).g-halves[i].get_pixel(x+1,y).g)>.04:edges[i]+=1
	captures.append({"name":tag,"leftPose":str(sim.eye_transforms[0]),"rightPose":str(sim.eye_transforms[1]),"eyeSeparation":sim.eye_transforms[0].origin.distance_to(sim.eye_transforms[1].origin),"headHeight":game.camera.global_position.y,"site":game.lab.point,"theta":game.lab.theta,"different":diff,"detail":edges,"ipd":sim.ipd,"head":str(game.camera.global_transform),"stage":game.lab.stage,"condition":game.lab.reading()})
	check(diff>600 and mini(edges[0],edges[1])>180,"different nonblank views "+tag)
	if tag.begins_with("IPD") or tag.begins_with("叠波"):
		check(full.save_png(output.path_join("原始-"+tag+".png"))==OK,"full size "+tag)
	full.resize(2160,1080,Image.INTERPOLATE_LANCZOS)
	check(full.save_png(output.path_join("Godot-"+tag+".png"))==OK,"save "+tag)
func describe(a):
	if a.is_empty():return {}
	a.sort()
	return {"frames":a.size(),"median":a[a.size()/2],"p95":a[ceili(a.size()*.95)-1],"max":a.back(),"over90":a.filter(func(t):return t>1000./90.).size(),"over72":a.filter(func(t):return t>1000./72.).size(),"over90Relaxed":a.filter(func(t):return t>1100./90.).size(),"over72Relaxed":a.filter(func(t):return t>1100./72.).size()}

func measure(name,mode=0):
	if quick:return
	var durations=[]
	var gpu=[]
	var cpu=[]
	var vp=root.get_viewport_rid()
	var calls=[]
	var t0=Time.get_ticks_usec()
	for n in 365:
		if mode==4:
			pose(origin*Transform3D(Basis.from_euler(Vector3(-.35+.24*sin(n*.045),.72*sin(.037*n),0)),Vector3(.21*sin(n*.032),.10*sin(.027*n),.15+.1*cos(n*.05))))
		await process_frame
		var t1=Time.get_ticks_usec()
		if n>=65:
			durations.append((t1-t0)/1000.)
			var g=RenderingServer.viewport_get_measured_render_time_gpu(vp)
			var c=RenderingServer.viewport_get_measured_render_time_cpu(vp)
			if g>0.:gpu.append(g)
			if c>0.:cpu.append(c)
			calls.append(RenderingServer.viewport_get_render_info(vp,RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME))
		t0=t1
	for i in durations.size():raw_samples.append([name,str(i),"%.3f"%durations[i],str(calls[i]),"%.3f"%gpu[i] if gpu.size()==durations.size() else "","%.3f"%cpu[i] if cpu.size()==durations.size() else ""])
	calls.sort()
	var stats={"scene":name,"quality":game.vfx_quality,"wallIntervalMs":describe(durations),"viewportGpuMs":describe(gpu),"viewportCpuMs":describe(cpu),"medianDraws":calls[150]}
	check(durations.size()==300 and (name=="empty" or calls[150]>0),"measured "+name)
	print(JSON.stringify(stats))
	table.append(stats)

