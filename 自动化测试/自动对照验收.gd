extends SceneTree
## 用 Godot 运行。可在 -- 后传入一个目录，写入机器可读的验收摘要。
const Scan = preload("res://experiment/ComparisonScan.gd")
var checks := 0
var failures := []
var completed := []

func _init():
	call_deferred("run")

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		failures.append(label)
		if failures.size() <= 10:
			printerr("FAIL ", label)

func exercise_start():
	var scan = Scan.new()
	check(scan.current().is_empty() and not scan.busy(), "新实验没有采样记录")
	check(scan.begin("d", 0.240), "启动晶面间距对照")
	var r = scan.current()
	check(scan.busy() and r.index == 1 and r.state == "run", "首轮开始")
	check(r.settings == {"d":0.240, "wavelength":0.154, "n":16}, "只更改间距")
	check(r.points.size() == 1 and r.points[0].theta == 15.0 and r.points[0].arm == 30.0, "只采起点")
	check(r.best == r.points[0] and r.width2theta == -1.0, "尚未获得完整峰")
	check(r.get("half_edges", null) == [], "首点无半高交点")
	return true

func exercise_scan():
	var scan = Scan.new()
	if not scan.begin("d", 0.200):
		return false
	check(scan.tick(3.0), "推进半程")
	var r = scan.current()
	check(r.points.size() == 601 and r.points[-1].theta == 21.0, "半程含起点 601 点")
	check(r.best.theta <= 21.0 and r.width2theta < 0, "半程不能预读峰")
	for frame in 270:
		scan.tick(1.0 / 90.0)
	check(not scan.busy() and r.state == "done", "90 Hz 剩余半程按时完成")
	check(r.points.size() == 1201 and r.points[-1].theta == 27.0, "采齐终点")
	check(r.best.theta == 22.64 and absf(r.best.intensity-99.9979455794) < 1.e-8, "采样最大值")
	var edges=r.get("half_edges", [])
	check(edges.size() == 2 and absf(edges[0]-43.96502114917) < 1.e-8 and absf(edges[1]-46.61633703342) < 1.e-8, "展示交点为实采内插后的探测臂角")
	check(not scan.tick(1.0) and r.points.size() == 1201, "完成后不会重复采点")
	return true

func exercise_pause():
	var scan = Scan.new()
	check(not scan.pause() and not scan.resume() and not scan.stop(), "空闲时控制无效")
	check(scan.begin("n", 8.0), "开始 8 层")
	check(scan.tick(1.25) and scan.pause(), "中途暂停")
	var r = scan.current()
	check(r.state == "pause" and scan.busy() and not scan.begin("d", 0.2), "暂停时禁止开启另一轮")
	check(not scan.pause() and not scan.tick(100.0) and r.points.size() == 251, "暂停无补采")
	check(scan.resume() and not scan.resume() and scan.tick(0.25), "继续一段")
	check(scan.stop() and not scan.busy() and not scan.stop() and not scan.resume(), "停止后不能恢复")
	check(not scan.tick(100.0) and r.points.size() == 301 and r.state == "stop" and r.width2theta < 0, "只保留 301 个点")
	check(scan.begin("n", 32.0) and scan.pause() and scan.stop(), "暂停可以直接停止")
	check(scan.current().points.size() == 1 and r.points.size() == 301, "不同轮次各自保留")
	return true

func exercise_history():
	var scan = Scan.new()
	for bad in [["", 0.2], ["n", 12.0], ["d", NAN], ["wavelength", INF], ["wavelength", 0.24]]:
		check(not scan.begin(bad[0], bad[1]) and scan.runs.is_empty(), "拒绝无效条件 %s" % str(bad))
	check(scan.begin("wavelength", 0.135), "有效波长")
	check(not scan.begin("n", 16.0), "不允许并发扫描")
	for dt in [0.0, -1.0, INF, -INF, NAN]:
		check(not scan.tick(dt) and scan.current().points.size() == 1, "拒绝无效时间 %s" % str(dt))
	scan.tick(6.0)
	check(scan.begin("n", 8.0) and scan.tick(8.0), "长帧停在结束角")
	check(scan.current().settings == {"d":0.200, "wavelength":0.154, "n":8}, "新组不会沿用前一波长")
	check(scan.begin("wavelength", 0.135) and scan.tick(5.8) and scan.stop(), "相同条件再次采集后中断")
	check(scan.latest("wavelength", 0.135).index == 3 and scan.current().width2theta < 0.0, "覆盖峰的部分扫描也不能报告完整宽度")
	check(scan.current().get("half_edges", null) == [], "停止后未给出半高交点")
	check(scan.latest("wavelength", 0.135, true).index == 1, "中断不覆盖完整记录")
	check(scan.latest("n", 8.0).index == 2 and scan.latest("n", 16.0).is_empty(), "按条件查找")
	return true

func exercise_measurements():
	# 用独立的 sin²(Nx) / (N² sin²x) 解析式复算 0.01° 网格的峰位和 50% 插值宽度。
	# 预置中三项的基准虽数值相同，也须保留不同记录。
	var scan = Scan.new()
	for row in [
		["d", 0.200, 22.64, 2.6513158843], ["d", 0.240, 18.71, 2.1529088350],
		["wavelength", 0.135, 19.72, 2.2787340258], ["wavelength", 0.154, 22.64, 2.6513158843],
		["wavelength", 0.168, 24.83, 2.9414320421],
		["n", 8.0, 22.64, 5.3302803504], ["n", 16.0, 22.64, 2.6513158843], ["n", 32.0, 22.64, 1.3239636079]
	]:
		var name = "%s=%.3f" % [row[0], row[1]]
		check(scan.begin(row[0], row[1]), "开始 " + name)
		for frame in 432:
			scan.tick(1.0 / 72.0)
		var r = scan.latest(row[0], row[1], true)
		check(not r.is_empty() and r.points.size() == 1201, "72 Hz 采满 " + name)
		if r.is_empty():
			continue
		check(absf(r.best.theta - row[2]) < 1.e-10, "网格峰角 " + name)
		check(absf(r.width2theta - row[3]) < 1.e-8, "2θ 半高全宽 " + name)
		var edges = r.get("half_edges", [])
		check(edges.size() == 2 and edges[0] < r.best.arm and edges[1] > r.best.arm and absf(edges[1]-edges[0]-r.width2theta) < 1.e-12, "看板交点与宽度一致 " + name)
		var c = r.settings
		var grid_ok := true
		var error := 0.0
		for i in r.points.size():
			var p = r.points[i]
			grid_ok = grid_ok and absf(p.theta - (1500+i)/100.0) < 1.e-12 and p.arm == 2.0*p.theta
			var x: float = PI*2.0*c.d*sin(deg_to_rad(p.theta))/c.wavelength
			var expected := 100.0 * pow(sin(c.n*x)/(c.n*sin(x)), 2.0)
			error = maxf(error, absf(p.intensity - expected))
		check(grid_ok, "每个采样角 " + name)
		check(error < 1.e-8, "解析式强度 " + name)
		completed.append({"condition":name, "points":r.points.size(), "best":r.best, "width2theta":r.width2theta, "max_error":error})
	check(scan.runs.size() == 8 and scan.latest("d", 0.2).index == 1 and scan.latest("wavelength", 0.154).index == 4 and scan.latest("n", 16.0).index == 7, "三项基准记录互相独立")
	return completed.size() == 8

func run():
	# Godot 遇到脚本错误时可能只中断当前函数，显式检查每项都运行到了末尾。
	check(exercise_start() == true, "启动验收完整执行")
	check(exercise_scan() == true, "扫描验收完整执行")
	check(exercise_pause() == true, "中断验收完整执行")
	check(exercise_history() == true, "历史验收完整执行")
	check(exercise_measurements() == true, "八个预置均完成验收")
	var result = {"checks":checks, "failed":failures, "completed":completed}
	var args = OS.get_cmdline_user_args()
	if not args.is_empty():
		var f = FileAccess.open(args[0].path_join("自动对照验收.json"), FileAccess.WRITE)
		if not f:
			printerr("请指定可写的输出目录")
			quit(2)
			return
		f.store_string(JSON.stringify(result, "  ", true, true))
		f.close()
	print(JSON.stringify(result))
	quit(int(not failures.is_empty()))
