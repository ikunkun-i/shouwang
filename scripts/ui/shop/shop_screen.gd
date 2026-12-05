extends Control
## 商店界面（scenes/shop/shop.tscn）。Flow 切到 Screen.SHOP 时加载本场景。
##
## 本文件只做三件事：把 P2 算好的数据画到屏幕上、把玩家点的地方转成 Shop.xxx() 调用、
## 出错时给玩家一句人话。**不判断价格、不判断买不买得起、不加减代币**——
## 那些全部由 scripts/economy/shop.gd 负责（那边文件头写着「只碰 GameState.tokens，
## 一行都不碰 fee」，代币的唯一写入者就是它）。
##
## 为什么开商店要由本场景 _ready 调 Shop.open_shop()：
## shop.gd:27 的注释写明「由商店场景的 _ready 调用（P3 的 scenes/shop/shop.tscn）」。
## 陈列是每次进来重新生成的，所以要「进商店」这一刻才生成，不能在 Flow 里提前生好。
##
## 数据来源只有两个：
##   Shop.get_panel_state()  —— 一次拿全（陈列 / 升级 / 可出售 / 重置价 / 代币）
##   SignalBus               —— shop_offer_changed / tokens_changed 触发重画
## 不在 _process 里轮询，也不自己缓存一份数值：缓存迟早和 P2 的账不一样。

## 陈列区卡面。与出售/升级行不同，它长得像一张牌，所以用 shop_card。
const CARD_SCENE := "res://scenes/ui/shop/shop_card.tscn"
## 升级与出售共用的「一行」控件。
const ROW_SCENE := "res://scenes/ui/shop/shop_row.tscn"

## 提示条停留时长（秒）。和 build_feedback.gd 的 FLASH_SECONDS 保持同一节奏，
## 两个界面里的提示消失速度不一致会显得一个是 bug。
const TOAST_SECONDS := 1.6

## 提示条颜色：失败用暖红，成功/中性用暖黄。
const TOAST_ERROR := Color(0.94, 0.62, 0.55, 1.0)
const TOAST_INFO := Color(0.98, 0.86, 0.55, 1.0)

@onready var _station_label: Label = %StationLabel
@onready var _tokens_label: Label = %TokensLabel
@onready var _cards_row: HBoxContainer = %CardsRow
@onready var _offers_empty: Label = %OffersEmpty
@onready var _upgrades_list: VBoxContainer = %UpgradesList
@onready var _sell_list: VBoxContainer = %SellList
@onready var _sell_empty: Label = %SellEmpty
@onready var _reroll_button: Button = %RerollButton
@onready var _challenge_button: Button = %ChallengeButton
@onready var _leave_button: Button = %LeaveButton
@onready var _toast: Label = %Toast

@onready var _confirm_layer: Control = %ConfirmLayer
@onready var _confirm_title: Label = %ConfirmTitle
@onready var _confirm_text: Label = %ConfirmText
@onready var _confirm_yes: Button = %ConfirmYes
@onready var _confirm_no: Button = %ConfirmNo

@onready var _challenge_layer: Control = %ChallengeLayer
@onready var _challenge_title: Label = %ChallengeTitle
@onready var _challenge_text: Label = %ChallengeText
@onready var _challenge_close: Button = %ChallengeClose

## 最近一次刷新拿到的陈列数据。买的时候要按 card_id 反查它的 kind，
## 决定调 buy_tower_card 还是 buy_skill_card（两者在 P2 里是不同入口，
## 虽然都转发到 _buy_offer，但走对入口将来 P2 分叉了也不用改这里）。
var _offers: Array = []

## 提示条动画。每次弹新提示先 kill 旧的，否则连点时几条 Tween 互相打架，透明度会乱。
var _toast_tween: Tween = null

## 已经关过店没有。防「点两下离开」把 close_shop() 叫两次
## （P2 里有 `if not _is_open: return` 保护，但按钮也别让玩家按得着）。
var _leaving := false


func _ready() -> void:
	# 只有真的没开过才开：open_shop() 会重新生成陈列，
	# 重进场景时再调一次会把已经卖掉的牌子重新摆回来。
	if _shop_api_ready() and not bool(Shop.call("is_open")):
		Shop.call("open_shop", GameState.station_index)
	elif not _shop_api_ready():
		push_error("ShopScreen: Shop 的 get_panel_state/is_open 不可用，商店无法工作")

	# 数据变了就重画。三处都会变：
	#   shop_offer_changed —— 买了牌 / 重置了陈列
	#   tokens_changed     —— 花掉或拿回代币（价格的可买状态要跟着变）
	# 只订这两条，不去订 purchase_failed 改数据——它只负责提示（见下面）。
	if _shop_api_ready():
		SignalBus.shop_offer_changed.connect(_on_shop_offer_changed)
	SignalBus.tokens_changed.connect(_on_tokens_changed)
	SignalBus.purchase_failed.connect(_on_purchase_failed)

	_reroll_button.pressed.connect(_on_reroll_pressed)
	_challenge_button.pressed.connect(_on_challenge_pressed)
	_leave_button.pressed.connect(_on_leave_pressed)
	_confirm_yes.pressed.connect(_on_confirm_yes_pressed)
	_confirm_no.pressed.connect(_on_confirm_no_pressed)
	_challenge_close.pressed.connect(_on_challenge_close_pressed)
	_confirm_layer.hide()
	_challenge_layer.hide()
	_toast.modulate = Color(1, 1, 1, 0)

	_refresh()
	_wire_ui_audio()
	# 焦点默认给第一张可买的牌：键盘/手柄玩家进来就能直接操作，
	# 不用先猜「现在焦点在哪」。给不出时退回「离开商店」，不至于焦点悬空。
	if not _focus_first_actionable():
		_leave_button.grab_focus()


## P2 的商店接口在不在。用运行期探测而不是直接调用：
## Shop 是 autoload（已知类型），直接写 Shop.get_panel_state() 时若那边还没有这个方法，
## 整个脚本会编译不过——一个 P2 接口缺失不该让 P3 的界面文件连加载都失败。
func _shop_api_ready() -> bool:
	return Shop != null and Shop.has_method("get_panel_state") and Shop.has_method("is_open")


# ============================================================
# 刷新
# ============================================================

func _refresh() -> void:
	if not _shop_api_ready():
		_show_toast("商店数据不可用（P2 的 Shop 未就位）", TOAST_ERROR)
		return
	# 重画会释放旧的卡与行，焦点随之丢失。先记下「原来焦点在哪个东西上」，
	# 重画完再放回去——否则每买一张牌焦点都跳回第一个按钮，键盘玩家要重新数格子。
	var focus_key := _capture_focus_key()

	var state: Dictionary = Shop.call("get_panel_state")
	_fill_header(state)
	_rebuild_cards(state.get("offers", []))
	_rebuild_upgrades(state.get("upgrades", []))
	_rebuild_sell_list(state.get("sellable", []))
	_fill_footer(state)
	_restore_focus(focus_key)


func _fill_header(state: Dictionary) -> void:
	# 站号只在显示层 +1：GameState.station_index 从 0 起，玩家看到的从 1 起。
	# 这和 result_panel.gd / pre_battle_panel.gd 是同一个换算，三处口径必须一致。
	var index := int(state.get("station_index", GameState.station_index))
	var total := GameState.total_stations
	if total > 0:
		_station_label.text = "第 %d / %d 站" % [index + 1, total]
	else:
		_station_label.text = "第 %d 站" % (index + 1)
	_tokens_label.text = "代币 ◈ %d" % int(state.get("tokens", GameState.tokens))


func _rebuild_cards(offers: Array) -> void:
	_offers = offers
	for child in _cards_row.get_children():
		child.queue_free()
	_offers_empty.visible = offers.is_empty()
	if offers.is_empty():
		# 空陈列是可能的：三个塔型全解锁、技能牌池又刚好取空。
		# 这时候给一句话，而不是留一片空白让玩家以为界面坏了。
		_offers_empty.text = "本关没有可买的牌（塔型已全部解锁）"
		return
	for offer in offers:
		var card := load(CARD_SCENE).instantiate() as PanelContainer
		_cards_row.add_child(card)
		var card_id := StringName(String(offer.get("card_id", "")))
		var sold := bool(offer.get("sold", false))
		var affordable := bool(offer.get("affordable", false))
		# 副标题是玩家判断「买不买」的唯一依据，不能空着。
		# 但 cards.json 里六张技能牌都没有 desc 字段（只有塔牌写了），
		# 所以这里做一层显示兜底，而不是去改 P2 的数据文件。
		card.call("setup",
			String(offer.get("name", "未知")),
			_subtitle_of(offer),
			int(offer.get("price", 0)),
			affordable,
		)
		card.call("set_card_id", card_id)
		# 三态映射：已售出 > 买不起 > 可买。
		# 「买不起」不设成 disabled——禁用后点都没有点击事件，
		# 玩家会以为界面卡了；现在点了会有 purchase_failed 给出「代币不足」。
		if sold:
			card.call("set_state", "sold")
		elif affordable:
			card.call("set_state", "buy")
		else:
			card.call("set_state", "short")
		card.set_meta(&"_focus_key", "offer:%s" % card_id)
		card.connect("buy_pressed", _on_card_buy_pressed)


## 陈列卡的副标题。三档兜底：
##   1. P2 的 desc（塔牌有，六张技能牌目前没有）
##   2. 按技能牌 id 现写一句（仅显示层，不改 data/cards/cards.json——数值与文案归 P2）
##   3. 都查不到时给「技能牌」这个类别名，绝不把价格上面留一片空
## 第 2 档的文本一旦 P2 补上 desc 就会自动失效（第 1 档优先），所以补数据后不用回来删这里。
const SKILL_FALLBACK_DESC := {
	&"skill_attack_up": "目标塔攻击力提升，持续一轮",
	&"skill_range_up": "目标塔攻击范围扩大，持续一轮",
	&"skill_berserk": "目标塔攻击间隔减半，持续一轮",
	&"skill_repair": "目标塔持续回血，回满或到时停止",
	&"skill_freeze": "拖到地块上，经过的敌人减速",
	&"skill_poison": "拖到地块上，范围内的敌人持续掉血",
}


func _subtitle_of(offer: Dictionary) -> String:
	var desc := String(offer.get("desc", ""))
	if not desc.is_empty():
		return desc
	var card_id := StringName(String(offer.get("card_id", "")))
	if SKILL_FALLBACK_DESC.has(card_id):
		return String(SKILL_FALLBACK_DESC[card_id])
	# kind 是 P2 的字段（tower_skill / cell_skill），只用来分类显示，不做判断。
	var kind := String(offer.get("kind", ""))
	if kind == "tower_skill":
		return "塔技能牌：拖到一座塔上使用"
	if kind == "cell_skill":
		return "地块技能牌：拖到地面上使用"
	return ""


func _rebuild_upgrades(upgrades: Array) -> void:
	for child in _upgrades_list.get_children():
		child.queue_free()
	if upgrades.is_empty():
		var hint := Label.new()
		hint.text = "本关没有升级服务"
		hint.add_theme_color_override("font_color", Color(0.66, 0.70, 0.76, 1))
		_upgrades_list.add_child(hint)
		return
	for view in upgrades:
		var upgrade_id := StringName(String(view.get("id", "")))
		var maxed := bool(view.get("maxed", false))
		var current := int(view.get("current_tier", 0))
		var max_tier := int(view.get("max_tier", 0))
		var row := load(ROW_SCENE).instantiate() as PanelContainer
		_upgrades_list.add_child(row)
		# 标题带档位：「火力强化　1 / 2 档」。玩家最想知道的是「我现在几档、还能不能再升」，
		# 光看「火力强化」+一个价格是判断不出来的。
		row.call("setup",
			"%s　%d / %d 档" % [String(view.get("name", "升级")), current, max_tier],
			String(view.get("next_desc", "")),
			-1 if maxed else int(view.get("next_price", 0)),
			bool(view.get("affordable", false)),
			"已满级" if maxed else "升级",
			not maxed,
		)
		row.call("set_row_id", upgrade_id)
		row.set_meta(&"_focus_key", "upgrade:%s" % upgrade_id)
		row.connect("action_pressed", _on_upgrade_pressed)


func _rebuild_sell_list(sellable: Array) -> void:
	for child in _sell_list.get_children():
		child.queue_free()
	_sell_empty.visible = sellable.is_empty()
	if sellable.is_empty():
		_sell_empty.text = "牌组里没有可出售的技能牌"
		return
	for view in sellable:
		var card_id := StringName(String(view.get("card_id", "")))
		var refund := int(view.get("refund", 0))
		var row := load(ROW_SCENE).instantiate() as PanelContainer
		_sell_list.add_child(row)
		# 价格位留空（price = -1）：出售行的数字是「能拿回多少」，
		# 摆在价格位上会被读成「要花多少」——同一个位置两种含义，玩家必错。
		# 所以把返还额写进按钮文字里，一眼就知道点了会得到多少。
		var card_view: Dictionary = view.get("card", {})
		row.call("setup",
			String(view.get("name", "未知")),
			String(card_view.get("desc", "")),
			-1,
			true,
			"出售 ◈%d" % refund,
			true,
		)
		row.call("set_row_id", card_id)
		row.set_meta(&"_focus_key", "sell:%s" % card_id)
		row.connect("action_pressed", _on_sell_pressed)


func _fill_footer(state: Dictionary) -> void:
	var cost := int(state.get("reroll_cost", 0))
	var can_reroll := bool(state.get("can_reroll", false))
	# 降级开关归 P2：data/shop/shop.json 的 features 段。
	# get_panel_state() 已经把 challenge_enabled / reroll_enabled 算好一起返回，
	# 这里只管照办——界面自己再读一遍 JSON 会和 P2 的默认值打架。
	# 缺键时按「允许」处理，因为老版本的 get_panel_state() 没有这两个键，
	# 那种情况下隐藏入口会让商店少一半功能，比多显示一个入口更糟。
	var reroll_on := bool(state.get("reroll_enabled", true))
	var challenge_on := bool(state.get("challenge_enabled", true))

	# 按钮上直接写价格：玩家要先知道要花多少才决定按不按。
	# 买不起时不禁用（同卡面的理由），点了会走 purchase_failed 给提示。
	_reroll_button.visible = reroll_on
	_reroll_button.text = "重置陈列 ◈%d" % cost
	_reroll_button.disabled = _leaving
	# 涨价曲线会让「现在买不起」变成常态，用颜色提示能省掉一次点击。
	_reroll_button.modulate = Color(1, 1, 1, 1) if can_reroll else Color(0.72, 0.72, 0.76, 1)

	_challenge_button.visible = challenge_on
	_challenge_button.disabled = _leaving

	_leave_button.disabled = _leaving


# ============================================================
# 玩家操作 → P2 的调用
# ============================================================

func _on_card_buy_pressed(card_id: StringName) -> void:
	if not _shop_api_ready():
		return
	var kind := _kind_of_offer(card_id)
	# 按 kind 走对应入口。两者目前都转发到 _buy_offer，但 P2 将来若要
	# 「塔牌和技能牌走不同规则」，这行就是唯一要动的地方。
	if kind == "tower":
		Shop.call("buy_tower_card", card_id)
	else:
		Shop.call("buy_skill_card", card_id)
	# 成功时 P2 会发 shop_offer_changed + tokens_changed，刷新由信号触发，
	# 这里不再手动 _refresh()：手动刷新叠上信号刷新会重画两次，
	# 玩家鼠标停在卡上时会看到卡闪一下。


func _on_upgrade_pressed(upgrade_id: StringName) -> void:
	if not _shop_api_ready():
		return
	Shop.call("buy_upgrade", upgrade_id)
	# buy_upgrade 成功时不发 shop_offer_changed（只发 upgrade_purchased），
	# 所以这里要自己刷一次，否则档位和价格不会变。
	_refresh()


func _on_sell_pressed(card_id: StringName) -> void:
	if not _shop_api_ready():
		return
	Shop.call("sell_card", card_id)
	# sell_card 发 tokens_changed（会触发一次刷新），但可出售列表本身也变了，
	# shop_offer_changed 不发。单独刷一次保证列表跟着少一张。
	_refresh()


func _on_reroll_pressed() -> void:
	if not _shop_api_ready():
		return
	# 不在这里预先判「代币够不够」：判断归 P2（它还要看 max_rerolls）。
	# 界面提前判一次，两处规则迟早不一致，而且提示文案会变成两套。
	if bool(Shop.call("reroll")):
		_show_toast("陈列已重置", TOAST_INFO)
	# 失败时 P2 会发 purchase_failed，提示由 _on_purchase_failed 统一给。


func _on_leave_pressed() -> void:
	# 离开商店 = 进下一关，是不可逆的一大步（会把关号 +1）。
	# 所以先确认：误触一下整关就过去了，代价比退出游戏还大。
	_confirm_title.text = "离开商店？"
	_confirm_text.text = "离开后进入下一关，本关的商店不会再打开。"
	_confirm_layer.show()
	_confirm_no.grab_focus()


func _on_confirm_yes_pressed() -> void:
	_confirm_layer.hide()
	if _leaving or not _shop_api_ready():
		return
	_leaving = true
	# 关店后流程由 Flow 接管：它订了 shop_closed，会 goto(BATTLE)；
	# 关号 +1 是 Settlement 在同一信号里做的（advance_to_next_station）。
	# 这里只喊 close_shop()，绝不能再自己改 station_index——那会双推跳关。
	Shop.call("close_shop")


func _on_confirm_no_pressed() -> void:
	_confirm_layer.hide()
	_leave_button.grab_focus()


func _on_challenge_pressed() -> void:
	if not _shop_api_ready():
		return
	var info: Dictionary = Shop.call("get_challenge_info")
	# P2 已经把这个面板从「开发占位」改成了玩家能读的下一关敌情：
	# note 里是「下一关敌情 / 第 1 波：普通×6 / ...」这种完整的几行，直接给玩家看。
	# 所以那句「（玩法待补充）」必须删掉——它现在是在成品界面里对玩家说开发进度。
	var note := String(info.get("note", ""))
	# 标题也用 P2 的 title（"挑战：下一关敌情"）：场景里写死的「本关挑战」是旧文案，
	# 而现在这个面板讲的其实**不是本关**，是下一关。玩家看到「本关挑战」会以为是在说眼前这关。
	var title := String(info.get("title", ""))
	if not title.is_empty():
		_challenge_title.text = title
	if note.is_empty():
		# 只有在 P2 明确说「波次数据没就绪」时才会走到这里。
		note = "下一关的敌情还没有准备好，先按自己的判断配牌。"
	_challenge_text.text = note
	_challenge_layer.show()
	_challenge_close.grab_focus()


func _on_challenge_close_pressed() -> void:
	_challenge_layer.hide()
	# 挑战入口可能被 P2 关掉（features.challenge_enabled = false），
	# 那时还它焦点会让焦点落在一个隐藏按钮上——退回到离开按钮。
	if _challenge_button.visible:
		_challenge_button.grab_focus()
	else:
		_leave_button.grab_focus()


# ============================================================
# P2 的信号
# ============================================================

func _on_shop_offer_changed(_offers_now: Array) -> void:
	_refresh()


func _on_tokens_changed(_value: int) -> void:
	# 代币变了要重画：卡面的「买得起/买不起」、升级的可买状态、
	# 重置按钮的价格颜色都跟着它变。这是本界面唯一需要「实时」的数值。
	_refresh()


## 买不成 / 卖不成 / 重置不成。P2 用 reason 说明原因，这里翻成玩家看得懂的话。
## 为什么不直接把 reason 显示出来：reason 是给程序看的标识（insufficient_tokens），
## 露给玩家等于把内部约定当文案用。
func _on_purchase_failed(reason: StringName, cost: int, balance: int) -> void:
	match reason:
		&"insufficient_tokens":
			_show_toast("代币不足：需要 ◈%d，现有 ◈%d" % [cost, balance], TOAST_ERROR)
		&"sold_out":
			_show_toast("这张牌已经卖掉了", TOAST_ERROR)
		&"already_owned":
			_show_toast("已经拥有这个塔型了", TOAST_ERROR)
		&"not_offered":
			_show_toast("这张牌不在本关陈列里", TOAST_ERROR)
		&"shop_closed":
			_show_toast("商店已经关门了", TOAST_ERROR)
		&"cannot_sell_tower":
			_show_toast("塔牌不能出售（会把已解锁的塔型收回）", TOAST_ERROR)
		&"not_in_deck":
			_show_toast("这张牌不在牌组里", TOAST_ERROR)
		&"max_tier":
			_show_toast("这项升级已经满级", TOAST_ERROR)
		&"unknown_upgrade":
			_show_toast("没有这项升级", TOAST_ERROR)
		&"max_rerolls":
			_show_toast("本关的重置次数已用完", TOAST_ERROR)
		_:
			# 没见过的 reason 也要说点什么：静默会让玩家以为按钮坏了。
			_show_toast("操作没有成功（%s）" % String(reason), TOAST_ERROR)


# ============================================================
# 提示条与焦点
# ============================================================

## 在底部弹一句话，TOAST_SECONDS 后淡出。
## 为什么用 Tween 不用 _process 计时：与 build_feedback.gd 保持同一做法——
## 界面上这些短命效果不该每帧占一次 CPU，也不该在暂停时继续走。
func _show_toast(text: String, color: Color) -> void:
	_toast.text = text
	_toast.add_theme_color_override("font_color", color)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast.modulate = Color(1, 1, 1, 0)
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast, "modulate", Color(1, 1, 1, 1), 0.12)
	_toast_tween.tween_interval(TOAST_SECONDS)
	_toast_tween.tween_property(_toast, "modulate", Color(1, 1, 1, 0), 0.35)


## 记下当前焦点落在哪个可重建控件上，返回 "offer:<id>" / "upgrade:<id>" / "sell:<id>"。
## 焦点实际在控件内部的 Button 上，所以要顺着父节点往上找带 _focus_key 的那个。
func _capture_focus_key() -> String:
	if not is_inside_tree():
		return ""
	var owner := get_viewport().gui_get_focus_owner()
	var node: Node = owner
	while node != null and node != self:
		if node.has_meta(&"_focus_key"):
			return String(node.get_meta(&"_focus_key"))
		node = node.get_parent()
	return ""


## 把焦点放回同一项。找不到（例如那一项已经被卖掉、或者本来就是空）就什么都不做，
## 由调用处决定兜底焦点——不要在这里抢着 grab_focus，否则空列表也会抢焦点。
func _restore_focus(key: String) -> void:
	if key.is_empty():
		return
	for container in [_cards_row, _upgrades_list, _sell_list]:
		for child in container.get_children():
			if child.has_meta(&"_focus_key") and String(child.get_meta(&"_focus_key")) == key:
				if child.has_method("grab_card_focus"):
					child.call("grab_card_focus")
				elif child.has_method("grab_row_focus"):
					child.call("grab_row_focus")
				return


## 把焦点给第一个「还能按」的东西。陈列优先（玩家进商店第一件事是看能买什么）。
## 返回 false 表示一个可操作的都没有，调用处要兜底。
func _focus_first_actionable() -> bool:
	for child in _cards_row.get_children():
		if child.has_method("grab_card_focus"):
			child.call("grab_card_focus")
			return true
	for child in _upgrades_list.get_children():
		if child.has_method("grab_row_focus"):
			child.call("grab_row_focus")
			return true
	return false


## 按 card_id 反查这一项是塔牌还是技能牌。
## 不在当前陈列里时返回空串：调用处据此走技能牌通道，P2 那边会回 not_offered。
func _kind_of_offer(card_id: StringName) -> String:
	for offer in _offers:
		if StringName(String(offer.get("card_id", ""))) == card_id:
			return String(offer.get("kind", ""))
	return ""


# ============================================================
# 音效
# ============================================================

## 给本界面所有按钮接上「点击」音（清单 UI-01）。
## 具体到哪一声由 audio_feedback 决定（同一 ID 有 3 个变体 + 随机音高），
## 这里只说「点了」，不关心放什么。
func _wire_ui_audio() -> void:
	var fb = Flow.get_audio_feedback()
	if fb == null:
		push_warning("ShopScreen: 音效层不可用，商店按钮没有点击音")
		return
	if fb.has_method("wire_buttons"):
		fb.call("wire_buttons", self)
