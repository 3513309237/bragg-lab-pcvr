extends RefCounted
## 直接从学生完成的扫描绘图。参考谱按相同横坐标对齐，未知谱保留原教学权重。
const INK="#13324a"
const BLUE="#0a61bb"
const AMBER="#b65306"
const GRID="#d5e2ea"
const CSV_SUFFIX="-粉末衍射谱.csv"
const SVG_SUFFIX="-粉末衍射谱.svg"

# 文件名来自本次导出的同目录文件。挪动整份报告时相对链接仍可用。
static func describe(record:Dictionary,lines:Array,stem:String):
	lines.append_array(["## 实验二 · XRD 物相鉴别","",
		"**鉴别结果**　在给定的候选物质中，多条特征峰支持样品 %s 同时含有%s。"%[record.sample,"和".join(record.identified)],"",
		"依次装入石英、方解石和 X，关门开机后系统自动扫描、自动标峰。每轮均在关闭射线、托架退回后归还样品，最后关好空柜门。三轮模拟均采用 Cu Kα₁，λ = %.5f nm。探测臂从 2θ = %.0f° 扫至 %.0f°，步长 %.3f°，每轮有效扫描 15 秒，采集 %d 个采样点。"%[record.wavelength,record.start,record.end,record.step,record.points],""])
	lines.append_array(["| 样品 | 已归架 | 归还确认时的柜门 | 开机 / 关机次数 |","|---|---|---|---:|"])
	for scan in record.scans:
		var safe=scan.get("safety",{})
		if safe:lines.append("| %s | %s | %s | %d / %d |"%[scan.sample,"是" if safe.returned else "否","已关闭" if safe.shut else "保持开启",safe.on,safe.off])
	lines.append("")
	if stem:
		lines.append_array(["![本次测得的三份模拟粉末谱](%s%s)"%[stem,SVG_SUFFIX],"",
			"[查看三轮原始扫描数据（CSV）](%s%s)"%[stem,CSV_SUFFIX],""])
	lines.append_array(["| 参考晶相 | 第一处匹配 2θ | 第二处匹配 2θ | 匹配方式 |","|---|---:|---:|---|",
		"| 石英 | %.2f° | %.2f° | 自动标峰 |"%record.quartz,
		"| 方解石 | %.2f° | %.2f° | 自动标峰 |"%record.calcite,"",
		"本次扫描中，石英有 5 个峰，方解石有 7 个峰。两者在 39.4° 附近的峰位仅相差约 0.054°，在本次模拟的分辨率下合并成一个峰，因此 X 共显示 11 个峰。单看这一处无法分辨两种晶相，需要同时核对多处峰位。","",
		"参考谱线来自 "+record.source+"。各峰采用半高全宽 %.2f° 的高斯峰形。混合谱取石英与方解石模拟强度的加权和，绘图系数分别为 0.65 和 0.85。不能据此推算质量分数或纯度。"%record.fwhm,""])

static func history(record:Dictionary,lines:Array):
	lines.append_array(["### 实验二 · 自动标峰","",
		"系统按每条曲线上采样点的局部极大值标峰。下表保留采样角度，前面的匹配表显示取两位小数的参考峰位。中途关机后从原位置继续扫描。","",
		"| 次序 | 样品 | 峰数 | 自动标出的 2θ | 中断次数 |","|---:|---|---:|---|---:|"])
	for i in record.scans.size():
		var scan=record.scans[i]
		var angles=PackedStringArray()
		for angle in scan.peaks:angles.append("%.3f°"%angle)
		lines.append("| %d | %s | %d | %s | %d |"%[i+1,scan.sample,angles.size(),"、".join(angles),scan.interruptions])
	lines.append_array(["","### 实验二 · 提交判断","","下表按顺序记录我对照三份图谱后提交的判断。","","| 次序 | 选择的晶相 | 结果 |","|---:|---|---|"])
	for i in record.submissions.size():
		var answer=record.submissions[i]
		var selected=[]
		if answer.quartz:selected.append("石英")
		if answer.calcite:selected.append("方解石")
		lines.append("| %d | %s | %s |"%[i+1,"、".join(selected) if selected else "未选择","通过" if answer.ok else "未通过"])
	lines.append("")

static func _x(arm:float)->float:
	return 110.+(arm-18.)*(1040./34.)

static func _label(f,text:String,x:float,y:float,px:int,fill:String,anchor="start",bold=false):
	f.store_line('<text x="%.2f" y="%.2f" font-size="%d" fill="%s" text-anchor="%s" font-weight="%d">%s</text>'%[x,y,px,fill,anchor,650 if bold else 450,text.xml_escape()])

static func _line(f,x0:float,y0:float,x1:float,y1:float,c:String,dashed=false):
	f.store_line('<path d="M%.2f %.2f L%.2f %.2f" fill="none" stroke="%s" stroke-width="1.5"%s/>'%[x0,y0,x1,y1,c,' stroke-dasharray="6 5"' if dashed else ''])

static func write(p,path:String)->bool:
	var f=FileAccess.open(path,FileAccess.WRITE)
	if not f:return false
	f.store_line('<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="884" viewBox="0 0 1200 884" font-family="Microsoft YaHei, Noto Sans CJK SC, sans-serif" role="img">')
	f.store_line('<title>样品 X 与石英、方解石的模拟粉末衍射谱</title>')
	f.store_line('<desc>三轮自动扫描各显示 5、7、11 个峰。石英与方解石分别有两处特征峰与未知谱吻合。39.4° 附近的峰互相重叠。</desc>')
	f.store_line('<rect width="1200" height="884" fill="#ffffff"/>')
	_label(f,"样品 X 的粉末衍射谱",54,60,37,INK,"start",true)
	_label(f,"教学模拟    Cu Kα₁    λ = 0.15406 nm",1148,57,23,INK,"end")
	for a in [20,25,30,35,40,45,50]:
		_line(f,_x(a),130,_x(a),684,GRID,true)
		_label(f,str(a)+"°",_x(a),715,19,INK,"middle")
	for i in 3:
		var values=[p.mixture,p.quartz,p.calcite][i]
		var color=[INK,BLUE,AMBER][i]
		var bottom=276.+i*204.
		_label(f,["样品 X    11 个峰","石英    5 个峰","方解石    7 个峰"][i],1148.,bottom-151.,25,color,"end",true)
		for h in [0,50,100]:
			var y=bottom-1.25*h
			_line(f,110.,y,1150.,y,GRID)
			_label(f,str(h),94.,y+6.,17,INK,"end")
		f.store_line('<rect x="%.1f" y="%.1f" width="20" height="125" fill="#889bab" opacity="0.18"/>'%[_x(39.4)-10,bottom-125])
		var points=PackedStringArray()
		for j in values.size():
			if j%20==0 or values[j]>.000005:points.append("%.2f,%.3f"%[_x(p.LO+j*p.STEP),bottom-1.25*values[j]])
		f.store_line('<polyline points="%s" stroke="%s" fill="none" stroke-width="3" stroke-linejoin="round"/>'%[" ".join(points),color])
		for angle in p.scans[[2,0,1][i]].peaks:
			var height=values[roundi((angle-p.LO)/p.STEP)]
			f.store_line('<circle cx="%.2f" cy="%.3f" r="4" stroke="%s" stroke-width="2.5" fill="#fff"/>'%[_x(angle),bottom-1.25*height,color])
	for i in 2:
		var color=[BLUE,AMBER][i]
		for a in [p.Q_PEAKS,p.found][i]:
			var px=_x(a)
			_line(f,px,135,px,480+204*i,color,true)
			_label(f,"%.2f°"%a,px,125,18,color,"middle",true)
	_label(f,"2θ",1148,715,20,INK,"end",true)
	_label(f,"圆圈表示自动标峰，虚线连接四处匹配。39.4° 附近的两条参考峰在 X 中合并。",54,765,23,INK)
	_label(f,"纵轴为相对强度。参考峰来自 Handbook of Mineralogy。模拟混合谱的权重不能用来推算质量分数。",54,820,19,INK)
	f.store_line("</svg>")
	f.flush()
	var ok=f.get_error()==OK
	f.close()
	return ok
