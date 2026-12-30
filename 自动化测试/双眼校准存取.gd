extends SceneTree
## 独立进程先用按钮写入两手不同的六个偏移量，再在第二进程读取。
## 仅读写本批次临时测试目录。绝不接触正常工程或真实用户的校准。
const Calibration=preload("res://interaction/ControllerCalibration.gd")
var failures=[]
var checks=0
var save_path=""
var output={}

func _init():call_deferred("run")

func verify(ok:bool,message:String):
	checks+=1
	if not ok:
		failures.append(message)
		printerr("FAIL ",message)

func require_isolation(args:PackedStringArray)->bool:
	if args.size()!=3 or args[1] not in ["write","read"]:return false
	var tmp=args[2].replace("\\","/").simplify_path().to_lower()
	var dest=args[0].replace("\\","/").simplify_path().to_lower()
	var folder=OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower()
	var src=ProjectSettings.globalize_path("res://").replace("\\","/").simplify_path().trim_suffix("/").to_lower()
	if not tmp.get_file().begins_with("simulation-") or tmp.get_file().length()!=43:return false
	if not tmp.get_file().trim_prefix("simulation-").is_valid_hex_number():return false
	if src!=tmp.path_join("project") or dest!=tmp.path_join("data"):return false
	if not folder.begins_with(tmp+"/"):return false
	var filename=ProjectSettings.globalize_path(Calibration.FILE).replace("\\","/").simplify_path().to_lower()
	return filename==folder.path_join("hands-v14.cfg")

func expected(hand:String):
	return [3.,-2.,1.,-5.,6.,-4.] if hand=="L" else [-1.,5.,-3.,2.,-4.,7.]

func verify_side(c,hand:String,want:Array):
	verify(c.values[hand].size()==6,"six saved values "+hand)
	for i in 6:verify(c.values[hand][i]==want[i],"channel "+str([hand,i,want[i]]))
	var t=c.local_pose(hand)
	var position=Vector3(want[3],want[4],want[5])*.001
	var angles=Vector3(deg_to_rad(want[0]),deg_to_rad(want[1]),deg_to_rad(want[2]))
	var expected_basis=Basis(Vector3.UP,angles.y)*Basis(Vector3.RIGHT,angles.x)*Basis(Vector3.BACK,angles.z)
	verify(t.origin.distance_to(position)<.000001,"millimetres to metres "+hand)
	verify(t.basis.is_equal_approx(expected_basis),"degrees to orientation "+hand)
	verify(absf(t.basis.determinant()-1.)<.00001,"no scale or mirror "+hand)

func write_both(c):
	var zero=Calibration.DEFAULT
	verify(not FileAccess.file_exists(Calibration.FILE),"isolated directory starts empty")
	c.restore()
	for hand in ["L","R"]:verify_side(c,hand,zero)
	for hand in ["L","R"]:
		c.change("hand_"+hand)
		var untouched="L" if hand=="R" else "R"
		var prior=c.values[untouched].duplicate()
		var want=expected(hand)
		for idx in 6:
			var action=("hand_add" if want[idx]>0. else "hand_sub")+str(idx)
			for i in int(absf(want[idx])):
				c.change(action)
				verify(not c.error and c.values[untouched]==prior,"only one hand changes "+str([hand,idx,i]))
		verify_side(c,hand,want)
	verify(FileAccess.file_exists(Calibration.FILE),"configuration was written")
	verify(Calibration.DEFAULT==[0.,0.,0.,0.,0.,0.],"defaults untouched")
	output["saved"]=c.values.duplicate(true)
	output["sha256"]=FileAccess.get_sha256(Calibration.FILE)
	var cfg=ConfigFile.new()
	verify(cfg.load(Calibration.FILE)==OK,"read as standard Godot config")
	for hand in ["L","R"]:
		for idx in 6:verify(cfg.get_value(hand,str(idx),null)==expected(hand)[idx],"file channel "+str([hand,idx]))

func read_both(c):
	verify(FileAccess.file_exists(Calibration.FILE),"configuration survived process restart")
	output["sha256"]=FileAccess.get_sha256(Calibration.FILE)
	c.restore()
	for hand in ["L","R"]:verify_side(c,hand,expected(hand))
	output["restored"]=c.values.duplicate(true)
	var preview=Calibration.new()
	preview.persist=false
	preview.change("hand_L")
	preview.change("hand_add0")
	preview.change("hand_R")
	preview.change("hand_reset")
	verify(FileAccess.get_sha256(Calibration.FILE)==output.sha256,"preview cannot overwrite measurements")
	c.change("hand_L")
	c.change("hand_reset")
	verify(not c.error,"reset written")
	var reloaded=Calibration.new()
	reloaded.restore()
	verify_side(reloaded,"L",Calibration.DEFAULT)
	verify_side(reloaded,"R",expected("R"))
	output["leftReset"]=reloaded.values.duplicate(true)
	var limits=Calibration.new()
	limits.persist=false
	for hand in ["L","R"]:
		limits.change("hand_"+hand)
		for idx in 6:
			for tick in 68:limits.change("hand_add"+str(idx))
			verify(limits.values[hand][idx]==60.,"upper clamp "+str([hand,idx]))
			for tick in 130:limits.change("hand_sub"+str(idx))
			verify(limits.values[hand][idx]==-60.,"lower clamp "+str([hand,idx]))
		limits.change("hand_reset")
		verify_side(limits,hand,Calibration.DEFAULT)
	# 检查用户误编辑配置后的边界处理。这里只修改沙箱中的副本。
	var malformed=ConfigFile.new()
	malformed.set_value("L","1",-61)
	malformed.set_value("L","2","invalid")
	malformed.set_value("R","3",87.)
	malformed.set_value("R","5",2.)
	verify(malformed.save(Calibration.FILE)==OK,"sandbox malformed input saved")
	var imported=Calibration.new()
	imported.restore()
	verify_side(imported,"L",[0.,-60.,0.,0.,0.,0.])
	verify_side(imported,"R",[0.,0.,0.,60.,0.,2.])
	output["clamped"]=imported.values.duplicate(true)

func run():
	var args=OS.get_cmdline_user_args()
	if not require_isolation(args):
		printerr("FAIL this calibration test requires a unique temporary project and a private user path")
		quit(2)
		return
	save_path=args[0].path_join("calibration-"+args[1]+".json")
	var c=Calibration.new()
	verify(c.persist,"default persistence enabled")
	if args[1]=="write":write_both(c)
	else:read_both(c)
	output["checks"]=checks
	output["failures"]=failures
	output["process"]=OS.get_process_id()
	output["mode"]=args[1]
	output["labels"]=Calibration.LABEL
	output["notice"]="ControllerCalibration isolated file I/O and transform tests. No real headset or user data."
	var f=FileAccess.open(save_path,FileAccess.WRITE)
	f.store_string(JSON.stringify(output,"  ",true,true))
	f.close()
	print("CALIBRATION ",args[1]," CHECKS ",checks," FAILURES ",failures.size())
	quit(int(not failures.is_empty()))
