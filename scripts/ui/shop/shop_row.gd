extends PanelContainer
## 商店里的一条列表项（升级服务 / 出售列表共用）。
##
## 为什么升级和出售用同一个控件：两者在结构上完全一样——名字、说明、价格、一个动作按钮，
## 差别只有标题文字和点了以后调哪个方法。做成两个控件就要同步改两份布局，
## 8 天里必然走形（改了卡面的间距忘了改升级的）。
##
## 和 shop_card 同一条铁律：**这个控件不读任何 JSON，也不判断买不买得起**。
## 它只吃调用方按 P2 的 view model 算好的显示值。理由是数据口径归 P2，
## 界面再算一遍迟早和 P2 对不上（价格有涨价曲线、返还比例、满级判定）。
##
## 用量：
##   row.setup("火力强化　1 / 2 档", "全部塔攻击力 +30%（累计，非叠加）", 130, true, "升级", true)
##   row.set_row_id(&"damage")
##   row.action_pressed.connect(_on_upgrade_pressed)

## 玩家点了这一行的动作按钮。id 由调用方通过 set_row_id() 先塞进来。
signal action_pressed(id: StringName)

## 这一行代表的 id：升级是 upgrade_id，出售是 card_id。
var _id: StringName = &""

@onready var _title_label: Label = %TitleLabel
@onready var _subtitle_label: Label = %SubtitleLabel
## 价格标签复用共享控件，保证和陈列区的价格同款字体颜色。
@onready var _price_label: Label = %PriceLabel
@onready var _action_button: Button = %ActionButton


func _ready() -> void:
	_action_button.pressed.connect(_on_action_pressed)


## 一次性填好这一行。参数全是调用方算好的「显示值」。
## price 传 -1 表示不标价——出售行就是这种：它的数字是「能拿回多少」，
## 标在价格位上会被误读成「要花多少」。
## action_enabled 传 false 时按钮禁用（目前只有「已满级」会用到）。
func setup(
	title: String,
	subtitle: String,
	price: int,
	affordable: bool,
	action_text: String,
	action_enabled: bool,
) -> void:
	_title_label.text = title
	_subtitle_label.text = subtitle
	if price < 0:
		_price_label.clear_price()
	else:
		_price_label.set_price(price, affordable)
	_action_button.text = action_text
	_action_button.disabled = not action_enabled


## 设置这一行的 id，点击动作时原样发回来。
func set_row_id(id: StringName) -> void:
	_id = id


## 取这一行的 id。重画之后要按 id 把焦点放回同一行时用（见 shop_screen.gd）。
func get_row_id() -> StringName:
	return _id


## 让这一行拿焦点，键盘/手柄操作时用。
func grab_row_focus() -> void:
	_action_button.grab_focus()


func _on_action_pressed() -> void:
	action_pressed.emit(_id)
