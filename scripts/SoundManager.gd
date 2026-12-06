extends Node

var bgm_player: AudioStreamPlayer
var bgm_looping := true
var current_bgm_name := ""

var sfx_players: Array[AudioStreamPlayer] = []
var sfx_cache: Dictionary = {}
var bgm_cache: Dictionary = {}
var sfx_index := 0

func _ready() -> void:
	bgm_player = AudioStreamPlayer.new()
	bgm_player.volume_db = -7.0
	add_child(bgm_player)
	bgm_player.finished.connect(_on_bgm_finished)

	for i in range(12):
		var p := AudioStreamPlayer.new()
		p.volume_db = -4.0
		add_child(p)
		sfx_players.append(p)

func _on_bgm_finished() -> void:
	if bgm_looping and bgm_player.stream != null:
		bgm_player.play()

func play_bgm(name: String, loop: bool = true) -> void:
	if current_bgm_name == name and bgm_player.playing:
		return
	current_bgm_name = name
	bgm_looping = loop
	var path := "res://assets/audio/%s.wav" % name
	if not bgm_cache.has(name):
		bgm_cache[name] = load(path)
	var stream: AudioStream = bgm_cache[name]
	if stream:
		bgm_player.stream = stream
		bgm_player.play()

func stop_bgm() -> void:
	bgm_looping = false
	current_bgm_name = ""
	bgm_player.stop()

func _exit_tree() -> void:
	bgm_player.stream = null
	for p in sfx_players:
		p.stream = null
	bgm_cache.clear()
	sfx_cache.clear()

func play_sfx(name: String, pitch_var: float = 0.06, vol_db: float = -4.0) -> void:
	var path := "res://assets/audio/%s.wav" % name
	if not sfx_cache.has(name):
		sfx_cache[name] = load(path)
	var stream: AudioStream = sfx_cache[name]
	if not stream:
		return
	var p := sfx_players[sfx_index]
	sfx_index = (sfx_index + 1) % sfx_players.size()
	p.stream = stream
	p.volume_db = vol_db
	p.pitch_scale = randf_range(1.0 - pitch_var, 1.0 + pitch_var)
	p.play()
