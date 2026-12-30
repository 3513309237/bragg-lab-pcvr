extends RefCounted
## 本文件含教师用的样品真值。学生界面只在完成核对后显示。
const CODES=["d","wavelength","n","darks","unknown","scan","count"]
const TITLES={"d":"晶面间距","wavelength":"X 射线波长","n":"晶面层数","darks":"两个暗点","unknown":"未知样品","scan":"采样步长","count":"计数时间"}
const UNKNOWN=[.210,.220,.230]
const STEPS=[.50,.10,.05,.01]
const TIMES=[.1,1.,10.]
const COUNT_PLACES=["亮峰","下降段","暗点"]
const PEAK_RATE=1000.
const BACKGROUND=10.
const MAX_ERROR=.001
const START=18.
const STOP=27.
const SCAN_SECONDS=9.
const SLIDE_SECONDS=.55
const OPEN_OFFSET=.42

# 按报告所示的六位小数划分计数位置。保留原始角度供 CSV 和物理计算使用。
static func count_position(theta:float)->String:
	return "%.6f"%theta
