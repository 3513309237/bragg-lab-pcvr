extends RefCounted
## 实验二。只由主实验的联锁调用 power_on、power_off 和 returned。
## 角度均为探测臂 2θ（度）。模拟谱与实验汇报/答辩改版/混合谱/plot.py 使用同一组谱线。
## 矿物参考线来自 Handbook of Mineralogy, Mineral Data Publishing, Quartz 和 Calcite 的
## X-ray Powder Pattern。各对数值依次为晶面间距（Å）和相对强度，含扫描范围外的两条谱线。
const QUARTZ=[[3.342,100],[4.257,22],[1.8179,14],[1.5418,9],[2.457,8],[2.282,8],[1.3718,8]]
const CALCITE=[[3.035,100],[2.285,18],[2.095,18],[1.913,17],[1.875,17],[2.495,14],[3.86,12]]
const WAVELENGTH=.15406
const LO=18.
const HI=52.
const STEP=.005
const FWHM=.22
const INTERVALS=6800
const SCAN_SECONDS=15.
const SAMPLES=["石英","方解石","X"]
# 架上从右往左的编号仍是 X、石英、方解石。测量顺序独立于架位。
const RACK_IDS=[1,2,0]
const Q_PEAKS=[26.65,20.85]
const C_PEAKS=[23.02,29.41]
const SOURCE="Handbook of Mineralogy · Quartz / Calcite"
var phase="intro"
var revision=0
var progress=0.
var elapsed=0.
var powered=false
var arm=LO
var signal_value=0.
var round_index=0
var scans=[]
var peaks=[]
var _peak_lists=[]
var _interruptions=0
# 留给历史回看和复测的两处方解石对应位置，仅在独立判断通过后写入。
var found=[]
var submissions=[]
var quartz_selected=false
var calcite_selected=false
var note=""
var quartz=PackedFloat64Array()
var calcite=PackedFloat64Array()
var mixture=PackedFloat64Array()
var _lines=[]
var _scanned_seconds=0.
func rack_id()->int:
	return RACK_IDS[round_index]

func sample_name()->String:
	return SAMPLES[round_index]

func values()->PackedFloat64Array:
	return [quartz,calcite,mixture][round_index]


static func two_theta(d_angstrom:float)->float:
	return 2.*rad_to_deg(asin(10.*WAVELENGTH/(2.*d_angstrom)))

static func _spectrum(lines:Array,angle:float)->float:
	var value=0.
	for item in lines:
		var ratio=(angle-item[0])/FWHM
		value+=item[1]*exp(-4.*log(2.)*ratio*ratio)
	return value

func _prepare():
	if not mixture.is_empty():return
	# 高斯项在 17 倍半高全宽外小于 exp(-801)，在 double 中已经下溢为 0。
	# 逐条谱线累加有效采样区，避免进入实验二时同步计算 9.5 万次指数函数。
	var curves=[]
	for source in [QUARTZ,CALCITE]:
		var terms=[]
		var intensities=PackedFloat64Array()
		intensities.resize(INTERVALS+1)
		for pair in source:
			var center=two_theta(pair[0])
			var weight=float(pair[1])
			terms.append([center,weight])
			var a=maxi(0,floori((center-17.*FWHM-LO)/STEP))
			var b=mini(INTERVALS,ceili((center+17.*FWHM-LO)/STEP))
			for j in range(a,b+1):
				var ratio=(LO+j*STEP-center)/FWHM
				intensities[j]+=weight*exp(-4.*log(2.)*ratio*ratio)
		_lines.append(terms)
		curves.append(intensities)
	quartz=curves[0]
	calcite=curves[1]
	mixture.resize(INTERVALS+1)
	for j in INTERVALS+1:
		# 仅为此教学谱选定的绘图系数，不代表质量分数。
		mixture[j]=.65*quartz[j]+.85*calcite[j]

	# 逐采样点判定局部极大值。运行时扫过峰右邻点才公开峰位，不受刷新率影响。
	for curve in [quartz,calcite,mixture]:
		var positions=[]
		for j in range(1,INTERVALS):
			if curve[j]>.001 and curve[j]>curve[j-1] and curve[j]>=curve[j+1]:
				positions.append(LO+j*STEP)
		_peak_lists.append(positions)

func intensity(angle:float,index:=-1)->float:
	if not is_finite(angle) or angle<LO or angle>HI:return 0.
	_prepare()
	var current=round_index if index<0 else index
	if current<2:return _spectrum(_lines[current],angle)
	return .65*_spectrum(_lines[0],angle)+.85*_spectrum(_lines[1],angle)

func _enter(next:String):
	phase=next
	elapsed=0.
	note=""
	revision+=1

func _begin_round(i:int):
	round_index=i
	_scanned_seconds=0.
	_interruptions=0
	progress=0.
	arm=LO
	powered=false
	signal_value=0.
	peaks=[]
	_enter("load")

func reset():
	quartz_selected=false
	calcite_selected=false
	scans=[]
	found=[]
	submissions=[]
	_prepare()
	_begin_round(0)
	_enter("intro")

func power_on()->bool:
	if phase!="load" or powered:return false
	powered=true
	signal_value=intensity(arm)
	_enter("scanning")
	return true

func power_off()->bool:
	if not powered:return false
	powered=false
	signal_value=0.
	if phase=="scanning":
		_interruptions+=1
		_enter("load")
		if progress>0.:note="已暂停，开机后从当前角度续扫。"
	else:revision+=1
	return true

func returned(safety:Dictionary={})->bool:
	if phase!="unload" or progress<1. or powered or scans.size()!=round_index:return false
	if safety and (safety.sample!=sample_name() or not safety.returned or not safety.carrier_home or (round_index==2 and not safety.shut)):return false
	scans.append({"safety":safety.duplicate(true),"sample":sample_name(),"rack":rack_id(),"points":values().size(),
		"seconds":_scanned_seconds,"interruptions":_interruptions,"peaks":peaks.duplicate()})
	if round_index<2:_begin_round(round_index+1)
	else:_enter("compare")
	return true

func allowed(id:String)->bool:
	match id:
		"powderStart":return phase=="intro"
		"powderContinue":return phase in ["compare","evidence"]
		"powderQuartz","powderCalcite","powderSubmit":return phase=="answer"
		"powderReport":return phase=="identified" and elapsed>=1. and scans.size()==3
	return false

func act(id:String)->bool:
	if not allowed(id):return false
	match id:
		"powderStart":_enter("load")
		"powderContinue":_enter("answer" if phase=="compare" else "identified")
		"powderQuartz","powderCalcite":
			if id=="powderQuartz":quartz_selected=not quartz_selected
			else:calcite_selected=not calcite_selected
			note=""
			revision+=1
		"powderSubmit":
			var ok=quartz_selected and calcite_selected
			submissions.append({"quartz":quartz_selected,"calcite":calcite_selected,"ok":ok})
			if ok:
				found=C_PEAKS.duplicate()
				_enter("evidence")
			else:
				note="请逐一核对每份谱的多个峰位。"
				revision+=1
	return true

func advance(dt:float)->bool:
	if not is_finite(dt) or dt<=0.:return false
	if phase=="scanning" and powered:
		_scanned_seconds=minf(_scanned_seconds+dt,SCAN_SECONDS)
		if SCAN_SECONDS-_scanned_seconds<1.e-8:_scanned_seconds=SCAN_SECONDS
		progress=_scanned_seconds/SCAN_SECONDS
		arm=lerpf(LO,HI,progress)
		signal_value=intensity(arm)
		var positions=_peak_lists[round_index]
		while peaks.size()<positions.size() and positions[peaks.size()]+STEP<=arm+1.e-9:
			peaks.append(positions[peaks.size()])
		if progress>=1.:_enter("unload")
		else:revision+=1
		return true
	if phase=="identified" and elapsed<1.:
		elapsed=minf(1.,elapsed+dt)
		revision+=1
		return true
	return false

func record()->Dictionary:
	if not allowed("powderReport"):return {}
	return {"sample":"X","wavelength":WAVELENGTH,"start":LO,"end":HI,"step":STEP,
		"fwhm":FWHM,"points":mixture.size(),"quartz":Q_PEAKS.duplicate(),"calcite":found.duplicate(),
		"found":found.duplicate(),"scans":scans.duplicate(true),"submissions":submissions.duplicate(true),
		"identified":["石英","方解石"],"source":SOURCE}

func write_csv(path:String)->bool:
	if not allowed("powderReport"):return false
	var file=FileAccess.open(path,FileAccess.WRITE)
	if not file:return false
	file.store_buffer(PackedByteArray([0xef,0xbb,0xbf]))
	file.store_csv_line(PackedStringArray(["two_theta_deg","quartz_reference","calcite_reference","sample_X_simulated"]))
	for j in INTERVALS+1:
		file.store_line("%.3f,%.6f,%.6f,%.6f"%[LO+j*STEP,quartz[j],calcite[j],mixture[j]])
	file.flush()
	var ok=file.get_error()==OK
	file.close()
	return ok

func write_svg(path:String)->bool:
	if not allowed("powderReport"):return false
	return preload("res://experiment/PowderReport.gd").write(self,path)
