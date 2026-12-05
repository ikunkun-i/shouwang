extends CanvasLayer
## 暂停面板 + 退出确认。
##
## 为什么根节点是 CanvasLayer 而不是 Control：暂停时要盖住整个战斗画面，
## 包括 HUD 自己的 layer=10。用一个更高的 layer（100）就不用跟任何人的层级吵架。
##
## 为什么 process_mode 必须是 ALWAYS：暂停的本质是 get_tree().paused = true，
## 这会把树上所有节点一起冻住——包括这个面板自己。不设 ALWAYS，暂停之后就
## 再也点不动「继续」，玩家只能 Alt+F4。这是暂停面板最容易犯的错。
##
## 本面板不写任何游戏状态，也不碰 GameState；「回主菜单」「重开」都只是转交 Flow，
## 让 Flow 决定该 reset 还是该保留。面板自己判断进度去留，就会和 Flow 各判一次。

## 盖在所有战斗 UI 之上的层号。HUD 是 10，这里留足余量。
const PAUSE_LAYER := 100

## 打开时的淡入秒数。设为 0 可关掉动画（低配机上淡入反而显得卡）。
const FADE_TIME := 0.12

## 是否允许暂停。由 Flow 在切场景时按界面设置：
## 只有战斗里为 true，主菜单/选牌组/结算/商店里为 false。
## 为什么不干脆在每个界面里各放一份面板：那要 P1、P2 改他们的场景，而这里一份就够。
var _enabled := true

## 面板当前是否打开。用它做守卫，避免 ESC 连按时 open/close 反复切。
var _is_open := false

## 确认框点「确定」之后要执行的动作。用 StringName 而不是 Callable，
## 是因为 Callable 存下来后如果目标节点被释放，调用时会报「已释放对象」，
## 而字符串只会走到 match 的 default 分支，可控。
var _pending_action: StringName = &""

## 确认框是从哪个按钮点开的。取消时把焦点还回原处，
## 否则玩家从「退出游戏」点开再按取消，焦点会跳到「返回主菜单」上。
var _confirm_origin: StringName = &""

## 两种危险动作各自的确认文案。写在这里而不是场景里，是因为同一个确认框
## 要服务三个动作：文案如果写死在场景里，「退出游戏」也会显示「本局进度会丢失」，
## 玩家会以为退出只是丢进度，实际是进程直接没了。
## 表里的键必须和 _ask_confirm 传入的 action 一一对应，漏写会被 _ask_confirm 报错。
const CONFIRM_TEXT := {
	&"main_menu": {
		"title": "返回主菜单？",
		"body": "当前这局的进度不会保留（游戏没有存档），回去后要从选牌组重新开始。",
	},
	&"restart": {
		"title": "重新开始本局？",
		"body": "整局会清零，回到选牌组重新选一套牌组，当前进度不会保留。",
	},
	&"quit_game": {
		"title": "退出游戏？",
		"body": "游戏会直接关闭，当前这局的进度不会保留。",
	},
}

@onready var _overlay: Control = %Overlay
@onready var _confirm: Control = %Confirm
@onready var _confirm_title: Label = %ConfirmTitle
@onready var _confirm_text: Label = %ConfirmText
@onready var _resume_button: Button = %ResumeButton
@onready var _settings_button: Button = %SettingsButton
@onready var _restart_button: Button = %RestartButton
@onready var _main_menu_button: Button = %MainMenuButton
@onready var _quit_game_button: Button = %QuitGameButton
@onready var _confirm_yes: Button = %ConfirmYes
@onready var _confirm_no: Button = %ConfirmNo


func _ready() -> void:
	layer = PAUSE_LAYER
	# 再设一次：场景文件里已经写了，但这里写死可以防止有人复制本场景后
	# 忘了改 process_mode，导致暂停后按钮点不动这类「看起来像引擎 bug」的问题。
	process_mode = Node.PROCESS_MODE_ALWAYS

	_overlay.visible = false
	_confirm.visible = false

	_resume_button.pressed.connect(_on_resume_pressed)
	_settings_button.pressed.connect(_on_settings_pressed)
	_restart_button.pressed.connect(_on_restart_pressed)
	_main_menu_button.pressed.connect(_on_main_menu_pressed)
	_quit_game_button.pressed.connect(_on_quit_game_pressed)
	_confirm_yes.pressed.connect(_on_confirm_yes_pressed)
	_confirm_no.pressed.connect(_on_confirm_no_pressed)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	# 被禁用时完全不处理 ESC：连 set_input_as_handled 都不做，
	# 让别的界面（商店、结算）自己去响应，不会被这里悄悄吃掉。
	if not _enabled:
		return
	# 设置层开着时一律不碰 ESC：那一层自己会关掉自己。
	# 正常顺序下（设置面板是 Flow 的最后一个子节点，_unhandled_input 逆序传播）
	# 这条 ESC 根本到不了这里；这个守卫是防止将来有人调整挂载顺序后，
	# 一下 ESC 同时关掉设置层和暂停层——那等于玩家按一次就把游戏恢复起来了。
	if _is_settings_open():
		return
	# 确认框开着时，ESC 先关确认框，而不是直接把游戏恢复起来：
	# 玩家按 ESC 的意图多半是「我刚点错了」，不该顺手让游戏跑起来。
	if _confirm.visible:
		_close_confirm()
	else:
		if _is_open:
			close()
		else:
			open()
	# 吃掉这次 ESC，避免战斗里别人再拿它做一件事（比如取消建塔）。
	get_viewport().set_input_as_handled()


## 问一下 Flow：设置面板是不是开着。
## 拿不到 Flow（理论上不会）时按「没开」处理，宁可让暂停照旧工作。
func _is_settings_open() -> bool:
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("is_settings_open"):
		return false
	return bool(flow.is_settings_open())


## 由 Flow 在切场景时调用：true 表示这个界面里 ESC 可以暂停。
## 关闭权限时顺手把已经打开的面板收掉并解暂停，
## 否则「在战斗里暂停 → 回主菜单」会把主菜单冻在那儿。
func set_enabled(on: bool) -> void:
	if _enabled == on:
		return
	_enabled = on
	if not on:
		close()


## 给外部（探针 / 未来的暂停按钮）查状态用。
func is_enabled() -> bool:
	return _enabled


func is_open() -> bool:
	return _is_open


## 打开暂停面板。public 是为了让「暂停按钮」或调试脚本也能直接调。
func open() -> void:
	# 被禁用时打开是矛盾的调用（比如主菜单里有人 hardcode 了 open()），
	# 直接拒绝，免得出现「在主菜单里暂停」这种断掉流程的状态。
	if not _enabled:
		push_warning("PausePanel: 当前界面不允许暂停，open() 被忽略")
		return
	if _is_open:
		return
	_is_open = true
	_overlay.visible = true
	_confirm.visible = false
	# 顺手清掉上次没走完的确认状态，否则「上次点了退出游戏又按 ESC」留下的
	# _pending_action 会挂到下一次点「确定」上，做出玩家没要求的事。
	_pending_action = &""
	_confirm_origin = &""
	# 先暂停再抢焦点：顺序反过来的话，焦点可能在暂停生效前被别的节点抢走，
	# 结果就是「暂停了但键盘按不到任何按钮」。
	get_tree().paused = true
	_resume_button.grab_focus()
	# 暂停音（清单 SFX-UI-10：「时间收紧」）。继续用 UI-11，见 close()。
	# 放在 get_tree().paused = true 之后仍然能出声，因为本节点是 PROCESS_MODE_ALWAYS。
	_play_ui_sound(&"SFX-UI-10")
	if FADE_TIME > 0.0:
		_overlay.modulate.a = 0.0
		# 不加 set_pause_mode：tween 默认绑定在创建它的节点上，
		# 本节点是 ALWAYS，所以树暂停时它照常跑。
		create_tween().tween_property(_overlay, "modulate:a", 1.0, FADE_TIME)


## 关闭并恢复游戏。
func close() -> void:
	if not _is_open:
		return
	_is_open = false
	_overlay.visible = false
	_confirm.visible = false
	_pending_action = &""
	_confirm_origin = &""
	# 无条件置 false：本面板是唯一有权暂停的节点（没有别的 autoload 会暂停），
	# 所以这里不需要「记住进来之前是不是暂停的」。
	get_tree().paused = false
	# 继续音用 UI-11，与暂停音 UI-10 是一对反演。音频同学是把两条分开做的，
	# 代码这边也分开，否则两种状态会响同一个声音，玩家分不出「刚才是暂停还是恢复」。
	_play_ui_sound(&"SFX-UI-11")


## 从 Flow 拿音效层播一条。拿不到就静默——缺音效不该让暂停按钮失灵。
## 暂停面板是 P3 唯一在战斗里常驻的界面，它出声的时机（开/关）与
## 清单 2.5 节「暂停 / 继续」那条一一对应。
func _play_ui_sound(id: StringName) -> void:
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("get_audio_feedback"):
		return
	var fb = flow.get_audio_feedback()
	if fb == null:
		return
	fb.play(id)


# ---------------------------------------------------------------- 按钮回调


func _on_resume_pressed() -> void:
	close()


## 打开设置层。这里刻意不 close() 自己：
## 「暂停」这个状态由本面板持有，设置只是盖在上面的一层。
## 如果先 close() 再开设置，get_tree().paused 会被置 false，玩家一关设置
## 就发现自己已经在挨打了——这是这类「设置从暂停里进」最常见的坑。
##
## 但本层自己的 Overlay 要先藏起来：两层模态叠着时，下层那排按钮会从
## 设置层的遮罩里透出来（试过把遮罩压到 0.94 还能看见「已暂停」），
## 看着像没画完。所以打开前 hide、设置发 closed 时再 show 回。
## 注意只藏 Overlay 不动 _is_open / get_tree().paused——暂停这个事实没变，
## 变的只是「这一层此刻画不画」。
##
## 焦点传给「设置」按钮本身，关设置时由设置面板还回这里。
func _on_settings_pressed() -> void:
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("open_settings"):
		# 拿不到流程层时不要静默：玩家会以为「设置」按钮坏了。
		push_error("PausePanel: Flow.open_settings 不可用，设置界面打不开")
		return
	var panel = flow.get_settings_panel()
	if panel != null and panel.has_signal("closed"):
		# 连接前先断开旧连接：本面板会被反复打开，重复 connect 会让
		# 一次关闭触发好几次 _on_settings_closed()。
		if panel.closed.is_connected(_on_settings_closed):
			panel.closed.disconnect(_on_settings_closed)
		panel.closed.connect(_on_settings_closed)
	# 藏自己之前先把焦点交出去：此刻焦点在「设置」按钮上，
	# 该按钮马上要被隐藏，隐藏控件持有着焦点会让键盘彻底失灵。
	_settings_button.release_focus()
	_overlay.visible = false
	flow.open_settings(_settings_button)


## 设置层关掉了，把暂停层重新画出来。
func _on_settings_closed() -> void:
	if not _is_open:
		return
	_overlay.visible = true
	# 焦点还回「设置」——玩家刚动的就是它。
	if is_instance_valid(_settings_button):
		_settings_button.grab_focus()


func _on_restart_pressed() -> void:
	# 「重新开始本局」按 plan v2.0 的「一次失败会结束本轮挑战」，
	# 是整局清零回到选牌组，不是重开这一关。清零的职责在 Flow.restart_run()。
	# 这个动作也要确认：它同样是「进度不可恢复」的操作，误点一下整局就没了。
	_ask_confirm(&"restart")


func _on_main_menu_pressed() -> void:
	_ask_confirm(&"main_menu")


func _on_quit_game_pressed() -> void:
	_ask_confirm(&"quit_game")


func _on_confirm_no_pressed() -> void:
	# 焦点由 _close_confirm() 还给点开确认框的那个按钮，
	# 这里不再指定——从「退出游戏」点出来再取消，焦点该回「退出游戏」而不是「返回主菜单」。
	_close_confirm()


func _on_confirm_yes_pressed() -> void:
	var action := _pending_action
	_pending_action = &""
	_confirm_origin = &""
	_close_confirm()
	match action:
		&"restart":
			_leave_tree_to(func() -> void: Flow.restart_run())
		&"main_menu":
			_leave_tree_to(func() -> void: Flow.go_to_main_menu())
		&"quit_game":
			# 退出整局游戏不需要先解除暂停，进程直接结束。
			get_tree().quit()
		_:
			push_error("PausePanel: 确认动作未知（%s），什么也没做" % action)


# ---------------------------------------------------------------- 内部


## 清掉暂停状态并把界面藏起来，然后执行跳转。
##
## 为什么要单独一个函数：change_scene 会把本节点一起释放，如果在释放前
## 忘了把 get_tree().paused 置回 false，新场景会以「冻结」状态加载——
## 表现为「回主菜单后点不动任何按钮」，而且日志里一行错都没有。
func _leave_tree_to(action: Callable) -> void:
	_is_open = false
	_overlay.visible = false
	_confirm.visible = false
	get_tree().paused = false
	action.call()


func _ask_confirm(action: StringName) -> void:
	# 文案查不到就说明调用方拼错了 action 名：直接报错停下，
	# 不要让玩家看到一个「确定吗？」却不知道确定的是什么。
	if not CONFIRM_TEXT.has(action):
		push_error("PausePanel: 未知的确认动作 %s，确认框未打开" % action)
		return
	_pending_action = action
	_confirm_origin = action
	var text: Dictionary = CONFIRM_TEXT[action]
	_confirm_title.text = String(text["title"])
	_confirm_text.text = String(text["body"])
	_confirm.visible = true
	# 默认焦点放在「取消」上：误触 ESC 或连按回车时，代价小的一侧应该是默认。
	_confirm_no.grab_focus()


## 关闭确认框，并把焦点还给点开它的那个按钮。
## 统一在这里还焦点，是因为关确认框有三条路（点取消 / 按 ESC / 点确定后离开），
## 分散写容易漏掉 ESC 那条，玩家按 ESC 取消后键盘就没有焦点了。
func _close_confirm() -> void:
	var origin := _confirm_origin
	_confirm.visible = false
	_pending_action = &""
	_confirm_origin = &""
	if not _is_open:
		return
	match origin:
		&"restart":
			_restart_button.grab_focus()
		&"quit_game":
			_quit_game_button.grab_focus()
		&"main_menu":
			_main_menu_button.grab_focus()
