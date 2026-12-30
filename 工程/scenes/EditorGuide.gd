@tool
extends Node3D
## 仅在编辑器中绘制示意点阵和光路。运行时由实际测量驱动，不参与衍射计算。
@export_enum("Crystal","Transition") var view_kind:int=0
@export_range(15.,27.,.01) var preview_theta:=24.15:
	set(value):
		preview_theta=value
		if is_inside_tree() and Engine.is_editor_hint():_preview()
func _ready():
	if Engine.is_editor_hint():_preview()
	else:hide()
func _make(parent,mesh,at,color):
	var item=MeshInstance3D.new()
	var mat=StandardMaterial3D.new()
	mat.albedo_color=color
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a<1.:mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	item.mesh=mesh
	item.material_override=mat
	parent.add_child(item)
	item.position=at
	return item
func _preview():
	for item in get_children():
		if not item.owner:item.queue_free()
	var lattice=MultiMesh.new()
	var sphere=SphereMesh.new()
	sphere.height=.072
	sphere.radius=.036
	sphere.radial_segments=10
	sphere.rings=5
	lattice.mesh=sphere
	lattice.transform_format=MultiMesh.TRANSFORM_3D
	lattice.instance_count=77
	for i in 77:
		lattice.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3(0,(i%7-3)*.448,(floori(i/7.)-5)*.58)))
	var angle=deg_to_rad(preview_theta)
	rotation.y=angle if view_kind else 0.
	for j in 5:
		var group=Node3D.new()
		add_child(group)
		group.position=Vector3(2*j,0,0)
		var atoms=MultiMeshInstance3D.new()
		group.add_child(atoms)
		atoms.multimesh=lattice
		var tint=[Color("48d9ff"),Color("bb81ff"),Color("4173b2")][mini(2,j)]
		var mat=StandardMaterial3D.new()
		mat.albedo_color=tint
		mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		atoms.material_override=mat
		if j<2:
			_make(group,BoxMesh.new(),Vector3.ZERO,Color(tint,.11)).scale=Vector3(.005,3.1,6.7)
			if not view_kind:
				var run=3.9+2.*j*sin(angle)
				var ray=_make(group,BoxMesh.new(),Vector3(-sin(angle),0,-cos(angle))*run*.5,tint)
				ray.rotation.y=angle
				ray.scale=Vector3(.02,.02,run)
