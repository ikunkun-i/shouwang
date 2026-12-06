extends CanvasLayer
## Formal skill input: P2 owns hand consumption/refund; P1 owns effects.
var battle: Node2D
var selected: StringName = &""
var column: VBoxContainer
var hint: Label
var signature := ""
func _ready() -> void:
	layer = 12
	column = VBoxContainer.new()
	column.position = Vector2(1100,100)
	column.custom_minimum_size = Vector2(172,0)
	add_child(column)
	hint = Label.new()
	hint.text = "技能牌：选牌后点地图"
	hint.add_theme_font_size_override("font_size",13)
	column.add_child(hint)
	_refresh()
func _process(_delta: float) -> void:
	if battle._finished: selected = &""
	_refresh()
func _refresh() -> void:
	var counts: Dictionary = {}
	for card in Cards.get_hand_view():
		if card.kind == "cell_skill": counts[card.id] = int(counts.get(card.id,0))+1
	var next := str(counts)+str(selected)
	if next == signature: return
	signature = next
	for child in column.get_children():
		if child != hint:
			column.remove_child(child)
			child.queue_free()
	for id in counts:
		var button := Button.new()
		button.text = ("▶ " if selected == StringName(id) else "")+Cards.get_display_name(id)+" ×"+str(counts[id])
		button.tooltip_text = String(Cards.get_card_view(id).get("desc",""))
		button.pressed.connect(_select.bind(StringName(id)))
		column.add_child(button)
	hint.visible = not counts.is_empty()
func _select(id: StringName) -> void:
	selected = &"" if selected == id else id
	battle._pending_tower = &""
	battle._clear_feedback_highlight()
func _unhandled_input(event: InputEvent) -> void:
	if selected == &"" or battle._finished: return
	if not event is InputEventMouseButton or not event.pressed: return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		selected = &""
		get_viewport().set_input_as_handled()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		var point: Vector2 = battle._mouse_logic_point(event)
		var cell := Vector2i((point/BattleTrack.CELL).round())
		Cards.request_cell_skill(selected,cell)
		selected = &""
		get_viewport().set_input_as_handled()
