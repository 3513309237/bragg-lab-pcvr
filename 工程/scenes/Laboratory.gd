extends Node3D
## 结构由可独立编辑的 GLB 实例组成，脚本只负责铭牌、光照和教学可视化。
const Config=preload("res://config/Tuning.gd")
@export var enamel:=Config.LAB_ENAMEL
@export var accent:=Config.LAB_ACCENT
const INK=Color("142e42")
const LIGHT=Color("f2fdff")
var overlays:Array=[]
var h
var lcd
var surface
var logbook
var note
var note_base
var last_note=-1
var last_session
var held_by=""
var origin_book=Vector3(.493,.933,.14)
var is_cutaway:=true
var detail_nodes:Array=[]
var casters:Array=[]
var custom_mats:Dictionary={}

func build(host):
	h=host
	$Room.position.y=-Config.TABLE_LIFT
	var rig=h.bench.get_node("FixedBench")
	overlays=[rig.get_node("Incident"),h.beam,h.glow,h.spot,h.crystal.get_node("CrystalPlane")]
	overlays.append_array(h.labels)
	plate($Room/Windows,Vector3(0,2.176,.103),"X 射线衍射实验室",.143,INK)
	plate($Room/Windows,Vector3(0,1.958,.103),"MATERIALS ANALYSIS    /    XRD   01",.061,accent)
	plate($Room,Vector3(0,1.907,3.80),"材料分析与表征中心",.172,accent).rotation.y=PI
	plate($Room,Vector3(0,1.694,3.80),"M A T E R I A L S     ·     X R D    /    0 1",.072,INK).rotation.y=PI
	plate($Room/Exit,Vector3(0,2.561,.101),"出口    EXIT",.084,LIGHT)
	build_station()
	plate($Room/PrepBench,Vector3(-.052,1.077,.258),"READY",.023,LIGHT)
	plate($Enclosure/Shield,Vector3(-.518,2.074,-.534),"XRD   /   01      测角单元",.044,INK)
	plate($Enclosure/Shield,Vector3(.64,2.074,-.526),"教学模拟     SIMULATOR",.027,Color("72ffda"))
	plate($Enclosure,Vector3(-.69,.818,-.55),"XRD   /   SIMULATOR",.024,LIGHT)
	plate($Enclosure,Vector3(.75,.518,-.561),"射线防护",.027,INK)
	plate($Enclosure,Vector3(.75,.477,-.561),"教学模拟装置",.018,INK)
	plate($Enclosure,Vector3(0,2.025,-1.841),"D I F F R A C T O M E T E R    /    0 1",.024,LIGHT)
	for m in h.bench.find_children("*","MeshInstance3D",true,false):
		if not m.mesh or m.mesh.get_surface_count()==0:continue
		var suffix=str(m.name)
		if m.is_class("Label3D"):continue
		var part=m.mesh.surface_get_material(0)
		if part is StandardMaterial3D and part.resource_name in ["Glass","BrushedSteel"]:
			if not custom_mats.has(part.resource_name):
				var surface_mat=ShaderMaterial.new()
				surface_mat.shader=preload("res://shaders/guard_glass.gdshader") if part.resource_name=="Glass" else preload("res://shaders/machined_steel.gdshader")
				custom_mats[part.resource_name]=surface_mat
			m.material_override=custom_mats[part.resource_name]
		if part is StandardMaterial3D and part.resource_name in ["PowderWhite","Turquoise"]:
			if not custom_mats.has(part.resource_name):
				var custom=part.duplicate()
				custom.albedo_color=enamel if part.resource_name=="PowderWhite" else accent
				custom_mats[part.resource_name]=custom
			m.material_override=custom_mats[part.resource_name]
		# 仅让房内可动装置和局部近景投射阴影。墙体和吊顶不能遮光。
		var cast=not $Room.is_ancestor_of(m) and not $Enclosure.is_ancestor_of(m)
		if suffix.contains("Glass") or suffix.contains("Crystal") or suffix.contains("Planes"):cast=false
		if m.mesh is ArrayMesh:
			m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if cast:casters.append(m)
		if suffix.contains("BackVents") or suffix.contains("Foliage") or suffix.contains("_Key_") or suffix.contains("Notes_") or suffix.contains("_Samples_") or suffix.contains("Grate_") or suffix.contains("_Labels_"):detail_nodes.append(m)
	set_cutaway(true)
	h.shadow($Room,Vector3(2.1,.005,-3.43),Vector2(4.42,1.31))
	h.shadow($Room,Vector3(-1.9,.005,-3.43),Vector2(4.42,1.31))
	h.shadow($Room,Vector3(-4.55,.006,.43),Vector2(1.45,4.36))
	h.shadow($Room,Vector3(4.28,.006,-1.2),Vector2(1.64,2.9))

func plate(parent,p:Vector3,caption:String,size:float,tone:Color):
	var tag=h.label(parent,p,caption,56,size/56.,tone)
	tag.double_sided=false
	return tag

func set_cutaway(enabled:bool):
	is_cutaway=enabled
	# 实体防护结构永远保留，教学模式只调整玻璃透明度和光路示意。
	$Enclosure/Shield.show()
	for part in $Enclosure/Shield.find_children("*","MeshInstance3D",true,false):
		if "Glass" in part.name:part.visible=not enabled
	if h.bay:h.bay.set_cutaway(enabled)
	if not enabled:
		for node in overlays:node.visible=false

func quality(tier:int):
	for item in detail_nodes:item.visible=tier>0
	$Room/WindowLight.visible=tier>0
	$Room/Workstations.visible=tier>0
	for item in casters:
		item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if tier>0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func build_station():
	lcd=SubViewport.new()
	lcd.name="LiveDisplay"
	lcd.size=Vector2i(768,416)
	lcd.disable_3d=true
	lcd.render_target_update_mode=SubViewport.UPDATE_ONCE
	add_child(lcd)
	surface=preload("res://ui/Station.gd").new()
	lcd.add_child(surface)
	surface.size=lcd.size
	var plane=QuadMesh.new()
	plane.size=Vector2(.63,.351)
	var mat=StandardMaterial3D.new()
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture=lcd.get_texture()
	mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR
	h.obj($Room/AnalysisBench,Vector3(-.097,1.28,-.016),plane,mat).name="LiveAnalysis"
	logbook=h.group($Room/AnalysisBench,origin_book,"LabBook")
	for item in $Room/AnalysisBench.find_children("*","MeshInstance3D",true,false):
		if str(item.name).contains("_Book_") or str(item.name).contains("_Pages_") or str(item.name).contains("_Notes_") or str(item.name).contains("_Pen_"):
			item.reparent(logbook,true)
			if str(item.name).contains("_Notes_"):item.visible=false
	note=h.label(logbook,Vector3(.022,.010,-.005),"实验记录",48,.00030,INK)
	note.rotation=Vector3(-PI/2,-.17,0.)
	note.outline_size=0
	note.double_sided=false
	note_base=logbook.transform
	var nameplate=h.label($Room/AnalysisBench,Vector3(.49,.841,.381),"实验记录    /    拿起查看",48,.00042,LIGHT)
	nameplate.outline_size=1

func update_station(s):
	if not h.bench.visible or s.stage=="flight":return
	surface.update_state(s)
	if s==last_session and last_note==s.revision:return
	last_session=s
	last_note=s.revision
	note.text=("示例记录" if s.preview_mode else "实验记录")+"\n"+("θ  "+s.deg(s.theta)+"\n2θ  "+s.deg(s.arm)+"\n"+s.pct(s.signal_value) if s.safety.powered or s.guide.simulation(s) else "未出束")
	if s.study.unlocked():note.text+="\n峰  "+s.deg(s.study.primary.peak.arm)+"\n暗  "+s.deg(s.study.primary.dark.arm)+"\n（2θ）"

func take_book(hand,from,dir,grip=null):
	if held_by or not logbook.is_visible_in_tree():return false
	var p=logbook.global_position
	var close=grip!=null and grip.distance_to(p)<.18
	var v=p-from
	if not close and (v.length()>3.9 or v.dot(dir)<=0. or v.cross(dir).length()>.139):return false
	held_by=hand
	move_book(from,dir,grip)
	return true

func move_book(from,dir,grip=null):
	if not held_by:return
	var where=grip if grip!=null else from+dir*.58
	logbook.global_position=where+Vector3.UP*.04
	var v=from-logbook.global_position
	if grip!=null:
		logbook.global_basis=Basis(Vector3.UP,atan2(-dir.x,-dir.z))*Basis(Vector3.RIGHT,.64)
	elif v.length()>.01 and absf(v.normalized().dot(Vector3.UP))<.99:
		logbook.global_basis=Basis.looking_at(-v.normalized(),Vector3.UP)*Basis(Vector3.RIGHT,PI*.5)

func put_book(hand):
	if held_by!=hand:return
	logbook.transform=note_base
	held_by=""
