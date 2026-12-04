第一关：带美术资源版（与原白模版并存）

原版入口：res://scenes/battle/battle.tscn，原文件保留不替换。
美术版入口：res://scenes/battle/battle_level_1_art.tscn。

入口：res://scenes/battle/battle_level_1_art.tscn，在 Godot 4.7.2 中按 F6。
空格开始；T 切换4倍速；R恢复预放；F切换无防御；G切换点击放置测试。
默认使用第一关原有三波与10座预放白模塔。塔、敌人及原有攻击调试表现未改。
这不是P3正式HUD，也没有接入商店或正式经济流程。

实现：继承第一关航路、基地和验收装配器，仅覆盖 _draw。
所有路径、塔位顺序、坐标、判定、射程、费用调用与波次均复用白模。
伪俯视来自贴图中的顶面、前侧墙与光照；没有启用3D或旋转逻辑坐标。
保留原有52个塔位、三个独立基地，不把概念图中的建筑数量当成规则变更。

素材：内置 image_gen 生成，2026-12-04；风格参考用户提供的第一关美术风格概念图.jpg。
参考图不直接打包，不复制其水印或文字。未使用额外插件。
原始生成图直接复制入本目录，未进行离线去背或重绘，透明精灵保留原始alpha。
lunar_ground.png：岩地与周边玄武岩、微量蓝色晶体。
build_platform.png：可复用金属塔位平台，透明背景。
evacuation_bunker.png：撤离点建筑，透明背景。
service_road.png：混凝土道路表面，通过世界坐标UV连续铺设。
完整生成提示词见 generation_prompts.txt。

验证：art_equivalence_test.gd 对比原版与美术版的路径、塔位、建造合法性、
完整战斗事实顺序和胜败结果；art_visual_check.gd 使用实际GL窗口验证画面与点击。
启动时既有P2波次JSON缺失提示与本预览无关，正式流程仍需另行联调。
