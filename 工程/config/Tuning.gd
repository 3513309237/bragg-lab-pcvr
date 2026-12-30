extends RefCounted
## 米、度和秒。可在 Godot 中修改后重新运行。VR 仍按真实米制跟踪。
const TABLE_LIFT := 0.0
const WORK_DISTANCE := 0.82
const COARSE_RATIO := 25.0
const FINE_RATIO := 1000.0
# 穿梭时的跳过按钮独立定位，最远档仍在 1.45 m 内。到达后右板向前多留 10 cm。
const FLIGHT_PANEL_OFFSET := Vector3(.665,1.48,-.980)
const FLIGHT_PANEL_YAW := -.611
const PANEL_OFFSET := Vector3(.665,1.48,-1.08)
const PANEL_SIZE := Vector2(.4644,.645)
const PANEL_YAW := -.56
# 装样时把手的最右端约在 33°。实验室操作区向右让出把手、导轨和说明牌。
# 两个空间各有固定锚点，开关柜门不会触发位置变化。
const LAB_PANEL_OFFSET := Vector3(.637,1.48,-.503)
const LAB_PANEL_YAW := -.52
const PANEL_TILT := 0.0
const FONT_SCALE := 1.0
const EYE_HEIGHT := 1.60
const MAX_TELEPORT := 15.0
const SCREEN_TRAVEL := 1.65
const DESKTOP_SPEED := 1.65
const TRANSITION_SECONDS := 6.0
const WAVE_WIDTH := 1.54
const WAVE_RATE := 1.0
const AMBIENT_LIGHT := 0.47
const LAB_ENAMEL := Color("e9eff0")
const LAB_ACCENT := Color("108886")
const MASTER_VOLUME := 0.62
const ROOM_LEVEL := 0.32
const EFFECT_LEVEL := 0.65
const QUALITY := 1

const TEACHING_LEVEL := 0.49
const OBSERVATION_SIZE := 1.28
const WAVE_OPACITY := .84

const BOARD_RADIUS := 1.35
