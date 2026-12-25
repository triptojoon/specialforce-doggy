extends Node2D

const FLOOR_Y := 600.0
const STAGE_WIDTH := 4300.0

var player: PoppyPlayer
var cam: Camera2D
var boss: BossAlien
var goal_portal: Node2D

var world_bg_node: Node2D
var level_node: Node2D
var zombies_node: Node2D
var projectiles_node: Node2D
var pickups_node: Node2D
var effects_node: Node2D
var hazards: Array[Dictionary] = [] # 용암, 우주 레이저 등 위험 요소

# HUD
var hud_layer: CanvasLayer
var hp_label: Label
var kills_label: Label
var stage_name_label: Label
var stage_prog_fill: ColorRect
var slot_panels: Array[PanelContainer] = []
var slot_labels: Array[Label] = []
var reload_bg: ColorRect
var reload_fill: ColorRect
var reload_sweetspot: ColorRect
var toast_panel: PanelContainer
var toast_label: Label
var toast_timer := 0.0

var boss_bar_panel: Control
var boss_bar_fill: ColorRect
var boss_title_label: Label

var title_panel: ColorRect
var overlay_panel: ColorRect
var overlay_title: Label
var overlay_sub: Label
var overlay_trophy: TextureRect
var is_game_ended := false
var is_stage_clearing := false
var hazard_time := 0.0
var run_time := 0.0 # 1스테이지부터 걸린 시간 (홈페이지 랭킹용)
var from_first_stage := true
var ended_at := 0
var last_web_hud := ""

var smoke_tex: Texture2D

func _ready() -> void:
	smoke_tex = load("res://assets/kenney/Smoke Particles/Gas/gas04.png")

	world_bg_node = Node2D.new()
	level_node = Node2D.new()
	zombies_node = Node2D.new()
	pickups_node = Node2D.new()
	projectiles_node = Node2D.new()
	effects_node = Node2D.new()

	add_child(world_bg_node)
	add_child(level_node)
	add_child(zombies_node)
	add_child(pickups_node)
	add_child(projectiles_node)
	add_child(effects_node)

	# 주인공 뽀삐 생성
	player = PoppyPlayer.new()
	player.main_ref = self
	player.global_position = Vector2(140, FLOOR_Y - 10)
	add_child(player)

	cam = Camera2D.new()
	cam.limit_left = 0
	cam.limit_right = int(STAGE_WIDTH)
	cam.limit_top = 0
	cam.limit_bottom = 720
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 7.5
	player.add_child(cam)

	player.hp_changed.connect(_on_hp_changed)
	player.hud_updated.connect(_refresh_hud)
	player.toast_requested.connect(show_toast)
	player.player_died.connect(_on_player_died)

	_build_hud()
	_build_title_screen()
	_load_stage(GameData.current_stage)

	if GameData.show_title_screen:
		player.controls_enabled = false
		title_panel.visible = true
	else:
		player.controls_enabled = true
		title_panel.visible = false
		GameData.tell_web("playing", true)

func _clear_stage_nodes() -> void:
	for parent in [world_bg_node, level_node, zombies_node, pickups_node, projectiles_node, effects_node]:
		for c in parent.get_children():
			c.queue_free()
	if is_instance_valid(boss):
		boss.queue_free()
		boss = null
	goal_portal = null
	hazards.clear()
	boss_bar_panel.visible = false
	is_stage_clearing = false

func _load_stage(stage_num: int) -> void:
	_clear_stage_nodes()
	GameData.current_stage = stage_num
	var sdata: Dictionary = GameData.STAGES[stage_num]

	# 뽀삐 위치 및 중력 초기화 (우주 스테이지는 살짝 가벼운 점프!)
	player.global_position = Vector2(140, FLOOR_Y - 10)
	player.velocity = Vector2.ZERO
	player.hp = player.max_hp
	player.gravity_scale = 0.78 if stage_num == 4 else 1.0
	_on_hp_changed(player.hp, player.max_hp)

	# 스테이지별 배경, 맵, 좀비, 음악 로드!
	_build_stage_background(stage_num)
	_build_stage_level(stage_num)
	_spawn_stage_zombies(stage_num)
	if stage_num == 4:
		_spawn_boss()
	else:
		_spawn_goal_portal(Vector2(4060, FLOOR_Y - 75), stage_num)

	SoundManager.play_bgm(sdata["bgm"], true)
	stage_name_label.text = sdata["name"]
	stage_name_label.add_theme_color_override("font_color", sdata["accent"])
	_refresh_hud()
	if not GameData.show_title_screen:
		show_toast("%s — %s" % [sdata["name"], sdata["subtitle"]], sdata["accent"])

func _process(delta: float) -> void:
	if title_panel.visible:
		return
	if is_game_ended:
		if Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_R):
			_restart_game()
		return

	run_time += delta

	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0:
			toast_panel.visible = false

	# 스테이지 진행도 바 업데이트
	var prog := clampf(player.global_position.x / 4050.0, 0.0, 1.0)
	stage_prog_fill.size.x = 260.0 * prog

	# 위험 요소(용암, 우주 레이저) 업데이트
	hazard_time += delta
	for h in hazards:
		var htype: String = h["type"]
		if htype == "lava":
			var rect: Rect2 = h["rect"]
			var ppos := player.global_position + Vector2(0, -10)
			if rect.has_point(ppos):
				player.take_damage(1)
				player.velocity.y = -520.0
		elif htype == "laser":
			var beam: ColorRect = h["node"]
			var active: bool = fmod(hazard_time + h["offset"], 2.8) < 1.35
			beam.visible = active
			if active:
				var rect: Rect2 = h["rect"]
				if rect.has_point(player.global_position + Vector2(0, -30)):
					player.take_damage(1)

	# 스테이지 1~3 클리어 포털 체크
	if not is_stage_clearing and is_instance_valid(goal_portal):
		if player.global_position.distance_to(goal_portal.global_position) < 90.0: # 걸어서 들어가도 열리게 (문 중심이 바닥에서 75 위)
			is_stage_clearing = true
			_advance_to_next_stage()

	# 스테이지 4 보스전 진입 체크
	if GameData.current_stage == 4 and is_instance_valid(boss) and not boss.is_active and player.global_position.x > 3150.0:
		boss.activate()
		boss_bar_panel.visible = true
		SoundManager.play_bgm("bgm_boss", true)
		show_toast("👾 거대 파란 뿔 외계인 등장! (1분 지나면 분노 변신!)", Color(0.4, 0.85, 1.0))

	# 픽업 아이템 수집 체크
	for p in pickups_node.get_children():
		if is_instance_valid(p) and player.global_position.distance_to(p.global_position) < 58.0:
			_collect_pickup(p)

func _restart_game() -> void:
	GameData.show_title_screen = false
	GameData.reset_run(1)
	get_tree().reload_current_scene()

func _advance_to_next_stage() -> void:
	SoundManager.play_sfx("sfx_box_win")
	player.controls_enabled = false
	var next_stage := GameData.current_stage + 1
	show_toast("🎉 STAGE %d 클리어!! 다음: %s!" % [GameData.current_stage, GameData.STAGES[next_stage]["name"]], Color(1.0, 0.92, 0.25))
	await get_tree().create_timer(1.7).timeout
	if is_instance_valid(self):
		_load_stage(next_stage)
		player.controls_enabled = true

# === 스테이지별 향상된 16-bit 배경 & 그래픽 ===

func _draw_sky_gradient(top_col: Color, mid_col: Color, bot_col: Color) -> void:
	var bands := [
		[0, 220, top_col],
		[220, 200, mid_col],
		[420, 220, bot_col],
	]
	for b in bands:
		var r := ColorRect.new()
		r.position = Vector2(-200, b[0])
		r.size = Vector2(STAGE_WIDTH + 600, b[1])
		r.color = b[2]
		r.z_index = -20
		world_bg_node.add_child(r)

func _build_stage_background(stage_num: int) -> void:
	if stage_num == 1:
		# Stage 1: 동네 (멍멍월드) - 화창한 하늘 + 언덕 + 서울 아파트 + 구름 + 가로등
		_draw_sky_gradient(Color(0.28, 0.65, 0.96), Color(0.50, 0.80, 0.98), Color(0.76, 0.92, 1.0))
		for i in range(20):
			var c := ColorRect.new()
			c.position = Vector2(i * 230 + 40, 62 + (i % 3) * 44)
			c.size = Vector2(120 + (i % 2) * 35, 28)
			c.color = Color(1, 1, 1, 0.88)
			c.z_index = -18
			world_bg_node.add_child(c)
		# 멀리 보이는 푸른 언덕
		for i in range(14):
			var hill := ColorRect.new()
			var hh := 90 + (i % 3) * 35
			hill.position = Vector2(i * 340 - 40, FLOOR_Y - hh)
			hill.size = Vector2(380, hh)
			hill.color = Color(0.45, 0.76, 0.50)
			hill.z_index = -16
			world_bg_node.add_child(hill)
		# 서울 아파트 & 창문
		for i in range(20):
			var bh := 170 + (i * 47) % 150
			var b := ColorRect.new()
			b.position = Vector2(i * 220 + 30, FLOOR_Y - bh)
			b.size = Vector2(138, bh)
			b.color = Color(0.84, 0.82, 0.78) if i % 2 == 0 else Color(0.72, 0.79, 0.88)
			b.z_index = -14
			world_bg_node.add_child(b)
			var roof := ColorRect.new()
			roof.position = Vector2(b.position.x - 4, b.position.y - 10)
			roof.size = Vector2(146, 12)
			roof.color = Color(0.32, 0.56, 0.44) if i % 2 == 0 else Color(0.36, 0.48, 0.68)
			roof.z_index = -13
			world_bg_node.add_child(roof)
			for wy in range(int(FLOOR_Y - bh + 22), int(FLOOR_Y - 30), 34):
				for wx in range(int(b.position.x + 18), int(b.position.x + 118), 34):
					var w := ColorRect.new()
					w.position = Vector2(wx, wy)
					w.size = Vector2(18, 18)
					w.color = Color(1.0, 0.94, 0.62) if (wx + wy) % 3 == 0 else Color(0.48, 0.68, 0.86)
					w.z_index = -12
					world_bg_node.add_child(w)
		# 가로등 (Kenney prop)
		var lamp_tex: Texture2D = load("res://assets/kenney/Pixel Vehicle Pack/Props/light_double.png")
		for i in range(10):
			var sp := Sprite2D.new()
			sp.texture = lamp_tex
			sp.scale = Vector2(2.6, 2.6)
			sp.position = Vector2(320 + i * 400, FLOOR_Y - 58)
			sp.z_index = -8
			world_bg_node.add_child(sp)

	elif stage_num == 2:
		# Stage 2: 네온 도시 - 노을 보라 하늘 + 초고층 빌딩 + 네온사인
		_draw_sky_gradient(Color(0.14, 0.10, 0.30), Color(0.34, 0.16, 0.44), Color(0.75, 0.32, 0.42))
		for i in range(26):
			var bh := 220 + (i * 73) % 240
			var b := ColorRect.new()
			b.position = Vector2(i * 170, FLOOR_Y - bh)
			b.size = Vector2(145, bh)
			b.color = Color(0.14, 0.16, 0.28) if i % 2 == 0 else Color(0.18, 0.14, 0.32)
			b.z_index = -15
			world_bg_node.add_child(b)
			# 네온 간판
			var neon := ColorRect.new()
			neon.position = Vector2(b.position.x + 16, b.position.y + 24)
			neon.size = Vector2(110, 14)
			neon.color = [Color(0.2, 0.95, 1.0), Color(1.0, 0.25, 0.72), Color(1.0, 0.88, 0.2)][i % 3]
			neon.z_index = -13
			world_bg_node.add_child(neon)
			for wy in range(int(FLOOR_Y - bh + 56), int(FLOOR_Y - 30), 28):
				for wx in range(int(b.position.x + 16), int(b.position.x + 128), 26):
					if (wx + wy + i) % 3 != 0:
						var w := ColorRect.new()
						w.position = Vector2(wx, wy)
						w.size = Vector2(12, 14)
						w.color = Color(1.0, 0.88, 0.45) if (wx + i) % 2 == 0 else Color(0.4, 0.9, 1.0)
						w.z_index = -13
						world_bg_node.add_child(w)

	elif stage_num == 3:
		# Stage 3: 화산 - 붉은 화산 하늘 + 거대 화산 봉우리 + 불티
		_draw_sky_gradient(Color(0.18, 0.04, 0.06), Color(0.45, 0.10, 0.08), Color(0.86, 0.28, 0.08))
		for i in range(10):
			var peak := Polygon2D.new()
			var bx := i * 460.0
			var ph := 280.0 + float((i * 59) % 140)
			peak.polygon = PackedVector2Array([
				Vector2(bx - 120, FLOOR_Y),
				Vector2(bx + 150, FLOOR_Y - ph),
				Vector2(bx + 230, FLOOR_Y - ph),
				Vector2(bx + 500, FLOOR_Y),
			])
			peak.color = Color(0.26, 0.11, 0.12) if i % 2 == 0 else Color(0.34, 0.14, 0.12)
			peak.z_index = -15
			world_bg_node.add_child(peak)
			# 화산 분화구 용암 빛
			var glow := ColorRect.new()
			glow.position = Vector2(bx + 150, FLOOR_Y - ph - 6)
			glow.size = Vector2(80, 12)
			glow.color = Color(1.0, 0.65, 0.15)
			glow.z_index = -14
			world_bg_node.add_child(glow)
		# 떠다니는 불티
		for i in range(45):
			var ember := ColorRect.new()
			ember.position = Vector2(randf_range(0, STAGE_WIDTH), randf_range(60, FLOOR_Y - 40))
			ember.size = Vector2(6, 6)
			ember.color = Color(1.0, 0.82, 0.22, 0.85)
			ember.z_index = -10
			world_bg_node.add_child(ember)

	else:
		# Stage 4: 우주 (외계인 모선) - 별빛 우주 + 행성 + UFO
		_draw_sky_gradient(Color(0.03, 0.03, 0.10), Color(0.06, 0.05, 0.18), Color(0.12, 0.08, 0.28))
		for i in range(110):
			var star := ColorRect.new()
			var sz := 3 if i % 3 != 0 else 6
			star.position = Vector2((i * 197) % int(STAGE_WIDTH), (i * 89) % int(FLOOR_Y - 40))
			star.size = Vector2(sz, sz)
			star.color = [Color.WHITE, Color(0.7, 0.9, 1.0), Color(1.0, 0.95, 0.65)][i % 3]
			star.z_index = -18
			world_bg_node.add_child(star)
		# 토성 행성
		var planet := ColorRect.new()
		planet.position = Vector2(900, 110)
		planet.size = Vector2(110, 110)
		planet.color = Color(0.55, 0.35, 0.88)
		planet.z_index = -16
		world_bg_node.add_child(planet)
		var ring := ColorRect.new()
		ring.position = Vector2(855, 158)
		ring.size = Vector2(200, 16)
		ring.color = Color(0.95, 0.82, 0.45, 0.85)
		ring.z_index = -15
		world_bg_node.add_child(ring)
		# 배경 UFO (Kenney Pixel Shmup)
		var ufo_tex: Texture2D = load("res://assets/kenney/Pixel Shmup/Ships/ship_0004.png")
		for i in range(6):
			var sp := Sprite2D.new()
			sp.texture = ufo_tex
			sp.scale = Vector2(2.4, 2.4)
			sp.position = Vector2(520 + i * 620, 130 + (i % 2) * 70)
			sp.modulate = Color(0.85, 0.9, 1.0, 0.75)
			sp.z_index = -12
			world_bg_node.add_child(sp)

func _build_stage_level(stage_num: int) -> void:
	# 좌우 경계 벽
	_create_solid_block(Vector2(-40, 0), Vector2(40, 720), Color(0, 0, 0, 0), Color(0, 0, 0, 0))
	_create_solid_block(Vector2(STAGE_WIDTH, 0), Vector2(40, 720), Color(0, 0, 0, 0), Color(0, 0, 0, 0))

	if stage_num == 1:
		# Stage 1: 동네 (풀밭 바닥 + 맨홀 구덩이 + 쓰레기통/바리케이드 + 비밀 벽)
		_create_solid_block(Vector2(0, FLOOR_Y), Vector2(1100, 140), Color(0.32, 0.78, 0.30), Color(0.54, 0.36, 0.22))
		_create_solid_block(Vector2(1240, FLOOR_Y), Vector2(1060, 140), Color(0.32, 0.78, 0.30), Color(0.54, 0.36, 0.22))
		_create_solid_block(Vector2(2440, FLOOR_Y), Vector2(1900, 140), Color(0.32, 0.78, 0.30), Color(0.54, 0.36, 0.22))

		_create_prop_obstacle(Vector2(470, FLOOR_Y), "res://assets/kenney/Pixel Vehicle Pack/Props/barrier.png", Vector2(56, 50))
		_create_solid_block(Vector2(860, FLOOR_Y - 68), Vector2(64, 68), Color(0.68, 0.42, 0.22), Color(0.50, 0.30, 0.16))
		_create_solid_block(Vector2(1070, FLOOR_Y - 120), Vector2(210, 26), Color(0.95, 0.74, 0.25), Color(0.75, 0.52, 0.16))
		_create_prop_obstacle(Vector2(1580, FLOOR_Y), "res://assets/kenney/Pixel Vehicle Pack/Props/barrier.png", Vector2(56, 50))
		_create_solid_block(Vector2(1920, FLOOR_Y - 135), Vector2(240, 26), Color(0.95, 0.74, 0.25), Color(0.75, 0.52, 0.16))
		_create_solid_block(Vector2(2380, FLOOR_Y - 115), Vector2(200, 26), Color(0.95, 0.74, 0.25), Color(0.75, 0.52, 0.16))
		_create_solid_block(Vector2(2920, FLOOR_Y - 72), Vector2(64, 72), Color(0.45, 0.52, 0.58), Color(0.32, 0.38, 0.44))

		_create_secret_wall(Vector2(1740, FLOOR_Y - 140), Vector2(46, 140))
		spawn_heal_pickup(Vector2(1820, FLOOR_Y - 36))
		spawn_weapon_box(Vector2(1875, FLOOR_Y - 36))
		spawn_heal_pickup(Vector2(1170, FLOOR_Y - 160))
		spawn_bomb_pickup(Vector2(2040, FLOOR_Y - 175))
		spawn_heal_pickup(Vector2(3350, FLOOR_Y - 36))

	elif stage_num == 2:
		# Stage 2: 도시 (아스팔트 도로 + 노란 중앙선 + Kenney 자동차 장애물!)
		_create_solid_block(Vector2(0, FLOOR_Y), Vector2(4340, 140), Color(0.35, 0.38, 0.44), Color(0.18, 0.20, 0.25))
		for i in range(36):
			var stripe := ColorRect.new()
			stripe.position = Vector2(i * 120 + 20, FLOOR_Y + 28)
			stripe.size = Vector2(64, 8)
			stripe.color = Color(1.0, 0.85, 0.2)
			level_node.add_child(stripe)

		_create_prop_obstacle(Vector2(520, FLOOR_Y), "res://assets/kenney/Pixel Vehicle Pack/Cars/taxi.png", Vector2(96, 56))
		_create_prop_obstacle(Vector2(1040, FLOOR_Y), "res://assets/kenney/Pixel Vehicle Pack/Cars/rounded_red.png", Vector2(92, 54))
		_create_solid_block(Vector2(1280, FLOOR_Y - 130), Vector2(240, 24), Color(0.25, 0.85, 1.0), Color(0.16, 0.26, 0.38))
		_create_prop_obstacle(Vector2(1760, FLOOR_Y), "res://assets/kenney/Pixel Vehicle Pack/Cars/bus_school.png", Vector2(138, 68))
		_create_solid_block(Vector2(2260, FLOOR_Y - 140), Vector2(220, 24), Color(1.0, 0.35, 0.72), Color(0.28, 0.16, 0.32))
		_create_prop_obstacle(Vector2(2880, FLOOR_Y), "res://assets/kenney/Pixel Vehicle Pack/Cars/ambulance.png", Vector2(110, 62))
		_create_prop_obstacle(Vector2(3420, FLOOR_Y), "res://assets/kenney/Pixel Vehicle Pack/Props/barrier.png", Vector2(60, 52))

		_create_secret_wall(Vector2(2040, FLOOR_Y - 140), Vector2(46, 140))
		spawn_heal_pickup(Vector2(2120, FLOOR_Y - 36))
		spawn_weapon_box(Vector2(2180, FLOOR_Y - 36))
		spawn_bomb_pickup(Vector2(1390, FLOOR_Y - 170))
		spawn_heal_pickup(Vector2(2360, FLOOR_Y - 180))

	elif stage_num == 3:
		# Stage 3: 화산 (흑요석 바위 바닥 + 부글부글 용암 웅덩이 + 공중 발판!)
		_create_solid_block(Vector2(0, FLOOR_Y), Vector2(820, 140), Color(0.36, 0.22, 0.24), Color(0.18, 0.10, 0.12))
		_create_lava_pool(Vector2(820, FLOOR_Y + 18), Vector2(280, 122))
		_create_solid_block(Vector2(900, FLOOR_Y - 105), Vector2(130, 24), Color(0.95, 0.45, 0.15), Color(0.32, 0.14, 0.14))

		_create_solid_block(Vector2(1100, FLOOR_Y), Vector2(840, 140), Color(0.36, 0.22, 0.24), Color(0.18, 0.10, 0.12))
		_create_lava_pool(Vector2(1940, FLOOR_Y + 18), Vector2(320, 122))
		_create_solid_block(Vector2(2030, FLOOR_Y - 120), Vector2(150, 24), Color(0.95, 0.45, 0.15), Color(0.32, 0.14, 0.14))

		_create_solid_block(Vector2(2260, FLOOR_Y), Vector2(900, 140), Color(0.36, 0.22, 0.24), Color(0.18, 0.10, 0.12))
		_create_lava_pool(Vector2(3160, FLOOR_Y + 18), Vector2(260, 122))
		_create_solid_block(Vector2(3220, FLOOR_Y - 110), Vector2(140, 24), Color(0.95, 0.45, 0.15), Color(0.32, 0.14, 0.14))

		_create_solid_block(Vector2(3420, FLOOR_Y), Vector2(920, 140), Color(0.36, 0.22, 0.24), Color(0.18, 0.10, 0.12))

		_create_secret_wall(Vector2(1520, FLOOR_Y - 140), Vector2(46, 140))
		spawn_heal_pickup(Vector2(1600, FLOOR_Y - 36))
		spawn_weapon_box(Vector2(1660, FLOOR_Y - 36))
		spawn_bomb_pickup(Vector2(2100, FLOOR_Y - 160))
		spawn_heal_pickup(Vector2(2760, FLOOR_Y - 36))

	else:
		# Stage 4: 우주 (외계인 모선 금속 갑판 + 주기적 레이저 함정 + 최종 보스 아레나!)
		_create_solid_block(Vector2(0, FLOOR_Y), Vector2(4340, 140), Color(0.35, 0.85, 1.0), Color(0.16, 0.18, 0.28))
		_create_solid_block(Vector2(660, FLOOR_Y - 130), Vector2(220, 24), Color(0.75, 0.42, 1.0), Color(0.22, 0.18, 0.36))
		_create_solid_block(Vector2(1420, FLOOR_Y - 150), Vector2(240, 24), Color(0.75, 0.42, 1.0), Color(0.22, 0.18, 0.36))
		_create_solid_block(Vector2(2260, FLOOR_Y - 140), Vector2(240, 24), Color(0.75, 0.42, 1.0), Color(0.22, 0.18, 0.36))

		# 주기적으로 켜지는 우주 레이저 함정
		_create_laser_hazard(Vector2(1060, FLOOR_Y - 170), 170.0, 0.0)
		_create_laser_hazard(Vector2(1940, FLOOR_Y - 170), 170.0, 1.2)
		_create_laser_hazard(Vector2(2740, FLOOR_Y - 170), 170.0, 0.6)

		_create_secret_wall(Vector2(1740, FLOOR_Y - 140), Vector2(46, 140))
		spawn_heal_pickup(Vector2(1820, FLOOR_Y - 36))
		spawn_weapon_box(Vector2(1880, FLOOR_Y - 36))
		spawn_bomb_pickup(Vector2(760, FLOOR_Y - 170))
		spawn_heal_pickup(Vector2(2960, FLOOR_Y - 36))
		spawn_weapon_box(Vector2(3040, FLOOR_Y - 36))

func _create_solid_block(pos: Vector2, sz: Vector2, top_col: Color, body_col: Color) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.position = pos + sz * 0.5

	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = sz
	col.shape = shape
	body.add_child(col)

	if body_col.a > 0.0:
		var rect := ColorRect.new()
		rect.position = -sz * 0.5
		rect.size = sz
		rect.color = body_col
		body.add_child(rect)

		var top := ColorRect.new()
		top.position = -sz * 0.5
		top.size = Vector2(sz.x, min(14.0, sz.y))
		top.color = top_col
		body.add_child(top)

		var highlight := ColorRect.new()
		highlight.position = -sz * 0.5
		highlight.size = Vector2(sz.x, 3.0)
		highlight.color = Color(1, 1, 1, 0.25)
		body.add_child(highlight)

	level_node.add_child(body)
	return body

func _create_prop_obstacle(bottom_center: Vector2, tex_path: String, col_size: Vector2) -> void:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.position = Vector2(bottom_center.x, bottom_center.y - col_size.y * 0.5)

	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = col_size
	col.shape = sh
	body.add_child(col)

	var sp := Sprite2D.new()
	sp.texture = load(tex_path)
	if sp.texture:
		var ts := sp.texture.get_size()
		var sc := col_size.x / maxf(1.0, ts.x)
		sp.scale = Vector2(sc, sc)
	body.add_child(sp)
	level_node.add_child(body)

func _create_lava_pool(pos: Vector2, sz: Vector2) -> void:
	var lava := ColorRect.new()
	lava.position = pos
	lava.size = sz
	lava.color = Color(1.0, 0.32, 0.08)
	level_node.add_child(lava)

	var glow := ColorRect.new()
	glow.position = pos
	glow.size = Vector2(sz.x, 12)
	glow.color = Color(1.0, 0.82, 0.2)
	level_node.add_child(glow)

	hazards.append({"type": "lava", "rect": Rect2(pos, sz)})

func _create_laser_hazard(top_pos: Vector2, height: float, offset: float) -> void:
	var emitter := ColorRect.new()
	emitter.position = top_pos - Vector2(14, 14)
	emitter.size = Vector2(28, 16)
	emitter.color = Color(0.55, 0.6, 0.72)
	level_node.add_child(emitter)

	var beam := ColorRect.new()
	beam.position = top_pos - Vector2(7, 0)
	beam.size = Vector2(14, height)
	beam.color = Color(1.0, 0.2, 0.35, 0.88)
	level_node.add_child(beam)

	hazards.append({
		"type": "laser",
		"node": beam,
		"offset": offset,
		"rect": Rect2(top_pos - Vector2(10, 0), Vector2(20, height)),
	})

func _create_secret_wall(pos: Vector2, sz: Vector2) -> void:
	var wall := _create_solid_block(pos, sz, Color(1.0, 0.72, 0.22), Color(0.58, 0.30, 0.16))
	wall.set_meta("secret_wall", true)
	wall.set_meta("wall_hp", 8)

	var lbl := Label.new()
	lbl.text = "비밀 벽\n(미니건)"
	lbl.position = Vector2(-34, -sz.y * 0.5 - 40)
	UITheme.style_label(lbl, 12, Color(1.0, 0.92, 0.3))
	wall.add_child(lbl)

func _spawn_goal_portal(pos: Vector2, stage_num: int) -> void:
	goal_portal = Node2D.new()
	goal_portal.global_position = pos

	var outer := ColorRect.new()
	outer.size = Vector2(74, 130)
	outer.position = -outer.size * 0.5
	outer.color = GameData.STAGES[stage_num + 1]["accent"]
	goal_portal.add_child(outer)

	var inner := ColorRect.new()
	inner.size = Vector2(54, 110)
	inner.position = -inner.size * 0.5
	inner.color = Color(1, 1, 1, 0.85)
	goal_portal.add_child(inner)

	var lbl := Label.new()
	lbl.text = "NEXT ▶\nSTAGE %d" % (stage_num + 1)
	lbl.position = Vector2(-46, -98)
	UITheme.style_label(lbl, 16, Color(1.0, 0.95, 0.35))
	goal_portal.add_child(lbl)

	level_node.add_child(goal_portal)

func _spawn_stage_zombies(stage_num: int) -> void:
	var spawns: Array = []
	if stage_num == 1:
		spawns = [
			["normal", 620.0, FLOOR_Y - 10], ["normal", 780.0, FLOOR_Y - 10],
			["goldbox", 980.0, FLOOR_Y - 10], ["jogger", 1360.0, FLOOR_Y - 10],
			["shield", 1500.0, FLOOR_Y - 10], ["goldbox", 1660.0, FLOOR_Y - 10],
			["jogger", 2060.0, FLOOR_Y - 10], ["normal", 2240.0, FLOOR_Y - 10],
			["shield", 2580.0, FLOOR_Y - 10], ["goldbox", 2780.0, FLOOR_Y - 10],
			["jogger", 3150.0, FLOOR_Y - 10], ["shield", 3520.0, FLOOR_Y - 10],
		]
	elif stage_num == 2:
		spawns = [
			["cop", 680.0, FLOOR_Y - 10], ["skater", 900.0, FLOOR_Y - 10],
			["goldbox", 1180.0, FLOOR_Y - 10], ["brute", 1500.0, FLOOR_Y - 10],
			["skater", 1920.0, FLOOR_Y - 10], ["cop", 2220.0, FLOOR_Y - 10],
			["goldbox", 2500.0, FLOOR_Y - 10], ["shield", 2720.0, FLOOR_Y - 10],
			["brute", 3120.0, FLOOR_Y - 10], ["skater", 3560.0, FLOOR_Y - 10],
			["cop", 3740.0, FLOOR_Y - 10],
		]
	elif stage_num == 3:
		spawns = [
			["magma", 560.0, FLOOR_Y - 10], ["bat", 950.0, FLOOR_Y - 220],
			["lava_thrower", 1280.0, FLOOR_Y - 10], ["goldbox", 1420.0, FLOOR_Y - 10],
			["obsidian", 1740.0, FLOOR_Y - 10], ["bat", 2080.0, FLOOR_Y - 230],
			["lava_thrower", 2440.0, FLOOR_Y - 10], ["magma", 2680.0, FLOOR_Y - 10],
			["goldbox", 2920.0, FLOOR_Y - 10], ["bat", 3260.0, FLOOR_Y - 220],
			["obsidian", 3580.0, FLOOR_Y - 10], ["lava_thrower", 3780.0, FLOOR_Y - 10],
		]
	else:
		spawns = [
			["astro", 580.0, FLOOR_Y - 10], ["zerog", 860.0, FLOOR_Y - 210],
			["alien_minion", 1220.0, FLOOR_Y - 10], ["goldbox", 1480.0, FLOOR_Y - 10],
			["obsidian", 1640.0, FLOOR_Y - 10], ["zerog", 2100.0, FLOOR_Y - 230],
			["alien_minion", 2460.0, FLOOR_Y - 10], ["astro", 2680.0, FLOOR_Y - 10],
			["goldbox", 2880.0, FLOOR_Y - 10],
		]

	for sp in spawns:
		var z := ZombieEnemy.new()
		z.setup(sp[0], self, player)
		z.global_position = Vector2(sp[1], sp[2])
		zombies_node.add_child(z)

func _spawn_boss() -> void:
	boss = BossAlien.new()
	boss.setup(self, player)
	boss.global_position = Vector2(3980, FLOOR_Y)
	boss.boss_hp_changed.connect(_on_boss_hp_changed)
	boss.boss_enraged.connect(func():
		SoundManager.play_sfx("sfx_boss_enrage")
		show_toast("🔥 1분 경과!! 파란 외계인이 빨간 분노 모드로 각성했다!!", Color(1.0, 0.28, 0.22))
	)
	boss.boss_defeated.connect(_on_boss_defeated)
	add_child(boss)

# === 전투 & 무기 효과 ===

func spawn_bullet(pos: Vector2, dir: int, speed: float, dmg: int, color: Color, is_rocket: bool, breaks_walls: bool, vy: float = 0.0) -> void:
	var b := Area2D.new()
	b.global_position = pos
	b.collision_layer = 0
	b.collision_mask = 5

	var col := CollisionShape2D.new()
	var sh := CircleShape2D.new()
	sh.radius = 10.0 if is_rocket else 5.0
	col.shape = sh
	b.add_child(col)

	var vis := ColorRect.new()
	vis.size = Vector2(22, 10) if is_rocket else Vector2(12, 6)
	vis.position = -vis.size * 0.5
	vis.color = color
	b.add_child(vis)

	b.set_meta("vel", Vector2(dir * speed, vy))
	b.set_meta("dmg", dmg)
	b.set_meta("dir", dir)
	b.set_meta("rocket", is_rocket)
	b.set_meta("breaks_walls", breaks_walls)
	b.set_meta("life", 1.2)
	projectiles_node.add_child(b)

	b.body_entered.connect(func(body: Node):
		if not is_instance_valid(b):
			return
		if body is ZombieEnemy:
			if is_rocket:
				_explode(b.global_position, 125.0, dmg, Color(1.0, 0.5, 0.2))
			else:
				body.take_damage(dmg, dir > 0, false, true)
			b.queue_free()
		elif body is BossAlien:
			if is_rocket:
				_explode(b.global_position, 125.0, dmg, Color(1.0, 0.5, 0.2))
			else:
				body.take_damage(dmg)
			b.queue_free()
		elif body is StaticBody2D:
			if body.get_meta("secret_wall", false):
				if breaks_walls:
					var whp: int = body.get_meta("wall_hp") - 1
					body.set_meta("wall_hp", whp)
					spawn_dust(b.global_position, Color(1.0, 0.82, 0.3))
					if whp <= 0:
						SoundManager.play_sfx("sfx_explosion")
						spawn_floating_text(body.global_position + Vector2(0, -60), "💥 비밀 벽 파괴!!", Color(1.0, 0.88, 0.2))
						body.queue_free()
				else:
					SoundManager.play_sfx("sfx_wall_hit")
					spawn_floating_text(body.global_position + Vector2(0, -60), "미니건 필요!", Color(1.0, 0.82, 0.4))
			elif is_rocket:
				_explode(b.global_position, 125.0, dmg, Color(1.0, 0.5, 0.2))
			b.queue_free()
	)

func fire_energy_lightning(origin: Vector2, dir: int) -> void:
	var targets: Array = []
	for z in zombies_node.get_children():
		if z is ZombieEnemy and not z.is_dead:
			var dx: float = (z.global_position.x - origin.x) * dir
			if dx > -20.0 and dx < 540.0:
				targets.append(z)
	targets.sort_custom(func(a, b): return origin.distance_to(a.global_position) < origin.distance_to(b.global_position))

	var line := Line2D.new()
	line.width = 6.0
	line.default_color = Color(0.42, 0.96, 1.0)
	line.add_point(origin)

	var hit_count := 0
	var prev := origin
	for t in targets:
		if hit_count >= 3:
			break
		var dst: Vector2 = t.global_position + Vector2(0, -36)
		line.add_point((prev + dst) * 0.5 + Vector2(0, randf_range(-20, 20)))
		line.add_point(dst)
		prev = dst
		t.take_damage(10, dir > 0, true, true)
		hit_count += 1

	if is_instance_valid(boss) and boss.is_active and abs(boss.global_position.x - origin.x) < 560.0:
		line.add_point(boss.global_position + Vector2(0, -120))
		boss.take_damage(4)
		hit_count += 1

	if hit_count == 0:
		line.add_point(origin + Vector2(dir * 180.0, randf_range(-18, 18)))
		line.add_point(origin + Vector2(dir * 360.0, randf_range(-12, 12)))

	effects_node.add_child(line)
	var tw := create_tween()
	tw.tween_property(line, "modulate:a", 0.0, 0.24)
	tw.tween_callback(line.queue_free)

func _has_wall_between(from_pos: Vector2, to_pos: Vector2) -> bool:
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(from_pos, to_pos, 1)
	var hit := space.intersect_ray(query)
	return not hit.is_empty()

func perform_melee(center: Vector2, dir: int, m_id: String, melee: Dictionary) -> void:
	var rng: float = melee["range"]
	var dmg: int = melee["damage"]
	var origin: Vector2 = player.global_position + Vector2(0, -32.0)

	var max_reach := rng
	var wall_blocked := false
	var space := get_world_2d().direct_space_state
	var wall_query := PhysicsRayQueryParameters2D.create(origin, origin + Vector2(dir * rng, 0), 1)
	var wall_hit := space.intersect_ray(wall_query)
	if not wall_hit.is_empty():
		var hit_pos: Vector2 = wall_hit["position"]
		max_reach = maxf(16.0, absf(hit_pos.x - origin.x))
		wall_blocked = true

	if m_id == "trex_sword":
		SoundManager.play_sfx("sfx_trex")
		spawn_floating_text(origin + Vector2(dir * minf(65.0, max_reach), -62), "🦖 크앙!! 냠냠!", Color(1.0, 0.88, 0.15))
		var jaw_w := minf(130.0, max_reach)
		var upper := ColorRect.new()
		upper.size = Vector2(jaw_w, 32)
		upper.position = origin + Vector2(dir * jaw_w * 0.5, -36) - upper.size * 0.5
		upper.color = Color(0.22, 0.78, 0.34, 0.9)
		effects_node.add_child(upper)
		var lower := ColorRect.new()
		lower.size = Vector2(jaw_w, 32)
		lower.position = origin + Vector2(dir * jaw_w * 0.5, 18) - lower.size * 0.5
		lower.color = Color(0.22, 0.78, 0.34, 0.9)
		effects_node.add_child(lower)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(upper, "position:y", upper.position.y + 22.0, 0.18)
		tw.tween_property(lower, "position:y", lower.position.y - 22.0, 0.18)
		tw.chain().tween_property(upper, "modulate:a", 0.0, 0.16)
		tw.parallel().tween_property(lower, "modulate:a", 0.0, 0.16)
		tw.chain().tween_callback(func(): upper.queue_free(); lower.queue_free())

		var eaten := 0
		for z in zombies_node.get_children():
			if z is ZombieEnemy and not z.is_dead:
				var zpos: Vector2 = z.global_position + Vector2(0, -32)
				if center.distance_to(zpos) <= rng and not _has_wall_between(origin, zpos):
					z.take_damage(99, dir > 0, true, false)
					eaten += 1
					if eaten >= 3:
						break
		if is_instance_valid(boss) and boss.is_active:
			var bpos: Vector2 = boss.global_position + Vector2(0, -100)
			if center.distance_to(bpos) <= rng + 70.0 and not _has_wall_between(origin, bpos):
				boss.take_damage(7)
		return

	var slash_w := minf(rng * 0.75, max_reach)
	var slash := ColorRect.new()
	slash.size = Vector2(slash_w, 22)
	slash.position = origin + Vector2(dir * (slash_w * 0.5 + 14.0), 0) - slash.size * 0.5
	slash.color = GameData.GRADE_COLORS[melee["grade"]]
	effects_node.add_child(slash)
	var stw := create_tween()
	stw.tween_property(slash, "modulate:a", 0.0, 0.14)
	stw.tween_callback(slash.queue_free)

	var hit_any := false
	for z in zombies_node.get_children():
		if z is ZombieEnemy and not z.is_dead:
			var zpos: Vector2 = z.global_position + Vector2(0, -32)
			if center.distance_to(zpos) <= rng and not _has_wall_between(origin, zpos):
				z.take_damage(dmg, dir > 0, true, false)
				hit_any = true
	if is_instance_valid(boss) and boss.is_active:
		var bpos: Vector2 = boss.global_position + Vector2(0, -100)
		if center.distance_to(bpos) <= rng + 70.0 and not _has_wall_between(origin, bpos):
			boss.take_damage(dmg)
			hit_any = true

	if wall_blocked and not hit_any:
		SoundManager.play_sfx("sfx_wall_hit")
		spawn_dust(wall_hit["position"], Color(0.85, 0.85, 0.85))
	else:
		SoundManager.play_sfx("sfx_melee")

func throw_bomb(pos: Vector2, dir: int, b_id: String) -> void:
	if b_id == "annihilate":
		SoundManager.play_sfx("sfx_explosion", 0.03, 0.0)
		var flash := ColorRect.new()
		flash.position = Vector2(cam.get_screen_center_position().x - 700, 0)
		flash.size = Vector2(1400, 720)
		flash.color = Color(1.0, 0.92, 0.45, 0.9)
		effects_node.add_child(flash)
		var tw := create_tween()
		tw.tween_property(flash, "modulate:a", 0.0, 0.55)
		tw.tween_callback(flash.queue_free)
		show_toast("💥 초토화!! 화면 전체 좀비 일소!", Color(1.0, 0.85, 0.15))

		for z in zombies_node.get_children():
			if z is ZombieEnemy and not z.is_dead and abs(z.global_position.x - player.global_position.x) < 760.0:
				z.take_damage(99, true, true, true)
		if is_instance_valid(boss) and boss.is_active:
			boss.take_damage(12)
		return

	var target := pos + Vector2(dir * 220.0, 40.0)
	target.y = min(target.y, FLOOR_Y - 12.0)

	var orb := ColorRect.new()
	orb.size = Vector2(16, 16)
	orb.position = pos - Vector2(8, 8)
	orb.color = GameData.GRADE_COLORS[GameData.BOMBS[b_id]["grade"]]
	effects_node.add_child(orb)

	var tw := create_tween()
	tw.tween_property(orb, "position", target, 0.35).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		orb.queue_free()
		var bdata: Dictionary = GameData.BOMBS[b_id]
		if b_id == "thunder":
			SoundManager.play_sfx("sfx_lightning")
			var bolt := ColorRect.new()
			bolt.position = Vector2(target.x - 16, 0)
			bolt.size = Vector2(32, target.y)
			bolt.color = Color(0.55, 0.95, 1.0, 0.9)
			effects_node.add_child(bolt)
			var btw := create_tween()
			btw.tween_property(bolt, "modulate:a", 0.0, 0.3)
			btw.tween_callback(bolt.queue_free)
			_explode(target, bdata["radius"], bdata["damage"], Color(0.45, 0.9, 1.0))
		elif b_id == "molotov":
			_explode(target, bdata["radius"], bdata["damage"], Color(1.0, 0.45, 0.1))
		else:
			_explode(target, bdata["radius"], bdata["damage"], Color(1.0, 0.75, 0.2))
	)

func _explode(pos: Vector2, radius: float, dmg: int, color: Color) -> void:
	SoundManager.play_sfx("sfx_explosion")
	spawn_dust(pos, color)
	var ring := ColorRect.new()
	ring.size = Vector2(radius * 1.4, radius * 1.4)
	ring.position = pos - ring.size * 0.5
	ring.color = Color(color.r, color.g, color.b, 0.65)
	effects_node.add_child(ring)
	var tw := create_tween()
	tw.tween_property(ring, "modulate:a", 0.0, 0.28)
	tw.tween_callback(ring.queue_free)

	for z in zombies_node.get_children():
		if z is ZombieEnemy and not z.is_dead and pos.distance_to(z.global_position + Vector2(0, -30)) <= radius:
			z.take_damage(dmg, true, true, true)
	if is_instance_valid(boss) and boss.is_active and pos.distance_to(boss.global_position + Vector2(0, -100)) <= radius + 80.0:
		boss.take_damage(dmg)

func spawn_enemy_projectile(pos: Vector2, vel: Vector2, color: Color) -> void:
	var p := Area2D.new()
	p.global_position = pos
	p.collision_layer = 0
	p.collision_mask = 2

	var col := CollisionShape2D.new()
	var sh := CircleShape2D.new()
	sh.radius = 12.0
	col.shape = sh
	p.add_child(col)

	var vis := ColorRect.new()
	vis.size = Vector2(20, 20)
	vis.position = -vis.size * 0.5
	vis.color = color
	p.add_child(vis)

	p.set_meta("vel", vel)
	p.set_meta("life", 2.8)
	projectiles_node.add_child(p)

	p.body_entered.connect(func(body: Node):
		if body is PoppyPlayer:
			body.take_damage(1)
			p.queue_free()
	)

func _physics_process(delta: float) -> void:
	for p in projectiles_node.get_children():
		if not is_instance_valid(p):
			continue
		var vel: Vector2 = p.get_meta("vel", Vector2.ZERO)
		p.global_position += vel * delta
		var life: float = p.get_meta("life", 1.0) - delta
		p.set_meta("life", life)
		if life <= 0.0:
			p.queue_free()

# === 픽업 & 이펙트 ===

func spawn_weapon_box(pos: Vector2) -> void:
	var node := Node2D.new()
	node.global_position = pos
	node.set_meta("pickup_type", "weapon_box")

	var border := ColorRect.new()
	border.size = Vector2(40, 40)
	border.position = Vector2(-20, -20)
	border.color = Color(0.55, 0.34, 0.06)
	node.add_child(border)

	var box := ColorRect.new()
	box.size = Vector2(34, 34)
	box.position = Vector2(-17, -17)
	box.color = Color(1.0, 0.84, 0.15)
	node.add_child(box)

	var lbl := Label.new()
	lbl.text = "?"
	lbl.position = Vector2(-7, -14)
	UITheme.style_label(lbl, 22, Color.WHITE)
	node.add_child(lbl)
	pickups_node.add_child(node)

func spawn_heal_pickup(pos: Vector2) -> void:
	var node := Node2D.new()
	node.global_position = pos
	node.set_meta("pickup_type", "heal")

	var sp := Sprite2D.new()
	sp.texture = load("res://assets/kenney/Pixel Platformer Food Expansion/Tiles/tile_0000.png")
	sp.scale = Vector2(2.2, 2.2)
	node.add_child(sp)
	pickups_node.add_child(node)

func spawn_bomb_pickup(pos: Vector2) -> void:
	var node := Node2D.new()
	node.global_position = pos
	node.set_meta("pickup_type", "bomb")

	var lbl := Label.new()
	lbl.text = "💣"
	lbl.position = Vector2(-14, -16)
	UITheme.style_label(lbl, 22, Color(1.0, 0.9, 0.3))
	node.add_child(lbl)
	pickups_node.add_child(node)

func _collect_pickup(p: Node) -> void:
	var ptype: String = p.get_meta("pickup_type", "")
	p.queue_free()
	if ptype == "weapon_box":
		var res := GameData.open_weapon_box()
		if res["dud"]:
			SoundManager.play_sfx("sfx_box_dud")
			show_toast("💨 꽝!! 이미 가진 [%s] 입니다!" % res["name"], Color(0.85, 0.85, 0.85))
		else:
			SoundManager.play_sfx("sfx_box_win")
			var col: Color = GameData.GRADE_COLORS[res["grade"]]
			show_toast("🎉 [%s] %s 획득!!" % [res["grade"], res["name"]], col)
		_refresh_hud()
	elif ptype == "heal":
		player.heal(1)
	elif ptype == "bomb":
		GameData.bomb_count = min(GameData.MAX_BOMBS, GameData.bomb_count + 1)
		SoundManager.play_sfx("sfx_heal")
		show_toast("💣 폭탄 +1 보충!", Color(1.0, 0.82, 0.3))
		_refresh_hud()
	elif ptype == "trophy":
		_show_victory_screen()

func spawn_dropped_shield(pos: Vector2, dir: int) -> void:
	var lid := ColorRect.new()
	lid.size = Vector2(30, 34)
	lid.pivot_offset = lid.size * 0.5
	lid.position = pos - lid.pivot_offset
	lid.color = Color(0.72, 0.78, 0.85)
	effects_node.add_child(lid)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lid, "position:x", lid.position.x + dir * 58.0, 0.45)
	tw.tween_property(lid, "position:y", FLOOR_Y - 22.0, 0.45).set_ease(Tween.EASE_IN)
	tw.tween_property(lid, "rotation", dir * 5.2, 0.45)
	tw.chain().tween_interval(1.2)
	tw.tween_property(lid, "modulate:a", 0.0, 0.4)
	tw.tween_callback(lid.queue_free)

func spawn_dust(pos: Vector2, color: Color) -> void:
	for i in range(5):
		var sp := Sprite2D.new()
		sp.texture = smoke_tex
		sp.position = pos + Vector2(randf_range(-16, 16), randf_range(-14, 4))
		sp.scale = Vector2(0.08, 0.08)
		sp.modulate = color
		effects_node.add_child(sp)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(sp, "position:y", sp.position.y - randf_range(16, 40), 0.38)
		tw.tween_property(sp, "scale", Vector2(0.14, 0.14), 0.38)
		tw.tween_property(sp, "modulate:a", 0.0, 0.38)
		tw.chain().tween_callback(sp.queue_free)

func spawn_floating_text(pos: Vector2, text: String, color: Color) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.global_position = pos
	UITheme.style_label(lbl, 16, color)
	effects_node.add_child(lbl)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "position:y", pos.y - 38.0, 0.7)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.7)
	tw.chain().tween_callback(lbl.queue_free)

func on_zombie_killed() -> void:
	_refresh_hud()

# === 세련된 16-bit 아케이드 UI & 타이틀 화면 ===

func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	add_child(hud_layer)

	# 상단 왼쪽: 뽀삐 상태 카드
	var status_panel := PanelContainer.new()
	status_panel.position = Vector2(18, 14)
	status_panel.custom_minimum_size = Vector2(360, 52)
	status_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.07, 0.09, 0.16, 0.90), Color(0.98, 0.78, 0.22), 3, 10))
	hud_layer.add_child(status_panel)

	var shbox := HBoxContainer.new()
	shbox.add_theme_constant_override("separation", 18)
	status_panel.add_child(shbox)

	hp_label = Label.new()
	UITheme.style_label(hp_label, 20, Color.WHITE)
	shbox.add_child(hp_label)

	kills_label = Label.new()
	UITheme.style_label(kills_label, 16, Color(0.75, 0.95, 1.0))
	shbox.add_child(kills_label)

	# 상단 중앙: 스테이지 이름 + 진행도 바
	var stage_panel := PanelContainer.new()
	stage_panel.position = Vector2(460, 14)
	stage_panel.custom_minimum_size = Vector2(360, 58)
	stage_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.07, 0.09, 0.16, 0.90), Color(0.45, 0.65, 0.95), 3, 10))
	hud_layer.add_child(stage_panel)

	var svbox := VBoxContainer.new()
	stage_panel.add_child(svbox)

	stage_name_label = Label.new()
	stage_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(stage_name_label, 15, Color(0.4, 0.95, 0.5))
	svbox.add_child(stage_name_label)

	var prog_wrap := Control.new()
	prog_wrap.custom_minimum_size = Vector2(260, 10)
	svbox.add_child(prog_wrap)

	var prog_bg := ColorRect.new()
	prog_bg.position = Vector2(40, 0)
	prog_bg.size = Vector2(260, 8)
	prog_bg.color = Color(0.18, 0.20, 0.30)
	prog_wrap.add_child(prog_bg)

	stage_prog_fill = ColorRect.new()
	stage_prog_fill.position = Vector2(40, 0)
	stage_prog_fill.size = Vector2(0, 8)
	stage_prog_fill.color = Color(1.0, 0.86, 0.22)
	prog_wrap.add_child(stage_prog_fill)

	# 하단 왼쪽: 세련된 무기 슬롯 카드 3개
	for i in range(3):
		var p := PanelContainer.new()
		p.position = Vector2(18 + i * 258, 636)
		p.custom_minimum_size = Vector2(246, 68)
		p.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.07, 0.09, 0.16, 0.90), Color(0.35, 0.4, 0.55), 3, 10))
		hud_layer.add_child(p)
		slot_panels.append(p)

		var lbl := Label.new()
		UITheme.style_label(lbl, 14, Color.WHITE)
		p.add_child(lbl)
		slot_labels.append(lbl)

	# 하단 오른쪽: 조작키 안내 배지
	var help_panel := PanelContainer.new()
	help_panel.position = Vector2(822, 646)
	help_panel.custom_minimum_size = Vector2(440, 54)
	help_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.06, 0.08, 0.14, 0.82), Color(0.32, 0.38, 0.52), 2, 8))
	hud_layer.add_child(help_panel)

	var help := Label.new()
	help.text = "이동:←→/AD  2단점프:Space  구르기:Shift\n공격:Z/클릭  무기:1·2·3 (Q교체)  재장전:R"
	UITheme.style_label(help, 12, Color(0.86, 0.92, 1.0), 2)
	help_panel.add_child(help)

	# 터치에서는 화면 버튼(web/touch.js)이 무기 카드와 조작키 안내를 대신한다
	if GameData.touch_mode:
		help_panel.visible = false
		for p in slot_panels:
			p.visible = false
		# 작은 화면에서도 하트가 잘 보이게 키운다
		status_panel.custom_minimum_size.x = 250
		status_panel.scale = Vector2(1.5, 1.5)

	# 재장전 게이지
	reload_bg = ColorRect.new()
	reload_bg.position = Vector2(18, 618)
	reload_bg.size = Vector2(246, 12)
	reload_bg.color = Color(0.12, 0.14, 0.2, 0.95)
	reload_bg.visible = false
	hud_layer.add_child(reload_bg)

	reload_sweetspot = ColorRect.new()
	reload_sweetspot.position = Vector2(18 + 246 * 0.45, 618)
	reload_sweetspot.size = Vector2(246 * 0.27, 12)
	reload_sweetspot.color = Color(0.25, 0.92, 0.38, 0.85)
	reload_sweetspot.visible = false
	hud_layer.add_child(reload_sweetspot)

	reload_fill = ColorRect.new()
	reload_fill.position = Vector2(18, 618)
	reload_fill.size = Vector2(0, 12)
	reload_fill.color = Color(1.0, 0.9, 0.25)
	reload_fill.visible = false
	hud_layer.add_child(reload_fill)

	if GameData.touch_mode:
		for bar in [reload_bg, reload_sweetspot, reload_fill]:
			bar.position += Vector2(499, -402)
			bar.size.y = 20

	# 중앙 알림 배너
	toast_panel = PanelContainer.new()
	toast_panel.position = Vector2(240, 86)
	toast_panel.custom_minimum_size = Vector2(800, 44)
	toast_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.06, 0.08, 0.14, 0.90), Color(1.0, 0.86, 0.25), 3, 12))
	toast_panel.visible = false
	hud_layer.add_child(toast_panel)

	toast_label = Label.new()
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(toast_label, 20, Color.WHITE)
	toast_panel.add_child(toast_label)

	# 보스 체력 바
	boss_bar_panel = Control.new()
	boss_bar_panel.visible = false
	hud_layer.add_child(boss_bar_panel)

	var bbg := ColorRect.new()
	bbg.position = Vector2(340, 162)
	bbg.size = Vector2(600, 24)
	bbg.color = Color(0.10, 0.10, 0.16, 0.95)
	boss_bar_panel.add_child(bbg)

	boss_bar_fill = ColorRect.new()
	boss_bar_fill.position = Vector2(343, 165)
	boss_bar_fill.size = Vector2(594, 18)
	boss_bar_fill.color = Color(0.25, 0.65, 1.0)
	boss_bar_panel.add_child(boss_bar_fill)

	boss_title_label = Label.new()
	boss_title_label.position = Vector2(340, 134)
	boss_title_label.size = Vector2(600, 26)
	boss_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(boss_title_label, 18, Color.WHITE)
	boss_bar_panel.add_child(boss_title_label)

	if GameData.touch_mode:
		toast_panel.position.y = 98
		boss_bar_panel.position.y = 14

	# 승리 / 게임오버 오버레이
	overlay_panel = ColorRect.new()
	overlay_panel.size = Vector2(1280, 720)
	overlay_panel.color = Color(0.04, 0.05, 0.12, 0.88)
	overlay_panel.visible = false
	hud_layer.add_child(overlay_panel)
	if GameData.touch_mode:
		overlay_panel.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and is_game_ended and Time.get_ticks_msec() - ended_at > 800:
				_restart_game()
		)

	overlay_trophy = TextureRect.new()
	overlay_trophy.texture = load("res://assets/sprites/golden_bone_trophy.png")
	overlay_trophy.position = Vector2(540, 135)
	overlay_trophy.size = Vector2(200, 200)
	overlay_trophy.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	overlay_trophy.visible = false
	overlay_panel.add_child(overlay_trophy)

	overlay_title = Label.new()
	overlay_title.position = Vector2(90, 355)
	overlay_title.size = Vector2(1100, 64)
	overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(overlay_title, 36, Color(1.0, 0.88, 0.2), 4)
	overlay_panel.add_child(overlay_title)

	overlay_sub = Label.new()
	overlay_sub.position = Vector2(140, 440)
	overlay_sub.size = Vector2(1000, 64)
	overlay_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(overlay_sub, 20, Color.WHITE)
	overlay_panel.add_child(overlay_sub)

func _build_title_screen() -> void:
	title_panel = ColorRect.new()
	title_panel.size = Vector2(1280, 720)
	title_panel.color = Color(0.06, 0.08, 0.18, 0.94)
	hud_layer.add_child(title_panel)

	var brand := Label.new()
	brand.text = "★ TEO GAMES PRESENTS ★"
	brand.position = Vector2(0, 74)
	brand.size = Vector2(1280, 34)
	brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(brand, 20, Color(0.45, 0.90, 1.0))
	title_panel.add_child(brand)

	var title := Label.new()
	title.text = "특수부대 강아지 : 뽀삐의 모험"
	title.position = Vector2(0, 118)
	title.size = Vector2(1280, 72)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(title, 48, Color(1.0, 0.88, 0.2), 5)
	title_panel.add_child(title)

	var hero_img := TextureRect.new()
	hero_img.texture = load("res://assets/sprites/poppy_idle.png")
	hero_img.position = Vector2(540, 210)
	hero_img.size = Vector2(200, 190)
	hero_img.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	title_panel.add_child(hero_img)

	var start_btn := UITheme.make_button("▶  1스테이지부터 모험 시작!", Color(0.30, 0.92, 0.45), 24)
	start_btn.position = Vector2(440, 430)
	start_btn.size = Vector2(400, 64)
	start_btn.pressed.connect(func():
		_start_from_stage(1)
	)
	title_panel.add_child(start_btn)

	var sub := Label.new()
	sub.text = "원하는 스테이지로 바로 점프!"
	sub.position = Vector2(0, 520)
	sub.size = Vector2(1280, 30)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(sub, 16, Color(0.85, 0.9, 1.0))
	title_panel.add_child(sub)

	var stage_names := ["1. 동네", "2. 네온 도시", "3. 화산", "4. 우주 + 보스"]
	for i in range(4):
		var snum := i + 1
		var btn := UITheme.make_button(stage_names[i], GameData.STAGES[snum]["accent"], 16)
		btn.position = Vector2(230 + i * 210, 560)
		btn.size = Vector2(190, 50)
		btn.pressed.connect(func():
			_start_from_stage(snum)
		)
		title_panel.add_child(btn)

func _start_from_stage(stage_num: int) -> void:
	GameData.show_title_screen = false
	GameData.reset_run(stage_num)
	title_panel.visible = false
	run_time = 0.0
	from_first_stage = (stage_num == 1)
	_load_stage(stage_num)
	player.controls_enabled = true
	GameData.tell_web("playing", true)

func _on_hp_changed(hp: int, max_hp: int) -> void:
	if not hp_label:
		return
	var hearts := ""
	for i in range(max_hp):
		hearts += "❤️" if i < hp else "🖤"
	hp_label.text = "🐶 뽀삐  " + hearts

func _refresh_hud() -> void:
	if slot_labels.is_empty():
		return
	kills_label.text = "🧟 %d" % GameData.kills

	var gun: Dictionary = GameData.GUNS[GameData.current_gun]
	var ammo_txt := "∞ 무한" if gun["infinite"] else ("%d/%d" % [player.ammo_map[GameData.current_gun], gun["mag_size"]])
	var mdata: Dictionary = GameData.MELEES[GameData.current_melee]
	var bdata: Dictionary = GameData.BOMBS[GameData.current_bomb]

	var grades := [gun["grade"], mdata["grade"], bdata["grade"]]
	slot_labels[0].text = "[1] %s (%s)\n탄약: %s" % [gun["name"], gun["grade"], ammo_txt]
	slot_labels[1].text = "[2] %s (%s)\n근접무기" % [mdata["name"], mdata["grade"]]
	slot_labels[2].text = "[3] %s (%s)\n수량: %d/%d" % [bdata["name"], bdata["grade"], GameData.bomb_count, GameData.MAX_BOMBS]

	for i in range(3):
		var col: Color = GameData.GRADE_COLORS[grades[i]]
		slot_labels[i].add_theme_color_override("font_color", col)
		var is_active := (player.active_slot == i)
		var bg := Color(0.14, 0.18, 0.30, 0.96) if is_active else Color(0.06, 0.08, 0.14, 0.82)
		var border := col if is_active else Color(0.28, 0.32, 0.44)
		slot_panels[i].add_theme_stylebox_override("panel", UITheme.make_panel_style(bg, border, 4 if is_active else 2, 10))

	if GameData.touch_mode:
		var web_hud := {
			"active": player.active_slot,
			"names": [gun["name"], mdata["name"], bdata["name"]],
			"counts": [ammo_txt, mdata["grade"], "%d/%d" % [GameData.bomb_count, GameData.MAX_BOMBS]],
			"colors": grades.map(func(g): return "#" + GameData.GRADE_COLORS[g].to_html(false)),
		}
		var packed := JSON.stringify(web_hud)
		if packed != last_web_hud:
			last_web_hud = packed
			GameData.tell_web("hud", web_hud)

	reload_bg.visible = player.is_reloading
	reload_fill.visible = player.is_reloading
	reload_sweetspot.visible = player.is_reloading and gun["reload_type"] == "active_timing"
	if player.is_reloading:
		var prog: float = clampf(1.0 - (player.reload_timer / maxf(0.01, player.reload_duration)), 0.0, 1.0)
		reload_fill.size.x = 246.0 * prog

func show_toast(text: String, color: Color) -> void:
	if not toast_label:
		return
	toast_label.text = text
	toast_label.add_theme_color_override("font_color", color)
	toast_panel.visible = true
	toast_timer = 2.8

func _on_boss_hp_changed(hp: int, max_hp: int, enraged: bool, time_left: float) -> void:
	boss_bar_fill.size.x = 594.0 * clampf(float(hp) / float(max_hp), 0.0, 1.0)
	if enraged:
		boss_bar_fill.color = Color(1.0, 0.22, 0.22)
		boss_title_label.text = "🔥 화난 빨간 뿔 외계인!! (분노 모드)"
	else:
		boss_bar_fill.color = Color(0.28, 0.68, 1.0)
		boss_title_label.text = "👾 거대 파란 뿔 외계인  (분노까지 %d초)" % int(ceil(time_left))

func _on_boss_defeated(pos: Vector2) -> void:
	boss_bar_panel.visible = false
	show_toast("🏆 외계인 격파!! 황금 뼈다귀 트로피를 획득하세요!!", Color(1.0, 0.9, 0.2))

	var trophy := Node2D.new()
	trophy.global_position = Vector2(pos.x, FLOOR_Y - 52)
	trophy.set_meta("pickup_type", "trophy")
	var sp := Sprite2D.new()
	sp.texture = load("res://assets/sprites/golden_bone_trophy.png")
	sp.scale = Vector2(0.38, 0.38)
	trophy.add_child(sp)
	pickups_node.add_child(trophy)

func _restart_hint() -> String:
	return "화면을 누르세요!" if GameData.touch_mode else "R 또는 Enter 키를 누르세요!"

func _finish_game() -> void:
	is_game_ended = true
	ended_at = Time.get_ticks_msec()
	GameData.tell_web("playing", false)

func _show_victory_screen() -> void:
	if is_game_ended:
		return
	_finish_game()
	# 1스테이지부터 끝까지 깬 기록만 랭킹에 올린다
	if from_first_stage:
		GameData.tell_web("clear", int(round(run_time * 1000.0)))
	SoundManager.play_bgm("bgm_victory", false)
	overlay_panel.visible = true
	overlay_trophy.visible = true
	overlay_title.text = "🏆 세상을 구했다! 황금 뼈다귀 트로피 획득! 🏆"
	overlay_sub.text = "Teo Games — 특수부대 강아지 전 스테이지 클리어! (처치: %d마리)\n다시 플레이하려면 %s" % [GameData.kills, _restart_hint()]

func _on_player_died() -> void:
	_finish_game()
	overlay_panel.visible = true
	overlay_trophy.visible = false
	overlay_title.text = "💥 뽀삐가 쓰러졌어요!"
	overlay_title.add_theme_color_override("font_color", Color(1.0, 0.4, 0.4))
	overlay_sub.text = "다시 도전하려면 " + _restart_hint()
