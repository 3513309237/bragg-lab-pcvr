extends RefCounted
## 理想单色波，等振幅相干叠加。角以度输入，长度以 nm 输入，相位以弧度输出。
## 保留双精度标量，只有绘图时才转成 Vector2。
const LAMBDA = 0.154
const N = 16
const SPACING = 0.200

static func path_difference(t:float, spacing:float) -> float:
	return 2.0 * spacing * sin(deg_to_rad(t))

static func phase(t:float, spacing:float, wavelength:float=LAMBDA) -> float:
	# 去掉一整周期，保留一级峰附近相对于同相的有符号偏差。
	return TAU * (path_difference(t, spacing) / wavelength - 1.0)

static func intensity(t:float, spacing:float=SPACING, wavelength:float=LAMBDA, n:int=N) -> float:
	var p := phase(t, spacing, wavelength)
	var x := 0.0
	var y := 0.0
	for j in n:
		x += cos(j*p)
		y += sin(j*p)
	return 100.0 * (x*x + y*y) / (n*n)

static func chain(t:float, spacing:float, count:int=N, wavelength:float=LAMBDA) -> Array:
	var pts := [[0.0,0.0]]
	var p := phase(t, spacing, wavelength)
	for j in count:
		pts.append([pts[j][0]+cos(j*p), pts[j][1]+sin(j*p)])
	return pts

static func samples(segment:Array, spacing:float, wavelength:float=LAMBDA, n:int=N) -> Array:
	# 横轴是 2θ，区间端点是实际角度。补画的中间值不参与挑选实测最高值。
	var lo:float = segment[0]
	var hi:float = segment[1]
	var pts := [[2*lo,intensity(lo,spacing,wavelength,n)]]
	for j in range(floori(lo*100)+1,ceili(hi*100-1e-9)):
		pts.append([j/50.0,intensity(j/100.0,spacing,wavelength,n)])
	if hi>lo:
		pts.append([2*hi,intensity(hi,spacing,wavelength,n)])
	return pts

static func preset(variable:String, value:float) -> Dictionary:
	# 单变量对照每次从样品 A 重新取值，不能在上一次对照条件上叠加另一变量。
	var values := {"d":[SPACING,0.240], "wavelength":[0.135,LAMBDA,0.168], "n":[8.0,16.0,32.0]}
	if not values.has(variable) or value not in values[variable]:
		return {}
	var settings := {"d":SPACING, "wavelength":LAMBDA, "n":N}
	settings[variable] = int(value) if variable=="n" else value
	settings.make_read_only()
	return settings

static func peak_angle(d:float, wavelength:float)->float:
	return rad_to_deg(asin(wavelength/(2.*d)))

static func dark_angle(d:float,wavelength:float,n:int,side:=1)->float:
	return rad_to_deg(asin(wavelength*(1.+float(side)/n)/(2.*d)))

static func measured_width(params:Dictionary,segments:Array)->float:
	# 连续扫描区间需要覆盖一级峰两侧的 50% 交点。只在该区间内对曲线做二分内插。
	var best=peak_angle(params.d,params.wavelength)
	for seg in segments:
		if seg[0]>=best or seg[1]<=best:continue
		var edges=[maxf(seg[0],dark_angle(params.d,params.wavelength,params.n,-1)),minf(seg[1],dark_angle(params.d,params.wavelength,params.n))]
		var answers=[]
		for edge in edges:
			if intensity(edge,params.d,params.wavelength,params.n)>50.:return -1.
			var center=best
			var outside:float=edge
			for j in 35:
				var pos=(center+outside)*.5
				if intensity(pos,params.d,params.wavelength,params.n)>50.:center=pos
				else:outside=pos
			answers.append((center+outside)*.5)
		return 2.*(answers[1]-answers[0])
	return -1.
