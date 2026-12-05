extends RefCounted
## 三关地面底图槽位集中映射。
##
## 素材口径：以下底图均为 AI 占位生成，待美术审核；后续美术补充或替换时，
## 直接覆盖同名 PNG 即可，不需要改本脚本。
##   关1 lunar_ground.png    月面岩地，玄武岩与微量蓝晶
##   关2 level2_ground.png   翠谷，灰绿裸地、青绿水晶与电流溪
##   关3 level3_ground.png   红岩戈壁，红褐砂岩、白晶与边缘岩壁
## Boss 关（station_index 3）按既定口径复用关3红岩底图；换色图到位后再改下表。

const LEVEL_1 := preload("res://scenes/battle/track/art/lunar_ground.png")
const LEVEL_2 := preload("res://scenes/battle/track/art/level2_ground.png")
const LEVEL_3 := preload("res://scenes/battle/track/art/level3_ground.png")

## station_index 从 0 开始；越界回退关1。
static func texture_for(station_index: int) -> Texture2D:
	match station_index:
		1:
			return LEVEL_2
		2, 3:
			return LEVEL_3
		_:
			return LEVEL_1
