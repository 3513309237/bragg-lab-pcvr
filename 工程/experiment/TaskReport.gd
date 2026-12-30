extends RefCounted
const T=preload("res://config/Tasks.gd")
const O=preload("res://physics/diffraction.gd")
const Study=preload("res://experiment/Study.gd")
# Windows 导出的 GDScript 会丢掉仅含 U+FEFF 的字符串。显式写字节，确保 Excel 可以识别中文列。
const CSV_BOM=[0xef,0xbb,0xbf]
const STATE={"run":"采集中","pause":"已暂停","stop":"已停止","done":"已完成","measure":"寻找亮峰","peak":"已标峰，待标暗点"}
const CONCLUSION={
	"d":"晶面间距增大时，达到同一光程差所需的角度减小，一级峰移向小角度。",
	"wavelength":"波长增加时，满足一级布拉格条件所需的晶面角增大，一级峰移向大角度。",
	"n":"晶面层数增加时，一级峰位置不变，峰两侧的相位偏差累积得更快，主峰变窄。"
}

static func comparisons(q,lines):
	if not q.comparison.runs:return
	lines.append_array(["### 自动对照","","基准样品 A 的 d = 0.200 nm，λ = 0.154 nm，N = 16。每次只改变一个条件，按 θ 从 15° 扫到 27°，步长 0.01°，完整一轮共 1,201 点。","",
		"理论峰角由 2d sin θ = λ 算出。网格峰角取本轮采样中强度最高的点。主峰左右两侧分别在相邻点之间插值得到 50% 强度交点，两者的探测臂角之差是 2θ 半高全宽。未完成的轮次只列已采数据。",""])
	for family in Study.FAMILIES:
		if not q.visits.has(family):continue
		lines.append_array(["#### "+T.TITLES[family],"",
			"| 轮次 | "+Study.SYMBOLS[family]+" | 状态 | 点数 | 末点 θ | 已采最高强度 | 理论峰角 θ | 网格峰角 θ | 2θ 半高全宽 |",
			"|---:|---:|---|---:|---:|---:|---:|---:|---:|"])
		var measured={}
		for r in q.comparison.runs:
			if r.family!=family:continue
			var done=r.state=="done" and r.points.size()==r.size
			if done:measured[r.preset]=r
			lines.append("| %d | %s | %s | %d | %.2f° | %.6f%% | %s | %s | %s |"%[
				r.index,Study.unit(family,r.preset),STATE[r.state],r.points.size(),r.points[-1].theta,r.best.intensity,
				"%.3f°"%O.peak_angle(r.settings.d,r.settings.wavelength) if done else "—",
				"%.2f°"%r.best.theta if done else "—",
				"%.4f°"%r.width2theta if done and r.width2theta>0. else "—"])
		lines.append("")
		if measured.size()<2:
			lines.append_array(["还需完整扫描基准和另一组不同条件，才能比较。",""])
		elif not q.completed.has(family):
			lines.append_array(["对照数据已采集，尚未确认观察结论。",""])
		else:
			var ref=q.confirmed_at[family]
			lines.append_array(["最近一次确认比较的是第 %d 轮基准与第 %d 轮对照。"%[ref.base,ref.run],"","**已确认的结论**　"+CONCLUSION[family],""])
	lines.append_array(["作图时打开同名「自动对照.csv」，按 variable 和 run 分组。以 two_theta_deg 为横轴、intensity_pct 为纵轴，只比较状态为 done 的完整曲线。",""])

static func manual(q,lines):
	if not q.manual_runs:return
	lines.append_array(["### 手动复测","","手轮每次改变角度后保存一个读数。最高读数取自实际停点，标记角度取自本人确认的亮峰和首个高角暗点。","",
		"| 轮次 | 条件 | 状态 | 点数 | 最高读数 θ | 最高强度 | 标峰 θ | 标暗 θ |",
		"|---:|---|---|---:|---:|---:|---:|---:|"])
	var attempted=false
	for r in q.manual_runs:
		if r.attempts:attempted=true
		lines.append("| %d | %s | %s | %d | %.6f° | %.6f%% | %s | %s |"%[
			r.index,Study.SYMBOLS[r.family]+" = "+Study.unit(r.family,r.preset),STATE[r.state],r.points.size(),r.best.theta,r.best.intensity,
			"%.6f°"%r.peak.theta if r.peak else "—","%.6f°"%r.dark.theta if r.dark else "—"])
	lines.append_array(["","同名「手动复测.csv」按轮次和采集顺序保存。peak_mark 和 dark_mark 为 1 的行分别对应亮峰和暗点。以 two_theta_deg 和 intensity_pct 画散点图，避免把未测角度连成曲线。",""])
	if not attempted:return
	lines.append_array(["#### 手动标记尝试","","| 轮次 | 点号（从 0 起） | 标记 | θ | 2θ | 强度 | 结果 |",
		"|---:|---:|---|---:|---:|---:|---|"])
	for r in q.manual_runs:
		for a in r.attempts:
			lines.append("| %d | %d | %s | %.6f° | %.6f° | %.6f%% | %s |"%[
				r.index,a.sample_index,"亮峰" if a.kind=="peak" else "暗点",a.theta,a.arm,a.intensity,"通过" if a.ok else "未通过"])
	lines.append("")

static func describe(q,lines):
	if q.visits.is_empty():return
	lines.append_array(["## 研究任务",""])
	comparisons(q,lines)
	manual(q,lines)
	if q.visits.has("darks"):
		lines.append_array(["### 两个暗点","","| 谷底 | θ | 2θ | 强度 | 相邻偏差 | 1、9 层相差 | 两层合振幅 | 前 8 层 | 全部 16 层 |","|---|---:|---:|---:|---:|---:|---:|---:|---:|"])
		for j in 2:
			var r=q.marks[j]
			if r:
				var m=r.metrics
				lines.append("| 第 %d 个 | %.6f° | %.6f° | %.7f%% | %.4f° | %.4f° | %.6f | %.6f | %.6f |"%[j+1,r.theta,r.arm,r.intensity,m.adjacent,m.pair,m.pair_amp,m.eight,m.all])
			else:lines.append("| 第 %d 个 | 暂未标记 | — | — | — | — | — | — | — |"%(j+1))
		lines.append("")
		if q.completed.has("darks") and q.marks[0] and q.marks[1]:
			lines.append_array(["**已确认的结论**　理论上第一暗点要到 16 层才绕满一圈，第二暗点每 8 层就绕一圈。第 1、9 两层接近同相时，全部 16 层仍可能相消。表中保留实测残差。",""])
		else:
			lines.append_array(["待完成两次标记和相位对照，并确认观察结论。",""])
	if q.visits.has("unknown"):
		lines.append_array(["### 未知样品鉴定","","一级峰的晶面角为本人测得的探测臂角的一半。按 d = λ / (2 sin θ) 求间距，λ = 0.154 nm。",""])
		# 只读取已经核对的解答。待核对的原始读数也含 d，不能直接序列化。
		if q.measured and q.calc in ["arm","theta","estimate"]:
			lines.append_array(["%s 待核对。已标记亮峰，探测臂角 2θ = %.6f°。"%[q.measured.sample,q.measured.arm],""])
		elif not q.solutions:lines.append_array(["本次还没有核对样品。",""])
		if q.solutions:
			lines.append_array(["| 样品 | 本人 2θ | θ | 反算 d / nm | 真值 / nm | 绝对误差 / nm | 核对方式 |","|---|---:|---:|---:|---:|---:|---|"])
			for a in q.solutions:
				lines.append("| %s | %.6f° | %.6f° | %.7f | %.3f | %.7f | %s |"%[a.sample,a.point.arm,a.point.theta,a.estimate,a.true_d,a.error,"跳过，查看讲解" if a.skipped else "在容差内" if a.ok else "建议重测"])
			lines.append("")
			if q.completed.has("unknown"):
				var ref=q.confirmed_at.unknown
				lines.append_array(["最近一次安全收尾对应第 %d 条核对记录，样品 %s。"%[ref.row,ref.sample],""])
				lines.append_array(["**已确认的结论**　波长已知时，测得一级亮峰的探测臂角，除以 2 得到晶面角，就可以反算晶面间距。",""])
	if q.visits.has("scan"):
		lines.append_array(["### 采样步长","","N = 32，每次从 θ = 18° 开始。统计只取已采集的离散点。",""])
		if q.runs:
			lines.append_array(["| 轮次 | θ 步长 | 有效点数 | 末点 2θ | 采到的最高强度 | 对应 2θ | 状态 |","|---|---:|---:|---:|---:|---:|---|"])
			for r in q.runs:
				lines.append("| %d | %.2f° | %d | %.2f° | %.6f%% | %.2f° | %s |"%[r.index,r.step,r.points.size(),r.points[-1].arm,r.best.intensity,r.best.arm,STATE[r.state]])
			lines.append_array(["","打开同名「采样.csv」，按轮次分别画散点图。横轴选择 two_theta_deg，纵轴选择 intensity_pct。",""])
			if q.completed.has("scan"):
				lines.append_array(["最近一次确认时查看的是第 %d 轮与理论线的对照。"%q.confirmed_at.scan.run,""])
				lines.append_array(["**已确认的结论**　采样步长过大时，相邻两点之间可能错过峰顶，导致采到的最高强度偏低。",""])
		else:lines.append_array(["尚未启动扫描。",""])
	if q.visits.has("count"):
		lines.append_array(["### 计数时间","","模拟计数含 10 次/秒背景。峰顶信号率为 1000 次/秒。不同计时条件按计数率比较。",""])
		if q.counts:
			lines.append_array(["| θ | 计时 / s | 测量次数 | 平均计数 | 平均计数率 / s⁻¹ | 理论相对标准差 |","|---:|---:|---:|---:|---:|---:|"])
			var bins={}
			for r in q.counts:
				var key="%s/%.1f"%[T.count_position(r.theta),r.t]
				if not bins.has(key):bins[key]={"r":r,"sum":0.,"n":0}
				bins[key].sum+=r.counts
				bins[key].n+=1
			for b in bins.values():
				var m=b.sum/b.n
				lines.append("| %.6f° | %.1f | %d | %.3f | %.3f | %.3f%% |"%[b.r.theta,b.r.t,b.n,m,m/b.r.t,100./sqrt(b.r.expected)])
			lines.append_array(["","打开同名「计数.csv」，按 θ 保留六位小数划分测量位置，在同一位置按 duration_s 分组比较 rate_per_s 的分布。每行保留随机种子，可用相同的计数模型重放。",""])
			if q.completed.has("count"):
				var ref=q.confirmed_at.count
				lines.append_array(["最近一次确认比较的位置为 θ = %.6f°，使用计数表中截至第 %d 次测量的同位置记录。"%[ref.theta,ref.through],""])
				lines.append_array(["**已确认的结论**　固定测量位置后，延长计数时间通常会减小计数率的相对统计波动。少量重复测量仍可能偏离这一趋势。",""])
		else:lines.append_array(["尚无完整计数。",""])

static func _write_comparisons(runs,filename:String,is_manual:bool)->bool:
	if not runs:return true
	var file=FileAccess.open(filename,FileAccess.WRITE)
	if not file:return false
	file.store_buffer(PackedByteArray(CSV_BOM))
	var columns=["run","status","variable","preset","d_nm","wavelength_nm","N","sample_index","theta_deg","two_theta_deg","intensity_pct"]
	if is_manual:columns.append_array(["peak_mark","dark_mark"])
	file.store_csv_line(columns)
	var angle="%.12f" if is_manual else "%.2f"
	for r in runs:
		var preset=str(int(r.preset)) if r.family=="n" else "%.3f"%r.preset
		var prefix=[str(r.index),r.state,r.family,preset,"%.3f"%r.settings.d,"%.3f"%r.settings.wavelength,str(r.settings.n)]
		for i in r.points.size():
			var v=r.points[i]
			var row=prefix+[str(i),angle%v.theta,angle%v.arm,"%.12f"%v.intensity]
			# 回转或重复经过同一角度时，只标记真正按下按钮的采样点。
			if is_manual:
				row.append("1" if r.peak.get("sample_index",-1)==i else "0")
				row.append("1" if r.dark.get("sample_index",-1)==i else "0")
			file.store_csv_line(row)
	file.flush()
	var ok=file.get_error()==OK
	file.close()
	return ok

static func write_csv(q,stem:String)->bool:
	if not _write_comparisons(q.comparison.runs,stem+"-自动对照.csv",false):return false
	if not _write_comparisons(q.manual_runs,stem+"-手动复测.csv",true):return false
	if q.runs:
		var scan=FileAccess.open(stem+"-采样.csv",FileAccess.WRITE)
		if not scan:return false
		scan.store_buffer(PackedByteArray(CSV_BOM))
		scan.store_csv_line(["run","status","step_theta_deg","N","sample_index","theta_deg","two_theta_deg","intensity_pct"])
		for r in q.runs:
			for i in r.points.size():
				var v=r.points[i]
				scan.store_csv_line([str(r.index),r.state,"%.2f"%r.step,"32",str(i),"%.2f"%v.theta,"%.2f"%v.arm,"%.12f"%v.intensity])
		scan.flush()
		var ok=scan.get_error()==OK
		scan.close()
		if not ok:return false
	if q.counts:
		var count=FileAccess.open(stem+"-计数.csv",FileAccess.WRITE)
		if not count:return false
		count.store_buffer(PackedByteArray(CSV_BOM))
		count.store_csv_line(["measurement","position","theta_deg","two_theta_deg","ideal_pct","duration_s","expected_counts","counts","rate_per_s","seed"])
		for j in q.counts.size():
			var r=q.counts[j]
			count.store_csv_line([str(j+1),T.COUNT_PLACES[r.place] if r.place>=0 else "手动","%.12f"%r.theta,"%.12f"%r.arm,"%.14f"%r.intensity,"%.1f"%r.t,"%.12f"%r.expected,str(r.counts),"%.8f"%r.rate,str(r.seed)])
		count.flush()
		var ok=count.get_error()==OK
		count.close()
		if not ok:return false
	return true
