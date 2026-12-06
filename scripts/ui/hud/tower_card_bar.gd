extends Control
## 战斗内左下角的塔牌栏：显示四种塔，点一张进入「准备建造」状态。
##
## 四条设计约束：
## 1. 塔的数据从 data/towers/towers.json 读，不写死在脚本里。
##    数值归 P2，写死一份就等于在两个地方各有一份造价，改一处必然对不上。
## 2. 能不能买得起，用 GameState.fee 判断；费用变了靠 SignalBus.fee_changed 刷新，
##    不在 _process 里轮询。
## 3. 「选中了哪种塔」这件事必须传出去，但 SignalBus 的信号里没有它，且已冻结。
##    所以这里发的是**本控件自己的信号**（只在本 UI 内部用），
##    由 P3 的战斗装配器 battle_runner.gd 连接（P1 从不读 selected_tower_id）。
## 4. 本局没解锁的塔显示商店解锁提示。unlocked_towers 只有 P2 能写，这里只读；
##    商店买到塔牌会解锁新塔型，靠 SignalBus.tower_unlocked 当场补牌。

## 玩家选中了一张塔牌。tower_id 是 towers.json 里的 id（"A"/"B"/"C"）。
## 只在本控件与 P1 的建造系统之间用，**没有**经过 SignalBus。
signal tower_card_selected(tower_id: StringName)

## 玩家取消了选择（再点一次同一张、或右键）。
signal tower_card_cleared()

## 玩家切换了「用塔牌免费建 / 花费用建」。card_id 非空 = 本次建造消耗这张牌。
## 装配器拿它去设置 _pending_card，玩家改主意时不用重新选一次塔。
signal build_mode_changed(use_card: bool, card_id: StringName)

const TOWERS_PATH := "res://data/towers/towers.json"

## 塔牌卡面（data/cards/cards.json 的 tower_cards）里 kind/card 之间的关系：
## 卡牌的 tower_type 是塔型（"A"/"B"/"C"），卡牌的 id 是 "tower_A"。两者不是一回事，
## 混用会让 consume_tower_card() 报「%s 不能建 %s 塔」。
const CARDS_PATH := "res://data/cards/cards.json"

## 塔型缩略图，与战场塔 CombatArt 复用同一套 art 目录；id 为 A/B/C/D。
const TOWER_ART_PATH := "res://scenes/battle/tower/art/tower_%s.png"

## 单张卡片的尺寸。1280 宽的基准下三张并排不挡中间战场。
const CARD_SIZE := Vector2(168, 96)

## 当前选中的塔 id，空表示没选。
var selected_tower_id: StringName = &""

## 玩家是否选择「有塔牌就用塔牌免费建」。默认开——塔牌不进费用体系，
## 攥着不打等于白买，默认该是替玩家省钱的那一边。
## 关掉之后走普通建造（扣费用），给「想留着牌、这关先花钱」的玩家一条路。
var use_card_when_available: bool = true

## tower_type -> Array[StringName]，手里每种塔型有几张牌、分别是哪几张。
## 每帧重算太浪费，改为在 card_added / card_removed / 选中变化时刷新。
var _hand: Dictionary = {}

## 从 JSON 读到的塔定义，按文件顺序。
var _towers: Array[Dictionary] = []
## tower_id -> Button，刷新买得起与否时要逐个改外观。
var _cards: Dictionary = {}

@onready var _cards_row: HBoxContainer = %CardsRow
@onready var _use_card_toggle: CheckButton = %UseCardToggle
@onready var _mode_label: Label = %ModeLabel


func _ready() -> void:
	_towers = _read_towers()

	if _towers.is_empty():
		# 读不到数据时不要留一个空栏假装正常：这多半是 JSON 被改坏了。
		push_error("TowerCardBar: %s 没读到任何塔，塔牌栏为空" % TOWERS_PATH)
		_use_card_toggle.visible = false
		_mode_label.visible = false
		return

	_build_unlocked_cards()
	_refresh_hand()

	# 余额变化就重刷「买得起/买不起」，因为费用是战斗内唯一会动的资源。
	SignalBus.fee_changed.connect(_on_fee_changed)
	# 商店买到塔牌 = 解锁该塔型，当场把卡补进来。
	SignalBus.tower_unlocked.connect(_on_tower_unlocked)
	SignalBus.station_started.connect(_on_station_started)
	# 手牌增减要重算「这张塔牌能不能免费建」。
	SignalBus.card_added.connect(_on_hand_changed)
	SignalBus.card_removed.connect(_on_card_removed)

	_use_card_toggle.button_pressed = use_card_when_available
	_use_card_toggle.toggled.connect(_on_use_card_toggled)
	_refresh_affordability(GameState.fee)
	_refresh_mode_row()


## 按本局已解锁的塔型铺卡。unlocked_towers 由 P2 的 Settlement.start_run 填入，
## 这里只读；没解锁的塔不该出现在栏里，否则玩家点得动一座买不了的塔。
func _build_unlocked_cards() -> void:
	# 固定四个入口；未解锁显式标注，避免玩家无法区分「未买到」与按钮丢失。
	for tower in _towers:
		var id := StringName(tower.get("id", ""))
		if _cards.has(id): continue
		var card := _make_card(tower)
		_cards_row.add_child(card)
		_cards[id] = card
	visible = not _cards.is_empty()


func _on_tower_unlocked(_tower_type: StringName) -> void:
	_refresh_hand()
	_refresh_affordability(GameState.fee)
	_refresh_mode_row()


func _on_station_started(_index: int) -> void:
	_refresh_hand()
	_refresh_affordability(GameState.fee)
	_refresh_mode_row()


# ---------------------------------------------------------------- 卡片


func _make_card(tower: Dictionary) -> Button:
	var id := StringName(tower.get("id", ""))
	var display_name := String(tower.get("name", "?"))
	var cost := int(tower.get("cost", 0))

	var card := Button.new()
	# 节点名用 PascalCase + id，方便按标识检索：TowerCardA / TowerCardB / TowerCardC。
	card.name = "TowerCard%s" % String(id)
	card.custom_minimum_size = CARD_SIZE
	# 卡片是可点的，保持默认 mouse_filter（STOP）；不改成 Ignore。
	card.toggle_mode = false
	card.tooltip_text = "%s（造价 %d）" % [display_name, cost]
	card.alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.text = ""
	card.add_theme_font_size_override("font_size", 12)
	card.pressed.connect(_on_card_pressed.bind(id))

	# 卡面内部布局：左侧塔型缩略图，右侧塔名 + 费用。
	# 子节点全部 Ignore 鼠标，点击仍落到 Button 上，避免挡住 pressed。
	var hbox := HBoxContainer.new()
	hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 4)
	card.add_child(hbox)

	var thumb := TextureRect.new()
	thumb.texture = load(TOWER_ART_PATH % String(id).to_lower())
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.custom_minimum_size = Vector2(48, 72)
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(thumb)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(col)

	var name_lbl := Label.new()
	name_lbl.text = "%s · %s" % [String(id), display_name]
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 12)
	name_lbl.clip_text = true
	name_lbl.max_lines_visible = 1
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(name_lbl)

	var cost_lbl := Label.new()
	cost_lbl.text = "◈ %d" % cost
	cost_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cost_lbl.add_theme_font_size_override("font_size", 12)
	cost_lbl.clip_text = true
	cost_lbl.max_lines_visible = 1
	cost_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(cost_lbl)

	var state_lbl := Label.new()
	state_lbl.name = "StateLabel"
	state_lbl.text = ""
	state_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	state_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	state_lbl.add_theme_font_size_override("font_size", 11)
	state_lbl.add_theme_color_override("font_color", Color(0.82, 0.86, 0.92, 1))
	state_lbl.clip_text = true
	state_lbl.max_lines_visible = 1
	state_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(state_lbl)
	card.set_meta(&"state_label", state_lbl)

	return card


func _on_card_pressed(tower_id: StringName) -> void:
	# 先判钱。钱不够时**不进入选中态**，只闪一条「费用不足」。
	#
	# 为什么不是在选中之后由 P1 拒绝：带着一个买不起的塔进建造模式，
	# P1 的 build_system 只按「格子是否可建」判断，会把格子判成合法并亮绿灯，
	# 玩家点下去才发现建不了——两处提示互相矛盾。
	# 所以这道坎必须卡在选中之前，而它不依赖 P1 任何东西，纯 P3 侧就能做完。
	#
	# 例外：手里正好有这张塔牌、且开关打开时，建造不花费用，
	# 这时余额不足根本不该拦——否则玩家明明有免费券却被告知「费用不足」。
	if not GameState.is_tower_unlocked(tower_id): return
	var card_id := card_id_for(tower_id)
	var will_be_free := use_card_when_available and card_id != &""
	if not will_be_free and GameState.fee < _cost_of(tower_id):
		_notify_insufficient(_cost_of(tower_id))
		return

	# 再点一次同一张 = 取消。不用 ESC：ESC 已经被暂停面板占了，
	# 两个地方同时抢 ui_cancel，结果取决于谁先收到，不可预测。
	if selected_tower_id == tower_id:
		selected_tower_id = &""
		_refresh_selection_visual()
		_refresh_mode_row()
		tower_card_cleared.emit()
		return

	selected_tower_id = tower_id
	_refresh_selection_visual()
	_refresh_mode_row()
	tower_card_selected.emit(tower_id)
	# 选中之后立刻把「这次用什么付」告诉装配器一次，
	# 免得玩家只切换了塔型而没动开关时，_pending_card 还停在上一次的牌上。
	_emit_mode()


## 切换「用塔牌免费建 / 花费用建」。切换本身不改选中状态，
## 玩家可能先选塔再想清楚这关要不要花牌。
func _on_use_card_toggled(on: bool) -> void:
	use_card_when_available = on
	# 关掉开关时如果当前塔型已经买不起了，要立刻给反馈——
	# 否则玩家看着绿框点下去才被告知没钱，和上面那道坎的初衷相反。
	if not on and selected_tower_id != &"" and GameState.fee < _cost_of(selected_tower_id):
		_notify_insufficient(_cost_of(selected_tower_id))
	_refresh_mode_row()
	_emit_mode()


func _emit_mode() -> void:
	# 关掉开关时把 card_id 传空，而不是「如果打开会用的那张」：
	# 这个信号的语义是「这次建造打算怎么付」，关掉就是不走牌，
	# 传一个非空的卡 id 只会让调用方多写一次判断，迟早有人漏。
	build_mode_changed.emit(
		use_card_when_available,
		card_id_for(selected_tower_id) if use_card_when_available else &"",
	)


## 当前该用哪张牌付。没有牌、或开关关着，返回空。
## 只在本 UI 内判断，真实能不能消耗由 P2 的 consume_tower_card() 说了算。
func card_id_for(tower_type: StringName) -> StringName:
	if tower_type == &"":
		return &""
	var ids: Array = _hand.get(tower_type, [])
	if ids.is_empty():
		return &""
	return StringName(ids[0])


## 手里每种塔型各几张牌。读 GameState.deck（唯一可写的入口在 P2），
## 再用 Cards 的卡面把「卡牌 id」映射回「塔型」——deck 里存的是 card id。
func _refresh_hand() -> void:
	_hand.clear()
	for card_id in GameState.deck:
		var view: Dictionary = Cards.get_card_view(card_id)
		if view.is_empty():
			continue
		if String(view.get("kind", "")) != "tower":
			continue
		# get_card_view() 不返回 tower_type，只能回原表里取。
		var card: Dictionary = Cards.get_card(card_id)
		var tower_type := StringName(card.get("tower_type", ""))
		if tower_type == &"":
			continue
		if not _hand.has(tower_type):
			_hand[tower_type] = []
		(_hand[tower_type] as Array).append(card_id)


func _on_hand_changed(_card_id: StringName) -> void:
	_refresh_hand()
	_refresh_selection_visual()
	_refresh_affordability(GameState.fee)
	_refresh_mode_row()


# card_removed 带 refund 参数，单独接一个，不然参数个数对不上会报错。
func _on_card_removed(_card_id: StringName, _refund: int) -> void:
	_on_hand_changed(_card_id)


## 刷新卡片底部那一行：显示「这张塔牌有没有牌、这次是免费还是花费用」。
## 为什么要有这一行：玩家分不清「我现在点下去是扣钱还是扣牌」，
## 只看卡片本身是看不出来的——同一张卡两种付法外观一样。
func _refresh_mode_row() -> void:
	var count_total := 0
	for ids in _hand.values():
		count_total += (ids as Array).size()

	if count_total <= 0:
		# 一张塔牌都没有：开关没有意义，藏起来比留一个永远无效的勾选框好。
		_use_card_toggle.visible = false
		_mode_label.text = "手里没有塔牌 · 建造扣费用"
		return

	_use_card_toggle.visible = true
	if selected_tower_id == &"":
		_mode_label.text = "手里有 %d 张塔牌 · 选中一座塔后生效" % count_total
		return

	var card_id := card_id_for(selected_tower_id)
	if not use_card_when_available:
		_mode_label.text = "本次建造将扣费用 %d" % _cost_of(selected_tower_id)
	elif card_id != &"":
		_mode_label.text = "本次建造消耗塔牌 %s，不扣费用" % String(card_id)
	else:
		# 手里有牌但没有这一种的牌：说清是「缺这种」，不是「开关没生效」。
		_mode_label.text = "手里没有 %s 型塔牌 · 本次扣费用 %d" % [
			String(selected_tower_id), _cost_of(selected_tower_id),
		]


## 弹「费用不足」。走的是建造反馈层，和 P1 扣费失败时弹的是同一个控件、同一句文案，
## 玩家不会看到两种说法。
func _notify_insufficient(required: int) -> void:
	# 费用不足音（清单 SFX-ECO-04，清单里明说「塔牌被点的拦截音」正是这一处）。
	# 注意顺序：先出声再一次，再出文字提示。玩家听到的必须和看到的同步，
	# 反过来（先出提示后出声）会有明显的错位感。
	var fb = Flow.get_audio_feedback()
	if fb != null:
		fb.play(&"SFX-ECO-04")
	var feedback = Flow.get_build_feedback()
	if feedback == null:
		# 反馈层没起来时不要静默：否则玩家点了卡什么都不发生，看起来像游戏卡了。
		# 声音已经响过了，所以这里的 warning 是「没文字提示」而不是「没反馈」。
		push_warning("TowerCardBar: 建造反馈层不可用，费用不足的文字提示未能显示")
		return
	feedback.flash_insufficient_fee(required, GameState.fee)


## 查某座塔的造价。造价来自 towers.json（归 P2），这里只查不算。
func _cost_of(tower_id: StringName) -> int:
	for tower in _towers:
		if StringName(tower.get("id", "")) == tower_id:
			return int(tower.get("cost", 0))
	return 0


# ---------------------------------------------------------------- 刷新


func _refresh_selection_visual() -> void:
	for id in _cards:
		var card: Button = _cards[id]
		# 选中的那张加一圈亮边；没选中的保持默认外观。
		card.modulate = Color(1, 1, 1, 1) if id == selected_tower_id else Color(0.82, 0.84, 0.87, 1)


func _refresh_affordability(fee: int) -> void:
	for tower in _towers:
		var id := StringName(tower.get("id", ""))
		if not _cards.has(id):
			continue
		var card: Button = _cards[id]
		var cost := int(tower.get("cost", 0))
		var unlocked := GameState.is_tower_unlocked(id)
		card.disabled = not unlocked
		var state_lbl := card.get_meta(&"state_label") as Label
		if not unlocked:
			if state_lbl != null: state_lbl.text = "商店解锁"
			card.tooltip_text = "在关间商店购买该塔牌后解锁"
			card.self_modulate = Color(0.6,0.6,0.65)
			continue
		var ticket := use_card_when_available and card_id_for(id) != &""
		if state_lbl != null:
			state_lbl.text = "塔牌免费 ×%d" % (_hand.get(id, []) as Array).size() if ticket else "费用 %d" % cost
		# 有塔牌且开关打开时，这张卡这一局**不需要费用**就能建——
		# 此时还按 fee < cost 压暗，就是在骗玩家「买不起」。
		var affordable := ticket or fee >= cost
		# 买不起时压暗，但**不禁用按钮**：点了要能给出「费用不足」的反馈，
		# 禁用按钮则连点击事件都没有，玩家只会觉得点了没反应。
		card.self_modulate = Color(1, 1, 1, 1) if affordable else Color(0.55, 0.55, 0.6, 1)
		# 费用不够时把差价写进 tooltip，玩家不用自己减。
		# 有免费券时写清是「用牌」，不然玩家会疑惑为什么这张没被压暗。
		if ticket:
			card.tooltip_text = "%s（有塔牌：本次免费建造，不扣费用）" % String(tower.get("name", "?"))
		elif affordable:
			card.tooltip_text = "%s（造价 %d）" % [String(tower.get("name", "?")), cost]
		else:
			card.tooltip_text = "%s（造价 %d，还差 %d）" % [
				String(tower.get("name", "?")), cost, cost - fee,
			]


func _on_fee_changed(value: int) -> void:
	_refresh_affordability(value)


# ---------------------------------------------------------------- 读配置


func _read_towers() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not FileAccess.file_exists(TOWERS_PATH):
		return result
	var f := FileAccess.open(TOWERS_PATH, FileAccess.READ)
	if f == null:
		push_error("TowerCardBar: 打不开 %s，错误码 %d" % [TOWERS_PATH, FileAccess.get_open_error()])
		return result
	var text := f.get_as_text()
	f.close()

	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("TowerCardBar: %s 不是合法 JSON 对象" % TOWERS_PATH)
		return result
	var raw: Variant = (data as Dictionary).get("towers")
	if typeof(raw) != TYPE_ARRAY:
		push_error("TowerCardBar: %s 缺少 towers 数组" % TOWERS_PATH)
		return result

	for item in (raw as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var d := item as Dictionary
		# id / name / cost 三个字段缺一个就没法显示，直接跳过并报出来，
		# 不要让界面出现一个写着 "?" 的空卡。
		if not (d.has("id") and d.has("name") and d.has("cost")):
			push_error("TowerCardBar: towers.json 里有一条缺 id/name/cost，已跳过：%s" % str(d))
			continue
		result.append(d)
	return result

