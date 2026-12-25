extends Node

# 무기 등급 (낮음 -> 높음: 신화 -> 전설 순서 확정)
const GRADE_ORDER := ["일반", "드문", "레어", "영웅", "신화", "전설"]

const GRADE_COLORS := {
	"일반": Color(0.92, 0.92, 0.92),
	"드문": Color(0.35, 0.95, 0.45),
	"레어": Color(0.30, 0.72, 1.00),
	"영웅": Color(0.78, 0.42, 1.00),
	"신화": Color(1.00, 0.55, 0.18),
	"전설": Color(1.00, 0.86, 0.15),
}

# BB탄총 (원거리)
const GUNS := {
	"pistol": {
		"name": "권총",
		"grade": "일반",
		"weight": 0,
		"mag_size": 8,
		"infinite": false,
		"reload_time": 1.0,
		"reload_type": "quick",
		"fire_rate": 0.28,
		"damage": 1,
		"color": Color(1.0, 0.9, 0.3),
	},
	"dual_pistol": {
		"name": "쌍권총",
		"grade": "드문",
		"weight": 90,
		"mag_size": 16,
		"infinite": false,
		"reload_time": 1.5,
		"reload_type": "spin",
		"fire_rate": 0.16,
		"damage": 1,
		"color": Color(0.4, 1.0, 0.6),
	},
	"assault_rifle": {
		"name": "돌격소총",
		"grade": "레어",
		"weight": 70,
		"mag_size": 24,
		"infinite": false,
		"reload_time": 1.8,
		"reload_type": "active_timing",
		"fire_rate": 0.11,
		"damage": 1,
		"color": Color(0.35, 0.8, 1.0),
	},
	"rocket_launcher": {
		"name": "로켓런처",
		"grade": "영웅",
		"weight": 50,
		"mag_size": 1,
		"infinite": false,
		"reload_time": 2.0,
		"reload_type": "heavy_single",
		"fire_rate": 0.7,
		"damage": 4,
		"color": Color(0.85, 0.45, 1.0),
	},
	"energy_rifle": {
		"name": "에너지라이플",
		"grade": "신화",
		"weight": 40,
		"mag_size": 999,
		"infinite": true,
		"reload_time": 0.0,
		"reload_type": "infinite",
		"fire_rate": 0.42,
		"damage": 3,
		"color": Color(0.3, 0.95, 1.0),
	},
	"minigun": {
		"name": "미니건",
		"grade": "전설",
		"weight": 20,
		"mag_size": 999,
		"infinite": true,
		"reload_time": 0.0,
		"reload_type": "infinite",
		"fire_rate": 0.06,
		"damage": 1,
		"breaks_walls": true,
		"color": Color(1.0, 0.85, 0.2),
	},
}

# 근접무기
const MELEES := {
	"knife": {"name": "칼", "grade": "일반", "weight": 0, "range": 78.0, "cooldown": 0.28, "damage": 2},
	"spear": {"name": "창", "grade": "레어", "weight": 80, "range": 135.0, "cooldown": 0.36, "damage": 2},
	"chainsaw": {"name": "전기톱", "grade": "신화", "weight": 40, "range": 95.0, "cooldown": 0.12, "damage": 2},
	"trex_sword": {"name": "티라노사우루스 이빨검", "grade": "전설", "weight": 20, "range": 175.0, "cooldown": 0.55, "damage": 5},
}

# 폭탄 (수량 제한)
const BOMBS := {
	"grenade": {"name": "수류탄", "grade": "일반", "weight": 0, "radius": 115.0, "damage": 4},
	"thunder": {"name": "썬더", "grade": "레어", "weight": 60, "radius": 170.0, "damage": 6},
	"molotov": {"name": "화염병", "grade": "신화", "weight": 40, "radius": 150.0, "damage": 3},
	"annihilate": {"name": "초토화", "grade": "전설", "weight": 20, "radius": 9999.0, "damage": 99},
}

var unlocked_guns: Array[String] = ["pistol"]
var unlocked_melees: Array[String] = ["knife"]
var unlocked_bombs: Array[String] = ["grenade"]

var current_gun: String = "pistol"
var current_melee: String = "knife"
var current_bomb: String = "grenade"

var bomb_count: int = 3
const MAX_BOMBS := 5
var kills: int = 0
var current_stage: int = 1
var show_title_screen: bool = true

# 웹에서 휴대폰/태블릿으로 접속하면 true (web/touch.js 가 알려준다)
var touch_mode: bool = false

const STAGES := {
	1: {
		"name": "STAGE 1 · 동네 (멍멍월드)",
		"subtitle": "평화로운 멍멍월드에 좀비가 나타났다!",
		"bgm": "bgm_stage",
		"accent": Color(0.35, 0.92, 0.45),
	},
	2: {
		"name": "STAGE 2 · 네온 도시",
		"subtitle": "자동차와 바리케이드를 넘어 도시를 돌파하라!",
		"bgm": "bgm_stage2",
		"accent": Color(0.35, 0.82, 1.0),
	},
	3: {
		"name": "STAGE 3 · 뜨거운 화산",
		"subtitle": "용암 웅덩이와 불덩이를 피해 화산을 넘어라!",
		"bgm": "bgm_stage3",
		"accent": Color(1.0, 0.48, 0.18),
	},
	4: {
		"name": "STAGE 4 · 우주 (외계인 모선)",
		"subtitle": "거대 뿔 외계인을 물리치고 세상을 구하라!",
		"bgm": "bgm_stage4",
		"accent": Color(0.75, 0.45, 1.0),
	},
}

func _ready() -> void:
	_setup_inputs()
	if OS.has_feature("web"):
		touch_mode = bool(JavaScriptBridge.eval("!!window.TEO_TOUCH", true))

# 웹 페이지(web/index.html)의 window.doggy 함수를 부른다. 컴퓨터용 실행에서는 아무 일도 하지 않는다.
func tell_web(func_name: String, value: Variant) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.doggy.%s(%s)" % [func_name, JSON.stringify(value)], true)

func reset_run(start_stage: int = 1) -> void:
	unlocked_guns = ["pistol"]
	unlocked_melees = ["knife"]
	unlocked_bombs = ["grenade"]
	current_gun = "pistol"
	current_melee = "knife"
	current_bomb = "grenade"
	bomb_count = 3
	kills = 0
	current_stage = start_stage

func _setup_inputs() -> void:
	_add_key_action("move_left", [KEY_LEFT, KEY_A])
	_add_key_action("move_right", [KEY_RIGHT, KEY_D])
	_add_key_action("jump", [KEY_SPACE, KEY_W, KEY_UP])
	_add_key_action("roll", [KEY_SHIFT, KEY_X])
	_add_key_action("attack", [KEY_Z, KEY_J])
	_add_key_action("reload", [KEY_R])
	_add_key_action("slot_1", [KEY_1])
	_add_key_action("slot_2", [KEY_2])
	_add_key_action("slot_3", [KEY_3])
	_add_key_action("cycle_subweapon", [KEY_Q, KEY_TAB])

func _add_key_action(action_name: String, keys: Array) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		if not InputMap.action_has_event(action_name, ev):
			InputMap.action_add_event(action_name, ev)

# 상자 뽑기: 이미 보유한 무기가 나오면 꽝!
func open_weapon_box() -> Dictionary:
	var pool: Array[Dictionary] = []
	var total_weight := 0
	for id in GUNS:
		if GUNS[id]["weight"] > 0:
			pool.append({"category": "gun", "id": id, "data": GUNS[id]})
			total_weight += GUNS[id]["weight"]
	for id in MELEES:
		if MELEES[id]["weight"] > 0:
			pool.append({"category": "melee", "id": id, "data": MELEES[id]})
			total_weight += MELEES[id]["weight"]
	for id in BOMBS:
		if BOMBS[id]["weight"] > 0:
			pool.append({"category": "bomb", "id": id, "data": BOMBS[id]})
			total_weight += BOMBS[id]["weight"]

	var roll := randi_range(1, total_weight)
	var acc := 0
	var picked: Dictionary = pool[0]
	for item in pool:
		acc += item["data"]["weight"]
		if roll <= acc:
			picked = item
			break

	var cat: String = picked["category"]
	var id: String = picked["id"]
	var already_owned := false
	if cat == "gun":
		already_owned = id in unlocked_guns
		if not already_owned:
			unlocked_guns.append(id)
			current_gun = id
	elif cat == "melee":
		already_owned = id in unlocked_melees
		if not already_owned:
			unlocked_melees.append(id)
			current_melee = id
	elif cat == "bomb":
		already_owned = id in unlocked_bombs
		if not already_owned:
			unlocked_bombs.append(id)
			current_bomb = id
			bomb_count = min(MAX_BOMBS, bomb_count + 2)

	return {
		"dud": already_owned,
		"category": cat,
		"id": id,
		"name": picked["data"]["name"],
		"grade": picked["data"]["grade"],
	}
