extends RefCounted
## 一次导出一份 Markdown，附本次粉末扫描的 SVG、CSV 和已访问的研究任务数据。
const TaskReport=preload("res://experiment/TaskReport.gd")
const PowderReport=preload("res://experiment/PowderReport.gd")
const Optics=preload("res://physics/diffraction.gd")
const Study=preload("res://experiment/Study.gd")
const SUFFIXES=[".md",PowderReport.CSV_SUFFIX,PowderReport.SVG_SUFFIX,"-自动对照.csv","-手动复测.csv","-采样.csv","-计数.csv"]
static func row(label:String,m:Dictionary)->String:
	return "| %s | %.6f° | %.6f° | %.6f%% |"%[label,m.theta,m.arm,m.intensity]
static func span_text(segments:Array)->String:
	var ranges=[]
	for r in segments:ranges.append("%.4f° 至 %.4f°"%[2*r[0],2*r[1]])
	return "、".join(ranges) if ranges else "尚未扫描"
static func attempts(lines,history,label):
	lines.append("### "+label)
	lines.append("")
	lines.append("| 次序 | 标记 | 晶面角 θ | 探测臂角 2θ | 相对强度 | 判定 |")
	lines.append("|---:|---|---:|---:|---:|---|")
	for i in history.size():
		var entry=history[i]
		lines.append("| %d | %s | %.6f° | %.6f° | %.6f%% | %s |"%[i+1,"亮峰" if entry.kind=="peak" else "暗点",entry.theta,entry.arm,entry.intensity,"通过" if entry.ok else "未通过"])
	lines.append("")
static func _phase_row(label:String,m:Dictionary)->String:
	var path=Optics.path_difference(m.theta,m.d)
	var phase=rad_to_deg(Optics.phase(m.theta,m.d,m.wavelength))
	return "| %s | %.8f nm | %.5f° | %.5f° |"%[label,path,phase,absf(wrapf(phase*8.,-180.,180.))]

static func _permitted(s)->bool:
	if s.preview_mode or not s.study.unlocked():return false
	# 独立的旧版单实验调用只保存 study.primary。完整引导须经过第二次收尾和查看报告。
	if s.first_run or s.powder.phase!="intro" or s.guide.finished:
		return s.guide.finished and s.powder.phase=="identified" and not s.safety.unknown
	return true

static func text(s,source,stem:String="")->String:
	if not _permitted(s):return ""
	var record=s.study.primary
	var powder=s.powder.record()
	var groups=s.study.summary(s)
	var dark=record.dark
	var pair=Optics.intensity(dark.theta,dark.d,dark.wavelength,2)
	var lines=["# 晶面之间 · 我的衍射实验","",Time.get_datetime_string_from_system(false,true)+"　·　"+source+"　·　V1.8.1","",
		"## 实验一 · 布拉格衍射原理","", "理想晶体 A　d = %.3f nm　λ = %.3f nm　N = %d。所有读数均来自模拟。"%[dark.d,dark.wavelength,dark.n],"",
		"| 本人记录 | 晶面角 θ | 探测臂角 2θ | 相对强度 |","|---|---:|---:|---:|",
		row("亮峰",record.peak),row("首个高角暗点",record.dark),row("手动复亮",record.restored),"",
		"我把晶体多转了 **%.6f°**，相对强度下降 %.6f 个百分点。"%[record.dark.theta-record.peak.theta,record.peak.intensity-record.dark.intensity],"",
		"实际扫描的探测臂角范围为 "+span_text(record.spans)+"。","",
		"### 从角度到光强","",
		"亮峰时，第 2 层的光在入射和出射时各多走 d sin θ，合计 %.6f 个波长。第 1 层同时出发的波峰先到，紧随其后的波峰与第 2 层波峰接近对齐。"%(Optics.path_difference(record.peak.theta,record.peak.d)/record.peak.wavelength),"",
		"相邻晶面的光程差 Δ = 2d sin θ。一级亮峰满足 Δ = λ。下表用 360° × (Δ / λ − 1) 表示相邻层相对一级同相条件的偏差，正负号表示多走或少走。","",
		"| 时刻 | 相邻层光程差 Δ | 相邻相位偏差 | 第 2、10 层最小相位差 |","|---|---:|---:|---:|",
		_phase_row("标记亮峰时",record.peak),_phase_row("标记暗点时",dark),_phase_row("复亮时",record.restored),"",
		"在我测得的暗点，只看相邻两层，相对光强仍有 %.4f%%。计入全部 16 层，相对光强降至 %.6f%%。两组读数都以各自同相时的光强为 100%%。"%[pair,dark.intensity],"",
		"从第 2 层到第 10 层，微小的偏差累积了八次，两列波接近反相。其余七组也接近反相，16 层合振幅只剩 %.6f（单层振幅为 1）。"%(dark.n*sqrt(dark.intensity/100.)),"",
		"相对光强等于合振幅与同相时最大振幅之比的平方。反转手轮后，各层波峰重新对齐，光斑恢复明亮。",""]
	if powder:PowderReport.describe(powder,lines,stem.get_file())
	if groups:
		lines.append_array(["## 单变量对照","","曲线以各自理想峰值归一化。只有扫描区间连续覆盖峰两侧 50% 交点时，表中才列出 2θ 半高全宽。","",
		"| 条件 | 标峰 θ | 标暗 θ | 2θ 半高全宽 | 已扫 2θ |","|---|---:|---:|---:|---|"])
		for id in groups:
			var g=s.study.groups[id]
			var width=groups[id].width2theta
			lines.append("| %s | %s | %s | %s | %s |"%[Study.SYMBOLS[g.family]+" = "+Study.unit(g.family,g.preset),
				"%.6f°"%g.peak.theta if g.peak else "未标记","%.6f°"%g.dark.theta if g.dark else "未标记",
				"%.4f°"%width if width>0. else "待补扫",span_text(g.spans)])
		lines.append("")
		if s.peak_b:
			lines.append("样品 B 与 A 的实测峰差为 2θB − 2θA = %.6f°。"%s.shift)
			if s.prediction:lines.append("换样前预测向"+s.prediction+"移。")
			lines.append("")
	TaskReport.describe(s.tasks,lines)
	lines.append_array(["## 标记记录",""])
	attempts(lines,record.attempts,"实验一 · 主实验" if powder else "主实验")
	if powder:PowderReport.history(powder,lines)
	for g in s.study.groups.values():
		if g.attempts:attempts(lines,g.attempts,Study.SYMBOLS[g.family]+" = "+Study.unit(g.family,g.preset))
	lines.append("以上数值分别舍入。慢放只重现标记角度之间的变化。亮峰、暗点和复亮读数均来自手动操作。")
	return "\n".join(lines)+"\n"

static func _occupied(stem:String)->bool:
	for ext in SUFFIXES:
		if FileAccess.file_exists(stem+ext) or DirAccess.dir_exists_absolute(stem+ext):return true
	return false

static func _write(s,stem:String,body:String)->bool:
	if s.powder.phase=="identified":
		if not s.powder.write_csv(stem+PowderReport.CSV_SUFFIX):return false
		if not s.powder.write_svg(stem+PowderReport.SVG_SUFFIX):return false
	if not TaskReport.write_csv(s.tasks,stem):return false
	var f=FileAccess.open(stem+".md",FileAccess.WRITE)
	if not f:return false
	var ok=f.store_string(body)
	f.flush()
	ok=ok and f.get_error()==OK
	f.close()
	return ok

static func save(s,source:String,directory:String)->String:
	if not _permitted(s):return ""
	if DirAccess.make_dir_recursive_absolute(directory)!=OK:return ""
	var stamp=Time.get_datetime_string_from_system().replace(":","-")
	var base=directory.path_join("晶面之间-"+stamp+"-"+str(OS.get_process_id()))
	var stem=base
	var index=1
	while _occupied(stem):
		stem=base+"-"+str(index)
		index+=1
	var body=text(s,source,stem.get_file())
	if not body.is_empty() and _write(s,stem,body):return stem+".md"
	# 不留下一份引用缺失图谱的报告。上方已确保同名前缀的各个文件都不存在。
	for ext in SUFFIXES:
		if FileAccess.file_exists(stem+ext):DirAccess.remove_absolute(stem+ext)
	return ""
