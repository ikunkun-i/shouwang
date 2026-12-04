extends Control
## 起始牌组选择界面（可选：最后一项是「跳过」）。
##
## 数据来源只有一个：Cards.get_start_deck_options()（P2，autoload 名 Cards）。
## 界面不读 data/start_decks/index.json、不判断哪套牌更强、也不自己拼「跳过」那一项——
## P2 保证「最后一项固定是跳过」，照数组顺序画即可。
##
## 选中之后交给谁：只喊 Flow.start_run(deck_id)。
## 清局 + 装配牌组是 Settlement.start_run 的事（P2 的写权限），本界面不碰 GameState。

## 标题下那行小字：告诉玩家这是整局的第几步。
## 这是纯界面文案（P3 自己的），不来自 P2 的配置；
## 一局的步骤按主线数：选牌组 → 战斗 → 结算 → 商店，共 4 步。
const STEP_HINT := "第 1 步 / 共 4 步"

@onready var _cards_row: HBoxContainer = %CardsRow
@onready var _detail_label: Label = %DetailLabel
@onready var _confirm_button: Button = %ConfirmButton
@onready var _back_button: Button = %BackButton
@onready var _empty_label: Label = %EmptyLabel
@onready var _step_hint: Label = %StepHint

## 当前选中的牌组 id。空 StringName 是合法值——它就是「跳过」那一项。
var _selected_id: StringName = &""
var _selected_name: String = ""
## 卡面节点，按键与选项顺序一致，用于切选中态和抢焦点。
var _cards: Array[DeckCard] = []


func _ready() -> void:
	_step_hint.text = STEP_HINT
	_confirm_button.pressed.connect(_on_confirm_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_build_cards()
	_wire_ui_audio()


## 选牌组界面的 UI 音（清单 2.5 节）：
## 选项切换用 SFX-UI-07，确认开服用 SFX-UI-08，返回用 SFX-UI-04。
## 四张卡是按 Cards.get_start_deck_options() 动态建的，所以接线放在建卡之后。
func _wire_ui_audio() -> void:
	var fb = Flow.get_audio_feedback()
	if fb == null:
		return
	# 「确认开局」是决定性动作，用更重的一条，跳过通用点击音。
	_confirm_button.set_meta(&"_audio_skip_click", true)
	_confirm_button.pressed.connect(func() -> void: fb.play_confirm())
	# 「返回」是下沉音，与通用点击区分。
	_back_button.set_meta(&"_audio_skip_click", true)
	_back_button.pressed.connect(func() -> void: fb.play(&"SFX-UI-04"))
	# 卡片自己的选中音在 _on_card_chosen 里播（那里才知道是不是「换了」一张），
	# 所以这里给整棵树接上通用点击音，卡片内的 PickButton 只响通用那一下。
	fb.wire_buttons(self)


## 拉选项、建卡。缺 Cards 或选项为空时不留一个死界面，直接说明原因。
func _build_cards() -> void:
	var options: Array = []
	# 用 Object.has_method 探一下：Cards 可能是 P2 分支还没合并时的空壳，
	# 直接写 Cards.get_start_deck_options() 会在那种情况下直接编译/运行中断。
	if Cards != null and Cards.has_method("get_start_deck_options"):
		options = Cards.get_start_deck_options()

	if options.is_empty():
		push_error("DeckSelect: Cards.get_start_deck_options() 没有返回任何选项，界面无法开工")
		_empty_label.visible = true
		_empty_label.text = "牌组数据未就绪\n请确认 Cards.get_start_deck_options() 能返回选项"
		_confirm_button.disabled = true
		_detail_label.text = ""
		return

	_empty_label.visible = false
	for option in options:
		if typeof(option) != TYPE_DICTIONARY:
			continue
		var scene := load("res://scenes/boot/deck_card.tscn") as PackedScene
		if scene == null:
			push_error("DeckSelect: 卡面场景 res://scenes/boot/deck_card.tscn 加载失败")
			return
		var card := scene.instantiate() as DeckCard
		_cards_row.add_child(card)
		card.setup(option)
		card.chosen.connect(_on_card_chosen)
		_cards.append(card)

	# 默认选中第一项，让「确认」一开始就有意义；玩家不改也能直接开局。
	if not _cards.is_empty():
		_apply_selection(_cards[0])
		_cards[0].grab_card_focus()


## 选中互斥：把除目标外全部置为未选中。
## 用一次遍历而不是记「上一个是谁」，少一个可能对不上的状态。
func _apply_selection(target: DeckCard) -> void:
	_selected_id = target.get_deck_id()
	_selected_name = target.get_title()
	for card in _cards:
		card.set_selected(card == target)
	_update_detail()


## 详情栏说清「这一选意味着什么」。特别点明跳过的后果，避免玩家以为跳过=白送一套。
func _update_detail() -> void:
	if _selected_name.is_empty():
		_detail_label.text = ""
		return
	if _selected_id == &"":
		_detail_label.text = "已选：跳过 · 本局只带一种基础塔开局，不带任何技能牌"
	else:
		_detail_label.text = "已选：%s" % _selected_name


func _on_card_chosen(_deck_id: StringName) -> void:
	# 信号只带 id，这里按 id 找回是哪张卡（同一 id 不会重复出现，直接找第一个即可）。
	for card in _cards:
		if card.get_deck_id() == _deck_id:
			# 只在「换了一张」时响选中音（清单 SFX-UI-07）。
			# 重复点同一张不该再响——那会让玩家以为自己选了什么新的。
			if _selected_id != _deck_id or _selected_name != card.get_title():
				_play_select_sound()
			_apply_selection(card)
			break


func _play_select_sound() -> void:
	var fb = Flow.get_audio_feedback()
	if fb != null:
		fb.play_select()


func _on_confirm_pressed() -> void:
	# 只喊一句 Flow.start_run(deck_id)，其余都在流程层：
	#   Flow.start_run → Settlement.start_run（清局 + 装配牌组 + 发 run_started）→ 进战斗
	# 界面不自己调 Settlement、也不自己 change_scene，否则「开局做了什么」
	# 就有了两个版本，将来加一步（比如播个开场）得改两处。
	Flow.start_run(_selected_id)


func _on_back_pressed() -> void:
	Flow.go_to_main_menu()
