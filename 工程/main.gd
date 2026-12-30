extends Node3D
const Report=preload("res://experiment/Report.gd")
const Lab=preload("res://experiment/Lab.gd")
const Instrument=preload("res://scenes/Instrument.gd")
const Display=preload("res://scenes/MeasurementPanel.tscn")
const FONT=preload("res://assets/NotoSansSC.ttf")
const Config=preload("res://config/Tuning.gd")
const Travel=preload("res://interaction/Locomotion.gd")
const PANEL_OFFSET=Config.PANEL_OFFSET
const PANEL_SIZE=Config.PANEL_SIZE
const PANEL_YAW=Config.PANEL_YAW
const OBSERVERS=Travel.SITES
const Router=preload("res://interaction/InteractionRouter.gd")
var router=Router.new()
var board=preload("res://interaction/MovableBoard.gd").new()
var last_step=""
var last_powder=""
var knob_owner:=""
var knob_capture={}
var knob_valid:=false
var last_help_revision=-1
var last_point=-1
var last_panel_update=0
var last_safety_state=""
var nav=Travel.new()
var recall_frame=Transform3D.IDENTITY
var ray_fade_until:=0
var vfx_quality:=Config.QUALITY
var level:=Config.MASTER_VOLUME
var muted:=false
var audio=preload("res://interaction/Acoustics.gd").new()
var lab=Lab.new()
const Preview=preload("res://experiment/Preview.gd")
var selector
var preview_index=-1
var preview_key=""
var preview_enabled=false
var direct_crest=false
var instrument
var panel=Display.instantiate()
var xr:XRInterface
var in_vr=false
var rig:XROrigin3D
var camera:Camera3D
var stage_view:SubViewport
var screen_view:SubViewport
var screen:TextureRect
var vr_screen:MeshInstance3D
var safety_card:MeshInstance3D
var stage_rect:TextureRect
var header:Control
var help:Label
var mode:Label
var badge:Label
var title:Label
var phase_label:Label
var flash:ColorRect
var last_stage=""
var drag={}
var hold_button={}
var azimuth=0.
var elevation=0.
var zoom=1.
var focus=Vector3.ZERO
var flight_start=0
var wave_time=0.
const Wave=preload("res://physics/WaveFrame.gd")
var scrub_owner=""
var flight_paused_at=-1
var flight_paused_ms=0
var flight_u=0.

func stop_scrub():
	if scrub_owner:router.release(scrub_owner)
	scrub_owner=""
	lab.scrubbing=false

func time_target(start:Vector3,dir:Vector3,active=false):
	if panel.menu or panel.diagnostic or not lab.guide.can_scrub(lab):return null
	var hit=Router.hit(vr_screen,PANEL_SIZE,panel,start,dir,active)
	if not hit or hit.button!="timeline":return null
	return Router.scrub_fraction(hit.pixel)

func scrub(owner,u):
	if u==null or panel.menu or panel.diagnostic or not lab.guide.can_scrub(lab):return
	if (scrub_owner and scrub_owner!=owner) or lab.hold or hold_button or nav.targeting:return
	if not scrub_owner and not router.take(owner,"timeline"):return
	scrub_owner=owner
	lab.scrubbing=true
	lab.frozen=true
	lab.guide.touch()
	lab.guide.time_touched=true
	lab.time_cursor=clampf(u,0.,1.)
	wave_time=Wave.seek(lab.time_cursor,Wave.REFERENCE_DISTANCE,lab.wavelength)
	panel.time_value=lab.time_cursor
	lab.revision+=1

func suspend_flight(now:int,suspended:bool):
	if lab.stage!="flight":return
	if suspended and flight_paused_at<0:
		# 以已经呈现的最后一帧为准，失焦事件可能发生在下一次绘制之前。
		var length_ms=Config.TRANSITION_SECONDS*1000. if lab.entry=="fly" else 230.
		flight_paused_at=mini(now,flight_start+flight_paused_ms+roundi(flight_u*length_ms))
		audio.pause_flight(true)
	elif not suspended and flight_paused_at>=0:
		flight_paused_ms+=now-flight_paused_at
		flight_paused_at=-1
		audio.pause_flight(false)

var armed=false
var pinned_symbol=""
var last_diag=0
var message=""
var focused=true
var controls={}
var ray_hit:MeshInstance3D
var model_cursor:MeshInstance3D
var frame_times=[]
var last_tick_us=0
var gpu_name=""
var crest_side_view:=false
var crest_yaw:=0.
var crest_pitch:=0.
var last_crest_cue:=""
const Journey=preload("res://physics/CrestJourney.gd")
var crest_manual_front:=false
var desktop_w=0.
var desktop_h=0.
var log_file:FileAccess
var last_log_time=0
var previous_hold=""
var saved_file=""
var allow_xr_input=true
var audit_mode=false
var alignment=Transform3D.IDENTITY
var align_pending=false
var anchor=preload("res://interaction/SpatialAnchor.gd").new()
var calibration=preload("res://interaction/ControllerCalibration.gd").new()
var orientation_card=false
var console_eyes=Config.EYE_HEIGHT
var fixed_zone=""
var latest_target={"L":"","R":""}
var head_tracking=false
var entry_pose=Vector3.ZERO
var vr_curtain:MeshInstance3D
var fade_start=-2000
# 第二幕的进出与进入外部操作台共用淡变。完全遮挡时才切换模型。
const RESTORE_FADE=.21
var restore_fade:float=-1.
var fade_action:=""

func experiment_interface()->XRInterface:
	return XRServer.find_interface("OpenXR")

func _ready():
	audit_mode=OS.get_cmdline_user_args().has("--self-test")
	preview_enabled=OS.get_cmdline_user_args().has("--preview")
	direct_crest=OS.get_cmdline_user_args().has("--crest") and not preview_enabled
	lab.preview_mode=preview_enabled or direct_crest
	lab.crest_only=direct_crest
	lab.guide.begin(lab)
	gpu_name=RenderingServer.get_video_adapter_name()
	xr=experiment_interface()
	in_vr=xr!=null and xr.is_initialized() and not audit_mode and not preview_enabled
	# 按次留存试戴记录，后续桌面预演不会覆盖 VR 记录。
	if not preview_enabled and OS.get_cmdline_user_args().has("--vr"):
		var base=OS.get_executable_path().get_base_dir() if OS.has_feature("template") else ProjectSettings.globalize_path("res://")
		var dir=base.path_join("../试戴记录").simplify_path()
		if DirAccess.make_dir_recursive_absolute(dir)==OK:
			var stamp=Time.get_datetime_string_from_system().replace(":","-")
			log_file=FileAccess.open(dir.path_join("Godot-%s-%d.jsonl"%[stamp,OS.get_process_id()]),FileAccess.WRITE)
	if not log_file:log_file=FileAccess.open("user://preview-session.jsonl" if preview_enabled else "user://crest-session.jsonl" if direct_crest else "user://last-session.jsonl",FileAccess.WRITE)
	message="桌面预演"
	if in_vr:
		get_viewport().physics_object_picking=false
		get_viewport().use_xr=true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		message="OpenXR 已初始化，等待头显和双手数据"
		vr_setup()
	else:
		if OS.get_cmdline_user_args().has("--vr"):
			message="未建立 VR 会话 · 当前为桌面预演"
		desktop_setup()
	var parent:Node=self if in_vr else stage_view
	instrument=get_node_or_null("World")
	if not instrument:
		instrument=preload("res://scenes/World.tscn").instantiate()
		parent.add_child(instrument)
	elif parent!=self:
		instrument.reparent(parent,false)
	instrument.build(in_vr)
	model_cursor=instrument.ball(parent,Vector3.ZERO,.012,instrument.mat(Color("ffda62"),true).duplicate())
	model_cursor.name="OpticalPointer"
	model_cursor.material_override.no_depth_test=true
	model_cursor.material_override.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	model_cursor.material_override.render_priority=92
	model_cursor.hide()
	board.name="MovableBoard"
	parent.add_child(board)
	board.desktop=not in_vr
	board.build(instrument)
	board.head_floor=_head_floor
	nav.setup(instrument)
	parent.add_child(audio)
	panel.nav=nav
	panel.calibration=calibration
	calibration.persist=not (audit_mode or preview_enabled or OS.get_cmdline_user_args().has("--simulate") or OS.get_cmdline_user_args().has("--research-test"))
	if calibration.persist:calibration.restore()
	panel.volume=level
	panel.room=audio.ambient_level
	panel.effects=audio.effects_level
	panel.teaching=audio.teaching_level
	panel.quality=vfx_quality
	screen_view=SubViewport.new()
	screen_view.size=Vector2i(720,1000)
	screen_view.disable_3d=true
	screen_view.transparent_bg=not in_vr
	screen_view.render_target_update_mode=SubViewport.UPDATE_ONCE
	add_child(screen_view)
	panel.s=lab
	panel.vr=in_vr
	screen_view.add_child(panel)
	if in_vr:
		make_world_panel(self)
		init_hands()
	else:
		screen.texture=screen_view.get_texture()
		get_viewport().size_changed.connect(layout)
		layout()
	sync()
	if direct_crest and not in_vr:
		mode.text="未连接 VR · 桌面示例" if OS.get_cmdline_user_args().has("--vr") else "第四步试戴  ·  示例数据"
	if not preview_enabled:
		panel.menu="orientation"
		panel.invalidate()
	refresh()
	report_event("startup",{"mode":message,"gpu":gpu_name,"godot":Engine.get_version_info().string,"runtime":runtime_name(),"sessionFocused":in_vr and allow_xr_input})
	apply_preferences()
	if preview_enabled:
		selector=preload("res://ui/PreviewMenu.gd").new()
		add_child(selector)
		Preview.open_menu(self)
	if OS.get_cmdline_user_args().has("--preview-test"):
		call_deferred("test_preview")
	if audit_mode:call_deferred("self_test")
	elif OS.get_cmdline_user_args().has("--research-test") and not in_vr and not preview_enabled:
		call_deferred("test_research")

func make_world_panel(parent):
	instrument.attach_readout_spot(screen_view.get_texture())
	var plane=PlaneMesh.new()
	plane.size=PANEL_SIZE
	plane.orientation=PlaneMesh.FACE_Z
	var material=StandardMaterial3D.new()
	material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture=screen_view.get_texture()
	material.cull_mode=BaseMaterial3D.CULL_DISABLED
	vr_screen=instrument.obj(parent,PANEL_OFFSET,plane,material)
	instrument.wave_world.control_panel=vr_screen
	vr_screen.rotation.y=PANEL_YAW
	board.attach_console(vr_screen)
	# 安全须知有自己的位置和射线命中面。阅读、关闭提示都不会改变仪器右侧屏幕的锚点。
	var front_material=material.duplicate()
	front_material.no_depth_test=true
	front_material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	front_material.render_priority=50
	safety_card=instrument.obj(parent,Vector3.ZERO,plane,front_material)
	safety_card.name="SafetyNotice"
	safety_card.hide()

func control_surface():
	return safety_card if safety_card and safety_card.visible else vr_screen

func report_event(kind:String,payload={}):
	if not log_file:return
	var row={"ms":Time.get_ticks_msec(),"type":kind,"xr":in_vr,"simulated":in_vr and xr!=null and xr.get_name()!="OpenXR","sample":lab.sample,"d":lab.d,"stage":lab.stage,"theta":lab.theta,"two_theta":lab.arm,"intensity":lab.signal_value,"k":lab.k,"owner":lab.hold.get("hand",""),"wavelength":lab.wavelength,"n":lab.n,"observedDark":lab.observed_dark,"windowFocus":focused,"xrFocus":allow_xr_input,"diagnostic":panel.diagnostic,"comparison":lab.other_layer,"best":lab.best,"version":"1.8.1","example":lab.preview_mode}
	if lab.stage=="powder":
		row.erase("d")
		row.erase("best")
		row.erase("n")
		row.merge({"powderPhase":lab.powder.phase,"scanProgress":lab.powder.progress,"round":lab.powder.round_index+1,"peaks":lab.powder.peaks.duplicate(),"matched":lab.powder.found.duplicate()})
	row.merge(payload)
	row.merge({"guide":lab.guide.step,"safety":lab.safety.status(),"on":lab.safety.powered,"door":lab.safety.door,"doorMoving":lab.safety.door_moving(),"doorOwner":lab.safety.door_owner,"cue":lab.tour.cue,"fineRatio":lab.fine_ratio,"sweepProgress":lab.sweep_fraction,"sampleAt":lab.safety.location,"board":board.key})
	# 课上显示的设备诊断和本机事件日志都不提前公开未知间距。
	if lab.tasks.code=="unknown" and lab.tasks.calc!="answer":
		for key in ["d","best","marked"]:row.erase(key)
	log_file.store_line(JSON.stringify(row,"",true,true))
	log_file.flush()

func runtime_name():
	if not in_vr:return "desktop"
	return "OpenXR · %s Hz"%str(xr.call("get_display_refresh_rate")) if xr and xr.has_method("get_display_refresh_rate") else "OpenXR"

func vr_setup():
	rig=preload("res://scenes/Player.tscn").instantiate()
	add_child(rig)
	camera=rig.get_node("Head")
	camera.near=.024
	camera.far=90.
	camera.current=true
	var quad=QuadMesh.new()
	quad.size=Vector2(1,1)
	var shade=StandardMaterial3D.new()
	shade.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.cull_mode=BaseMaterial3D.CULL_DISABLED
	shade.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.no_depth_test=true
	shade.render_priority=127
	vr_curtain=MeshInstance3D.new()
	vr_curtain.mesh=quad
	vr_curtain.material_override=shade
	vr_curtain.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	camera.add_child(vr_curtain)
	vr_curtain.position=Vector3(0,0,-.1)
	vr_curtain.visible=false
	for evt in ["session_stopping","session_loss_pending","session_visible","session_focussed","session_begun"]:
		if xr.has_signal(evt):xr.connect(evt,session_change.bind(evt))
	if xr.has_signal("pose_recentered"):xr.connect("pose_recentered",system_reference_changed)
	allow_xr_input=xr.get_session_state()==OpenXRInterface.SESSION_STATE_FOCUSED

func system_reference_changed():
	# 运行时已经更新参考空间。禁止再次按当前头部方向重置原点。
	cancel()
	anchor.system_change()
	report_event("system_reference",spatial_log())

func spatial_log()->Dictionary:
	return {"basisVersion":anchor.generation,"baseYaw":rad_to_deg(anchor.initial_yaw),
		"headYaw":rad_to_deg(anchor.yaw_of(camera.global_transform)),
		"heightOffset":nav.height_adjust,"console":str(recall_frame),
		"panelDistance":nav.reach,"panelTilt":rad_to_deg(nav.tilt),"boardFolded":board.folded,
		"origin":str(rig.transform) if rig else "desktop","site":lab.point,"target":latest_target.duplicate()}

func request_alignment():
	if lab.stage=="flight":return
	cancel()
	panel.menu="reorient"
	panel.diagnostic=false
	orientation_card=false
	panel.invalidate()
	report_event("orientation_prompt",spatial_log())

func confirm_orientation()->bool:
	if panel.menu not in ["orientation","reorient"]:return false
	if in_vr and (not head_tracking or not allow_xr_input):return false
	var first=panel.menu=="orientation"
	var head=camera.transform if in_vr else Transform3D(Basis.IDENTITY,Vector3.UP*Config.EYE_HEIGHT)
	if not align_head(head):return false
	cancel()
	orientation_card=false
	panel.menu=""
	if first:
		if direct_crest:
			if not Preview.prepare(lab,"chain"):return false
			preview_key="chain"
		else:lab.guide.go(lab,"safety")
	if in_vr:rig.transform=anchor.origin_for(nav.position,nav.height_adjust,camera.position)
	_dock(site_anchor(lab.point if is_micro() else 0))
	sync()
	report_event("confirm_front" if first else "explicit_reorientation",spatial_log())
	panel.invalidate()
	return true

func set_height_adjust(value:float):
	var previous=nav.height_adjust
	nav.height_adjust=clampf(value,-.48,.48)
	if in_vr:rig.position.y+=nav.height_adjust-previous
	elif nav.walking:aim_camera()
	console_eyes=(camera.position.y if in_vr else Config.EYE_HEIGHT)+nav.height_adjust
	_dock(recall_frame.origin,recall_frame.basis.get_euler().y)
	report_event("height_only",spatial_log())

func session_change(evt):
	allow_xr_input=evt=="session_focussed"
	if not allow_xr_input:
		lab.tasks.interrupt(lab)
		suspend_flight(Time.get_ticks_msec(),true)
		head_tracking=false
		cancel()
		frame_times.clear()
		last_tick_us=0
	message="OpenXR · "+str(evt)
	report_event("session",{"state":evt})
	if is_instance_valid(panel):panel.invalidate()

func text_label(p,txt,sz,col):
	var o=Label.new()
	o.text=txt
	var f=FontVariation.new()
	f.base_font=FONT
	f.variation_opentype={TextServerManager.get_primary_interface().name_to_tag("wght"):620 if sz>=22 else 510}
	o.add_theme_font_override("font",f)
	o.add_theme_font_size_override("font_size",sz)
	o.add_theme_color_override("font_color",col)
	o.mouse_filter=Control.MOUSE_FILTER_IGNORE
	o.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	p.add_child(o)
	return o

func desktop_setup():
	var bg=ColorRect.new()
	bg.color=Color("e5efef")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	stage_view=SubViewport.new()
	stage_view.msaa_3d=Viewport.MSAA_2X
	stage_view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	stage_view.own_world_3d=true
	stage_view.audio_listener_enable_3d=true
	add_child(stage_view)
	camera=Camera3D.new()
	camera.fov=41.
	camera.near=.016
	camera.far=100.
	stage_view.add_child(camera)
	camera.current=true
	stage_rect=TextureRect.new()
	stage_rect.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	stage_rect.texture=stage_view.get_texture()
	stage_rect.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(stage_rect)
	flash=ColorRect.new()
	flash.color=Color(0.,.13,.15,0.)
	flash.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(flash)
	screen=TextureRect.new()
	screen.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	screen.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(screen)
	header=ColorRect.new()
	header.color=Color("fdfefd")
	add_child(header)
	title=text_label(header,"晶面之间    /    衍射原理与物相鉴别",24,panel.INK)
	phase_label=text_label(header,"01    测角仪",19,panel.TEAL)
	phase_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	mode=text_label(header,message,17,panel.TEAL if not OS.get_cmdline_user_args().has("--vr") else panel.ORANGE)
	mode.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	badge=text_label(self,"样品 A    ·    理想晶体",18,panel.TEAL)
	help=text_label(self,"沿轮缘拖动调角     ·     鼠标拖动空白处环视     ·     滚轮缩放     ·     Home 复位视角",16,panel.INK)
	help.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	var bg_style=StyleBoxFlat.new()
	bg_style.bg_color=Color(1.,1.,1.,.91)
	bg_style.set_corner_radius_all(12)
	help.add_theme_stylebox_override("normal",bg_style)
	badge.add_theme_stylebox_override("normal",bg_style)
	badge.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER

func layout():
	if in_vr:return
	var area=get_viewport().get_visible_rect().size
	var bar=74.
	var h=minf(area.y-bar-44.,area.x*.39/.72)
	var w=h*.72
	desktop_w=roundf(area.x-w-42.)
	desktop_h=roundf(area.y-bar-57.)
	stage_view.size=Vector2i(int(desktop_w),int(desktop_h))
	stage_rect.size=Vector2(desktop_w,desktop_h)
	stage_rect.position=Vector2(0,bar)
	flash.position=stage_rect.position
	flash.size=stage_rect.size
	screen.position=Vector2(area.x-w-28,bar+(area.y-bar-h)/2)
	screen.size=Vector2(w,h)
	header.size=Vector2(area.x,bar)
	title.position=Vector2(32,0)
	title.size=Vector2(442,bar)
	phase_label.position=Vector2(area.x*.5-152,0)
	phase_label.size=Vector2(304,bar)
	mode.position=Vector2(area.x-451,0)
	mode.size=Vector2(420,bar)
	badge.position=Vector2(24,bar+10)
	badge.size=Vector2(230,45)
	help.size=Vector2(minf(desktop_w-36.,700.),43)
	help.position=Vector2((desktop_w-help.size.x)/2,area.y-50)
	aim_camera()

func is_micro()->bool:
	return lab.microscopic or lab.stage in ["spacing","predict"]

func align_head(head:Transform3D)->bool:
	if not anchor.confirm(head):return false
	alignment=anchor.reference
	console_eyes=anchor.initial_height+nav.height_adjust
	return true

func update_origin():
	if not allow_xr_input:return
	var head=XRServer.get_tracker("head")
	var pose=head.get_pose("default") if head else null
	var valid=pose!=null and pose.has_tracking_data and pose.tracking_confidence==XRPose.XR_TRACKING_CONFIDENCE_HIGH
	if head_tracking!=valid:
		head_tracking=valid
		cancel()
		frame_times.clear()
		last_tick_us=0
		if not valid:
			lab.tasks.interrupt(lab)
			message="等待头部追踪恢复，松开扳机后再抓取"
		else:message="OpenXR · 头部追踪有效"
		report_event("head_tracking",{"tracked":head_tracking})
	if valid and panel.menu in ["orientation","reorient"]:
		# 仅在定位卡上让明显的转向重新居中。轻微的头动不会把确认键移出射线。
		var target=anchor.facing_card(camera.global_transform)
		var yaw_delta=wrapf(anchor.yaw_of(target)-anchor.yaw_of(vr_screen.global_transform),-PI,PI)
		if not orientation_card or absf(yaw_delta)>deg_to_rad(12.) or target.origin.distance_to(vr_screen.global_position)>.24:
			vr_screen.global_transform=target
			orientation_card=true

func apply_preferences():
	var viewport=get_viewport() if in_vr else stage_view
	audio.gain=level
	audio.is_muted=muted
	audio.apply()
	if instrument.flight.qlevel!=vfx_quality or not instrument.has_meta("quality"):
		instrument.set_meta("quality",vfx_quality)
		instrument.laboratory.quality(vfx_quality)
		instrument.wave_world.quality(vfx_quality)
		instrument.flight.qlevel=vfx_quality
		instrument.env.reflected_light_source=Environment.REFLECTION_SOURCE_SKY if vfx_quality>0 else Environment.REFLECTION_SOURCE_DISABLED
		instrument.get_node("KeyLight").directional_shadow_max_distance=[6.,8.,12.][vfx_quality]
	instrument.get_node("KeyLight").shadow_enabled=vfx_quality>0
	viewport.msaa_3d=[Viewport.MSAA_DISABLED,Viewport.MSAA_2X,Viewport.MSAA_4X][vfx_quality]
	panel.invalidate()

func _dock(offset:Vector3,heading:=0.):
	var turn=Basis(Vector3.UP,heading)
	recall_frame=Transform3D(turn,offset)
	board.dock_console(recall_frame,is_micro(),console_eyes,nav.reach,nav.tilt,lab.stage=="micro" and lab.guide.step in ["sweep","cancelled"],lab.stage=="micro" and lab.guide.step in ["restore","restored"])
	if is_micro():instrument.place(offset,heading,console_eyes)
	set_board_site()

func set_board_site():
	var key="micro%d"%lab.point if is_micro() else "task" if lab.guide.simulation(lab) else "result" if lab.stage=="result" else "lab"
	# 读谱时恢复归还前的看板位置。退样时要同时看见完整图谱和左侧架位。
	if lab.stage=="powder" and lab.powder.phase=="unload":key="unload"
	board.set_site(key,recall_frame)

func site_anchor(site:int)->Vector3:
	if site==0 and not is_micro():
		# 调整人与主机的间距，不移动机柜、轴心和可落脚区域。
		return Vector3(0.,0.,clampf(Config.WORK_DISTANCE-.47,-.10,.50))
	return OBSERVERS[site]

func _head_floor()->Vector3:
	if in_vr:return Vector3(camera.global_position.x,nav.position.y,camera.global_position.z)
	return nav.position

func recall_console():
	# 显式回到预设操作位，操作台本身永远不跟随头部。
	if busy() or lab.stage=="flight":return
	visit_site(lab.point if is_micro() else 0)
	report_event("return_to_station",spatial_log())

func relocate(where:Vector3,site:int=-1)->bool:
	if busy() or lab.guide.step in ["flight","front","safety"] or not Travel.clear(where,is_micro()):return false
	if site>=0 and (site>=OBSERVERS.size() or (not is_micro() and site>0) or not where.is_equal_approx(site_anchor(site))):return false
	if lab.stage in ["micro","bragg_task"] and lab.guide.active and site!=lab.point:return false
	if site<0 and not can_travel(where):return false
	var before=lab.reading()
	instrument.recalled_in_desktop=false
	cancel()
	nav.position=where
	if site>=0:lab.point=site
	lab.revision+=1
	panel.menu=""
	armed=false
	if in_vr:
		rig.transform=anchor.origin_for(where,nav.height_adjust,camera.position)
		if site>=0:_dock(site_anchor(site))
	elif site>=0 and not nav.walking:
		home()
	else:
		nav.walking=true
		if site>=0 and is_micro():nav.look_at_site(site)
		elif site==0:
			nav.yaw=0.
			nav.pitch=-.37
		aim_camera()
		if site>=0:_dock(site_anchor(site))
	ray_fade_until=Time.get_ticks_msec()+130
	panel.invalidate()
	report_event("view_selected" if site>=0 else "teleport",spatial_log().merged({"position":str(where),"unchanged":before==lab.reading()}))
	return true

func micro_badge()->String:
	if lab.stage=="bragg_task":return "三维对照    ·    "+lab.tasks.C.TITLES[lab.tasks.code]
	if lab.stage=="micro":
		if lab.tour.is_overhead():return "16 层    ·    反射方向 ↑"
		if lab.guide.step=="path":return "相邻两层    ·    波形截面"
		if lab.tour.cue in ["look_ready","look","opposed"]:return "第 2、10 层    ·    同一截面"
		if lab.tour.cue in ["launch","ride"]:return "第 2 层    ·    参考波峰"
		if lab.guide.step in ["restore","restored"]:return "外部观察    ·    手动复亮"
		return "16 层    ·    出射方向"
	return Travel.TITLES[lab.point]

func visit_site(site:int):
	if site<0 or site>=OBSERVERS.size() or (site!=0 and not is_micro()):return
	if relocate(site_anchor(site),site):
		last_point=lab.point
		lab.guide.touch()
		if is_micro():
			instrument.observation.visit(site)
			if badge:badge.text=micro_badge()
		update_task_help()

func can_travel(where=null)->bool:
	if busy() or panel.menu or panel.diagnostic or lab.guide.step in ["front","safety","flight"]:return false
	var mic=is_micro()
	if mic and (lab.point!=2 or (lab.stage=="micro" and lab.guide.active)):return false
	if where==null:return true
	if not Travel.clear(where,mic) or (mic and where.distance_to(OBSERVERS[2])>Config.SCREEN_TRAVEL):return false
	if not board.clear_foot(where):return false
	# 为即将出现的复亮轮留出位置，避免切换阶段时手轮穿过身体。
	if mic and not Travel.clear_of_panel(where,instrument.micro_rail.global_transform,Vector2(.94,.1),.32):return false
	return true

func busy()->bool:
	return restore_fade>=0. or knob_owner!="" or not lab.hold.is_empty() or not hold_button.is_empty() or scrub_owner!="" or board.holder!="" or (instrument!=null and (instrument.observation.holder!="" or instrument.bay.carrier!="" or instrument.bay.door_owner!="" or instrument.laboratory.held_by!=""))

func set_walk(active:bool):
	if in_vr or focused_board() or (lab.stage in ["micro","bragg_task"] and lab.guide.active) or lab.guide.step in ["front","safety","flight"] or busy():return
	cancel()
	nav.walking=active
	if lab.point>=OBSERVERS.size():lab.point=0
	if active:
		nav.position=site_anchor(lab.point)
		if is_micro():nav.look_at_site(lab.point)
		else:
			nav.yaw=0.
			nav.pitch=-.37
		if is_micro():_dock(site_anchor(lab.point))
		aim_camera()
	else:home()
	panel.invalidate()

func _pulse(hand:String,strength:=.28,seconds:=.032):
	if hand not in ["L","R"] or not controls.has(hand):return
	nav.pulse_count+=1
	if in_vr and xr and xr.get_name()=="OpenXR" and allow_xr_input and controls[hand].grip_ok:
		controls[hand].grip.trigger_haptic_pulse("haptic",0.,strength,seconds,0.)

func home(preserve_position:=false):
	crest_side_view=false
	crest_manual_front=true
	crest_yaw=0.
	crest_pitch=0.
	if preserve_position:
		_dock(site_anchor(lab.point if is_micro() else 0))
		return
	var mic=is_micro()
	instrument.recalled_in_desktop=false
	if lab.point>=OBSERVERS.size() or not mic:lab.point=0
	nav.position=site_anchor(lab.point)
	if nav.walking:
		if mic:nav.look_at_site(lab.point)
		else:
			nav.yaw=0.
			nav.pitch=-.37
	azimuth=0.
	elevation=.0 if mic else .155
	zoom=1.
	focus=nav.position+Vector3(0,1.60,-1.95) if mic else Vector3(-.15,1.34,-1.04)

	if in_vr:
		rig.transform=anchor.origin_for(nav.position,nav.height_adjust,camera.position)
		_dock(nav.position)
	else:
		_dock(nav.position)
		aim_camera()

func focused_board()->bool:
	return lab.guide.step in ["interlude","report"] or (lab.stage=="powder" and lab.guide.powder_page(lab)>=3)

func knob_target(start,dir)->Dictionary:
	if lab.stage!="bragg_task" or panel.menu or panel.diagnostic or nav.targeting:return {}
	var handle=instrument.observation.guided.bragg.handle_hit(start,dir)
	if handle and board.blocks_ray(start,dir,start.distance_to(handle.point)):return {}
	return handle

func take_knob(owner:String,hit:Dictionary)->bool:
	if owner not in ["mouse","R"] or not hit or busy() or lab.stage!="bragg_task":return false
	if not router.take(owner,"variable"):return false
	knob_capture=hit
	knob_owner=owner
	knob_valid=true
	lab.guide.touch()
	_pulse(owner)
	return true

func turn_knob(start,dir):
	var bragg=instrument.observation.guided.bragg
	var value=bragg.handle_value(knob_capture,start,dir)
	knob_valid=value!=null
	if not knob_valid:return null
	lab.tasks.model_value(lab,value)
	var point=knob_capture.plane.intersects_ray(start,dir)
	show_cursor(start,point)
	return point

func end_capture(owner:String,commit:bool):
	if owner and owner==knob_owner:
		knob_owner=""
		knob_capture={}
		if lab.stage=="bragg_task":lab.tasks.model_release(lab,commit and knob_valid)
		knob_valid=false
		lab.revision+=1
		lab.guide.touch()

func aim_camera():
	if in_vr or desktop_h<=0:return
	camera.fov=78. if nav.walking else 68. if is_micro() else 45.
	if nav.walking:
		nav.view(camera)
	elif focused_board():
		# 电脑收尾后镜头正对原有左板，保持单份报告。头显中的设备和屏幕保持原位。
		var d=maxf(.78,.94*desktop_h/desktop_w)
		var n=board.global_basis.z.normalized()
		camera.position=board.global_position+n*d
		camera.look_at(board.global_position)
	elif lab.stage in ["micro","bragg_task"] and lab.guide.active:
		var aspect=desktop_w/desktop_h
		var section=lab.point==1
		camera.position=nav.position+Vector3.UP*(1.54 if section else instrument.observation.eye_height)
		if section:
			camera.fov=rad_to_deg(2.*atan(maxf(.49,.62/aspect)))
			camera.look_at(camera.position+Basis(Vector3.UP,deg_to_rad(8.))*Vector3.FORWARD*2.1-Vector3.UP*.065)
		elif lab.guide.step in ["restore","restored"]:
			camera.fov=rad_to_deg(2.*atan(maxf(.751,.70/aspect)))
			camera.rotation=Vector3(deg_to_rad(-11.7),0.,0.)
		elif lab.tour.is_overhead():
			# 竖直正视，按模型的宽和高留出边缘，窄窗口也能看全 16 层。
			var extent=instrument.observation.guided.overhead.SIZE*.5
			camera.fov=rad_to_deg(2.*atan(maxf(extent.y,extent.x/aspect)*1.12/2.55))
			camera.rotation=Vector3.ZERO
		elif crest_side_view:
			camera.fov=rad_to_deg(2.*atan(maxf(1.04,1.02/aspect)))
			camera.rotation=Vector3(deg_to_rad(crest_pitch),deg_to_rad(crest_yaw),0.)
		else:
			var inbound=lab.tour.cue in ["launch","ride"]
			camera.fov=rad_to_deg(2.*atan(maxf(.79 if inbound else .63,(.93 if inbound else .53)/aspect)))
			camera.rotation=Vector3(deg_to_rad(-23. if inbound else 0.),0.,0.)
			_desktop_bend()
	else:
		var aspect=desktop_w/desktop_h
		var radius=(1.95 if is_micro() else maxf(2.78,3.65/aspect))*zoom
		camera.position=focus+radius*Vector3(sin(azimuth)*cos(elevation),sin(elevation),cos(azimuth)*cos(elevation))
		if not is_micro():
			camera.position.y=clampf(camera.position.y,.21,3.43)
			camera.position.x=clampf(camera.position.x,-4.72,4.72)
			camera.position.z=clampf(camera.position.z,-3.9,3.75)
		camera.look_at(focus)
	update_task_help()

func _desktop_bend():
	# 桌面帮助只改变观察方向。手动环视优先，头显全程使用真实追踪。
	if in_vr or crest_side_view or crest_manual_front or lab.tour.cue not in ["ride","look"]:return
	var t:float=lab.tour.elapsed
	if lab.tour.cue=="look":
		var side=smoothstep(.22,1.86,t)*(1.-smoothstep(6.77,8.3,t)) if lab.auto_turn else 0.
		var down=smoothstep(1.92,3.99,t)
		camera.fov=rad_to_deg(2.*atan(lerpf(maxf(.63,.53/(desktop_w/desktop_h)),maxf(1.06,1.02/(desktop_w/desktop_h)),side)))
		camera.rotation=Vector3(deg_to_rad(-side*(18.+37.*down)),deg_to_rad(side*(81.+8.*down)),0.)
		return
	var pitch=-23.
	var yaw=0.
	var factor=0.
	if lab.auto_turn and t<Journey.RIDE_LEG+Journey.REST+Journey.FADE*.5:
		var glance=smoothstep(1.04,2.68,t)
		var bend=smoothstep(3.62,4.88,t)
		yaw=lerpf(-67.*glance,-30.,bend)
		pitch=lerpf(-23.-31.*glance,-74.,bend)
		factor=glance
	elif lab.auto_turn:
		var bend=1.-smoothstep(6.04,7.40,t)
		var glance=smoothstep(7.61,9.22,t)*(1.-smoothstep(9.68,11.,t))
		yaw=-69.*glance
		pitch=-23.-43.*bend-33.*glance
		factor=maxf(bend,glance)
	camera.fov=rad_to_deg(2.*atan(maxf(.79,.93/(desktop_w/desktop_h))+.25*factor))
	camera.rotation=Vector3(deg_to_rad(pitch),deg_to_rad(yaw),0.)

func update_task_help():
	if in_vr or not help:return
	last_help_revision=lab.revision
	var hint="拖动空白处环视   ·   滚轮缩放   ·   F1 辅助菜单   ·   Home 复位视图"
	var step=lab.guide.step
	if nav.walking and (not is_micro() or lab.point==2):hint="WASD 漫游   ·   拖动环视   ·   右键选点、左键确认   ·   F 返回"
	elif step=="front":hint="点击右侧「确认正前方」或按回车开始"
	elif step=="safety":hint="阅读安全须知，点击右侧按钮继续"
	elif step=="pair" and lab.preview_mode and preview_key=="peak":hint="点右侧的「看亮峰」与「看暗点」来回对照   ·   F2 返回"
	elif step in lab.guide.PHYSICAL:
		hint={"pick":"按住左侧高亮样品，拖向中央槽","open":"按住门把手向右拉，松手让门滑到位","load":"把样品拖到中央金色装样槽，松开鼠标","close":"托架停稳后，向左拉动把手关门","power":"点击两轮之间的红色 Power On 按钮","power_off":"点击绿色 Power Off，确认警示灯熄灭","unlock":"向右拉动把手，松手开门","remove":"将送出的样品拖回左侧架位","return":"把样品拖回左侧高亮的原架位","empty":"向左拉回空柜门，结束本次测量"}[step]
		if lab.safety.door_moving():hint="等待柜门停稳"
		elif step=="close" and not lab.safety.seated:hint="托架正在将样品送到中央"
		elif step=="remove" and lab.safety.carrier_position>0.:hint="托架正在退样"
	elif step=="report":hint="左侧为示例报告   ·   示例数据不写入个人报告   ·   F2 返回目录" if lab.preview_mode else "左侧为本次报告   ·   右侧可导出报告或进入自由探索   ·   F1 辅助菜单"
	elif step=="interlude":hint="对照三次读数   ·   点击右侧「继续」" if lab.guide.summary_page==0 else "实验一的记录已保留   ·   点击右侧「开始实验二」"
	elif step=="powder":
		match lab.powder.phase:
			"compare":hint="沿同一条横轴比较三份图谱的峰位，再点「进行判断」"
			"scanning":hint="自动扫描中，观察光斑变亮时左板出现的峰"
			"answer":hint="选择样品 X 中存在的晶相，可多选，然后提交"
			"intro":hint="点击右侧「先测石英」，依次测量石英、方解石和样品 X"
			_:hint="观察左侧图谱   ·   按右侧提示继续"
	elif lab.stage=="bragg_task":hint="拖动绿色圆点改变条件   ·   滚轮缩放   ·   拖动其余部分移动模型"
	elif step=="flight":hint="沿入射光束进入晶体   ·   可随时跳过"
	elif lab.stage=="micro":
		if lab.point==1:
			hint="滚轮缩放光路   ·   左键拖动模型   ·   Home 复位视图   ·   F1 辅助菜单"
		elif lab.tour.is_overhead():
			hint="左键拖动晶格    ·    滚轮缩放    ·    Home 复位视图    ·    F1 辅助菜单"
		elif step in ["restore","restored"]:
			hint="拖动轮缘，松手确认   ·   ← → 微调   ·   滚轮缩放   ·   Home 复位"
		else:
			hint="L 左看    R 右看    ↓ 低头    空格回正    ·    右键环视    ·    F1 辅助菜单"
	elif is_micro() and lab.point in [1,3,4]:hint="指向局部并滚动鼠标缩放   ·   T 观察位   ·   拖动青色把手移动看板"
	elif lab.guide.can_scrub(lab):hint="按住右侧宽滑轨来回拖动，松开定格   ·   T 观察位"
	elif lab.can_turn:hint="按住轮缘转动   ·   ← → 微调   ·   拖动看板上沿让出视线   ·   Home 复位"
	elif is_micro():hint="指向层编号或箭头   ·   T 观察位   ·   拖动青色把手移动看板"
	elif step=="task" and lab.tasks.code=="count":
		hint="正在计数   ·   需要中断可点「停止计数」" if lab.tasks.counting else "位置已锁定   ·   选择计数时间，再采集   ·   点「重新选位置」可调角"
	elif step=="task" and lab.tasks.code=="unknown":
		hint="核对完成   ·   按绿色 Power Off 关机，再卸样归还" if lab.tasks.calc=="answer" else "读数已锁定   ·   按右侧提示逐步反算间距，或重新测量"
	elif step=="task" and lab.tasks.code=="scan":
		hint="本轮仅记录实际采样点   ·   可继续或停止" if lab.tasks.state=="pause" else "本轮仅记录实际采样点   ·   可暂停或停止" if lab.tasks.state=="run" else "在右侧选择步长   ·   完成扫描后可叠加理论线"
	elif step=="task" and lab.tasks.manual_mode:hint="手动复测完成   ·   比较峰位后可回到自动对照"
	elif step=="task":hint="右侧按步骤操作   ·   拖动看板上沿调整位置   ·   "+("示例数据不写入个人报告" if lab.preview_mode else "辅助菜单可导出数据")
	if direct_crest and step=="restored":hint="本次试戴使用示例数据   ·   可重复体验或结束试戴"
	if help.text!=hint:help.text=hint

func sync():
	lab.guide.poll(lab)
	var step=lab.guide.step
	var powder_phase=lab.powder.phase if lab.stage=="powder" else ""
	var changed=lab.stage!=last_stage or step!=last_step or last_powder!=powder_phase
	var was_reading=last_step in ["interlude","report"] or last_powder in ["compare","answer","evidence","identified"]
	last_powder=powder_phase
	var zone="crystal" if is_micro() else "ride" if lab.stage=="flight" else "lab"
	var moved=zone!=fixed_zone or (is_micro() and last_point!=lab.point)
	if not in_vr and lab.stage=="micro" and last_crest_cue!=lab.tour.cue:
		last_crest_cue=lab.tour.cue
		crest_manual_front=false
		if badge:badge.text=micro_badge()
		if lab.point==2:
			if step in ["restore","restored"] or last_crest_cue in ["turn_ready","look_ready","pairs_ready","launch"]:
				crest_side_view=false
			aim_camera()
	if not changed and not moved:
		# 一个探索步骤内也会切换手轮、滑轨或计算器。只更新提示，不重置视角和面板。
		if not in_vr and (step=="task" or step in lab.guide.PHYSICAL) and last_help_revision!=lab.revision:update_task_help()
		return
	fade_start=Time.get_ticks_msec() if last_stage=="flight" and lab.stage=="micro" else -2000
	last_stage=lab.stage
	last_step=step
	last_point=lab.point
	if changed:
		if panel.menu not in ["orientation","reorient"]:panel.menu=""
		panel.zoom_phase=false
		panel.explain=false
		panel.diagnostic=false
		pinned_symbol=""
		lab.highlight_symbol=""
		panel.hot=""
		hold_button={}
		if focused_board() or (lab.stage=="powder" and powder_phase=="scanning"):
			if not in_vr or board.can_deploy(_head_floor(),false):board.folded=false
		if scrub_owner and not lab.guide.can_scrub(lab):stop_scrub()
	if moved:
		cancel()
		fixed_zone=zone
		if zone!="ride":home()
	if is_micro() and moved:instrument.observation.visit(lab.point)
	if changed and step=="restore":_dock(nav.position)
	if zone=="ride" and changed:
		flight_paused_at=-1
		flight_paused_ms=0
		flight_u=0.
		entry_pose=alignment*camera.position if in_vr else camera.global_position
		if not in_vr and (entry_pose.z<-.32 or entry_pose.y<1.37 or absf(entry_pose.x)>1.9):
			entry_pose=Vector3(.32,2.05,1.52)
		nav.walking=false
		panel.cutaway=true
		instrument.laboratory.set_cutaway(true)
	set_board_site()
	if not in_vr:
		if focused_board():
			nav.walking=false
			aim_camera()
		elif last_stage=="select" or (was_reading and not is_micro()):home()
		var chapter=lab.guide.current(lab)[0]
		phase_label.text=("%02d    "%(chapter+1) if chapter<6 else "")+lab.guide.CHAPTERS[chapter]
		badge.text="样品 A    ·    教学仪器"
		badge.visible=not (lab.stage=="micro" and lab.point==2 and step in ["sweep","cancelled"])
		if lab.stage=="powder":
			phase_label.text="实验二   ·   "+lab.guide.POWDER_CHAPTERS[lab.guide.powder_page(lab)]
			badge.text=("三份样品    ·    已归还" if lab.guide.powder_page(lab)>=3 else ("样品 X" if lab.powder.round_index==2 else lab.powder.sample_name())+"    ·    封装粉末")
		elif step=="interlude":
			phase_label.text="实验一完成"
			badge.text="样品 A    ·    已归还"
		elif is_micro():badge.text=micro_badge()
		elif step=="flight":badge.text="沿入射光束进入"
		elif lab.tasks.active(lab):badge.text="模拟对照  ·  "+lab.tasks.C.TITLES[lab.tasks.code] if not lab.safety.unknown else "编号样品    ·    鉴定"
		elif step in ["select","report"]:badge.text="已关机    ·    样品已归还"
		update_task_help()
		flash.color.a=0
	report_event("stage",spatial_log())
	panel.invalidate()

func cancel():
	end_capture(knob_owner,false)
	if instrument and instrument.observation:instrument.observation.release(instrument.observation.holder)
	if model_cursor:model_cursor.visible=false
	if instrument and instrument.laboratory and instrument.laboratory.held_by:instrument.laboratory.put_book(instrument.laboratory.held_by)
	if instrument and instrument.bay:
		for h in ["L","R","mouse"]:instrument.bay.release_active(lab,h,false)
	board.release(board.holder)
	router.cancel()
	stop_scrub()
	nav.stop()
	nav.both=false
	nav.inhibit={"L":true,"R":true}
	if ray_hit:ray_hit.visible=false
	lab.release()
	lab.ready_control("")
	drag={}
	hold_button={}
	if panel:
		panel.hot=""
		panel.invalidate()
	lab.point_at(0)
	for h in controls.values():
		h.blocked=true
		h.alt_blocked=true
		h.alt_down=false
		h.down=false
		h.grip_ok=false
		h.aim_ok=false
		h.trigger=0.
		h.squeeze=0.
		h.drag={}
		h.beam.visible=false
		h.marker.visible=false

func release(owner,commit:=true):
	end_capture(owner,commit)
	instrument.observation.release(owner)
	if instrument.laboratory.held_by==owner:instrument.laboratory.put_book(owner)
	if instrument.bay.busy(owner):
		instrument.bay.release_active(lab,owner,commit)
		sync()
		if commit and not lab.safety.message:_pulse(owner,.31,.04)
		report_event("release_item",{"by":owner,"commit":commit,"reason":lab.safety.message})
	if board.holder==owner:
		board.release(owner)
		report_event("board_move",spatial_log().merged({"layout":str(board.layouts[board.key])}))
	if scrub_owner==owner:
		report_event("scrub_end",{"by":owner,"cursor":lab.time_cursor})
		stop_scrub()
	if hold_button.get("owner")==owner:hold_button={}
	router.release(owner)
	lab.drive("release" if commit else "lost",owner)
	if owner=="mouse":drag={}

func try_item(hand,start,dir,grip=null)->bool:
	var bay=instrument.bay
	if not lab.guide.instrument_enabled(lab) or lab.guide.simulation(lab):return false
	if not board.target_clear(start,dir,grip) or not bay.begin(lab,hand,start,dir,grip):return false
	if bay.busy(hand):router.take(hand,"door" if bay.door_owner==hand else "sample")
	_pulse(hand,.12 if lab.safety.message else .36)
	sync()
	report_event("item",{"by":hand,"object":bay.last_target,"reason":lab.safety.message})
	return true

func try_board(hand,start,dir,grip=null)->bool:
	if busy() or not board.grab(hand,start,dir,grip):return false
	router.take(hand,"board")
	lab.guide.touch()
	_pulse(hand)
	return true

func save_result():
	if not lab.preview_mode and not lab.guide.allowed(lab,"saveReport"):return
	if lab.preview_mode:
		panel.export_note="示例数据不写入个人报告"
		panel.menu="saved"
		panel.invalidate()
		return
	var base=OS.get_executable_path().get_base_dir() if OS.has_feature("template") else ProjectSettings.globalize_path("res://")
	var directory=base.path_join("../试戴记录/个人报告").simplify_path()
	var source="PICO 串流" if in_vr else "电脑体验"
	if audit_mode or (in_vr and xr and xr.get_name()!="OpenXR"):
		directory=OS.get_user_data_dir().path_join("测试报告")
		source="自动验证"
	saved_file=Report.save(lab,source,directory)
	if not saved_file:
		saved_file=Report.save(lab,source,OS.get_user_data_dir().path_join("个人报告"))
	panel.export_note="已保存到「试戴记录 / 个人报告」" if saved_file and saved_file.get_base_dir()==directory else "已保存到用户目录下的「个人报告」" if saved_file else "保存未成功，请检查文件夹写入权限"
	if audit_mode:panel.export_note="自动检查已写入隔离的测试目录" if saved_file else "报告未能写入"
	panel.menu="saved"
	report_event("report",{"ok":not saved_file.is_empty()})

func action(id:String,owner="mouse"):
	if not focused or id=="" or id.begins_with("arrow_"):return
	if panel.menu in ["orientation","reorient"]:
		if id=="confirmFront":confirm_orientation()
		elif id=="cancelFront" and panel.menu=="reorient":
			orientation_card=false
			panel.menu="settings"
			_dock(recall_frame.origin)
			panel.invalidate()
		return
	if id.begins_with("hand_") and panel.menu=="hands":
		calibration.change(id)
		panel.invalidate()
		return
	if busy() or not lab.guide.allowed(lab,id):return
	if panel.diagnostic and id not in ["align","diag","closeMenu"]:return
	if panel.menu and (id.begins_with("powder") or id in ["startPowder","nextSummary","restartCrest"] or id.begins_with("do_") or id.begins_with("task_") or id in ["peak","dark","plus","minus","fly","enter","findDark","screenSite","result","beginRestore","nextCue","skipRide","pausePair","pauseSweep","replaySweep","freeze","slow","finishUnknown","acceptSafety","remeasure"]):return
	if id=="reset" and panel.menu!="requestReset":return
	if nav.targeting:nav.stop()
	lab.guide.touch()
	_pulse(owner,.16,.021)
	if panel.menu=="tools" and id!="tools":panel.menu=""
	if id not in ["peak","dark","mute","fly"]:audio.play("tap")

	if id in ["quality0","quality1","quality2"]:
		vfx_quality=int(id.right(1))
		panel.quality=vfx_quality
		apply_preferences()
	if id in ["roomMore","roomLess","fxMore","fxLess","eduMore","eduLess"]:
		var delta=.1 if id.ends_with("More") else -.1
		if id.begins_with("room"):audio.ambient_level=clampf(audio.ambient_level+delta,0.,1.)
		elif id.begins_with("edu"):audio.teaching_level=clampf(audio.teaching_level+delta,0.,1.)
		else:audio.effects_level=clampf(audio.effects_level+delta,0.,1.)
		panel.room=audio.ambient_level
		panel.effects=audio.effects_level
		panel.teaching=audio.teaching_level
		apply_preferences()
	if id in ["mute","volUp","volDown"]:
		if id=="mute":muted=not muted
		else:
			level=clampf(level+(.1 if id=="volUp" else -.1),0.,1.)
			muted=false
		panel.volume=level
		panel.muted=muted
		apply_preferences()
	if id=="startPowder" or id.begins_with("powder"):
		if lab.guide.powder_action(lab,id) and id=="powderSubmit" and lab.powder.phase=="evidence":
			audio.play("mark")
			_pulse(owner,.44,.07)
	elif id.begins_with("task_"):
		lab.guide.task_start(lab,id.trim_prefix("task_"))
	elif id.begins_with("do_"):
		lab.tasks.act(lab,id)
	elif id.begins_with("site_"):
		visit_site(id.trim_prefix("site_").to_int())
	match id:
		"nextSummary":
			if lab.guide.next_summary(lab):update_task_help()
		"restartCrest":
			if direct_crest:
				cancel()
				lab.reset()
				instrument.observation.reset_all()
				Preview.prepare(lab,"chain")
				home()
		"acceptSafety":lab.guide.go(lab,"open")
		"findDark":lab.guide.go(lab,"dark")
		"screenSite":
			if lab.guide.step=="path":lab.begin_sweep()
			else:visit_site(2)
		"pausePair","pauseSweep":lab.frozen=not lab.frozen
		"nextCue","skipRide":
			if id=="nextCue" and lab.tour.cue in ["aligned","turn_hold"]:
				fade_action=id
				restore_fade=0.
			else:lab.tour.act(lab,id)
		"replaySweep":
			# 同一幕中途重播也要恢复桌面引导视线。头显只跟踪佩戴者的真实朝向。
			if lab.tour.act(lab,id) and not in_vr and lab.point==2:
				crest_side_view=false
				crest_manual_front=false
				aim_camera()
		"autoTurn":
			lab.auto_turn=not lab.auto_turn
			lab.revision+=1
		"fineRatio":
			lab.fine_ratio=1500. if lab.fine_ratio==1000. else 1000.
			lab.revision+=1
		"beginRestore":
			fade_action=id
			restore_fade=0.
		"remeasure":lab.guide.remeasure(lab)
		"freeze":
			lab.frozen=not lab.frozen
			lab.time_cursor=-1.
		"slow":lab.slow=not lab.slow
		"zoomPlus","zoomMinus","zoomReset":
			if id=="zoomReset":instrument.observation.reset_zoom()
			else:instrument.observation.zoom_center(1.24 if id=="zoomPlus" else 1./1.24)
		"boardReset","boardFold":
			var reset=id=="boardReset"
			if not reset and not board.folded:
				board.folded=true
				report_event("board_fold",spatial_log())
			elif not board.can_deploy(_head_floor(),reset):
				# 看板收起后，学生可能已经传送到原位置。保留原布局，等待学生主动退开。
				panel.menu="boardBlocked"
				report_event("board_blocked",spatial_log().merged({"requested":id}))
			else:
				if reset:board.reset_layout()
				else:board.folded=false
				report_event("board_reset" if reset else "board_unfold",spatial_log())
		"review":
			panel.review_index=maxi(0,lab.guide.history.size()-1)
			panel.menu="review"
		"reviewPrev","reviewNext":panel.review_index=clampi(panel.review_index+(-1 if id=="reviewPrev" else 1),0,maxi(0,lab.guide.history.size()-1))
		"readings","requestReset","formula":panel.menu=id
		"finishUnknown":lab.guide.conclude_unknown(lab)
		"result":lab.result()
		"study":lab.guide.to_menu(lab)
		"mainReport":lab.guide.to_report(lab)

		"align":request_alignment()
		"hands":panel.menu="hands"
		"previewMenu":
			if preview_enabled:Preview.open_menu(self)
		"demoPeak","demoDark":
			if lab.preview_mode and lab.peak and lab.dark:
				lab.theta=lab.peak.theta if id=="demoPeak" else lab.dark.theta
				lab.revision+=1
		"diag":
			panel.diagnostic=not panel.diagnostic
			panel.menu=""
		"cutaway":
			panel.cutaway=not panel.cutaway
			instrument.laboratory.set_cutaway(panel.cutaway)
		"planes":lab.show_planes=not lab.show_planes

		"peak","dark":
			var ok=lab.guide.mark(lab,id)
			audio.play("mark" if ok else "tap")
			if ok:_pulse(owner,.48,.065)
		"minus","plus":lab.step(-1 if id=="minus" else 1)
		"reset":
			cancel()
			lab.reset()
			instrument.observation.reset_all()
			board.reset_layout()
			lab.guide.go(lab,"safety")
			nav.walking=false
			# 重开可能发生在实验室侧面。只回到固定站位，保留首次确认的方向、身高与手柄校准。
			home()
			report_event("restart_at_station",spatial_log())
			panel.menu=""
			panel.cutaway=true
			instrument.laboratory.set_cutaway(true)
			board.folded=false
			saved_file=""
		"enter","fly":
			if lab.enter(id=="fly"):
				flight_start=Time.get_ticks_msec()
				panel.menu=""
				lab.guide.go(lab,"flight")
		"skip":lab.arrive()

		"teleport","locations":
			panel.menu="locations"
			nav.pending=-1
		"land":
			if nav.pending>=0:visit_site(nav.pending)
		"bestView":
			if not in_vr:nav.walking=false
			if panel.menu=="settings":panel.menu=""
			if is_micro():instrument.observation.reset_zoom()
			if lab.guide.step=="safety":home()
			else:visit_site(lab.point if is_micro() else 0)
			board.reset_layout()
			board.folded=false
			if not in_vr and focused_board():aim_camera()
		"recall":recall_console()
		"saveReport":save_result()
		"tools":panel.menu="tools"
		"settingsBack":panel.menu="settings"

		"guide":panel.menu="guide"
		"sound":panel.menu="sound"
		"settings":
			panel.menu="settings"
		"closeMenu":
			panel.diagnostic=false
			panel.menu=""
			nav.pending=-1
			nav.stop()
		"roam":
			panel.menu=""
			set_walk(not nav.walking)
		"height":
			if in_vr and head_tracking:set_height_adjust(Config.EYE_HEIGHT-camera.position.y)
		"nearPanel","farPanel","tiltUp","tiltDown":
			if id in ["nearPanel","farPanel"]:nav.reach=clampf(nav.reach+(-.06 if id=="nearPanel" else .06),.84,1.22)
			else:nav.tilt=clampf(nav.tilt+(.0872665 if id=="tiltUp" else -.0872665),-.35,.44)
			_dock(recall_frame.origin,recall_frame.basis.get_euler().y)
			report_event("panel_adjust",spatial_log().merged({"requested":id}))
		"defaults":
			nav.reach=1.
			nav.tilt=Config.PANEL_TILT
			home(true)
			report_event("panel_defaults",spatial_log())


		"end":
			report_event("finish",{"peak":lab.peak,"dark":lab.dark,"restored":lab.restored,"B":lab.peak_b,"prediction":lab.prediction,"spans":lab.spans,"explorations":lab.study.summary(lab)})
			get_tree().quit()
	sync()
	report_event("action",{"id":id,"by":owner,"attempts":lab.attempts.size(),"hint":lab.display_hint(),"sample":lab.sample,"d":lab.d,"marked":lab.attempts.back() if id in ["peak","dark"] and lab.attempts else {},"point":lab.point})
	panel.invalidate()

# 命中测试只在开始抓取时检查遮挡。抓取中不因手抖或移出原轮缘而跳回面板。
func wheel_ray(kind:String,start:Vector3,dir:Vector3,captured:=false)->Dictionary:
	var axis=instrument.axis_for(kind)
	var normal=axis.global_basis.z.normalized()
	if normal.dot(dir)>-.01:return {}
	var point=Plane(normal,axis.global_position).intersects_ray(start,dir)
	if point==null or not point.is_finite() or point.distance_to(start)>8.:return {}
	var p=axis.to_local(point)
	if not captured and (not Lab.can_grab(kind,p.x,p.y,p.z) or board.blocks_ray(start,dir,start.distance_to(point))):return {}
	return {"pos":point,"xyz":[p.x,p.y,p.z]}

func model_hit(start:Vector3,dir:Vector3):
	if not lab.microscopic or panel.menu or panel.diagnostic or not lab.guide.allowed(lab,"zoomPlus"):return null
	var p=instrument.observation.hit(start,dir)
	if p==null or board.blocks_ray(start,dir,start.distance_to(p)):return null
	return p

func show_cursor(start,point):
	model_cursor.visible=point!=null
	if point==null:return
	model_cursor.scale=Vector3.ONE*clampf(start.distance_to(point)*.006,.008,.031)
	model_cursor.global_position=point-start.direction_to(point)*.013

func take_model(owner,start,dir)->bool:
	if busy() or model_hit(start,dir)==null or not instrument.observation.grab(owner,start,dir):return false
	if not router.take(owner,"model"):
		instrument.observation.release(owner)
		return false
	lab.guide.touch()
	_pulse(owner)
	return true

func on_plane(o,pos):
	var n=o.global_basis.z.normalized()
	var point=Plane(n,o.global_position).intersects_ray(camera.project_ray_origin(pos),camera.project_ray_normal(pos))
	if point==null:return []
	var v=o.to_local(point)
	return [v.x,v.y,v.z]

func _input(e):
	if restore_fade>=0.:return
	if not focused or not is_node_ready():return
	if preview_enabled and selector:
		if e is InputEventKey and e.pressed and not e.echo:
			if e.keycode==KEY_F2 or (e.keycode==KEY_ESCAPE and not panel.menu and not panel.diagnostic):
				Preview.open_menu(self)
				return
			if e.keycode>=KEY_1 and e.keycode<=KEY_9:
				Preview.load_example(self,e.keycode-KEY_1)
				return
		if selector.visible:
			if e is InputEventMouseMotion:selector.move(e.position)
			if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
				Preview.load_example(self,selector.pick(e.position))
			return
		if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT and mode.get_global_rect().has_point(e.position):
			Preview.open_menu(self)
			return
	if panel.menu in ["orientation","reorient"] and e is InputEventKey:
		if e.pressed and not e.echo:
			if e.keycode==KEY_ENTER and not in_vr:action("confirmFront")
			elif e.keycode==KEY_ESCAPE:action("cancelFront")
		return
	if e is InputEventKey and e.pressed and e.keycode==KEY_F1 and not e.echo:
		if lab.stage!="flight":action("closeMenu" if panel.menu or panel.diagnostic else "tools")
		return
	if e is InputEventKey and e.pressed and e.keycode==KEY_F3 and not e.echo:
		action("diag")
		return
	if in_vr or not screen or not is_instance_valid(stage_rect):return
	if e is InputEventKey and e.pressed:
		if e.keycode==KEY_ESCAPE:
			cancel()
			action("closeMenu")
			return
		if busy() or panel.menu or panel.diagnostic or lab.stage=="flight":return
		match e.keycode:
			KEY_HOME:action("bestView")
			KEY_L,KEY_R,KEY_DOWN,KEY_SPACE:
				if not e.echo and lab.stage=="micro" and lab.guide.step in ["sweep","cancelled"] and not lab.tour.is_overhead():
					var next_yaw:float={KEY_L:81.,KEY_R:-69.,KEY_DOWN:0.,KEY_SPACE:0.}[e.keycode]
					crest_side_view=e.keycode!=KEY_SPACE and not (crest_side_view and crest_yaw==next_yaw)
					crest_manual_front=not crest_side_view
					crest_yaw=next_yaw
					crest_pitch=-82. if e.keycode==KEY_DOWN else -56.
					aim_camera()
			KEY_F:
				if not e.echo:action("roam")
			KEY_M:action("settings")
			KEY_C:action("recall")
			KEY_T:action("locations")
			KEY_LEFT,KEY_RIGHT:
				if not nav.targeting:action("minus" if e.keycode==KEY_LEFT else "plus")
		return
	if not e is InputEventMouse:return
	var pos=e.position-stage_rect.position
	var pixel=(e.position-screen.position)*Router.RES/screen.size
	var start=camera.project_ray_origin(pos)
	var dir=camera.project_ray_normal(pos)
	var left=e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT
	if left and not e.pressed:
		if knob_owner=="mouse":turn_knob(start,dir)
		if instrument.bay.busy("mouse") and e.position!=drag.get("down",e.position):
			instrument.bay.move_active(lab,"mouse",start,dir)
		release("mouse")
		return
	if hold_button:return
	if knob_owner=="mouse":
		if e is InputEventMouseMotion:turn_knob(start,dir)
		return
	if scrub_owner=="mouse":
		if e is InputEventMouseMotion:scrub("mouse",Router.scrub_fraction(pixel))
		return
	if instrument.observation.holder=="mouse":
		if e is InputEventMouseMotion:show_cursor(start,instrument.observation.drag_to("mouse",start,dir))
		return
	if board.holder=="mouse":
		if e is InputEventMouseMotion:board.drag_to("mouse",start,dir)
		return
	if instrument.laboratory.held_by=="mouse":
		if e is InputEventMouseMotion:instrument.laboratory.move_book(start,dir)
		return
	if instrument.bay.busy("mouse"):
		if e is InputEventMouseMotion:
			instrument.bay.move_active(lab,"mouse",start,dir)
			sync()
		return
	var on_screen=screen.get_rect().has_point(e.position)
	var on_stage=stage_rect.get_rect().has_point(e.position)
	if on_stage and lab.stage=="micro" and lab.guide.step in ["sweep","cancelled"] and not lab.tour.is_overhead() and not panel.menu and not busy():
		if e is InputEventMouseMotion and e.button_mask&MOUSE_BUTTON_MASK_RIGHT:
			if not crest_side_view:
				crest_pitch=rad_to_deg(camera.rotation.x)
				crest_yaw=rad_to_deg(camera.rotation.y)
			crest_side_view=true
			crest_yaw=wrapf(crest_yaw-e.relative.x*.28,-180.,180.)
			crest_pitch=clampf(crest_pitch-e.relative.y*.23,-89.,75.)
			aim_camera()
			return
	var button_id=panel.hit(pixel) if on_screen else ""
	var knob=knob_target(start,dir) if on_stage and not drag else {}
	show_cursor(start,knob.point if knob else model_hit(start,dir) if on_stage and not drag else null)
	if on_stage and can_travel() and not drag:
		if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_RIGHT and e.pressed:
			if nav.targeting:nav.stop()
			else:preview_landing(start,dir,"mouse")
			return
		if nav.targeting:
			preview_landing(start,dir,"mouse")
			if left and e.pressed and nav.valid:relocate(nav.landing)
			return
	if e is InputEventMouseButton:
		if not e.pressed or lab.hold:return
		if on_screen:
			if left:
				if button_id=="timeline":scrub("mouse",Router.scrub_fraction(pixel))
				else:action(button_id)
			return
		if panel.diagnostic or panel.menu or not on_stage or lab.stage=="flight":return
		if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			if lab.guide.allowed(lab,"zoomPlus"):
				if model_hit(start,dir)!=null:instrument.observation.zoom_at(start,dir,1.12 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1./1.12)
				panel.invalidate()
			else:
				zoom=clampf(zoom*(.91 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.1),.52,1.85)
				aim_camera()
			return
		if not left or lab.guide.step=="report":return
		if take_knob("mouse",knob):return
		if focused_board():return
		if try_board("mouse",start,dir):return
		if try_item("mouse",start,dir):
			if instrument.bay.busy("mouse"):drag={"key":"item","down":e.position}
			return
		if lab.can_turn:
			for kind in ["wheel","fine"]:
				var target=wheel_ray(kind,start,dir)
				if target and lab.drive("grab","mouse",target.xyz,kind):
					router.take("mouse",kind)
					drag={"key":kind}
					return
		if take_model("mouse",start,dir):return
		if board.blocks_ray(start,dir) or (lab.stage=="micro" and lab.guide.active):return
		if not is_micro() and instrument.laboratory.take_book("mouse",start,dir):return
		if nav.walking:
			drag={"key":"walk","start":pos,"yaw":nav.yaw,"pitch":nav.pitch}
			return
		drag={"key":"camera","start":pos,"az":azimuth,"el":elevation}
	elif e is InputEventMouseMotion:
		if panel.hot!=button_id:
			panel.hot=button_id
			panel.invalidate()
		if not drag:
			lab.point_at(instrument.hit_layer(start,dir,lab.k) if on_stage and is_micro() and not panel.menu and lab.stage!="micro" and not board.blocks_ray(start,dir) else 0)
			return
		match drag.key:
			"walk":
				nav.yaw=drag.yaw-(pos.x-drag.start.x)*.005
				nav.pitch=clampf(drag.pitch-(pos.y-drag.start.y)*.005,-1.39,1.39)
				aim_camera()
			"camera":
				azimuth=drag.az-(pos.x-drag.start.x)*.006
				elevation=clampf(drag.el+(pos.y-drag.start.y)*.005,-.5,1.37)
				aim_camera()
			_:
				var coord=on_plane(instrument.axis_for(drag.key),pos)
				if coord:lab.drive("move","mouse",coord,drag.key)

func preview_landing(start,dir,hand):
	nav.preview(instrument,start,dir,is_micro(),hand)
	if nav.valid and (not can_travel(nav.landing) or board.blocks_ray(start,dir,start.distance_to(nav.landing))):
		nav.valid=false
		nav.indicator.text="请在光屏附近选择落点" if is_micro() and nav.landing.distance_to(OBSERVERS[2])>Config.SCREEN_TRAVEL else "请避开面板和操作台"
		for obj in [nav.ring,nav.dot,nav.line]:obj.material_override=nav.no_material

func _notification(what):
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT:
		focused=false
		lab.tasks.interrupt(lab)
		suspend_flight(Time.get_ticks_msec(),true)
		cancel()
		report_event("focus_lost")
	if what==NOTIFICATION_APPLICATION_FOCUS_IN:
		focused=true
		report_event("focus_back")

func init_hands():
	ray_hit=instrument.ball(self,Vector3.ZERO,.007,instrument.mat(Instrument.GOLD,true))
	# 光点和界面按同一遮挡规则绘制，以免定位卡或打开的安全门盖住指针。
	ray_hit.material_override=ray_hit.material_override.duplicate()
	ray_hit.material_override.no_depth_test=true
	ray_hit.material_override.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	ray_hit.material_override.render_priority=95
	ray_hit.visible=false
	for hand in ["L","R"]:
		var tracker="left_hand" if hand=="L" else "right_hand"
		var tint=Instrument.MINT if hand=="L" else Instrument.GOLD
		var grip=XRController3D.new()
		var aim=XRController3D.new()
		grip.tracker=tracker
		grip.pose="grip"
		aim.tracker=tracker
		aim.pose="aim"
		rig.add_child(grip)
		rig.add_child(aim)
		var h=calibration.assemble(self,instrument,hand)
		h.marker.hide()
		var beam=instrument.cyl(self,Vector3.ZERO,.0015,.2,instrument.mat(tint,true),"y",8)
		beam.hide()
		h.merge({"grip":grip,"aim":aim,"beam":beam,"tracker":tracker,"down":false,"blocked":true,"alt_down":false,"alt_blocked":true,"drag":{},"grip_ok":false,"aim_ok":false,"trigger":0.,"squeeze":0.,"profile":""})
		controls[hand]=h

func xr_panel_hit(start,dir):
	var hit=Router.hit(control_surface(),PANEL_SIZE,panel,start,dir)
	if hit and control_surface()==vr_screen and panel.menu not in ["orientation","reorient"] and lab.stage!="flight" and not board.console_clear(start,hit.pos):return {}
	return hit

func tracked_pose(controller:XRController3D)->bool:
	return controller.get_is_active() and controller.get_has_tracking_data() and controller.get_pose().tracking_confidence==XRPose.XR_TRACKING_CONFIDENCE_HIGH

func both_squeezed()->bool:
	for h in controls.values():
		if not tracked_pose(h.grip) or h.grip.get_float("grip")<.67:return false
	return controls.size()==2

func update_hands(dt:=.011):
	if xr and xr.is_initialized():
		var active=xr.get_session_state()==OpenXRInterface.SESSION_STATE_FOCUSED
		if active!=allow_xr_input:session_change("session_focussed" if active else "session_visible")
	if not allow_xr_input or (in_vr and (not focused or not head_tracking or align_pending)):return
	if both_squeezed():
		nav.inhibit={"L":true,"R":true}
		if nav.targeting:nav.stop()
	model_cursor.hide()
	var hot=""
	var nearby=[]
	var pressed_action=false
	var layer=0
	ray_hit.visible=false
	for hand in controls:
		var h=controls[hand]
		var grip:XRController3D=h.grip
		var aim:XRController3D=h.aim
		var tracker=XRServer.get_tracker(h.tracker)
		h.profile=tracker.profile if tracker else ""
		h.grip_ok=tracked_pose(grip)
		h.aim_ok=tracked_pose(aim)
		h.marker.visible=h.grip_ok
		h.beam.visible=h.aim_ok
		h.trigger=grip.get_float("trigger") if grip.get_is_active() else 0.
		h.squeeze=grip.get_float("grip") if grip.get_is_active() else 0.
		if h.grip_ok:
			var active_grab=knob_owner==hand or instrument.observation.holder==hand or lab.hold.get("hand","")==hand or scrub_owner==hand or instrument.bay.busy(hand) or board.holder==hand or instrument.laboratory.held_by==hand
			calibration.animate(h,hand,grip.global_transform,active_grab,grip.get_vector2("stick"))
		# 任一姿态不可靠，先撤销拖放再释放。禁止在丢追踪的一帧把悬停样品装入槽中。
		if not h.grip_ok or not h.aim_ok:
			if nav.owner==hand:nav.stop()
			if not h.blocked:lab.tasks.interrupt(lab)
			release(hand,false)
			latest_target[hand]=""
			h.drag={}
			h.down=false
			h.blocked=true
			h.alt_down=false
			h.alt_blocked=true
			h.beam.visible=false
			h.glow.visible=false
			nav.inhibit[hand]=true
			continue
		var alt=grip.is_button_pressed("secondary")
		if not alt:h.alt_blocked=false
		if alt and not h.alt_down and not h.alt_blocked and not busy() and not pressed_action and lab.guide.step not in ["front","flight"]:
			pressed_action=true
			if panel.menu=="reorient":action("cancelFront",hand)
			elif panel.menu or panel.diagnostic:action("closeMenu",hand)
			else:action("tools" if hand=="L" else "bestView",hand)
			h.alt_down=true
			h.blocked=true
			return
		h.alt_down=alt
		var down=h.trigger>(.28 if h.down else .64)
		if h.trigger<.28:h.blocked=false
		if h.squeeze<.30:nav.inhibit[hand]=false
		if h.squeeze>.67 and (busy() or h.down):nav.inhibit[hand]=true
		var start=aim.global_position
		var dir=-aim.global_basis.z.normalized()
		var palm=grip.global_position
		if h.down and not down:
			if knob_owner==hand:turn_knob(start,dir)
			release(hand)
			h.drag={}
			h.down=false
			h.blocked=h.trigger>=.28
			continue
		if knob_owner==hand:
			var pt=turn_knob(start,dir)
			if pt!=null:
				instrument.join(h.beam,start,pt,.0015)
				ray_hit.visible=true
				ray_hit.global_position=pt-dir*.01
			else:h.beam.visible=false
			h.down=down
			continue
		if instrument.observation.holder==hand:
			var point=instrument.observation.drag_to(hand,start,dir)
			if point!=null:
				instrument.join(h.beam,start,point,.0015)
				show_cursor(start,point)
			else:h.beam.visible=false
			h.down=down
			continue
		if instrument.bay.busy(hand):
			if down:
				var previous=lab.safety.door
				instrument.bay.move_active(lab,hand,start,dir,palm)
				if previous!=lab.safety.door and lab.safety.door in [0.,1.]:_pulse(hand,.46,.052)
				sync()
				h.beam.visible=not (instrument.bay.sample_direct if instrument.bay.carrier==hand else instrument.bay.door_direct)
				if h.beam.visible:
					var end=instrument.bay.handle.global_position if instrument.bay.door_owner==hand else instrument.bay.to_global(instrument.bay.carried)
					instrument.join(h.beam,start,end,.0015)
			h.down=down
			continue
		if board.holder==hand:
			board.drag_to(hand,start,dir,palm)
			instrument.join(h.beam,start,board.handle.global_position,.0015)
			h.down=down
			continue
		if instrument.laboratory.held_by==hand:
			instrument.laboratory.move_book(camera.global_position,-camera.global_basis.z,palm)
			h.beam.visible=false
			h.down=down
			continue
		if scrub_owner==hand:
			var captured=Router.hit(vr_screen,PANEL_SIZE,panel,start,dir,true)
			if captured:
				scrub(hand,Router.scrub_fraction(captured.pixel))
				instrument.join(h.beam,start,captured.pos,.0015)
				ray_hit.visible=true
				ray_hit.global_position=captured.pos-dir*.012
				hot="timeline"
			h.down=down
			continue
		if lab.hold.get("hand","")==hand:
			if h.drag.get("ray",false):
				var captured=wheel_ray(lab.hold.control,start,dir,true)
				if captured:
					lab.drive("move",hand,captured.xyz,lab.hold.control)
					instrument.join(h.beam,start,captured.pos,.0015)
					ray_hit.global_position=captured.pos-dir*.02
					ray_hit.visible=true
				else:release(hand,false)
			else:
				var local=instrument.axis_for(lab.hold.control).to_local(palm)
				lab.drive("move",hand,[local.x,local.y,local.z],lab.hold.control)
				h.beam.visible=false
			if not lab.hold:
				router.release(hand)
				h.blocked=true
			h.down=down
			continue
		if busy() and not (instrument.bay.door_owner or instrument.bay.carrier):
			h.beam.visible=false
			h.down=down
			continue

		if nav.owner==hand and h.squeeze<.3:
			nav.stop()
			h.blocked=true
			nav.inhibit[hand]=h.squeeze>=.30
			h.down=down
			continue
		if nav.targeting and nav.owner!=hand:
			h.down=down
			continue
		if (nav.owner==hand or (h.squeeze>.67 and not nav.inhibit[hand] and not h.blocked and not down)) and can_travel():
			preview_landing(start,dir,hand)
			h.beam.visible=false
			if down and not h.down and not h.blocked and nav.valid:
				_pulse(hand,.25,.05)
				relocate(nav.landing)
				return
			h.down=down
			continue
		var world=not panel.menu and not panel.diagnostic and lab.stage!="flight"
		var hit=xr_panel_hit(start,dir) if not busy() else {}
		var btn=hit.button if hit else ""
		var wheel=""
		if world and lab.can_turn and not busy():
			for kind in ["wheel","fine"]:
				var p=instrument.axis_for(kind).to_local(palm)
				if Lab.can_grab(kind,p.x,p.y,p.z):
					wheel=kind
					nearby.append(("左手" if hand=="L" else "右手")+("微调" if kind=="fine" else "粗调"))
					break
		var remote={}
		if world and lab.can_turn and not busy() and not wheel and not btn and hand=="R":
			for kind in ["wheel","fine"]:
				remote=wheel_ray(kind,start,dir)
				if remote:
					wheel=kind
					break
		var target=instrument.bay.target(lab,start,dir,palm) if world and not btn and not wheel and lab.guide.instrument_enabled(lab) and not lab.guide.simulation(lab) else ""
		if target and not board.target_clear(start,dir,palm):target=""
		var knob=knob_target(start,dir) if world and hand=="R" and not hit and not busy() else {}
		var on_board=board.intersection(start,dir) if board.visible and world and not busy() and not btn and not wheel else null
		var optical=null
		if hit:
			hot=btn
			ray_hit.visible=true
			ray_hit.global_position=hit.pos-dir*.010
		elif on_board!=null:
			ray_hit.visible=true
			ray_hit.global_position=on_board-dir*.01
		elif remote:
			ray_hit.visible=true
			ray_hit.global_position=remote.pos-dir*.020
		elif lab.microscopic and world and not busy() and not wheel:
			if lab.stage!="micro" and not board.blocks_ray(start,dir):layer=maxi(layer,instrument.hit_layer(start,dir,lab.k))
			optical=knob.point if knob else model_hit(start,dir)
			if optical!=null and hand=="R":
				show_cursor(start,optical)
				var y=grip.get_vector2("stick").y
				if absf(y)>.18 and not h.blocked and not down:
					if instrument.observation.zoom_at(start,dir,exp(y*clampf(dt,.0,.055)*1.25)):panel.invalidate()
		var end=hit.pos if hit else on_board if on_board!=null else remote.pos if remote else optical if optical!=null else start+dir*.32
		if target and on_board==null:
			var bay=instrument.bay
			end=bay.target_position(lab,start,dir,palm)
			ray_hit.visible=true
			ray_hit.global_position=end-dir*.02
		instrument.join(h.beam,start,end,.0015)
		latest_target[hand]=wheel if wheel else btn if btn else "variable" if knob else "board" if on_board!=null else "model" if optical!=null else target
		if down and not h.down and not h.blocked and not pressed_action:
			var taken=false
			if wheel:
				var pt=instrument.axis_for(wheel).to_local(palm)
				taken=lab.drive("grab",hand,remote.xyz if remote else [pt.x,pt.y,pt.z],wheel)
				if taken:
					h.drag={"ray":not remote.is_empty()}
					router.take(hand,wheel)
					_pulse(hand)
			if not taken and btn:
				pressed_action=true
				if btn=="timeline":scrub(hand,Router.scrub_fraction(hit.pixel))
				else:action(btn,hand)
			elif not taken and world:
				if not taken and knob:taken=take_knob(hand,knob)
				if not taken and not busy():taken=try_board(hand,start,dir,palm)
				if not taken and target:taken=try_item(hand,start,dir,palm)
				if not taken and hand=="L" and optical!=null:taken=take_model(hand,start,dir)
				if not taken and not busy() and not is_micro() and not board.blocks_ray(start,dir):instrument.laboratory.take_book(hand,start,dir,palm)
			report_event("trigger",{"by":hand,"hit":latest_target[hand],"held":router.captures.duplicate()})
		h.down=down

	lab.ready_control("、".join(nearby) if not lab.hold and not hold_button and not nav.targeting and lab.can_turn else "")
	lab.point_at(layer if not hot else panel.pick_arrow(hot))
	if panel.hot!=hot:
		panel.hot=hot
		panel.invalidate()

func diagnostic_lines()->Array:
	var lines=["Godot 4.7.2    ·    %d FPS   ·    %s"%[Engine.get_frames_per_second(),runtime_name()],message,gpu_name]
	for id in ["L","R"]:
		var name_hand="左手" if id=="L" else "右手"
		if not in_vr:
			lines.append_array([name_hand+"    未采集","握持 —    指向 —    扳机 —    侧握 —","XYZ    —"])
			continue
		var h=controls[id]
		lines.append(name_hand+"   "+str(h.profile))
		lines.append("握持 %s    指向 %s    扳机 %.2f    侧握 %.2f"%["有效" if h.grip_ok else "—","有效" if h.aim_ok else "—",h.trigger,h.squeeze])
		lines.append("XYZ    "+(str(h.grip.global_position) if h.grip_ok else "—"))
	lines.append_array(["占用    "+str(lab.hold.get("hand","无"))+"   "+str(lab.hold.get("control","")),"θ "+Lab.deg(lab.theta)+"     2θ "+Lab.deg(lab.arm)+"    I "+Lab.pct(lab.signal_value),"轴心    "+str(instrument.axis.global_position)])
	return lines

func refresh():
	if panel.menu or panel.diagnostic or not is_micro():model_cursor.hide()
	var highlight=""
	if panel.explain and not panel.diagnostic and lab.microscopic:
		highlight=panel.hot if panel.hot in ["d","delta","lambda"] else pinned_symbol
	lab.highlight_symbol=highlight
	calibration.display_guide(instrument,recall_frame,panel.menu=="hands")
	# 引导中的截面采用同一时刻。读板、调波长、暂停和复位都不能改变共同相位。
	var model_time=0. if lab.stage=="micro" and lab.guide.active else wave_time
	instrument.refresh(lab,model_time)
	var elapsed=Time.get_ticks_msec()
	var ready=not (preview_enabled and selector and selector.visible)
	board.present(lab,model_time,ready and panel.menu not in ["orientation","reorient"])
	panel.board_hidden=board.folded
	panel.rig_zoom=instrument.observation.factor
	panel.flight_fraction=flight_u
	panel.time_value=lab.time_cursor if lab.time_cursor>=0. and lab.frozen else Wave.cursor(wave_time,Wave.REFERENCE_DISTANCE,lab.wavelength)
	if (lab.stage=="flight" or (lab.guide.can_scrub(lab) and not lab.frozen)) and elapsed-last_panel_update>=33:
		last_panel_update=elapsed
		panel.invalidate()
	if vr_screen:
		var orient=panel.menu in ["orientation","reorient"]
		var notice=lab.guide.step=="safety" and panel.menu=="" and not panel.diagnostic
		if safety_card and safety_card.visible!=notice:
			if notice:
				var height=clampf(console_eyes,1.15,2.05)
				safety_card.global_transform=recall_frame*Transform3D(Basis.IDENTITY,Vector3(0.,height-.075,-1.08))
			safety_card.visible=notice
			vr_screen.visible=not notice
		var front=orient
		# 只有定位卡必须始终可见。实验操作板和仪器按实际深度显示。
		var keep_clear=front
		var material=vr_screen.material_override
		if material.no_depth_test!=keep_clear:
			material.no_depth_test=keep_clear
			material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA if keep_clear else BaseMaterial3D.TRANSPARENCY_DISABLED
			material.render_priority=50 if keep_clear else 0
		board.show_console_stand(not front and not notice and lab.stage!="flight")
	audio.follow(lab,instrument,flight_u,flight_paused_at>=0)
	if vr_screen:
		var spot=instrument.readout.get_node_or_null("FrontSignal")
		if spot:spot.visible=not panel.diagnostic and not panel.menu
	var now=Time.get_ticks_msec()
	if panel.diagnostic and (panel.pending or now-last_diag>=180):
		last_diag=now
		panel.info=diagnostic_lines()
		panel.invalidate()
	if panel.last!=lab.revision or panel.pending:
		panel.queue_redraw()
		screen_view.render_target_update_mode=SubViewport.UPDATE_ONCE
	var owner=lab.hold.get("hand","")
	if owner!=previous_hold or (in_vr and now-last_log_time>500):
		last_log_time=now
		previous_hold=owner
		var payload={"fps":Engine.get_frames_per_second(),"axis":str(instrument.axis.global_position),"fixed":str(instrument.stand.global_transform),"input":diagnostic_lines(),"focused":allow_xr_input and in_vr,"tracked":head_tracking,"control":lab.hold.get("control",""),"wheelDeg":-rad_to_deg(instrument.wheel.rotation.z),"point":lab.point}
		if in_vr:
			for id in ["L","R"]:
				var h=controls[id]
				var side="left" if id=="L" else "right"
				payload["profile"+id]=str(h.profile)
				payload[side+"Grip"]=h.grip_ok and head_tracking
				payload[side+"Aim"]=h.aim_ok and head_tracking
				payload[side+"Trigger"]=h.trigger
				payload[side+"Squeeze"]=h.squeeze
			if frame_times.size()>0:
				frame_times.sort()
				payload["frameCount"]=frame_times.size()
				payload["p95ms"]=frame_times[ceili(frame_times.size()*.95)-1]
				payload["maxMs"]=frame_times.back()
				frame_times.clear()
		report_event("sample",payload.merged(spatial_log()))

func _process(dt):
	if in_vr and allow_xr_input:
		var stamp=Time.get_ticks_usec()
		if last_tick_us>0:frame_times.append((stamp-last_tick_us)*.001)
		last_tick_us=stamp
	var now=Time.get_ticks_msec()
	var running=focused and (not in_vr or (head_tracking and allow_xr_input)) and not (selector and selector.visible)
	if running:
		instrument.bay.tick(lab,minf(dt,.1))
		lab.guide.poll(lab)
		var state=lab.safety.status()+"/"+lab.safety.location
		if state!=last_safety_state:
			last_safety_state=state
			report_event("interlock",{"station":state})
	if not in_vr and nav.walking and running and (not is_micro() or lab.point==2) and not busy() and not drag and not panel.menu and not panel.diagnostic and lab.stage!="flight":
		var input=Vector2(float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A)),float(Input.is_key_pressed(KEY_S))-float(Input.is_key_pressed(KEY_W)))
		if not input.is_zero_approx():
			nav.move(input,dt,is_micro(),can_travel)
			aim_camera()
	if lab.tasks.active(lab) and running and lab.guide.step=="task" and (lab.stage!="bragg_task" or (not panel.menu and not panel.diagnostic)):
		lab.tasks.tick(lab,minf(dt,.1))
	# 抓住模型时保持当前讲解和波形。松手只解除抓取，已手动暂停的演示仍暂停。
	var dragging_model=lab.stage=="micro" and instrument.observation.holder!=""
	var playing=running and not panel.menu and not panel.diagnostic and not lab.frozen and not dragging_model
	if playing and lab.stage=="powder":lab.advance_powder(minf(.1,dt))
	if playing and lab.guide.step in ["path","sweep","cancelled"]:lab.advance_sweep(minf(.1,dt))
	var alpha=clampf((ray_fade_until-now)/130.,0.,1.)
	if restore_fade>=0.:
		var prior=restore_fade
		if running:restore_fade+=minf(dt,.08)
		if prior<RESTORE_FADE and restore_fade>=RESTORE_FADE:
			restore_fade=RESTORE_FADE
			var changed=lab.tour.act(lab,fade_action) if fade_action=="nextCue" else lab.begin_restore()
			fade_action=""
			model_cursor.hide()
			if not changed:restore_fade=-1.
		if restore_fade>=2.*RESTORE_FADE:restore_fade=-1.
		if restore_fade>=0.:
			alpha=maxf(alpha,1.-smoothstep(0.,RESTORE_FADE,absf(restore_fade-RESTORE_FADE)))
	if lab.stage=="flight":
		var fly=lab.entry=="fly"
		suspend_flight(now,not running)
		var tick=flight_paused_at if flight_paused_at>=0 else now
		var u=clampf((tick-flight_start-flight_paused_ms)/(Config.TRANSITION_SECONDS*1000. if fly else 230.),0.,1.)
		flight_u=u
		alpha=maxf(clampf(1.-absf(u-.15)/.052,0.,1.),clampf((u-.92)/.08,0.,1.)) if fly else u
		instrument.flight_scene(lab,u)
		if fly and u<.15 and not in_vr:
			var focus_point=instrument.spot.global_position
			var t=smoothstep(0.,.15,u)
			camera.position=entry_pose.lerp(focus_point+Vector3(.03,.128,.39),t)+Vector3.UP*.135*sin(PI*t)
			camera.look_at(focus_point)
		if fly and u>=.15:
			var z=instrument.crossing_at(lab,u)
			if in_vr:
				var travel=Vector3(0,1.52,z)-entry_pose
				rig.transform=Transform3D(Basis.IDENTITY,travel)*alignment
				# travel 已扣除追踪空间中的起始偏移。跳过面板只跟随穿梭路径，不再重复扣除。
				var flight_offset=Config.FLIGHT_PANEL_OFFSET
				vr_screen.position=Vector3(0,1.52,z)+Vector3(flight_offset.x*nav.reach,flight_offset.y-Config.EYE_HEIGHT,flight_offset.z*nav.reach)
				vr_screen.basis=Basis(Vector3.UP,Config.FLIGHT_PANEL_YAW)*Basis(Vector3.RIGHT,nav.tilt)
			else:
				camera.position=Vector3(0,1.52,z)
				camera.look_at(Vector3(0,1.52,-10))
		if u>=1.:lab.arrive()
	sync()
	if lab.stage=="micro":
		alpha=maxf(alpha,clampf(1.-(now-fade_start)/210.,0.,1.))
		if lab.tour.cue in ["ride","look"]:_desktop_bend()
		if lab.tour.cue=="ride" and not panel.menu and not lab.frozen:
			alpha=maxf(alpha,Journey.of(lab).fade)
	if in_vr:
		vr_curtain.visible=alpha>.002
		if vr_curtain.visible:vr_curtain.material_override.albedo_color=Color(.03,.12,.16,alpha)
		update_origin()
		update_hands(dt)
	else:flash.color.a=alpha
	if playing and lab.stage!="micro" and not lab.frozen and not panel.menu and not panel.diagnostic:wave_time+=minf(.06,dt)*Config.WAVE_RATE*(.25 if lab.slow else 1.)
	refresh()

func test_research():
	var runner=load("res://research_test.gd").new()
	await runner.run(self)

func test_preview():
	var runner=load("res://preview_test.gd").new()
	await runner.run(self)

func self_test():
	var runner=load("res://desktop_test.gd").new()
	await runner.run(self)
