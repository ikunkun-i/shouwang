extends Node
## 流程推进器（autoload 名：Flow）。
##
## 职责只有一条：决定「此刻该显示哪个界面」，并在界面之间切换。
## 不读费用/代币的具体数值，也不判断胜负——胜负由 P1 发
## SignalBus.station_cleared / station_failed 通知，本脚本收到后换界面。
## 这样胜负规则永远只有一处（P1），界面不会自己算出另一个结果。

## 界面枚举。加一个界面 = 这里加一行 + SCENES 里加一行，两处必须同步。
enum Screen { MAIN_MENU, DECK_SELECT, BATTLE, RESULT, SHOP }

## 界面 → 场景路径。全项目所有跨目录路径集中在这张表里：
## 别人的场景改了文件名，只改这里一行，不用满仓库找。
## 注意：BATTLE / SHOP 指向 P1、P2 的场景，路径待他们确认。
const SCENES := {
	Screen.MAIN_MENU: "res://scenes/boot/main_menu.tscn",
	Screen.DECK_SELECT: "res://scenes/boot/deck_select.tscn",
	Screen.BATTLE: "res://scenes/battle/battle.tscn",
	Screen.RESULT: "res://scenes/ui/panels/result_panel.tscn",
	Screen.SHOP: "res://scenes/shop/shop.tscn",
}

## 暂停面板场景。挂在 Flow 自己身上而不是挂进 battle.tscn：
## battle.tscn 是 P1 的文件，P3 不能改；而这个面板需要「切场景后依然存在」，
## 挂在 autoload 下天然满足，P1 也不用为它做任何事。代价是它不属于任何一关，
## 所以用 set_enabled() 控制「哪几个界面里按 ESC 才有反应」。
const PAUSE_PANEL_SCENE := "res://scenes/ui/panels/pause_panel.tscn"

## 建造反馈层（塔位高亮 / 非法位置 / 费用不足）。和暂停面板同一个理由挂在 Flow 下：
## battle.tscn 归 P1，P3 不能往里加节点；而这层要跨「战斗 → 结算」存活到被清掉为止。
## 挂在这里的另一个后果是：它只在 P1 的 build_system 调它时才有画面，没有额外开销。
const BUILD_FEEDBACK_SCENE := "res://scenes/ui/build_feedback.tscn"

## 事件 → 音效接线层。它没有 .tscn，是一个纯脚本节点，所以这里存的是脚本路径。
## 挂 Flow 下的理由和上面两层一样：它是全程都在的一层，
## 而 battle.tscn 归 P1、P3 不能往里加节点；同时也不新增 autoload（项目约定）。
const AUDIO_FEEDBACK_SCRIPT := "res://scripts/ui/audio_feedback.gd"

## 当前界面。
var current: Screen = Screen.MAIN_MENU
## 上一关是赢是输。结算面板读它决定按钮是「进入商店」还是「重试」。
var last_result_clear: bool = false
## 本局选中的起始牌组 id，只暂存，不解析内容。
var pending_deck_id: StringName = &""

## 暂停面板实例。故意不标 CanvasLayer 类型：set_enabled() 是它挂的脚本提供的，
## 标了静态类型会被 Godot 判成「CanvasLayer 上没有这个方法」，整段编译不过。
var _pause_panel = null

## 建造反馈层实例。同样不标静态类型，理由同上：它的 show_highlight() 等是挂的脚本提供的。
var _build_feedback = null

## 音效接线层实例。同样不标静态类型。
var _audio_feedback = null


func _ready() -> void:
	# 只订阅「流程该拐弯了」的三个信号；其余信号归各自的 UI 自己听，
	# 流程层多听一个信号就多一处和界面抢着刷新的机会。
	SignalBus.station_cleared.connect(_on_station_cleared)
	SignalBus.station_failed.connect(_on_station_failed)
	SignalBus.shop_closed.connect(_on_shop_closed)
	_create_pause_panel()
	_create_build_feedback()
	_create_audio_feedback()


## 把建造反馈层挂到 autoload 下。
##
## 为什么挂这里而不是让 P1 在 battle.tscn 里加节点：battle.tscn 是 P1 的文件，
## P3 不能往里加东西。挂在这里 P1 什么都不用做，调 Flow.get_build_feedback() 就能拿到。
##
## 为什么不是「P1 自己 new 一个」：那样 P1 得知道界面长什么样（颜色、动画时长），
## 而那些正是 P3 该管的。这里只把「怎么显示」封装好，P1 只说「哪一格、什么状态」。
func _create_build_feedback() -> void:
	if not ResourceLoader.exists(BUILD_FEEDBACK_SCENE):
		# 缺层不阻断启动：战斗照样能打，只是没有高亮和提示。
		# 报错但不崩，原因同暂停面板：一个 UI 文件丢了不该让整个游戏起不来。
		push_error("Flow: 建造反馈层缺失 %s，战斗中不会有塔位高亮与提示" % BUILD_FEEDBACK_SCENE)
		return
	var scene := load(BUILD_FEEDBACK_SCENE) as PackedScene
	if scene == null:
		push_error("Flow: 建造反馈层加载失败 %s" % BUILD_FEEDBACK_SCENE)
		return
	_build_feedback = scene.instantiate()
	add_child(_build_feedback)


## 取建造反馈层，给 P1 的 build_system / track 用。
## 返回 null 表示这一层没起来（见上面 _create_build_feedback 的报错）。
## 调用方必须先判 null 再调方法，否则会报「null 实例上没有该方法」。
##
## 用法（P1 侧）：
##   var fb := Flow.get_build_feedback()
##   if fb != null:
##       fb.show_highlight(screen_rect, "legal")   # 或 "illegal" / "occupied"
##       fb.clear_highlight()
##       fb.flash("这里不能建")
func get_build_feedback():
	return _build_feedback


## 把音效接线层挂到 autoload 下。
##
## 它是纯脚本节点（没有 .tscn），所以用 load(脚本).new() 而不是 instantiate()。
## 用运行期 load 而不是 preload：preload 是编译期解析，脚本一旦被
## 别的分支删掉或改名，整个 flow.gd 会连编译都过不去，游戏直接起不来。
## 这一层的缺失是可以接受的降级（只是没声音），所以值得用「运行期才检查」换这份稳健。
func _create_audio_feedback() -> void:
	if not ResourceLoader.exists(AUDIO_FEEDBACK_SCRIPT):
		# 没音效不阻断启动：游戏玩得通，只是安静。
		push_error("Flow: 音效接线层缺失 %s，本局将没有音效" % AUDIO_FEEDBACK_SCRIPT)
		return
	var script := load(AUDIO_FEEDBACK_SCRIPT)
	if script == null:
		push_error("Flow: 音效接线层加载失败 %s" % AUDIO_FEEDBACK_SCRIPT)
		return
	_audio_feedback = script.new()
	if _audio_feedback == null:
		push_error("Flow: 音效接线层实例化失败 %s" % AUDIO_FEEDBACK_SCRIPT)
		return
	_audio_feedback.name = "AudioFeedback"
	add_child(_audio_feedback)


## 取音效接线层。目前没有外部调用方（它自己订信号就够了），
## 留这个入口是给两件事：①探针验证；②将来设置界面调 set_enabled() / missing_keys()。
func get_audio_feedback():
	return _audio_feedback


## 把暂停面板挂到 autoload 下，让它跨场景存在。
## 挂在这里而不是挂进 battle.tscn，是因为 battle.tscn 归 P1，P3 不能改；
## 而「ESC 暂停」必须在战斗里能用，所以只能由流程层自带。
## 面板初始禁用，等 goto(BATTLE) 时才 enable。
func _create_pause_panel() -> void:
	if not ResourceLoader.exists(PAUSE_PANEL_SCENE):
		# 缺面板不阻断启动：主菜单、选牌组都还能用，只是战斗里按 ESC 没反应。
		# 这种情况要报错但不要崩，否则一个 UI 文件丢了整个游戏起不来。
		push_error("Flow: 暂停面板缺失 %s，战斗中将无法暂停" % PAUSE_PANEL_SCENE)
		return
	var scene := load(PAUSE_PANEL_SCENE) as PackedScene
	if scene == null:
		push_error("Flow: 暂停面板加载失败 %s" % PAUSE_PANEL_SCENE)
		return
	_pause_panel = scene.instantiate()
	add_child(_pause_panel)
	# 只有战斗里按 ESC 该暂停。主菜单/选牌组/结算/商店里按 ESC 不该弹「已暂停」，
	# 那几个界面的 ESC 各有各的含义（商店要退出、结算要确认），抢了就乱。
	_set_pause_enabled(false)


## 按当前界面开关暂停面板。面板被禁用时不处理任何输入，
## 也就是「按 ESC 没反应」，而不是「按了但没弹窗」。
func _set_pause_enabled(on: bool) -> void:
	if _pause_panel == null:
		return
	if _pause_panel.has_method("set_enabled"):
		_pause_panel.set_enabled(on)
	elif on:
		push_error("Flow: 暂停面板没有 set_enabled()，无法启用暂停")


## 切到指定界面。所有跳转都必须走这里，不要在外面直接 change_scene。
func goto(screen: Screen) -> void:
	var path: String = SCENES[screen]
	# 队友的场景还没提交时不要硬切：change_scene 会留一个空树，
	# 看起来像「流程写错了」，实际只是文件没到。先探一下，缺文件就停在原地并说清缺哪个。
	if not ResourceLoader.exists(path):
		push_error("Flow: 场景缺失 %s（目标 %s），流程停在 %s" % [
			path, Screen.keys()[screen], Screen.keys()[current],
		])
		return
	current = screen
	# 只有战斗里 ESC 才是「暂停」。其余界面的 ESC 各有含义，别抢。
	_set_pause_enabled(screen == Screen.BATTLE)
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("Flow: 切换到 %s 失败，错误码 %d" % [path, err])


## 主菜单「开始游戏」：先去选牌组，不直接进战斗。
func start_new_run() -> void:
	goto(Screen.DECK_SELECT)


## 选牌组界面确认后调用：记下选择，清本局，进战斗。
##
## 清局 + 装配牌组都交给 Settlement.start_run()，这里不再自己 reset_run()。
## 为什么改掉原来那行：settlement.gd:42 里已经有一句 reset_run()，两处各调一次
## 虽然效果相同，但「谁负责清零」就说不清了，将来谁改了一处忘了另一处就会出鬼。
## 现在这里是纯粹的转发：流程层负责「什么时候开始」，P2 负责「开始的时候做什么」。
func start_run(deck_id: StringName) -> void:
	pending_deck_id = deck_id
	if Settlement != null and Settlement.has_method("start_run"):
		Settlement.start_run(deck_id)
	else:
		# P2 的 Settlement 没就位时不要假装开了局：状态没清、牌组没装配，
		# 进战斗会拿到上一局的残留。停下来并把缺什么写清楚。
		push_error("Flow: Settlement.start_run 不可用，无法开局（牌组未装配）")
		return
	goto(Screen.BATTLE)


## 失败后「重新开始」：按 plan v2.0「一次失败会结束本轮挑战」，
## 不是重开本关，而是整局从头 → 回选牌组重新选一套。
##
## 这里不再 reset_run()：真正的清零发生在玩家选完牌组、调 start_run() 的时候。
## 提前清零没有任何好处，反而会让「回主菜单看一眼再回来」也变成一次清档。
func restart_run() -> void:
	goto(Screen.DECK_SELECT)


## 回到主菜单。注意这里不 reset：玩家可能只是回主菜单看一眼，
## 真正开新局时才在 start_run() 里 reset。
func go_to_main_menu() -> void:
	goto(Screen.MAIN_MENU)


func _on_station_cleared(_station_index: int) -> void:
	# 结算数值由 P2 在发信号前算好，这里一个数都不碰；
	# 结算面板自己去读 GameState。
	last_result_clear = true
	goto(Screen.RESULT)


func _on_station_failed(_station_index: int) -> void:
	last_result_clear = false
	goto(Screen.RESULT)


func _on_shop_closed() -> void:
	# 商店关门 = 玩家买完了，进下一关。
	# 注意：station_index 的 +1 不在这里做——settlement.gd 的 _on_shop_closed()
	# 已经调了 advance_to_next_station()，这里再加一次就会双推、直接跳关。
	goto(Screen.BATTLE)


## 结算面板上玩家点了主按钮。参数由面板按胜负填好：
##   true  → 本关胜利，去商店（商店关掉后 shop_closed 会把流程带回战斗）
##   false → 本关失败，按 plan v2.0「一次失败结束本轮挑战」整局从头
##
## 为什么决策放在这里而不是面板里：面板只知道「我是赢是输」，
## 而「输了要回选牌组、赢了要去商店」是流程规则，属于本文件。
## 面板只负责显示和发信号，规则一变只改这里。
func continue_from_result(go_to_shop: bool) -> void:
	if go_to_shop:
		goto(Screen.SHOP)
	else:
		restart_run()
