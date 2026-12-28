extends RefCounted
# 桌面和双手模拟统一使用固定的证据文件名，同时改写副本中两条相对链接。原报告保持原样。
static func copy_bundle(source_md:String,target_stem:String,check_file:Callable):
	var stem=source_md.get_basename()
	var text=FileAccess.get_file_as_string(source_md)
	var parts=["-粉末衍射谱.svg","-粉末衍射谱.csv"]
	for ext in parts:
		var dst=target_stem+ext
		var src=stem+ext
		if not FileAccess.file_exists(src):
			check_file.call(false,"missing export "+ext)
			return
		var old="]("+src.get_file()+")"
		check_file.call(text.count(old)==1,"relative link "+ext)
		text=text.replace(old,"]("+dst.get_file()+")")
		check_file.call(DirAccess.copy_absolute(src,dst)==OK and FileAccess.get_sha256(src)==FileAccess.get_sha256(dst),"copy "+ext)
	var f=FileAccess.open(target_stem+".md",FileAccess.WRITE)
	check_file.call(f!=null and f.store_string(text),"copy .md")
	if f:f.close()
