extends RefCounted
## 三项自动对照共用采样网格，每次从样品 A 的参数重新选一个变量。
## 只保留已采点，不在手动测量本上补线。所有角度均为度。
const Optics = preload("res://physics/diffraction.gd")
const START := 15.0
const STOP := 27.0
const STEP := 0.01
const SIZE := 1 + roundi((STOP - START) / STEP)
const SECONDS := 6.0

var runs: Array = []
var _elapsed := 0.0

func current() -> Dictionary:
	return runs.back() if not runs.is_empty() else {}

func latest(family: String, value: float, complete_only := false) -> Dictionary:
	for i in range(runs.size()-1, -1, -1):
		var run: Dictionary = runs[i]
		if run.family == family and run.preset == value and (not complete_only or run.state == "done"):
			return run
	return {}

func busy() -> bool:
	return not runs.is_empty() and runs.back().state in ["run", "pause"]

func pause() -> bool:
	if runs.is_empty() or runs.back().state != "run":
		return false
	runs.back().state = "pause"
	return true

func resume() -> bool:
	if runs.is_empty() or runs.back().state != "pause":
		return false
	runs.back().state = "run"
	return true

func stop() -> bool:
	if not busy():
		return false
	runs.back().state = "stop"
	return true

func begin(family: String, value: float) -> bool:
	if busy() or not is_finite(value):
		return false
	var settings := Optics.preset(family, value)
	if settings.is_empty():
		return false
	var run := {
		"index":runs.size()+1, "family":family, "preset":value, "settings":settings,
		"state":"run", "size":SIZE, "step":STEP, "points":[], "best":{}, "width2theta":-1.0,
		"half_edges":[]
	}
	runs.append(run)
	_elapsed = 0.0
	_sample(run)
	return true

## 返回是否有新采样。按已运行时间算整数点号，低帧率也不跳点。
func tick(dt: float) -> bool:
	if not is_finite(dt) or dt <= 0.0 or runs.is_empty() or runs.back().state != "run":
		return false
	var run := current()
	_elapsed = minf(SECONDS, _elapsed + dt)
	var last := floori((_elapsed / SECONDS) * (SIZE-1) + 1.e-8)
	if last < run.points.size():
		return false
	while run.points.size() <= last:
		_sample(run)
	if run.points.size() == SIZE:
		run.half_edges = _half_edges(run)
		if run.half_edges.size() == 2:
			run.width2theta = run.half_edges[1] - run.half_edges[0]
		run.state = "done"
	return true

func _sample(run: Dictionary):
	var theta: float = START + run.points.size() * STEP
	var settings: Dictionary = run.settings
	var intensity := Optics.intensity(theta, settings.d, settings.wavelength, settings.n)
	var point := {"theta":theta, "arm":2.0*theta, "intensity":intensity}
	point.make_read_only()
	run.points.append(point)
	if run.best.is_empty() or intensity > run.best.intensity:
		run.best = point

## 实采曲线以理想峰为 100%。从采到的最高点向两侧找 50% 交点，
## 在相邻样本的 2θ 坐标间内插。没有两个交点就不报告宽度。
static func _half_edges(run: Dictionary) -> Array:
	if run.best.intensity <= 50.0:
		return []
	var points: Array = run.points
	var top := roundi((run.best.theta - START) / STEP)
	var edges := []
	for direction in [-1, 1]:
		var i := top
		while i >= 0 and i < points.size() and points[i].intensity > 50.0:
			i += direction
		if i < 0 or i >= points.size():
			return []
		var low: Dictionary = points[i]
		var high: Dictionary = points[i-direction]
		var f := inverse_lerp(low.intensity, high.intensity, 50.0)
		edges.append(lerpf(low.arm, high.arm, f))
	return edges
