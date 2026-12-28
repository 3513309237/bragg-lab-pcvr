extends Node3D
## 教学视图。长度以 10 m/nm 的演示单位计算，最后才按模型比例映射到 VR 空间。
## 两层模型随光屏移动。跟随波峰时，晶体固定在校准站位旁，前屏可单独移动。
const Wave=preload("res://physics/WaveFrame.gd")
const Trace=preload("res://shaders/guided_wave.gdshader")
const CYAN=Color("62ecff")
const VIOLET=Color("d4a4ff")
const GOLD=Color("ffcb64")
const PAIR_UNIT=.21
const Travel=preload("res://interaction/Locomotion.gd")

const SCREEN_DIMENSIONS=[Vector2(1.90,.779),Vector2(1.26,.5166),Vector2(2.1,1.12),Vector2(1.47,.784)]
const PIXELS=[Vector2i(1200,492),Vector2i(1200,492),Vector2i(1800,960),Vector2i(1800,960)]
const PAIR_GRAPH=Vector3(0,-.665,0)
const RESTORE_GRAPH=Vector3(0.,-.797,0.)
const SAMPLES=352
const SIDES=6
var host
var mode:=0
var paths:=[]
var labels:=[]
var bragg
var sheet:MultiMeshInstance3D
var atoms:MultiMeshInstance3D
var dots:MultiMeshInstance3D
var rays:MultiMeshInstance3D
var trace_material:ShaderMaterial
var base_screen:QuadMesh
var short_screen:QuadMesh
var array_screen:QuadMesh
var restore_screen:QuadMesh
var geometry_signature:=[]
var pair_marks:Node3D
var crest
var overhead

static func _tubes()->ArrayMesh:
	# 波管与平衡位置共用一次实例化绘制。各层更新角度时只写姿态和四个参数。
	var pts=PackedVector3Array()
	var coords=PackedVector2Array()
	var indices=PackedInt32Array()
	for guide in 2:
		var count=1 if guide else SAMPLES
		var offset=pts.size()
		for i in count+1:
			for j in SIDES:
				var a=TAU*j/SIDES
				pts.append(Vector3(float(i)/count,cos(a),sin(a)))
				coords.append(Vector2(0.,guide))
				if i==count:continue
				var v=offset+i*SIDES+j
				var w=offset+i*SIDES+(j+1)%SIDES
				indices.append_array(PackedInt32Array([v,v+SIDES,w,w,v+SIDES,w+SIDES]))
	var arrays=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=pts
	arrays[Mesh.ARRAY_TEX_UV]=coords
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

func _batch(title:String,mesh:Mesh,count:int,material:Material,custom=false)->MultiMeshInstance3D:
	var multi=MultiMesh.new()
	multi.transform_format=MultiMesh.TRANSFORM_3D
	multi.use_colors=true
	multi.use_custom_data=custom
	multi.mesh=mesh
	multi.instance_count=count
	var node=MultiMeshInstance3D.new()
	node.name=title
	node.multimesh=multi
	node.material_override=material
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb=AABB(Vector3(-1.4,-1.2,-.3),Vector3(2.8,2.1,2.2))
	add_child(node)
	return node

func setup(inst):
	host=inst
	base_screen=host.detector_surface.mesh
	short_screen=QuadMesh.new()
	short_screen.size=SCREEN_DIMENSIONS[1]
	array_screen=QuadMesh.new()
	array_screen.size=SCREEN_DIMENSIONS[2]
	restore_screen=QuadMesh.new()
	restore_screen.size=SCREEN_DIMENSIONS[3]
	trace_material=ShaderMaterial.new()
	trace_material.shader=Trace
	rays=_batch("PropagatingFields",_tubes(),32,trace_material,true)
	var pearl=host.mat(Color.WHITE,true).duplicate()
	pearl.vertex_color_use_as_albedo=true
	# 大幅移动局部放大的光路时，晶面和波线共用近眼淡出区间。
	pearl.distance_fade_mode=BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
	pearl.distance_fade_min_distance=.35
	pearl.distance_fade_max_distance=.62
	var glass=pearl.duplicate()
	glass.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode=BaseMaterial3D.CULL_DISABLED
	sheet=_batch("CrystalPlanes",BoxMesh.new(),16,glass)
	var jewel=SphereMesh.new()
	jewel.radius=1.
	jewel.height=2.
	jewel.radial_segments=10
	jewel.rings=5
	atoms=_batch("Lattice",jewel,16*25,pearl)
	dots=_batch("ScatteringAndArrival",jewel,32,pearl)
	pair_marks=host.group(self,Vector3.ZERO,"ExtraDistance")
	bragg=preload("res://scenes/BraggWorld.gd").new()
	bragg.name="BraggWorld"
	add_child(bragg)
	bragg.setup(self)
	pair_marks.hide()
	crest=preload("res://scenes/CrestWorld.gd").new()
	crest.name="CrestWorld"
	add_child(crest)
	crest.setup(self)
	overhead=preload("res://scenes/CrestOverhead.gd").new()
	overhead.name="CrestOverhead"
	overhead.hide()
	add_child(overhead)
	hide()

func select_view(index:int,top:=false):
	mode=index
	overhead.visible=mode==2 and top
	host.detector_surface.visible=not overhead.visible
	if overhead.visible:paths.clear()
	visible=mode>0
	host.lesson3d.visible=not visible
	bragg.visible=mode in [1,3]
	for bank in [rays,dots,sheet,atoms]:bank.visible=mode in [1,3]
	crest.visible=mode==2 and not overhead.visible
	crest.last_key.clear()
	host.detector_surface.mesh=[base_screen,short_screen,array_screen,restore_screen][mode]
	host.detector_view.size=PIXELS[mode]
	host.detector.size=Vector2(PIXELS[mode])
	host.detector.last_revision=-1
	geometry_signature.clear()
	align_screen()

func align_screen():
	if mode==0:
		host.detector_surface.transform=host.main_screen_pose
		return
	if mode==2:
		# 前屏可以放大、拖动，身边的晶面始终以校准站位为原点。
		crest.last_key.clear()
		crest.global_transform=Transform3D(Basis.IDENTITY,Travel.SITES[2]+Vector3.UP*host.observation.eye_height)
		geometry_signature.clear()
	var shift=graph_offset()
	host.detector_surface.global_transform=global_transform*Transform3D(Basis(),shift)

func graph_offset()->Vector3:
	return PAIR_GRAPH if mode==1 else RESTORE_GRAPH if mode==3 else Vector3.ZERO

func hit(start:Vector3,dir:Vector3):
	# 第二幕直接命中晶格与反射波，其余幕只移动前屏，保持第一人称参考点不动。
	if mode==2 and not (overhead.visible or host.detector_surface.visible):return null
	var o=to_local(start)
	var d=(global_basis.inverse()*dir).normalized()
	var p=Plane(Vector3.BACK,0.).intersects_ray(o,d)
	if p==null:return null
	var bounds=overhead.SIZE if overhead.visible else SCREEN_DIMENSIONS[mode]
	var on_screen=absf(p.x)<bounds.x*.5+.018 and absf(p.y-graph_offset().y)<bounds.y*.5+.018
	if mode in [1,3]:
		if not on_screen and (absf(p.x)>1.24 or p.y<-.41 or p.y>.94):return null
	elif not on_screen:return null
	var intersection=to_global(p)
	return intersection if intersection.distance_to(start)<10. else null

func _put(node:MultiMeshInstance3D,index:int,at:Vector3,axes:Basis,col:Color):
	node.multimesh.set_instance_transform(index,Transform3D(axes,at))
	node.multimesh.set_instance_color(index,col)

func _bead(node:MultiMeshInstance3D,index:int,at:Vector3,r:float,col:Color):
	_put(node,index,at,Basis().scaled(Vector3.ONE*r),col)

func _segment(index:int,at:Vector3,axis:Vector3,field:Vector3,col:Color,offset:float,run:float):
	_put(rays,index,at,Basis(axis,field,axis.cross(field)),col)
	var amplitude=.073 if mode in [1,3] else .013 if index%2 else .006
	var radius=.0071 if mode in [1,3] else .0034 if index%2 else .002
	rays.multimesh.set_instance_custom_data(index,Color(offset,run,amplitude,radius))

func update_fields(s,time:float):
	if mode in [1,3]:
		bragg.update_fields(s,time)
		if labels.size()!=bragg._words.size():labels=bragg._words.values()
	elif overhead.visible:
		overhead.update_fields(s,time)
	elif mode==2:
		crest.update_fields(s,time)
