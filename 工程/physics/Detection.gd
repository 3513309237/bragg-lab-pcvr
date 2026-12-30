extends RefCounted
## 独立的教学探测器。泊松采样只在计数任务中调用，随机数不进入理想光强或测角流程。
const C=preload("res://config/Tasks.gd")
const O=preload("res://physics/diffraction.gd")

static func spacing(arm_deg:float,wavelength:=O.LAMBDA)->float:
	if not is_finite(arm_deg) or arm_deg<=0. or arm_deg>=180.:return NAN
	return wavelength/(2.*sin(deg_to_rad(arm_deg*.5)))

static func grid_count(step:float)->int:
	return 1+roundi((C.STOP-C.START)/step) if step in C.STEPS else 0

static func grid_point(step:float,index:int)->Dictionary:
	if index<0 or index>=grid_count(step):return {}
	# 由整数序号生成每一个采样角，避免反复累加造成终点丢失。
	var theta=C.START+roundi(step*100.)*index/100.
	return {"theta":theta,"arm":2.*theta,"intensity":O.intensity(theta,O.SPACING,O.LAMBDA,32)}

static func expected(intensity:float,t:float)->float:
	return (C.PEAK_RATE*intensity/100.+C.BACKGROUND)*t

static func log_factorial(k:int)->float:
	if k<32:
		var y=0.
		for i in range(2,k+1):y+=log(float(i))
		return y
	var x=float(k)
	var inv=1./x
	return (x+.5)*log(x)-x+.9189385332046727+inv/12.-inv*inv*inv/360.+pow(inv,5)/1260.-pow(inv,7)/1680.

static func uniform(rng:RandomNumberGenerator)->float:
	return (float(rng.randi())+.5)/4294967296.

static func poisson(mu:float,rng:RandomNumberGenerator)->int:
	if mu<=0. or not is_finite(mu):return 0
	if mu<30.:
		var p=1.
		var threshold=exp(-mu)
		var k=0
		while p>threshold:
			k+=1
			p*=uniform(rng)
		return k-1
	# Hörmann 的 PTRS 拒绝采样，避免强信号下 exp(-mu) 下溢或高斯近似。
	var root=sqrt(mu)
	var b=.931+2.53*root
	var a=-.059+.02483*b
	var inv_alpha=1.1239+1.1328/(b-3.4)
	var vr=.9277-3.6224/(b-2.)
	while true:
		var u=uniform(rng)-.5
		var v=uniform(rng)
		var us=.5-absf(u)
		var k=floori((2.*a/us+b)*u+mu+.43)
		if us>=.07 and v<=vr:return k
		if k<0 or (us<.013 and v>us):continue
		if log(v*inv_alpha/(a/(us*us)+b))<=-mu+k*log(mu)-log_factorial(k):return k
	return 0

static func count_at(intensity:float,t:float,seed_value:int)->int:
	var rng=RandomNumberGenerator.new()
	rng.seed=seed_value
	return poisson(expected(intensity,t),rng)

static func dark_metrics(theta:float)->Dictionary:
	var p=O.phase(theta,.2)
	var a=O.chain(theta,.2,16)
	return {"adjacent":rad_to_deg(p),"pair":absf(wrapf(rad_to_deg(p)*8.,-180.,180.)),
		"pair_amp":2.*absf(cos(4.*p)),"eight":sqrt(a[8][0]*a[8][0]+a[8][1]*a[8][1]),
		"all":sqrt(a[16][0]*a[16][0]+a[16][1]*a[16][1])}
