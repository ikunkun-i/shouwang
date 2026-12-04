class_name DeckCard
extends PanelContainer
## 起始牌组卡片：选牌组界面里的一张。
##
## 只负责「画一张卡」和「我被点了一下」，不做任何选择逻辑——
## 选中互斥、确认开局都在 deck_select.gd 里。卡片自己不知道旁边还有没有别人，
## 这样以后要加「推荐」角标之类的展示，也不用碰选择流程。

## 被点了一下。deck_id 是牌组 id（「跳过」那一项是空 StringName，这是 P2 的约定）。
signal chosen(deck_id: StringName)

## 未选中 / 选中两套配色。用换 stylebox 而不是 modulate 压暗整张卡：
## 压暗会把文字一起弄灰，四张卡一起看反而分不清哪张是选中的。
const BG_NORMAL := Color(0.085, 0.092, 0.110, 1.0)
const BG_SELECTED := Color(0.125, 0.130, 0.150, 1.0)
const BORDER_NORMAL := Color(0.28, 0.31, 0.36, 1.0)
const BORDER_SELECTED := Color(0.91, 0.78, 0.45, 1.0)  # 暖金色，和冷灰底拉开

@onready var _name_label: Label = %NameLabel
@onready var _desc_label: Label = %DescLabel
@onready var _cards_label: Label = %CardsLabel
@onready var _hint_label: Label = %HintLabel
@onready var _pick_button: Button = %PickButton

var _deck_id: StringName = &""
var _title: String = ""


func _ready() -> void:
	# 整张卡可点：PickButton 铺满卡片、什么都不画；
	# 键盘和手柄的焦点也落在它身上，不用为「键盘能不能选」再写一套。
	_pick_button.pressed.connect(_on_pick_pressed)
	set_selected(false)


## 填一张卡。option 直接是 Cards.get_start_deck_options() 的一项，
## 字段为 {id, name, desc, cards, card_names, is_skip}。
## 界面不解析 cards.json、也不自己算「这套牌强不强」——那些都是 P2 的事。
func setup(option: Dictionary) -> void:
	_deck_id = StringName(String(option.get("id", "")))
	var is_skip := bool(option.get("is_skip", false))
	_title = String(option.get("name", "未命名"))
	_name_label.text = _title
	_desc_label.text = String(option.get("desc", ""))

	var names: Array = option.get("card_names", [])
	if names.is_empty():
		_cards_label.text = "（不带任何卡牌）"
	else:
		var lines := PackedStringArray()
		for card_name in names:
			lines.append("· %s" % String(card_name))
		_cards_label.text = "\n".join(lines)

	# 「跳过」不是一套牌，别让玩家以为它是第四套；用 hint 行说清它给什么。
	if is_skip:
		_hint_label.text = "跳过选择 · 只带基础塔开局"
	else:
		_hint_label.text = "共 %d 张牌" % names.size()


func get_deck_id() -> StringName:
	return _deck_id


func get_title() -> String:
	return _title


## 选中态只有边框和底色两处变化，字号字色都不动，扫一眼就知道选了哪张。
func set_selected(on: bool) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = BG_SELECTED if on else BG_NORMAL
	style.border_color = BORDER_SELECTED if on else BORDER_NORMAL
	style.set_border_width_all(2 if on else 1)
	style.set_corner_radius_all(4)
	# 内容边距交给内部的 MarginContainer：这里再留一份，两处边距会叠起来。
	style.set_content_margin_all(0.0)
	add_theme_stylebox_override("panel", style)


func grab_card_focus() -> void:
	_pick_button.grab_focus()


func _on_pick_pressed() -> void:
	chosen.emit(_deck_id)
