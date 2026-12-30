extends Node3D
## The moving crests, cross sections and the observation panel use one wave clock.
## Lengths are in demonstration metres at 10 m/nm. Heights represent the field.

const Wave=preload("res://physics/WaveFrame.gd")
const RIBBON = preload("res://shaders/crystal_ribbon.gdshader")
const COMBINED = preload("res://shaders/combined_field.gdshader")
const CREST = preload("res://shaders/crystal_crest.gdshader")
const ATOM = preload("res://shaders/crystal_atom.gdshader")
const FLOOR_SHADER = preload("res://shaders/crystal_floor.gdshader")
const COLORS = [Color("43dbfc"), Color("bd8aff")]
const GOLD = Color("ffc063")
const INCIDENT = Color("ffbf53")
const ORIGIN = Vector3(-1.0, 1.52, -2.65)

@export_range(0.1, 0.25, 0.005) var oscillation_height := 0.155
@export_range(1.25, 1.7, 0.01) var wave_half_width := 1.54

var _host: Node3D
var _rays := []
var _combined: MeshInstance3D
var _sum: ShaderMaterial
var _atoms := []
var _plane_mats := []
var _lambda_gauge: Node3D
var _lambda_bar: MeshInstance3D
var _lambda_mark: MeshInstance3D
var _lambda_text: Label3D
var _spacing: Node3D
var _ruler: Label3D
var _ruler_tip: MeshInstance3D
var _floor: ShaderMaterial
var _ruler_end: MeshInstance3D
var _margin := []
var _revision := -1
var _symbol := ""
var _planes := true
var _quality := 1
var _pulse_layer:=-1
var _pulse_tick:=-2000
var _last_k:=0
var _display_signature=[]
var control_panel:Node3D

func protect_view(board):
	var lower=.45 if _host.tiles[0].node.visible else 0.
	var panel_visible=is_instance_valid(control_panel) and control_panel.is_visible_in_tree()
	var control_pose=control_panel.global_transform if panel_visible else Transform3D.IDENTITY
	var signature=[board.visible,board.global_transform,lower,panel_visible,control_pose]
	if signature==_display_signature:return
	_display_signature=signature
	var bounds=board.mesh.size*board.global_basis.get_scale().x*.5 if board.visible else Vector2.ZERO
	bounds.y+=lower*.5
	for mat in _atoms+([_pulse_mat] if _pulse_mat else []):
		mat.set_shader_parameter("board_center",board.global_position-Vector3.UP*lower*.5)
		mat.set_shader_parameter("board_extents",bounds)
		mat.set_shader_parameter("control_frame",control_pose.affine_inverse())
		mat.set_shader_parameter("control_extents",_host.Config.PANEL_SIZE*.5 if panel_visible else Vector2.ZERO)

var _pulse_mat
var _particle_mesh: SphereMesh
var _far_mesh: SphereMesh

func _shader(program: Shader, tint: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = program
	material.set_shader_parameter("tint", tint)
	return material

func build(host):
	_host = host
	_make_floor()
	_make_lattice()
	_make_spacing_ruler()
	_make_fields()
	# A geometric reference section, not a pair of detectors.
	for piece in host.ref_screen.get_children():
		if piece is MeshInstance3D:
			piece.material_override = host.mat(Color(0.21, 0.51, 0.78, 0.052 if piece.scale.x > 1.0 else 0.37), true)
	host.ref_title.text = "共同参考面"
	host.ref_description.text = "平行光路标出传播方向，比较相位请看合成波"
	host.extra_path.text = "金色两段  ·  ΔL = 2d sin θ"

func _make_floor():
	_floor = ShaderMaterial.new()
	_floor.shader = FLOOR_SHADER
	for item in _host.micro.get_children():
		if item is MeshInstance3D and item.mesh is BoxMesh and item.position.y <= 0.0:
			if item.scale.x > 50.0:
				item.material_override = _floor
				item.position.x = 21.0
				item.scale.x = 142.0
			elif item.scale.y < 0.01:
				item.hide()

func _make_lattice():
	# Shared holographic surfaces for the selected family of planes.
	for tint in [COLORS[0], COLORS[1], Color("5cb0ee"), GOLD, Color("49719b")]:
		_atoms.append(_shader(ATOM, tint))
		_plane_mats.append(_host.mat(Color(tint, 0.125 if tint == GOLD else 0.035), true))
	var plane_mesh := QuadMesh.new()
	plane_mesh.size = Vector2(6.7, 3.1)
	var sphere := SphereMesh.new()
	_particle_mesh = sphere
	sphere.radius = 0.033
	sphere.height = 0.066
	sphere.radial_segments = 16
	sphere.rings = 8
	for layer in _host.layers:
		layer.dots.multimesh.mesh = sphere
		layer.pane.mesh = plane_mesh
		layer.pane.scale = Vector3.ONE
		layer.pane.rotation.y = PI / 2
	# Extend the periodic arrangement above, ahead and behind the learner.
	# These contextual sites do not add any scattering terms to the experiment.
	var positions := PackedVector3Array()
	for z in range(-27, 16):
		for y in range(-3, 11):
			if abs(z) <= 5 and y <= 3:
				continue
			positions.append(Vector3(0.0, y * 0.448, z * 0.58))
	var distant_sphere := SphereMesh.new()
	_far_mesh = distant_sphere
	distant_sphere.radius = 0.026
	distant_sphere.height = 0.052
	distant_sphere.radial_segments = 8
	distant_sphere.rings = 4
	var background := MultiMesh.new()
	background.transform_format = MultiMesh.TRANSFORM_3D
	background.mesh = distant_sphere
	background.instance_count = positions.size()
	for i in positions.size():
		background.set_instance_transform(i, Transform3D(Basis.IDENTITY, positions[i]))
	for j in range(-2,7):
		var margin := MultiMeshInstance3D.new()
		$OpticalModel/ScatteringCenters.add_child(margin)
		margin.position = ORIGIN + Vector3.RIGHT * j * 2.0
		margin.multimesh = background
		margin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		margin.material_override = _atoms[4]
		_margin.append(margin)

func _make_spacing_ruler():
	_spacing = _host.group($OpticalModel/Geometry, ORIGIN + Vector3(0, -0.7, 0.0), "PlaneSpacing")
	var tint = _host.mat(Color("8df1cf"), true)
	_ruler_tip = _host.line(_spacing, Vector3.ZERO, Vector3.RIGHT * 2.0, 0.006, tint)
	_ruler = _host.label(_spacing, Vector3.ZERO, "", 48, 0.00116, Color("8df1cf"), true)
	_host.box(_spacing, Vector3.ZERO, Vector3(0.012, 0.12, 0.012), tint)
	_ruler_end = _host.box(_spacing, Vector3.RIGHT * 2.0, Vector3(0.012, 0.12, 0.012), tint)

	_lambda_gauge = _host.group($OpticalModel/Geometry, ORIGIN, "WaveLength")
	var cyan = _host.mat(COLORS[0],true)
	_lambda_bar = _host.line(_lambda_gauge, Vector3.ZERO, Vector3.FORWARD*1.54,.005,cyan)
	_host.box(_lambda_gauge,Vector3.ZERO,Vector3(.014,.1,.014),cyan)
	_lambda_mark = _host.box(_lambda_gauge, Vector3.FORWARD*1.54,Vector3(.014,.1,.014),cyan)
	_lambda_text = _host.label(_lambda_gauge,Vector3.ZERO,"",48,.00125,COLORS[0],true)

func _make_fields():
	var cloth := PlaneMesh.new()
	cloth.size = Vector2.ONE
	cloth.subdivide_depth = 139
	cloth.subdivide_width = 2
	# The gold strip continues the common reference plane, without bending either ray.
	_sum = ShaderMaterial.new()
	_sum.shader = COMBINED
	_sum.set_shader_parameter("reference", _host.ENTRY_LENGTH + _host.EXIT_LENGTH)
	_combined = _host.obj($OpticalModel/Wavefronts, Vector3.ZERO, cloth, _sum)
	_combined.name = "CoherentSum"
	_combined.custom_aabb = AABB(Vector3(-.6,-.32,-2.2),Vector3(1.2,.64,2.3))
	var face := QuadMesh.new()
	face.size = Vector2(2.88, 0.68)
	for i in 2:
		var path = _host.paths[i]
		var tint: Color = COLORS[i]
		path.impact.hide()
		for index in 2:
			path.pieces[index].material_override = _host.mat(Color(INCIDENT if index==0 else tint, 0.80 if index==0 else 0.63), true)
		for mark in path.marks:
			mark.material_override = _host.mat(tint.lightened(0.35), true)
			mark.scale = Vector3.ONE * 0.021
		var segments := []
		for part in 2:
			var material := _shader(RIBBON, tint)
			material.set_shader_parameter("incident", part == 0)
			material.set_shader_parameter("opacity_limit",_host.Config.WAVE_OPACITY)
			material.set_shader_parameter("field_height", oscillation_height)
			material.set_shader_parameter("field_width", 0.54 if part == 0 else wave_half_width)
			var ribbon = _host.obj($OpticalModel/Wavefronts, Vector3.ZERO, cloth, material)
			ribbon.custom_aabb = AABB(Vector3(-1.8, -0.3, -5.5), Vector3(3.6, 0.6, 5.6))
			segments.append(ribbon)
		var crests := []
		for j in 5:
			crests.append(_host.obj($OpticalModel/Wavefronts, Vector3.ZERO, face, _shader(CREST, tint)))
		_rays.append({"segments": segments, "crests": crests})

func _apply_geometry(s, dist: float, extra: float, angle: float, wavelength: float):
	_host.env.background_color = Color("08182e")
	_floor.set_shader_parameter("distance_d", dist)
	_host.observation.show_rulers(s,angle,dist,extra)
	for j in _margin.size():
		_margin[j].position.x = ORIGIN.x + (j-2) * dist
		_margin[j].visible = not _host.observation.overhead and j < [5,8,9][_quality]
	_spacing.visible = s.highlight_symbol == "d" or s.stage == "spacing"
	_host.join(_ruler_tip, Vector3.ZERO, Vector3.RIGHT * dist, 0.006)
	_ruler.text = "d = %.3f nm" % s.d
	_ruler.position = Vector3(dist * 0.5, -0.1, 0)
	_ruler_end.position.x = dist
	_lambda_gauge.visible =  s.highlight_symbol=="lambda" or (s.extra and s.study.variable=="wavelength")
	_lambda_gauge.rotation.y=angle
	_lambda_gauge.position=ORIGIN+Vector3(-.08,-.38,-.12)
	_host.join(_lambda_bar,Vector3.ZERO,Vector3.FORWARD*wavelength,.005)
	_lambda_mark.position.z=-wavelength
	_lambda_text.position=Vector3(0.,-.102,-wavelength*.5)
	_lambda_text.text="λ = %.3f nm   ·   模型 %.2f m"%[s.wavelength,wavelength]
	var accent: bool = s.highlight_symbol == "delta"
	_host.each_leg.visible = false
	_host.extra_path.visible = s.microscopic and s.point==0
	_host.extra_path.text = "空间光路取第 1、2 层   ·   屏上比较第 1、%d 层"%s.other_layer if s.lesson=="pair" and s.compare9 and not accent else "金色两段   ·   ΔL = 2d sin θ"
	for index in [2, 3]:
		var highlight=s.point not in [3,4] or s.point==index+1
		_host.paths[1].pieces[index].material_override = _host.mat((Color("ffed8c") if accent else GOLD) if highlight else Color("b78be3"), true)
	for j in _host.layers.size():
		var layer = _host.layers[j]
		var active: bool = s.display_layer(j+1)
		var focus: bool = s.hover == j + 1 or (s.highlight_symbol == "d" and j < 2)
		for title in layer.node.get_children():
			if title is Label3D:title.visible=s.point==0
		var palette := 3 if focus else (1 if j + 1 == s.other_layer and active else (mini(j, 2) if active else 4))
		layer.dots.material_override = _atoms[2] if _host.observation.overhead and not active else _atoms[palette]
		layer.focus.material_override = _atoms[palette]
		layer.pane.visible = s.show_planes and (active or _host.observation.overhead) and (focus or j < [3,5,9][_quality])
		layer.pane.material_override = _plane_mats[2] if _host.observation.overhead and not active else _plane_mats[palette]
		var tile = _host.tiles[j]
		tile.back.material_override = _host.mat(GOLD if focus else Color("1c405c") if active else Color("102540"), true)
		tile.indicator.material_override = _host.mat(COLORS[0] if j==0 else COLORS[1] if j+1==s.other_layer else _host.MINT, true)
	# 空间合成带和观察面共用选层。纯传播环节只画两条相邻光路。
	_combined.visible=s.microscopic and s.point==0 and not s.propagation
	var tip: Array = Wave.displayed_vector(s)
	var scale_units: float=2. if s.lesson=="pair" and not s.propagation else float(s.n)
	_sum.set_shader_parameter("magnitude", sqrt(tip[0]*tip[0]+tip[1]*tip[1])/scale_units)
	_sum.set_shader_parameter("phase", atan2(tip[1],tip[0]))
	_sum.set_shader_parameter("wave_number", TAU / wavelength)
	_combined.position = _host.ref_screen.position
	_combined.rotation.y = angle
	var incoming := Vector3(sin(angle), 0, -cos(angle))
	for i in 2:
		var point := ORIGIN + Vector3.RIGHT * i * dist
		var entry: float = _host.ENTRY_LENGTH + extra * i
		var run: float = _host.EXIT_LENGTH + extra * i
		var pieces: Array = _rays[i].segments
		pieces[0].position = point - incoming * entry
		pieces[0].rotation.y = -angle
		pieces[1].position = point
		pieces[1].rotation.y = angle
		for part in 2:
			var mat: ShaderMaterial = pieces[part].material_override
			mat.set_shader_parameter("opacity_limit",_host.Config.WAVE_OPACITY*(.34 if s.point in [3,4] and s.point!=part+3 else 1.))
			mat.set_shader_parameter("field_width",(.48 if part==0 else .82) if _host.observation.overhead else (.52 if part==0 else wave_half_width))
			mat.set_shader_parameter("path_start", 0.0 if part == 0 else entry)
			mat.set_shader_parameter("segment_length", entry if part == 0 else run)
			mat.set_shader_parameter("wave_number", TAU / wavelength)

func refresh(s, time: float):
	var angle := deg_to_rad(float(s.theta))
	var dist: float = 10.0 * s.d
	var extra := dist * sin(angle)
	var wavelength: float = 10.0 * s.wavelength
	if _revision != s.revision or _symbol != s.highlight_symbol or _planes != s.show_planes:
		_revision = s.revision
		_symbol = s.highlight_symbol
		_planes = s.show_planes
		_apply_geometry(s, dist, extra, angle, wavelength)
	if s.k>_last_k and s.lesson=="chain" and s.k>2:
		if _pulse_layer>=0:
			var prior=_host.layers[_pulse_layer]
			if prior.dots.material_override==_pulse_mat:prior.dots.material_override=_atoms[2]
		_pulse_layer=s.k-1
		_pulse_tick=Time.get_ticks_msec()
		_pulse_mat=_atoms[2].duplicate()
	_last_k=s.k
	if _pulse_layer>=0:
		var elapsed=(Time.get_ticks_msec()-_pulse_tick)*.001
		var layer=_host.layers[_pulse_layer]
		if elapsed<.52 and _pulse_layer<s.k and s.hover!=_pulse_layer+1 and s.lesson=="chain":
			layer.dots.material_override=_pulse_mat
			_pulse_mat.set_shader_parameter("ripple",elapsed*7.)
		else:
			if layer.dots.material_override==_pulse_mat:layer.dots.material_override=_atoms[2]
			_pulse_layer=-1
	var travelled := fposmod(0.6 * time, wavelength)
	_sum.set_shader_parameter("travelled", travelled)
	var outgoing := Vector3(-sin(angle), 0, -cos(angle))
	for i in 2:
		for surface in _rays[i].segments:
			surface.material_override.set_shader_parameter("travelled", travelled)
		# At a common longitudinal coordinate r the second ray has travelled
		# 2 d sin(theta) farther: once at entry, once on the way out.
		var entry: float = _host.ENTRY_LENGTH + extra * i
		var run: float = _host.EXIT_LENGTH + extra * i
		for j in _rays[i].crests.size():
			var crest = _rays[i].crests[j]
			var r: float = fposmod(travelled - entry, wavelength) + j * wavelength
			crest.visible = r < run and _quality > 0
			if crest.visible:
				crest.position = _rays[i].segments[1].position + outgoing * r
				crest.rotation.y = angle
				crest.material_override.set_shader_parameter("visibility", smoothstep(0.0, 0.48, r) * smoothstep(0.0, 0.22, run - r))

func quality(level:int):
	_quality = clampi(level,0,2)
	_particle_mesh.radial_segments = [10,16,22][_quality]
	_particle_mesh.rings = [5,8,11][_quality]
	_far_mesh.radial_segments = [6,8,12][_quality]
	_far_mesh.rings = [3,4,6][_quality]
	_revision = -1
