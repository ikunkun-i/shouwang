extends Control
## 通关滚动字幕（电影谢幕式）：黑底白字自下往上滚，滚完图片全屏淡入，
## 最后给出「重新开始 / 退出游戏」两个出口。
##
## 为什么名单写在脚本里而不是读 json：它是固定在代码里的制作人员表，
## 一辈子改不了几次；放进数据文件反而多一层「文件丢了就白屏」的风险。
## 换行由 ENTRIES 的条目决定——策划要求一行一个人，所以这里不做自动折行，
## 每一条就是一个节点。
##
## 滚动速度按「每秒多少像素」算而不是按「几秒滚完」算：名单长短变了以后，
## 前者只是滚得久一点，后者会把字挤快，看起来像在赶人。

## 每秒上移多少像素。1280×720 下 60 左右是「能读完、又不拖沓」的节奏。
const SCROLL_SPEED := 64.0
## 第一行出现前、以及最后一行走完后的停顿，让画面不至于一上来就动。
const LEAD_IN := 1.1
## 文字全走完到图片开始淡入之间空多久。
const GAP_BEFORE_IMAGE := 0.9
## 图片淡入用多久。
const IMAGE_FADE := 1.1
## 底部按钮淡入用多久。
const BUTTON_FADE := 0.5

const ROLE_COLOR := Color(0.62, 0.66, 0.73, 1.0)
const NAME_COLOR := Color(0.96, 0.97, 1.0, 1.0)

## 名单。kind 三种：
##   title —— 单独一行的大字（校名、社团、作品名）
##   pair  —— 「职务 + 姓名」一行，职务灰、姓名白，靠右对齐成一列
##   gap   —— 纯空档，用来分段
const ENTRIES := [
	{"kind": "title", "text": "河南大学", "size": 44},
	{"kind": "title", "text": "青藤游戏开发社", "size": 30},
	{"kind": "gap", "size": 64},
	{"kind": "title", "text": "泥河奶龙王", "size": 36},
	{"kind": "gap", "size": 56},
	{"kind": "pair", "role": "策划", "name": "Crescent-Cat"},
	{"kind": "pair", "role": "策划", "name": "Candilian"},
	{"kind": "pair", "role": "音效", "name": "Candilian"},
	{"kind": "pair", "role": "美术", "name": "Jale"},
	{"kind": "pair", "role": "程序 P1", "name": "Siri"},
	{"kind": "pair", "role": "程序 P2", "name": "星辰"},
	{"kind": "pair", "role": "程序 P3", "name": "坤坤"},
	{"kind": "gap", "size": 96},
]

@onready var _lines: VBoxContainer = %Lines
@onready var _scroll_layer: Control = %ScrollLayer
@onready var _image: TextureRect = %Image
@onready var _bottom: VBoxContainer = %Bottom
@onready var _bottom_plate: TextureRect = %BottomPlate
@onready var _hint: Label = %Hint
@onready var _restart_button: Button = %RestartButton
@onready var _quit_button: Button = %QuitButton

## 文字总高（滚完的判据）。
var _content_h := 0.0
## 是否还在滚动。
var _scrolling := false
## 是否已经滚完、进入图片与按钮阶段。
var _done := false
## 开场停顿还剩多少秒。
var _lead_in_left := LEAD_IN

var _flow: Node = null


func _ready() -> void:
	_flow = get_node_or_null("/root/Flow")
	_build_lines()
	# 字幕阶段必须是纯黑底白字：结尾图先藏起来，等字滚完再淡入。
	_image.modulate = Color(1, 1, 1, 0)
	_bottom.modulate = Color(1, 1, 1, 0)
	_bottom_plate.modulate = Color(1, 1, 1, 0)
	_bottom.visible = false
	_bottom_plate.visible = false
	_restart_button.pressed.connect(_on_restart_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_wire_ui_audio()

	# 等一帧让 VBoxContainer 把每个 Label 的高度算出来，否则 size 还是 0，
	# 滚动起点会算错（第一段字会贴着屏幕顶部闪一下）。
	await get_tree().process_frame
	await get_tree().process_frame
	_content_h = _lines.size.y
	var vh := size.y if size.y > 0.0 else 720.0
	_lines.position = Vector2(0, vh)
	_scrolling = true


func _process(delta: float) -> void:
	if not _scrolling:
		return
	if _lead_in_left > 0.0:
		_lead_in_left -= delta
		return
	_lines.position.y -= SCROLL_SPEED * delta
	# 判据用「文字顶端已经高于 -总高」：底边完全离开屏幕才算滚完。
	if _lines.position.y <= -_content_h:
		_finish_scroll()


## 名单建节点。用 Label 而不是 RichTextLabel：这里不需要富文本，
## 而 RichTextLabel 的自动换行会在窄屏上把「程序 P1 / Siri」拆成两行。
func _build_lines() -> void:
	for entry in ENTRIES:
		var kind := String(entry.get("kind", "gap"))
		if kind == "gap":
			var spacer := Control.new()
			spacer.custom_minimum_size = Vector2(0, float(entry.get("size", 40)))
			spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_lines.add_child(spacer)
		elif kind == "title":
			var label := Label.new()
			label.text = String(entry.get("text", ""))
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.add_theme_font_size_override("font_size", int(entry.get("size", 32)))
			label.add_theme_color_override("font_color", NAME_COLOR)
			label.add_theme_constant_override("outline_size", 0)
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_lines.add_child(label)
		else:
			_lines.add_child(_make_pair(
				String(entry.get("role", "")), String(entry.get("name", ""))
			))


## 「职务 + 姓名」一行：左侧职务灰、右侧姓名白，中间用弹性空隙撑开，
## 这样整列在左、名字在右，视觉上是一条对齐的名单，而不是一堆散字。
func _make_pair(role: String, person: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var role_label := Label.new()
	role_label.text = role
	role_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	role_label.custom_minimum_size = Vector2(120, 0)
	role_label.add_theme_font_size_override("font_size", 24)
	role_label.add_theme_color_override("font_color", ROLE_COLOR)
	role_label.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var name_label := Label.new()
	name_label.text = person
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_label.custom_minimum_size = Vector2(200, 0)
	name_label.add_theme_font_size_override("font_size", 26)
	name_label.add_theme_color_override("font_color", NAME_COLOR)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE

	row.add_child(role_label)
	row.add_child(name_label)
	return row


## 滚完：停滚动、文字淡出、图片全屏淡入，最后露出两个按钮。
func _finish_scroll() -> void:
	if _done:
		return
	_done = true
	_scrolling = false

	var fade := create_tween()
	fade.tween_property(_lines, "modulate:a", 0.0, 0.6)
	# 图片晚一点起、慢一点到：先让最后一行彻底离开视线，再让画面亮起来。
	var image_tween := create_tween()
	image_tween.tween_interval(GAP_BEFORE_IMAGE)
	image_tween.tween_property(_image, "modulate:a", 1.0, IMAGE_FADE)
	image_tween.tween_callback(_show_buttons)

	# 图片从略大缩回原尺寸，像镜头轻轻推近再停住。
	_image.scale = Vector2(1.04, 1.04)
	var zoom := create_tween()
	zoom.tween_interval(GAP_BEFORE_IMAGE)
	zoom.tween_property(_image, "scale", Vector2.ONE, IMAGE_FADE + 0.6) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _show_buttons() -> void:
	_bottom.visible = true
	# 底部压一条半透明黑带：结尾那张图很亮，白字和按钮直接压上去会看不清。
	_bottom_plate.visible = true
	_hint.text = "按 Esc 或点按钮离开"
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(_bottom, "modulate:a", 1.0, BUTTON_FADE)
	tween.tween_property(_bottom_plate, "modulate:a", 1.0, BUTTON_FADE)
	# 给键盘玩家一个默认焦点：直接回车就能走。
	_restart_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if _done:
		return
	# 没滚完时允许跳过：demo 现场没人愿意等 30 秒，但要先进到图片阶段，
	# 不能直接跳走——结尾那张图是策划点名要的。
	if event is InputEventKey or event is InputEventMouseButton:
		_finish_scroll()
		accept_event()


func _on_restart_pressed() -> void:
	if _flow != null and _flow.has_method("start_new_run"):
		_flow.start_new_run()


func _on_quit_pressed() -> void:
	if _flow != null and _flow.has_method("quit_game"):
		_flow.quit_game()
	else:
		get_tree().quit()


## 按钮接悬停/点击音。拿不到音频层就算了，不能因为没声音就看不了字幕。
func _wire_ui_audio() -> void:
	if _flow == null or not _flow.has_method("get_audio_feedback"):
		return
	var fb = _flow.get_audio_feedback()
	if fb == null:
		return
	if fb.has_method("wire_buttons"):
		fb.wire_buttons(self)
