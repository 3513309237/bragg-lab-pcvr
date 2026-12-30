extends Node
## 由 Blender源文件/合成音效.py 生成的本地单声道 PCM，位置使用 Godot 米制坐标。
const Config=preload("res://config/Tuning.gd")
const Clips={
	"room":preload("res://assets/audio/LabAir.wav"),
	"mechanism":preload("res://assets/audio/Detent.wav"),
	"tap":preload("res://assets/audio/IndexClick.wav"),
	"mark":preload("res://assets/audio/Accept.wav"),
	"flight":preload("res://assets/audio/Scale.wav"),
	"sample":preload("res://assets/audio/Insert.wav"),
	"door":preload("res://assets/audio/Shutter.wav"),
	"collect":preload("res://assets/audio/Acquire.wav"),
	"layer":preload("res://assets/audio/Layer.wav"),
	"vent":preload("res://assets/audio/Vent.wav")}
const SPACE=["flight","mechanism","door","sample","collect","layer","vent"]
var channels={}
var gain:=Config.MASTER_VOLUME
var is_muted:=false
var last_state:=""
var last_angle:=18.
var last_motion:=18.
var last_ms:=0
var speed:=0.
var tick_at:=0
var ambient_level:=Config.ROOM_LEVEL
var effects_level:=Config.EFFECT_LEVEL
var teaching_level:=Config.TEACHING_LEVEL
var last_click_ms:=-500
var available:=false
var last_k=2
var air_gain=1.
# 失焦暂停和音量为零是两件事。前者保留播放位置，后者停声并在解除后按画面位置续播。
var _flight_started:=false
var _flight_paused:=false
var _flight_u:=-1.
var _flight_session:=0

func _ready():
	available=DisplayServer.get_name()!="headless" and AudioServer.get_driver_name()!="Dummy"
	for key in Clips:
		var source=AudioStreamPlayer3D.new() if key in SPACE else AudioStreamPlayer.new()
		add_child(source)
		source.name=key
		source.stream=Clips[key]
		if key in SPACE:
			source.unit_size=1.8 if key in ["layer","vent"] else .65
			source.max_distance=14. if key=="vent" else 9.
		if key=="flight":
			source.pitch_scale=source.stream.get_length()/Config.TRANSITION_SECONDS
			source.unit_size=2.25
			source.max_distance=18.
			source.max_db=0.
			# 速度只影响图像传播，不以多普勒改变六秒时长。
			source.doppler_tracking=AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		if key in ["room","vent"]:
			source.stream=source.stream.duplicate()
			source.stream.loop_mode=AudioStreamWAV.LOOP_FORWARD
			source.stream.loop_begin=0
			source.stream.loop_end=roundi(source.stream.get_length()*source.stream.mix_rate)
		channels[key]=source
	channels.vent.position=Vector3(-1.8,3.22,-1.1)
	apply()

func level_of(key:String):
	return ambient_level*air_gain if key in ["room","vent"] else teaching_level if key in ["mark","layer"] else effects_level

func apply():
	for key in channels:
		var amount=level_of(key)*gain
		channels[key].volume_db=-80. if is_muted or amount<=0. else linear_to_db(amount)
		if is_muted or amount<=0.:
			if key=="flight":_stop_flight()
			else:channels[key].stop()

func play(key:String):
	if key=="flight":return # 穿梭只由画面时钟发起，不能作为普通瞬时音效重播。
	if level_of(key)<=0. or not available or is_muted or gain<=0. or not channels.has(key):return
	if key=="tap" and Time.get_ticks_msec()-last_click_ms<65:return
	if key=="tap":last_click_ms=Time.get_ticks_msec()
	channels[key].play()

func _stop_flight():
	if _flight_started:
		channels.flight.stop()
		channels.flight.stream_paused=false
		_flight_started=false

func pause_flight(value:bool):
	if _flight_started and _flight_paused and not value:
		# 画面在最后一次呈现后可能卡顿，音频线程仍会播放到失焦事件。
		# 超出正常混音缓冲时先停，再由同帧的 follow 从画面时钟续播。
		var source:AudioStreamPlayer3D=channels.flight
		var offset:float=source.get_playback_position()-_flight_u*source.stream.get_length()
		if absf(offset)>.08*source.pitch_scale:_stop_flight()
	_flight_paused=value
	if _flight_started:channels.flight.stream_paused=value

func flight_position(state,inst,u:float)->Vector3:
	var ride=inst.flight
	if u<ride.START or not ride.visible:return inst.spot.global_position
	# 每个可见波前循环使用节点。选取最后一张完整波面并跟随同一个波峰，
	# 由累计行程反推出本帧的节点编号，避免跟着固定编号跳回一个波长。
	var spacing:float=state.wavelength*10.
	var initial:float=floor((ride.EXTENT-.03)/spacing)*spacing
	var remaining:float=initial-ride.travelled
	if remaining>0.:
		var first:float=ride.beacons[0].position.z
		var id=clampi(roundi((remaining-first)/spacing),0,ride.beacons.size()-1)
		var t=clampf(ride.travelled/initial,0.,1.)
		# 在同一张波面内由左向右掠过，最后回到晶体的真实入射点。
		var lateral=-.57*cos(PI*smoothstep(0.,.84,t))
		var p:Vector3=ride.beacons[id].to_global(Vector3(lateral,.13,0.))
		return p.lerp(ride.reticle.global_position,1.-smoothstep(0.,spacing,remaining))
	# 沿实际晶面局部 -Z 接近第一层的一个散射中心，再沿法线传向第二层。
	# 与 Transition.build 中的第 1 行、第 −2 列一致。不要反读 GPU 的 MultiMesh：
	# 无窗口渲染器没有这些 GPU 数据，晶面节点的真实旋转与缩放已包含在 to_global 中。
	var local=Vector3(0.,.448,-2.*.58)
	var first_atom:Vector3=ride.sites[0].to_global(local)
	var other_atom:Vector3=ride.sites[1].to_global(local)
	var handoff:float=ride.START+initial/(ride.DEMO_SPEED*Config.TRANSITION_SECONDS)
	var p:Vector3=ride.reticle.global_position.lerp(first_atom,smoothstep(handoff,ride.PASS,u))
	return p.lerp(other_atom,smoothstep(ride.PASS,ride.END,u))

func _follow_flight(state,inst,u:float,suspended:bool,dt:float):
	if state.stage!="flight" or state.entry!="fly":
		if _flight_u>=0.:
			_stop_flight()
			_flight_u=-1.
			_flight_paused=false
			_flight_session=0
		return
	# 两参数调用保留给旧场景。主入口传入同一个 flight_u，勿另起过场计时器。
	var session:int=state.get_instance_id()
	if u<0.:
		u=0. if _flight_session!=session else _flight_u+(0. if suspended else dt/Config.TRANSITION_SECONDS)
	u=clampf(u,0.,1.)
	if _flight_session!=session or u+.001<_flight_u:_stop_flight()
	_flight_session=session
	_flight_u=u
	if _flight_paused!=suspended:pause_flight(suspended)
	if u>=1.:
		_stop_flight()
		return
	var source:AudioStreamPlayer3D=channels.flight
	source.global_position=flight_position(state,inst,u)
	if suspended or _flight_started or not available or is_muted or gain<=0. or effects_level<=0.:return
	source.stream_paused=false
	source.play(u*source.stream.get_length())
	_flight_started=true

func follow(state,inst,flight_u:float=-1.,suspended:bool=false):
	var now=Time.get_ticks_msec()
	var dt=clampf((now-last_ms)*.001,.001,.09)
	last_ms=now
	_follow_flight(state,inst,flight_u,suspended,dt)
	if state.stage!=last_state:
		last_state=state.stage
		last_k=state.k
	var destination=0. if state.stage=="flight" or inst.micro.visible else 1.
	var fade=move_toward(air_gain,destination,dt*1.42)
	if inst.micro.visible:fade=0.
	if fade!=air_gain:
		air_gain=fade
		apply()
	var air=available and not is_muted and gain>0 and ambient_level>0 and air_gain>0.
	for channel in ["room","vent"]:
		if air and not channels[channel].playing:play(channel)
		if not air and channels[channel].playing:channels[channel].stop()
	if state.tasks.cue:
		var kind=state.tasks.cue
		if kind in SPACE:channels[kind].global_position=inst.bay.slot.global_position if kind in ["sample","door"] else inst.arm.global_position
		play(kind)
		state.tasks.cue=""
	if state.microscopic and state.lesson=="chain" and state.k>last_k:
		var source=inst.lesson3d
		if source.segments:
			var seg=source.segments[-1]
			channels.layer.global_position=source.to_global(source.at(seg[1].x,seg[1].y,seg[3]))
			channels.layer.pitch_scale=.86+float(state.k%8)*.044
			play("layer")
	last_k=state.k
	if state.hold:
		var fine=state.hold.control=="fine"
		var ratio=state.fine_ratio if fine else Config.COARSE_RATIO
		speed=lerpf(speed,minf(360.,absf(state.theta-last_motion)*ratio/dt),.42)
		if absf(state.theta-last_angle)*ratio>2.4 and now>=tick_at:
			channels.mechanism.global_position=inst.axis_for(state.hold.control).global_position
			channels.mechanism.pitch_scale=(1.16 if fine else .89)+minf(.4,speed*.00135)
			play("mechanism")
			last_angle=state.theta
			tick_at=now+int(clampf(92.-speed*.19,34.,94.))
	else:
		last_angle=state.theta
		speed=0.
	last_motion=state.theta

func _exit_tree():
	for player in channels.values():
		if is_instance_valid(player):
			player.stop()
			player.stream=null
	channels.clear()
