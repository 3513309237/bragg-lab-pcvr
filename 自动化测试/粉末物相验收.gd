extends SceneTree
## --headless --xr-mode off --path 工程 --script <本文件绝对路径> -- <输出目录> [原始曲线.csv]
const Powder=preload("res://experiment/Powder.gd")
var p=Powder.new()
var checks=0
var failures=[]
var max_error=0.
var ref_rows=0
var init_us=0
var out=""

func verify(ok:bool,label:String):
	checks+=1
	if not ok and failures.size()<50:
		failures.append(label)
		printerr("FAIL ",label)

func _init():
	call_deferred("run")

func compare_reference(path:String):
	var f=FileAccess.open(path,FileAccess.READ)
	verify(f!=null,"外部参考数据可读")
	if not f:return
	f.get_csv_line()
	for j in Powder.INTERVALS+1:
		var cells=f.get_csv_line()
		if cells.size()!=4:
			verify(false,"参考数据格式有误 "+str(j))
			break
		ref_rows+=1
		verify(absf(cells[0].to_float()-Powder.LO-Powder.STEP*j)<1.e-10,"参考谱横轴 "+str(j))
		var exact=p.intensity(cells[0].to_float())
		for k in 3:
			var value=[p.quartz[j],p.calcite[j],p.mixture[j]][k]
			var diff=absf(value-cells[k+1].to_float())
			max_error=maxf(max_error,diff)
			verify(diff<=5.001e-7,"六位舍入精度 "+str(j)+" "+str(k))
		verify(absf(exact-p.mixture[j])<1.e-9,"实时光强 "+str(j))
	f.close()

func scan():
	var start_us=Time.get_ticks_usec()
	p.reset()
	init_us=Time.get_ticks_usec()-start_us
	verify(p.phase=="intro" and not p.powered and p.mixture.size()==6801,"初始状态")
	verify(p.record().is_empty() and not p.write_csv(out.path_join("提前导出.csv")),"未提交前禁止导出")
	verify(not p.act("powderContinue") and not p.power_on(),"未装样")
	verify(p.act("powderStart") and p.phase=="load","准备装样")
	verify(not p.act("powderScan"),"未开机")
	for i in 3:
		verify(p.round_index==i and p.rack_id()==[1,2,0][i],"样品顺序")
		verify(p.power_on() and p.phase=="scanning" and p.arm==18. and p.peaks.is_empty(),"开机自动扫描")
		verify(not p.advance(-1.) and not p.advance(INF) and not p.advance(NAN),"帧长校验")
		p.advance(Powder.SCAN_SECONDS*.3)
		var angle=p.arm
		var marked=p.peaks.duplicate()
		verify(p.power_off() and p.phase=="load" and p.signal_value==0.,"中断后无显示光强")
		verify(not p.advance(30.) and p.arm==angle and not p.returned(),"断电停扫")
		verify(p.power_on() and p.arm==angle and p.peaks==marked,"原位自动续扫")
		var pre=p.arm
		for j in 945:
			p.advance(1./90.)
			verify(p.arm>pre and p.arm<=52.,"单调扫描 "+str(j))
			verify(absf(p.signal_value-p.intensity(p.arm,i))<1.e-9,"图谱、光斑同步 "+str(j))
			verify(p.peaks.is_empty() or p.peaks[-1]+p.STEP<=p.arm+1.e-9,"不显示未扫区峰位")
			pre=p.arm
		verify(p.arm==52. and p.phase=="unload","完成全部扫描")
		verify(p.peaks.size()==[5,7,11][i] and p.scans.size()==i,"自动标峰，等待关空柜门")
		var curve=p.values()
		for peak in p.peaks:
			var k=roundi((peak-p.LO)/p.STEP)
			verify(curve[k]>curve[k-1] and curve[k]>=curve[k+1],"自动峰来自本轮曲线")
		verify(not p.returned() and not p.allowed("powderContinue"),"必须断电归还")
		verify(p.power_off() and p.returned() and p.scans.size()==i+1,"安全收尾")
		verify(p.scans[i].interruptions==1 and p.scans[i].seconds==15.,"仅统计通电采集时间")

func reading():
	verify(p.phase=="compare" and p.found.is_empty() and not p.act("powderSubmit"),"三份谱同轴，未给答案")
	verify(p.act("powderContinue") and p.phase=="answer","独立判断")
	verify(p.act("powderSubmit") and p.phase=="answer" and p.note!="","空选")
	verify(p.act("powderQuartz") and p.act("powderSubmit") and p.phase=="answer" and p.found.is_empty(),"漏选方解石")
	verify(p.act("powderQuartz") and p.act("powderCalcite") and p.act("powderSubmit") and p.phase=="answer","漏选石英")
	verify(p.act("powderQuartz") and p.act("powderSubmit") and p.phase=="evidence","两项提交通过")
	verify(p.record().is_empty() and not p.allowed("powderReport") and p.found==p.C_PEAKS,"先看四处匹配")
	verify(p.act("powderContinue") and p.phase=="identified" and not p.allowed("powderReport"),"放大重叠峰")
	p.advance(1.1)
	verify(p.allowed("powderReport") and not p.allowed("powderSubmit") and p.record().submissions.size()==4,"报告记录")
	var rec=p.record()
	rec.found.clear()
	rec.scans[0].peaks.clear()
	verify(p.found.size()==2 and p.scans[0].peaks.size()==5,"报告持有快照副本")
	verify(p.write_csv(out.path_join("样品X.csv")) and p.write_svg(out.path_join("样品X.svg")),"导出图谱和数据")
	p.reset()
	verify(p.record().is_empty() and p.scans.is_empty() and p.found.is_empty() and not p.quartz_selected and not p.peaks and p.progress==0.,"清空新实验")

func run():
	var args=OS.get_cmdline_user_args()
	out=args[0] if not args.is_empty() else "user://powder-test"
	verify(DirAccess.make_dir_recursive_absolute(out)==OK,"输出目录")
	scan()
	if args.size()>1:compare_reference(args[1])
	reading()
	for fps in [24,30,60,72,90,120]:
		p.reset()
		p.act("powderStart")
		for i in 3:
			p.power_on()
			for j in int(fps*Powder.SCAN_SECONDS):p.advance(1./fps)
			verify(p.phase=="unload" and p.progress==1. and p.arm==52. and p.peaks.size()==[5,7,11][i],"扫描帧率 "+str(fps))
			verify(p.power_off() and p.returned(),"主动停机收尾 "+str(fps))
	var output={"ok":failures.is_empty(),"checks":checks,"failures":failures,"reference_rows":ref_rows,"max_error":max_error,"init_us":init_us}
	var f=FileAccess.open(out.path_join("粉末物相验收.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(output,"  "))
	f.close()
	print(JSON.stringify(output))
	quit(0 if failures.is_empty() else 1)
