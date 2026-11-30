extends Control
## 战前情报「整屏」版本：每进一关之前弹一次，看完再进战斗。
##
## 为什么不直接把 pre_battle_panel.tscn 塞进流程：
## 那个面板是 Control + 半透明遮罩，设计上是「盖在某个场景上面」用的（也用于预览场景）。
## 而流程里进战斗之前，上一个界面是商店或结算——把情报盖在商店上面，
## 玩家会以为还在商店里买东西，只是弹了个小窗。所以这里做一个带自己背景的整屏，
## 里面复用同一个面板：文案、敌人列表、预警规则都只有一份。
##
## 谁负责切场景：这屏什么都不切。它只在玩家点完「知道了」之后通知 Flow，
## 由 Flow 决定下一站是战斗还是别的地方（理由同结算面板：界面只报告，规则归流程层）。

## 面板场景。相对路径写在常量里，路径变了只改一行。
const PANEL_SCENE := "res://scenes/ui/panels/pre_battle_panel.tscn"

## 面板实例。故意不标 PreBattlePanel 类型：那一层是脚本挂的，没有全局类名。
var _panel = null


func _ready() -> void:
	if not ResourceLoader.exists(PANEL_SCENE):
		# 缺面板不卡住流程：直接当成「已经看过了」，让玩家能进战斗。
		# 否则玩家会卡在一个空屏上，既看不到情报也进不去下一关。
		push_error("PreBattleScreen: 情报面板缺失 %s，本关跳过战前情报" % PANEL_SCENE)
		_go_on()
		return

	var scene := load(PANEL_SCENE) as PackedScene
	if scene == null:
		push_error("PreBattleScreen: 情报面板加载失败 %s" % PANEL_SCENE)
		_go_on()
		return

	_panel = scene.instantiate()
	add_child(_panel)
	# 给面板加一层底板。
	#
	# pre_battle_panel.tscn 原本是「盖在某个场景上面」用的，它只有半透明遮罩、
	# 没有自己的底板——盖在战斗画面上时看得清。但这一屏底下是纯色背景，
	# 没有底板就变成「一片字浮在黑底上」，玩家分不清哪里是面板。
	# 所以在这里（整屏版本）补一层，面板文件本身不动，预览场景的观感不受影响。
	_apply_panel_backdrop()
	if _panel.has_signal("dismissed"):
		_panel.dismissed.connect(_on_panel_dismissed)
	_panel.open(_build_brief())


## 给面板里那个 PanelContainer 盖一层圆角深色底板。
## 节点路径写死成 "Center/Panel"：那是面板自己的结构，改结构时这里会立刻报 null 而不是悄悄失效。
func _apply_panel_backdrop() -> void:
	var box := _panel.get_node_or_null("Center/Panel") as PanelContainer
	if box == null:
		# 找不到不阻断：只是没底板，文案照样能读。
		push_warning("PreBattleScreen: 面板结构变了（Center/Panel 不存在），底板未加")
		return
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.085, 0.092, 0.110, 1.0)
	style.border_color = Color(0.26, 0.29, 0.34, 1.0)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(0)
	box.add_theme_stylebox_override("panel", style)


## 组装面板要的 brief。
##
## 四个键名用的是面板自己声明的接口（都取自 GameState 字段名），不是这里新造的。
## 数值一律当场读 GameState：进这屏之前 Flow 已经调过 begin_current_station()，
## 所以 base_points 是「本关满血值」，不是上一关打剩的残值。
func _build_brief() -> Dictionary:
	var brief := {
		"station_index": GameState.station_index,
		"total_stations": GameState.total_stations,
		"base_points": GameState.base_total_points,
		# 场上已有几座塔属于关卡数据，目前只有 P1 的关卡场景知道。
		# 传 -1 让面板显示「本关加载后显示」，而不是编一个 0 说「场上没有塔」。
		"tower_count": -1,
	}
	return brief


func _on_panel_dismissed() -> void:
	_go_on()


## 通知 Flow 继续。拿不到 Flow 时不要静默：
## 玩家已经点完「知道了」，界面若毫无反应就是卡死，必须留下能查的线索。
func _go_on() -> void:
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("confirm_briefing"):
		push_error("PreBattleScreen: Flow.confirm_briefing 不可用，战前情报之后无法进入战斗")
		return
	flow.confirm_briefing()
