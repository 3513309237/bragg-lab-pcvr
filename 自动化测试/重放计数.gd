extends SceneTree
## 从已保存的 UTF-8 CSV 重放每一个泊松计数。使用同版本引擎与探测器实现。
const Detection=preload("res://physics/Detection.gd")
const Optics=preload("res://physics/diffraction.gd")
var failed=[]
var checks:=0
var events:=0
var files:=[]
func check(value,at):
	checks+=1
	if not value:failed.append(at)

func replay(path:String):
	var source=FileAccess.open(path,FileAccess.READ)
	check(source!=null,path)
	if not source:return
	var headings=source.get_csv_line()
	headings[0]=headings[0].trim_prefix("\ufeff")
	check(",".join(headings)=="measurement,position,theta_deg,two_theta_deg,ideal_pct,duration_s,expected_counts,counts,rate_per_s,seed","header "+path)
	var lines=0
	var points=0
	var total=0
	while not source.eof_reached():
		var parts=source.get_csv_line()
		if parts.size()==1 and parts[0].is_empty():continue
		lines+=1
		var where=path.get_file()+" #"+str(lines)
		check(parts.size()==10,where+" columns")
		if parts.size()!=10:continue
		var th=float(parts[2])
		var level=Optics.intensity(th,.2,.154,16)
		var seconds=float(parts[5])
		var seed_number=int(parts[9])
		check(int(parts[0])==lines and th>=15 and th<=27 and absf(th*2.-float(parts[3]))<.00000001,where+" angles")
		check(parts[9].is_valid_int() and seed_number>=0 and seed_number<4294967296 and seconds in [.1,1.,10.],where+" settings")
		check(absf(level-float(parts[4]))<.00000001 and absf(Detection.expected(level,seconds)-float(parts[6]))<.0000001,where+" signal")
		var replayed=Detection.count_at(level,seconds,seed_number)
		check(replayed==int(parts[7]) and absf(replayed/seconds-float(parts[8]))<.000001,where+" seed")
		check(Detection.count_at(float(parts[4]),seconds,seed_number)==replayed,where+" serialized signal")
		points+=1
		total+=replayed
	source.close()
	check(points==lines and lines>0,path+" nonempty")
	files.append({"file":path.get_file(),"records":lines,"sum":total,"sha256":FileAccess.get_sha256(path)})
	events+=lines
func _init():
	var args=OS.get_cmdline_user_args()
	if args.size()<2:
		printerr("用法：-- 输出目录 计数.csv [其他计数.csv]")
		quit(2)
		return
	for path in args.slice(1):replay(path)
	var summary={"checks":checks,"failed":failed,"records":events,"files":files,"engine":Engine.get_version_info().string}
	var file=FileAccess.open(args[0].path_join("种子重放.json"),FileAccess.WRITE)
	if not file:
		quit(3)
		return
	file.store_string(JSON.stringify(summary,"  "));file.close()
	print(JSON.stringify(summary))
	quit(0 if failed.is_empty() else 1)
