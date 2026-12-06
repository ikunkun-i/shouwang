四关最新美术风格 / latest-2026-12-05

入口：battle_level_1_art.tscn、battle_level_2_art.tscn、battle_level_3_art.tscn、battle_level_4.tscn。
前三关白模入口保留；现有美术入口更新，不复制一套战斗逻辑。

来源：
level1.png：用户地图风格1.JPG，经内置 imagegen 清除预画道路，保留冰原、晶体、岩壁。
level2.png：用户地图风格2.JPG，经内置 imagegen 清除预画道路，保留绿地、遗迹、晶体。
level3.jpg：用户地图风格3.JPG 原图直接使用，原文件在工作区保留。
第四关：复用本项目 imagegen 生成的 level4/ground_v2.png。
四关平台：复用 imagegen 生成的 level4/platform_top_v2.png，统一投影顶面及侧墙。
未使用明日方舟游戏资产；仅按用户要求采用相近的斜俯视表现。

本轮 imagegen 完整编辑提示词（两个输入分别独立执行，未使用CLI）：
Edit this game background for production. Keep the original 16:9 composition, elevated orthographic camera, perimeter cliffs, crystals, colors and illumination as close as possible. Remove the prepainted rectangular road network and fill it seamlessly with the same natural ground texture. Central playable area must be a continuous flat level surface with small subtle texture only, no rocks tall enough to obstruct game units. Preserve the terrain character and perimeter details. Do not add paths, grids, platforms, buildings, units or UI. No lettering. This is a terrain-only background; actual road geometry is drawn in game. Keep the original visual style and avoid changing the perimeter.

显示实现：latest_map_view.gd，四关同一投影轴，按地图范围适配比例。
道路采样屏幕位置对应的背景，渐变边缘；平台绘制顶面、金属侧墙和接地阴影。
塔与敌人保留白色几何占位；基地恢复原撤离堡垒贴图和生命条，战斗坐标不变。
pick_point 屏幕点击先命中抬高顶面，再返回逻辑格心；不要直接用屏幕像素做建造判断。

第四关修正：删除路面预放点对 slots 的追加；测试塔从合法道路外 slots 选择。
路径形状与Boss技能不变。满塔位下A/B/C沿路移动均通过，不依赖Boss穿透能力。
前三关保留原测试用路面塔位与单位逻辑；这些路面点不绘制抬高平台。

验证：latest_art_test 699项；level4_test 191项；前三关art_equivalence全事实一致；
level4_playthrough 无防御失败、满合法C塔补防胜利（59次免费补防，不代表经济定稿）。
latest_art_visual 逐关生成真实Godot截图。现有缺失音频提示未在本次修改。

P3 接入需求（未修改P3文件）：
请正式装配器使用 LevelContent.get_level(index,true) 的 presentation_script，设置 view.battle、view.station 后调用 prepare；
隐藏原 Battlefield 显示，保留原节点执行战斗逻辑，输入用 view.pick_point 转回逻辑坐标。
当前最新外观已在P1独立美术入口生效，正式菜单不会因PR合并自动切到这套显示。
P2：未修改费用、奖励、退款和倍率配置，第四关临时Boss数值继续等待定稿。
