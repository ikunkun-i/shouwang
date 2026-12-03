extends Node2D
## 正式战斗装配器（P3）。
##
## 为什么有这个文件：
##   P1 的 scenes/battle/tests/local_runner.gd 是「独立验收装配器」，
##   它在文件头与 scenes/battle/tests/README.txt 里都写明：
##     「仅P1独立验收装配器，不是P3正式HUD/流程」「P3可替换local_runner.gd装配器」。
##   所以正式战斗由本文件接管装配，P1 的塔/敌/航路/波次脚本一行都不改。
##   local_runner.gd 保留原样，battle_level_2.tscn 与 F6 测试仍走它。
##
## 本文件只做「接线」，不实现任何战斗规则：
##   塔怎么打、敌人怎么走、波次怎么放，全部在 P1 的脚本里；
##   扣费退款全部在 P2 的 Fee / BuildEconomyBridge 里；
##   本文件只负责把它们连起来，并把战斗事实翻译成冻结的 SignalBus 信号。
##
## 三条硬约束（违反哪条都会让别的域出现难查的 bug）：
##   1. 不改 GameState 的任何字段——只有 P2 能写。这里只读。
##   2. 不新增、不改 SignalBus 的信号签名，只 emit 已有的。
##   3. 不订阅自己的信号做判断，只在事实到达时翻译一次。

const HUD_SCENE := "res://scenes/ui/hud/hud.tscn"
const BUILD_BRIDGE := "res://scripts/economy/build_economy_bridge.gd"
const ENEMIES_PATH := "res://data/enemies/enemies.json"
const GUIDE_SCENE := "res://scenes/ui/guide/tutorial_overlay.tscn"
const GUIDE_SCRIPT := "res://scripts/ui/guide/tutorial_overlay.gd"

## P1 的测试波次。P2 的 data/waves/wave_02.json、wave_03.json 还没交，
## 且 wave JSON 里的 path_id 与 P1 的 routes 下标没有对应表，
## 所以正式波次表暂时沿用 P1 这套 tres（结构与 P2 的 count/interval/start_delay 一致）。
## 换成 data/waves 需要 P1 给出 path_id → route 下标 的映射，已在交付说明里提出。
@export var wave_resources: Array[WaveData] = [
	preload("res://scripts/data/test_wave_01.tres"),
	preload("res://scripts/data/test_wave_02.tres"),
	preload("res://scripts/data/test_wave_03.tres")]

@onready var battlefield: Node2D = $Battlefield
@onready var track: BattleTrack = $Battlefield/航路
@onready var build: BuildSystem = $BuildSystem
@onready var director: WaveDirector = $WaveDirector

## 战斗事实的中转站。P1 的 CombatEvents 已经支持外挂一个 Callable（forward_fact），
## 所以我们不需要改 P1 一行代码，只要把自己的翻译函数挂上去。
var events := CombatEvents.new()

## BuildEconomyBridge 的实例必须一直有人引用：RefCounted 一旦没人持有，
## Callable 会失效，建塔就变成「不扣费」——这种失败是静默的，非常难查。
var _economy: RefCounted = null

var _hud: CanvasLayer = null
var _card_bar: Control = null
var _feedback = null
var _guide: CanvasLayer = null

## 当前玩家在塔牌栏选中的塔型；空 StringName 表示没选。
var _pending_tower: StringName = &""
var _finished := false

## 敌人类型 → 击杀奖励。从 P2 的 data/enemies/enemies.json 读，不在代码里写 50。
var _kill_reward: Dictionary = {}

## 塔的 numeric id → 塔型。P1 的拆除事实只带 tower_id 与 slot_id、不带塔型，
## 而退款额必须按塔型向 P2 查，所以在这里记一份对照表。
## 只会随建造增长，一关内塔数有限（塔位总数几十个），不需要清理。
var _tower_kind: Dictionary = {}


func _ready() -> void:
	# 1. P1 的依赖注入槽（顺序与 P1 自己的 local_runner 保持一致，便于对照排查）
	build.track = track
	build.tower_parent = battlefield
	build.enemy_source = director.live_enemies
	build.events = events

	director.track = track
	director.enemy_parent = battlefield
	director.tower_source = build.live_towers
	director.events = events
	director.on_finished = _on_battle_finished

	for id in range(1, 4):
		var node := battlefield.get_node_or_null("基地%d" % id)
		if node == null:
			push_error("BattleRunner: 场景缺少 基地%d 节点，基地失守判定会失效" % id)
			continue
		var base := node as BattleBase
		base.events = events
		base.on_lost = director.base_destroyed
		director.bases.append(base)

	director.waves = wave_resources.duplicate()

	# 2. 经济适配器：接上之后 try_build 才会真的扣费、try_sell 才会真的退款。
	#    不接的后果不是报错，而是「建塔免费」——所以失败必须喊出来。
	_attach_economy()

	# 3. 把战斗事实翻成冻结信号
	events.forward_fact = _on_combat_fact

	# 4. 建造判定结果 → 塔位高亮
	build.placement_result.changed.connect(_on_placement_result)

	# 5. 界面
	_kill_reward = _read_kill_rewards()
	_spawn_hud()
	_bind_card_bar()

	# 6. 提示怎么开始
	_poke_feedback("按 空格 开始第 1 波", Color(0.98, 0.86, 0.55, 1.0))
	set_process_unhandled_input(true)

	# 7. 首关引导：只在玩家第一次开战时弹一次。
	# 放在最后，因为引导里的高亮框要按 HUD 与塔牌栏的真实位置画，
	# 那两个节点必须先存在、且已经完成一次布局。
	await get_tree().process_frame
	_spawn_guide()


func _exit_tree() -> void:
	# 离开战斗时把高亮清掉：这一层挂在 Flow 上，不属于本场景，不会自己消失。
	if _feedback != null and is_instance_valid(_feedback):
		_feedback.clear_highlight()


# ============================================================
# 装配：经济适配器
# ============================================================

func _attach_economy() -> void:
	var script := load(BUILD_BRIDGE)
	if script == null:
		push_error("BattleRunner: 找不到 %s，本关建塔不会扣费" % BUILD_BRIDGE)
		return
	# attach 是 static，用 GDScript 的对象形式调用，避免 preload 常量把编译期绑死。
	_economy = script.attach(build)
	if _economy == null:
		push_error("BattleRunner: 经济适配器挂载失败，本关建塔不会扣费")
	else:
		print("[BattleRunner] 经济适配器已挂载：建塔扣费、拆塔退款生效")


# ============================================================
# 装配：界面
# ============================================================

func _spawn_hud() -> void:
	if not ResourceLoader.exists(HUD_SCENE):
		push_error("BattleRunner: 找不到 %s，本关没有 HUD" % HUD_SCENE)
		return
	var packed := load(HUD_SCENE) as PackedScene
	if packed == null:
		push_error("BattleRunner: %s 不是 PackedScene" % HUD_SCENE)
		return
	_hud = packed.instantiate() as CanvasLayer
	add_child(_hud)

	# 告诉 HUD 本关真正有几波。
	#
	# 为什么必须由这里给、不能让 HUD 自己读：P1 的波次表是
	# `scripts/data/test_wave_0X.tres`（第二关是 `level2_wave_0X.tres`），
	# HUD 没有可靠路径知道本关加载的是哪一组；它原来读的
	# `data/waves/index.json` 是单关索引（`level: 1`，total_waves = 3），
	# 一旦进到 4 波那关就会显示「第 4 波 / 共 3 波」。
	# director.waves 是装配器刚刚注入的本关真表，是这里唯一的可信来源。
	if _hud.has_method("set_total_waves"):
		_hud.call("set_total_waves", director.waves.size())
	else:
		push_warning("BattleRunner: HUD 没有 set_total_waves()，波次总数会退回读 data/waves/index.json")


func _bind_card_bar() -> void:
	if _hud == null:
		return
	_card_bar = _hud.get_node_or_null("TowerCardBar") as Control
	if _card_bar == null:
		push_error("BattleRunner: HUD 里没有 TowerCardBar，本关无法选塔建造")
		return
	# 塔牌栏的两个信号是 P3 自己的界面内部信号（冻结总线上没有「玩家选了哪种塔」）。
	if _card_bar.has_signal(&"tower_card_selected"):
		_card_bar.connect(&"tower_card_selected", _on_tower_card_selected)
	if _card_bar.has_signal(&"tower_card_cleared"):
		_card_bar.connect(&"tower_card_cleared", _on_tower_card_cleared)


func _on_tower_card_selected(tower_id: StringName) -> void:
	_pending_tower = tower_id
	var cost := _tower_cost(tower_id)
	_poke_feedback("已选 %s 型塔 · 造价 %d · 点地面放置" % [_tower_name(tower_id), cost],
			Color(0.75, 0.83, 0.92, 1.0))


func _on_tower_card_cleared() -> void:
	_pending_tower = &""
	_clear_feedback_highlight()


# ============================================================
# 装配：首关引导
# ============================================================

## 首关引导。只在玩家第一次开战时弹一次（TutorialOverlay 用 static 记「看过了」）。
##
## 为什么由战斗装配器挂、不挂进 battle_formal.tscn 当固定节点：
## 引导的每一步都要指「屏幕上方那一条」「左下角那三张牌」，
## 这些位置要按 HUD 与塔牌栏**实际排完版之后的矩形**算。
## 装配器刚好是唯一同时持有这两个节点的地方；写成场景里的静态节点
## 就得在 tscn 里手抄坐标，改一次 HUD 布局就全错。
func _spawn_guide() -> void:
	# 只看这一次：本进程里看过就跳过。判断交给 TutorialOverlay 自己，
	# 装配器不另存一份状态——两处各记一次迟早会不一致。
	var guide_script := load(GUIDE_SCRIPT) as GDScript
	if guide_script == null:
		push_warning("BattleRunner: 找不到 %s，首关引导不显示" % GUIDE_SCRIPT)
		return
	if not bool(guide_script.should_show()):
		return

	if not ResourceLoader.exists(GUIDE_SCENE):
		push_warning("BattleRunner: 找不到 %s，首关引导不显示" % GUIDE_SCENE)
		return
	var packed := load(GUIDE_SCENE) as PackedScene
	if packed == null:
		push_warning("BattleRunner: %s 不是 PackedScene，首关引导不显示" % GUIDE_SCENE)
		return

	_guide = packed.instantiate() as CanvasLayer
	if _guide == null:
		push_warning("BattleRunner: 引导层根节点不是 CanvasLayer，首关引导不显示")
		return
	add_child(_guide)
	if _guide.has_signal(&"finished"):
		_guide.connect(&"finished", _on_guide_finished)
	_guide.call("start", _build_guide_steps())
	# 战斗画面没有底部操作栏，面板保持默认位置即可，不抬。
	# 引到这一步时玩家还没开波，场上没有敌人，暂停也不会发生。


func _on_guide_finished(_skipped: bool) -> void:
	if _guide != null and is_instance_valid(_guide):
		_guide.call("queue_free")
	_guide = null


## 按当前界面的真实矩形生成引导步骤。
##
## 为什么要动态算、不写死坐标：
## HUD 是 CanvasLayer + 顶部 PanelContainer，塔牌栏挂在左下，
## 两块的尺寸都由容器和字体决定，改文案、改字号、改分辨率都会变。
## 写死一个 Rect2 的结果是「引导框指着空白处」，比不画框更糟。
##
## 拿不到某个节点时**不给 focus**（只留文字），不要编一个矩形。
func _build_guide_steps() -> Array:
	# 战斗界面的底部（y≈592 往下）是塔牌栏与「按空格开始」提示，
	# 引导面板的默认位置正好落在那一带，会把要讲的东西整块盖住（截图确认过）。
	# 所以战斗里的每一步都统一上抬，而不是只抬讲塔牌那一步——
	# 抬一步降一步会让面板在翻页时上下跳，比一直抬着更晃眼。
	const BATTLE_LIFT := 300.0
	var steps: Array = []

	steps.append({
		"text": "欢迎来到《守望》。你要守住撤离点，让民众一批批撤出去。",
		"lift": BATTLE_LIFT,
	})

	var hud_rect := _hud_row_rect()
	if hud_rect != Rect2():
		steps.append({
			"text": "屏幕上方这一条是费用、代币、波次和基地。费用只在战斗里用，代币只在关卡之间的商店里用，两者不能互换。",
			"focus": hud_rect,
			"lift": BATTLE_LIFT,
		})
	else:
		steps.append({
			"text": "屏幕上方一条是费用、代币、波次和基地。费用只在战斗里用，代币只在关卡之间的商店里用，两者不能互换。",
			"lift": BATTLE_LIFT,
		})

	var cards_rect := _card_bar_rect()
	if cards_rect != Rect2():
		steps.append({
			"text": "左下角这几张是塔牌。点一张选中它，鼠标在地图上滑动时，能建的格子会亮绿框、已经有塔的亮蓝框、不合适的亮红框。点绿框就能建造。",
			"focus": cards_rect,
			"lift": BATTLE_LIFT,
		})
	else:
		steps.append({
			"text": "左下角是塔牌栏。点一张选中它，鼠标在地图上滑动时，能建的格子会亮绿框、已经有塔的亮蓝框、不合适的亮红框。点绿框就能建造。",
			"lift": BATTLE_LIFT,
		})

	steps.append({
		"text": "费用会随时间自动恢复，每击杀一个敌人也会涨。选中的塔牌再点一次就取消选择，鼠标右键也能取消。",
		"lift": BATTLE_LIFT,
	})

	steps.append({
		"text": "准备好之后按 空格 开始第 1 波。撑过全部波次就算守住这一关，按 ESC 随时可以暂停。",
		"lift": BATTLE_LIFT,
	})

	return steps


## HUD 顶部那一条的屏幕矩形。整条 Bar 比只框一个「费用」更好认。
func _hud_row_rect() -> Rect2:
	if _hud == null:
		return Rect2()
	var bar := _hud.get_node_or_null("Bar") as Control
	if bar == null:
		return Rect2()
	if bar.size.x <= 0.0 or bar.size.y <= 0.0:
		return Rect2()
	# Bar 的 anchors_preset = 10（贴顶横向拉满），位置尺寸就是屏幕坐标。
	return Rect2(bar.global_position, bar.size)


## 左下塔牌栏的屏幕矩形。
##
## 它在 HUD 这个 CanvasLayer 下、锚在左下角，global_position 已经是屏幕像素，
## 不需要再换算。只框整个 Panel 而不是单张卡：玩家要先知道「这里有一栏」。
func _card_bar_rect() -> Rect2:
	if _card_bar == null:
		return Rect2()
	var panel := _card_bar.get_node_or_null("Panel") as Control
	var target: Control = panel if panel != null else _card_bar
	if target.size.x <= 0.0 or target.size.y <= 0.0:
		return Rect2()
	return Rect2(target.global_position, target.size)


# ============================================================
# 输入：建造
# ============================================================

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_SPACE:
		# 波次入口只有这一个：P1 的 WaveDirector.start() 自己会挡重复调用。
		if not _finished:
			director.start()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	# 鼠标移动也要处理：选中塔牌后要实时告诉玩家「这一格能不能建」。
	# 用输入事件而不是 _process 轮询——鼠标不动时不需要算，
	# 而且 _process 里每帧调 placement_reason() 会白跑 choose_facing 的航路扫描。
	if event is InputEventMouseMotion:
		if _pending_tower != &"" and not _finished:
			_preview_hover(battlefield.get_local_mouse_position())
		return

	if not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		# 右键取消选中，和塔牌栏「再点同一张」等价，给一条不依赖界面的退路。
		_pending_tower = &""
		_clear_feedback_highlight()
		get_viewport().set_input_as_handled()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if _pending_tower == &"" or _finished:
		return

	var raw := battlefield.get_local_mouse_position()
	var stats := TowerData.make(String(_pending_tower))
	if stats == null:
		push_error("BattleRunner: 塔型 %s 在 data/towers/towers.json 里没有" % _pending_tower)
		return

	# 先吸附到格心再交给 P1。理由和悬停预览同一条：
	# P1 的 track.nearest_slot() 容差只有 12 单位，而格子半对角线是 21.2 单位，
	# 直接传原始点会让「格子里靠边的位置」被判成 outside_slot。
	# 吸附之后，预览亮绿框的地方点下去一定会建在同一格，两者不会打架。
	var slot := _snap_slot(raw)
	if slot < 0:
		_poke_feedback("这里不能建塔", Color(0.94, 0.62, 0.55, 1.0))
		return
	var point: Vector2 = track.slots[slot]

	# 真正的位置合法性、扣费、建塔全部在 P1/P2 里完成，这里只发起。
	# 失败时 build.placement_result 会发 changed，由 _on_placement_result 显示原因。
	build.try_build(point, stats)
	get_viewport().set_input_as_handled()


# ============================================================
# 建造反馈：P1 的判定结果 → P3 的高亮与提示
# ============================================================

func _on_placement_result() -> void:
	var fb = _feedback_node()
	if fb == null:
		return
	var reason: StringName = build.placement_result.reason
	var slot: int = build.placement_result.slot_id
	var point: Vector2 = build.placement_result.point

	if reason == &"":
		# 成功：P1 已经把塔建好并发过 tower_built，这里只清高亮。
		fb.clear_highlight()
		return

	if reason == &"payment_rejected":
		# 钱不够是 P2 拒绝的（P2 已经发过 fee_insufficient），
		# 这里补一条带塔型的说明，避免「点了没反应」。
		fb.flash_insufficient_fee(_tower_cost(_pending_tower), GameState.fee)
		_show_slot(fb, slot, point, "illegal")
		return

	_show_slot(fb, slot, point, "occupied" if reason == &"occupied" else "illegal")
	fb.flash(_reason_text(reason), Color(0.94, 0.62, 0.55, 1.0))


## 悬停预览：鼠标停在哪一格，就把那一格该是什么颜色亮出来。
##
## 为什么这件事必须做：没有它，玩家只能「先点、再被拒绝、再换个地方点」，
## 而 30 单位的格子在一张 1280 宽的图上只占 51 像素，试错代价很高。
##
## 判定全部借 P1 的 build.placement_reason()，我不自己写一套：
## 自己写就会出现「预览说能建、点下去 P1 说不能」这种最难查的矛盾。
func _preview_hover(point: Vector2) -> void:
	var fb = _feedback_node()
	if fb == null:
		return
	var stats := TowerData.make(String(_pending_tower))
	if stats == null:
		return

	var slot := _snap_slot(point)
	if slot < 0:
		# 鼠标离所有塔位都超过一格时清掉高亮，
		# 免得把「离塔位还有 200 单位」的地方也标成可建。
		fb.clear_highlight()
		return

	# 用吸附后的塔位中心做判定，和真正点击时喂给 P1 的点完全一致，
	# 所以预览的颜色就是点下去的结果，不会有第二种答案。
	var reason: StringName = build.placement_reason(track.slots[slot], stats)
	var state := "legal"
	if reason == &"occupied":
		state = "occupied"
	elif reason != &"":
		state = "illegal"
	_show_slot(fb, slot, point, state)


## 把鼠标位置吸到最近的塔位上，返回塔位下标；超出半格多则返回 -1。
##
## 为什么不用 track.nearest_slot() 直接判：它的容差是 12 单位（SNAP_TOLERANCE），
## 而格子边长 30 单位，从格心到格角是 21.2 单位——用 12 的话，格子四边和四个角
## 都点不中，玩家在格子边缘点击会「看起来点在格子里，却什么也没发生」。
## 所以这里用 0.75 格（22.5 > 21.2）覆盖整格，再把吸附后的格心交给 P1，
## P1 的最近塔位判定必然命中同一个格子，两边的结论因此永远一致。
func _snap_slot(point: Vector2) -> int:
	var best := -1
	var limit := BattleTrack.CELL * 0.75
	var best_distance := limit
	for index in range(track.slots.size()):
		var current := point.distance_to(track.slots[index])
		if current <= limit and current < best_distance:
			best_distance = current
			best = index
	return best


## 把塔位换算成屏幕像素矩形喂给建造反馈层。
## 高亮层挂在 Flow 的 CanvasLayer 下，_draw 的坐标系就是屏幕像素，
## 所以这里必须用 to_global，而不是塔位自己的局部坐标。
func _show_slot(fb, slot: int, point: Vector2, state: String) -> void:
	var center := point
	if slot >= 0 and slot < track.slots.size():
		center = track.slots[slot]
	else:
		# 没落在任何塔位上时，高亮玩家点的那一格，别让高亮跳到别处。
		center = point
	var side := BattleTrack.CELL * battlefield.scale.x
	var rect := Rect2(battlefield.to_global(center) - Vector2(side, side) * 0.5, Vector2(side, side))
	fb.show_highlight(rect, state)


func _clear_feedback_highlight() -> void:
	var fb = _feedback_node()
	if fb != null:
		fb.clear_highlight()


func _feedback_node():
	if _feedback != null and is_instance_valid(_feedback):
		return _feedback
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("get_build_feedback"):
		return null
	_feedback = flow.get_build_feedback()
	return _feedback


func _poke_feedback(text: String, color: Color) -> void:
	var fb = _feedback_node()
	if fb != null:
		fb.flash(text, color)


## P1 的拒绝原因 → 玩家看得懂的中文。
## 原因常量全部来自 scripts/build_system.gd 的 placement_reason()，不是我编的。
func _reason_text(reason: StringName) -> String:
	match reason:
		&"invalid_kind":
			return "这种塔不存在"
		&"outside_slot":
			return "这里不能建塔"
		&"occupied":
			return "这个位置已经有塔了"
		&"overlap":
			return "离已有塔太近了"
		&"blocked":
			return "这个位置被挡住了"
		&"no_facing":
			return "这里朝向没有敌人经过的路线"
		&"economy_unavailable":
			return "经济系统未接上，无法建塔"
		&"payment_rejected":
			return "费用不足"
		_:
			return "无法在此建造"


# ============================================================
# 战斗事实 → 冻结信号
# ============================================================

func _on_combat_fact(event_name: StringName, facts: Dictionary) -> void:
	match event_name:
		&"wave_started":
			_relay_wave_started(facts)
		&"enemy_killed":
			_relay_enemy_killed(facts)
		&"tower_built":
			_relay_tower_built(facts)
		&"tower_sold":
			_relay_tower_sold(facts)
		&"base_lost":
			_relay_base_lost(facts)
		&"station_cleared":
			SignalBus.station_cleared.emit(GameState.station_index)
		&"station_failed":
			SignalBus.station_failed.emit(GameState.station_index)
		_:
			# P1 未来加新事实时不报错，也不假装转发了。
			pass


## P1 发布的 wave 是 1 起（wave_index + 1），冻结信号约定的是 0 起。
## HUD 那边 WAVE_IS_ZERO_BASED = true 会再 +1 显示，所以这里必须 -1，
## 否则第一波会显示成「第 2 波」。
func _relay_wave_started(facts: Dictionary) -> void:
	SignalBus.wave_started.emit(maxi(int(facts.get("wave", 1)) - 1, 0))


## P1 的 enemy_id 是节点名（"敌人3"），冻结信号要 int；
## reward 也不在 P1 那边算（P1 注释原文「不在 P1 发放 50 费用」），由这里从 P2 的
## data/enemies/enemies.json 的 reward_fee 取。取不到就传 0，
## 让 Fee 用它自己的 kill_reward_default 兜底（这是 P2 已经写好的分支）。
func _relay_enemy_killed(facts: Dictionary) -> void:
	var raw_name := String(facts.get("enemy_id", ""))
	var numeric := _trailing_number(raw_name)
	var kind := StringName(String(facts.get("kind", "")))
	var reward := int(_kill_reward.get(String(kind), 0))
	SignalBus.enemy_killed.emit(numeric, reward)
	# 敌人 A/B/C 三种死亡音不同（音效清单 CBT-06/07/08）。
	# SignalBus.enemy_killed 不带类型，所以这里直接调音效层的显式接口。
	var flow := get_node_or_null("/root/Flow")
	if flow != null and flow.has_method("get_audio_feedback"):
		var audio = flow.get_audio_feedback()
		if audio != null and audio.has_method("play_enemy_death"):
			audio.play_enemy_death(kind)


func _relay_tower_built(facts: Dictionary) -> void:
	var tower_id := _trailing_number(String(facts.get("tower_id", "")))
	var kind := StringName(String(facts.get("kind", "")))
	# 记下「编号 → 塔型」，拆除时要用它反查退款额（见 _relay_tower_sold）。
	_tower_kind[tower_id] = kind
	SignalBus.tower_built.emit(tower_id, kind)


func _relay_tower_sold(facts: Dictionary) -> void:
	var tower_id := _trailing_number(String(facts.get("tower_id", "")))
	# P1 的 tower_sold 事实只有 tower_id 与 slot_id，**不带塔型**，
	# 而退款额必须按塔型向 P2 查，所以用建造时记下的对照表反查。
	# 拿 P2 的应退金额填进信号，是为了让提示里的「返还 N」是真数；
	# 实际到账仍由 P2 的 BuildEconomyBridge.refund() 决定，两者口径一致。
	var kind := StringName(String(_tower_kind.get(tower_id, &"")))
	var refund := 0
	if kind != &"":
		refund = Fee.get_refund_amount(kind)
	_tower_kind.erase(tower_id)
	SignalBus.tower_sold.emit(tower_id, refund)


func _relay_base_lost(facts: Dictionary) -> void:
	var base_id := _trailing_number(String(facts.get("base_id", "")))
	SignalBus.base_lost.emit(base_id)


# ============================================================
# 终局
# ============================================================

func _on_battle_finished(_won: bool) -> void:
	_finished = true
	_pending_tower = &""
	_clear_feedback_highlight()
	# 终局后停掉本关单位，避免结算面板弹出时还在漏怪、还在掉点。
	# 这一段照抄 P1 local_runner 的做法，理由相同。
	for tower in build.live_towers():
		tower.set_physics_process(false)
	for enemy in director.live_enemies():
		enemy.set_physics_process(false)
	# 胜负已经由 _on_combat_fact 里的 station_cleared / station_failed 转发，
	# 结算与跳转由 P2 的 Settlement 与 P3 的 Flow 各自订阅完成，这里不再做任何跳转。
	if not _won:
		_poke_feedback("基地失守", Color(0.92, 0.55, 0.50, 1.0))


# ============================================================
# 杂项
# ============================================================

## 从 "敌人12" / "塔3" / "基地2" 里取出数字。取不到返回 0。
## 0 在 P2 那边是「无 id」的约定（Fee 的击杀去重会跳过 0），语义正好对应。
func _trailing_number(text: String) -> int:
	var digits := ""
	for index in range(text.length() - 1, -1, -1):
		var ch := text.substr(index, 1)
		if ch >= "0" and ch <= "9":
			digits = ch + digits
		else:
			break
	if digits.is_empty():
		return 0
	return int(digits)


## 击杀奖励表：{敌人类型: reward_fee}。读 P2 的配置，不在代码里写死 50。
func _read_kill_rewards() -> Dictionary:
	var result := {}
	if not FileAccess.file_exists(ENEMIES_PATH):
		push_warning("BattleRunner: 找不到 %s，击杀奖励回落到 P2 的默认值" % ENEMIES_PATH)
		return result
	var text := FileAccess.get_file_as_string(ENEMIES_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("BattleRunner: %s 不是合法 JSON 对象，击杀奖励回落到默认值" % ENEMIES_PATH)
		return result
	for entry: Variant in (parsed as Dictionary).get("enemies", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = entry
		result[String(row.get("id", ""))] = int(row.get("reward_fee", 0))
	return result


func _tower_cost(tower_id: StringName) -> int:
	if tower_id == &"":
		return 0
	return Fee.get_tower_cost(tower_id)


func _tower_name(tower_id: StringName) -> String:
	if tower_id == &"":
		return "?"
	var stats := TowerData.make(String(tower_id))
	if stats == null:
		return String(tower_id)
	return String(tower_id)


func _draw() -> void:
	# 只画底：文字全部交给 HUD（CanvasLayer），
	# 否则 P1 那套 draw_string 会和新 HUD 叠在一起。
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color("131619"))
