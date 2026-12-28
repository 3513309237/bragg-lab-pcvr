extends SceneTree
## 在空白项目中加载导出的 PCK，按 Godot 实际能访问的虚拟路径列出文件。
## 仅枚举资源，不运行包内脚本，不以工程目录中的缓存作为依据。
var files: Array[String] = []
var errors: Array[String] = []

func walk(path: String):
	var dir := DirAccess.open(path)
	if dir == null:
		errors.append("无法打开 "+path)
		return
	dir.include_hidden = true
	dir.include_navigational = false
	for name in dir.get_files():
		var file := path.path_join(name)
		if file=="res://project.godot":continue
		files.append(file.trim_prefix("res://"))
	for name in dir.get_directories():
		walk(path.path_join(name))

func _init():
	var args := OS.get_cmdline_user_args()
	if args.size()!=2 or not ProjectSettings.load_resource_pack(args[0],false):
		printerr("FAIL 未加载指定的独立资源包")
		quit(1)
		return
	walk("res://")
	files.sort()
	var report := FileAccess.open(args[1],FileAccess.WRITE)
	if not report:
		printerr("FAIL 无法写入 PCK 清单")
		quit(1)
		return
	report.store_string(JSON.stringify({"files":files,"errors":errors},"  "))
	report.close()
	print(JSON.stringify({"checks":files.size(),"failures":errors.size(),"failed":errors}))
	quit(int(not errors.is_empty() or files.is_empty()))
