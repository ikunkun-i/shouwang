extends CanvasLayer
## 设置面板（目前只有音量）。由 Flow 挂一份常驻，两个入口都调 Flow.open_settings()。
##
## 为什么常驻挂在 Flow 下而不是每个入口自己实例化：
##   ①「同一时刻只留一层」这条要求靠单实例才成立——两份实例时，
##     暂停面板无从知道主菜单那份是不是开着，按 ESC 就可能关错层。
##   ② ESC 的优先级要在面板内部判断（面板开着才拦），而不是散在两个入口里各判一次。
##   ③ 面板是 ALWAYS 的，切场景不影响它，常驻没有额外代价。
##
## 本面板不暂停游戏、不改 get_tree().paused：从暂停面板打开时，
## 「暂停」这个状态是暂停面板自己的，设置只是盖在它上面的第二层。
## 如果这里顺手把 paused 置 false，玩家关掉设置就会发现自己已经在挨打了。
##
## 本面板也不碰 ConfigFile：读写走 Flow.get_settings()，面板只负责画和转交。

## 面板被关掉时发出。给「从别的面板打开设置」的场景用：
## 暂停面板收到它就把自己那层重新显示出来（打开设置时它先把自己藏起来了，
## 否则两层模态叠在一起，下层按钮会从遮罩里透出来，看着很脏）。
signal closed

## 盖在暂停面板（layer 100）之上的层号。
const SETTINGS_LAYER := 110

## 滑条与面板之间的音量值由 Settings 节点持有，这里只做显示同步。
## _syncing 用来挡住「脚本改滑条值」引发的 value_changed 回环：
## 不挡的话，_ready 里给滑条赋初值会再触发一次写总线，虽然幂等但会多一次 IO 路径。
var _syncing := false

## 打开本面板的那一层，关的时候把焦点还回去。
## 存 Node 引用而不是 Callable：场景切换后旧节点会 free，
## 用 is_instance_valid 判一下比持有一个指向已释放对象的 Callable 安全。
var _return_focus: Control = null

@onready var _overlay: Control = %Overlay
@onready var _bgm_slider: HSlider = %BgmSlider
@onready var _sfx_slider: HSlider = %SfxSlider
@onready var _bgm_value: Label = %BgmValue
@onready var _sfx_value: Label = %SfxValue
@onready var _back_button: Button = %BackButton


func _ready() -> void:
	layer = SETTINGS_LAYER
	# 场景文件里已经写了，这里再写一次：从暂停面板打开时树是 paused 的，
	# 漏设这一行会让滑条与按钮全部点不动，而日志里一行错都没有。
	process_mode = Node.PROCESS_MODE_ALWAYS

	_overlay.visible = false

	# 滑块范围写死在代码里而不是只靠场景：场景是给人看的，
	# 代码是给逻辑看的，两边不一致时以代码为准更不容易出错。
	_bgm_slider.min_value = 0
	_bgm_slider.max_value = 100
	_bgm_slider.step = 1
	_sfx_slider.min_value = 0
	_sfx_slider.max_value = 100
	_sfx_slider.step = 1

	_bgm_slider.value_changed.connect(_on_bgm_changed)
	_sfx_slider.value_changed.connect(_on_sfx_changed)
	# 试听与落盘都放 released：拖动过程中 value_changed 会连续触发几十次，
	# 每次写盘在低配机上能拖出明显的卡顿。
	_sfx_slider.drag_ended.connect(_on_sfx_drag_ended)
	_bgm_slider.drag_ended.connect(_on_bgm_drag_ended)
	_back_button.pressed.connect(_on_back_pressed)

	_sync_from_settings()
	_wire_ui_audio()


## 打开面板。return_focus 是「关掉之后焦点回哪」，可以不给。
func open(return_focus: Control = null) -> void:
	if is_open():
		return
	# 先记来源再显示：_sync_from_settings 里改滑条值不涉及焦点，
	# 但顺序反了万一日后加了「打开即聚焦某个控件」会覆盖掉来源。
	_return_focus = return_focus
	_overlay.visible = true
	_sync_from_settings()
	# 焦点给「音乐音量」滑条：键盘用户进来第一件事通常就是调它，
	# 滑条本身支持左右键微调。
	_bgm_slider.grab_focus()
	_play(&"SFX-UI-05")


func close() -> void:
	if not is_open():
		return
	_overlay.visible = false
	# 关门时补存一次：键盘用户是用方向键改滑条的，那不会触发 drag_ended，
	# 只靠松手落盘会把他们的改动丢掉。多存一次是幂等的，代价可以忽略。
	_save()
	_play(&"SFX-UI-06")
	# 先通知外面的层（比如暂停面板把它的 Overlay 重新显示出来），
	# 再还焦点：要还的那个按钮可能正在那一层里，那一层还隐着的话
	# grab_focus 会被系统直接忽略，玩家关掉设置就再也没有键盘焦点了。
	var back := _return_focus
	_return_focus = null
	closed.emit()
	if is_instance_valid(back):
		back.grab_focus()


func is_open() -> bool:
	return _overlay.visible


func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		# 没开就完全不碰 ESC，连 set_input_as_handled 都不做：
		# 否则主菜单按 ESC 想退出之类的行为会被这里悄悄吃掉。
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	close()
	# 吃掉这次 ESC。本节点是 Flow 的最后一个子节点，会先于暂停面板收到
	# _unhandled_input；这里置 handled 之后，暂停面板就不会再收到它，
	# 于是「设置开着时按 ESC」只关设置，不会顺手把游戏也恢复了。
	get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- 滑条


func _on_bgm_changed(value: float) -> void:
	# _syncing 期间忽略：那些调用来自 _sync_from_settings() 的赋值，
	# 值本来就是从 Settings 读出来的，再写回去既没用又多一次总线调用。
	if _syncing:
		return
	var s = _settings()
	if s == null:
		return
	var percent := int(value)
	s.set_bgm_percent(percent)
	_bgm_value.text = "%d%%" % percent


func _on_sfx_changed(value: float) -> void:
	if _syncing:
		return
	var s = _settings()
	if s == null:
		return
	var percent := int(value)
	s.set_sfx_percent(percent)
	_sfx_value.text = "%d%%" % percent


## 松手才写盘。drag_ended 的参数在这里用不上：
## 滑条值已经通过 value_changed 同步到 Settings 里了，这里只负责落盘。
func _on_bgm_drag_ended(_value_changed: bool) -> void:
	_save()


func _on_sfx_drag_ended(_value_changed: bool) -> void:
	_save()
	# 音效滑条松手播一条试听：玩家调的就是这个音量，松手立刻听到结果。
	# 素材缺失时 play() 返回 false 并静默，不需要额外判。
	_play(&"SFX-UI-01")


## 把 Settings 里的当前值画到滑条与数值上。打开面板时调一次，
## 保证「上次存的 65%」不会显示成滑条默认的 80%。
func _sync_from_settings() -> void:
	var s = _settings()
	if s == null:
		# Settings 节点缺失（Flow 挂载失败）时面板仍然能用，
		# 只是调音量不会生效也不会存——比整块面板打不开好。
		push_warning("SettingsPanel: 取不到 Settings 节点，音量调整不会生效")
		return
	_syncing = true
	var bgm: int = s.bgm_percent()
	var sfx: int = s.sfx_percent()
	_bgm_slider.value = bgm
	_sfx_slider.value = sfx
	_syncing = false
	_bgm_value.text = "%d%%" % bgm
	_sfx_value.text = "%d%%" % sfx


func _save() -> void:
	var s = _settings()
	if s == null:
		return
	s.save()


func _on_back_pressed() -> void:
	close()


# ---------------------------------------------------------------- 内部


## 取 Settings 数据节点。拿不到返回 null，调用方各自判空。
func _settings():
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("get_settings"):
		return null
	return flow.get_settings()


## 播一条界面音。拿不到音效层就静默——缺音效不该让设置面板失灵。
func _play(id: StringName) -> void:
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("get_audio_feedback"):
		return
	var fb = flow.get_audio_feedback()
	if fb != null:
		fb.play(id)


## 通用点击 / 悬停音。只接面板内部这几个控件，
## 不用 wire_buttons(self) 一把梭：那样会把滑条也接上悬停音，
## 而滑条是「按住的」控件，鼠标划过就响会显得很吵。
func _wire_ui_audio() -> void:
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("get_audio_feedback"):
		return
	var fb = flow.get_audio_feedback()
	if fb == null:
		return
	fb.wire_buttons(_back_button)
