extends Node

# ============================================================
# AUDIO MANAGER — Singleton/Autoload
# Gestiona música y efectos de sonido
# ============================================================

@onready var _music_player: AudioStreamPlayer = AudioStreamPlayer.new()
@onready var _sfx_player: AudioStreamPlayer = AudioStreamPlayer.new()

var _current_track: String = ""
var music_volume: float = 0.8
var sfx_volume: float = 1.0

func _ready() -> void:
	add_child(_music_player)
	add_child(_sfx_player)
	_music_player.volume_db = linear_to_db(music_volume)
	_sfx_player.volume_db = linear_to_db(sfx_volume)
	print("[AudioManager] Inicializado.")

func play_music(track_path: String, fade: bool = true) -> void:
	if _current_track == track_path:
		return
	_current_track = track_path
	# TODO: Implementar fade in/out cuando haya assets de audio
	print("[AudioManager] Reproduciendo música: ", track_path)

func play_sfx(sfx_path: String) -> void:
	# TODO: Implementar cuando haya assets de audio
	pass

func set_music_volume(volume: float) -> void:
	music_volume = clamp(volume, 0.0, 1.0)
	_music_player.volume_db = linear_to_db(music_volume)

func set_sfx_volume(volume: float) -> void:
	sfx_volume = clamp(volume, 0.0, 1.0)
	_sfx_player.volume_db = linear_to_db(sfx_volume)

func stop_music() -> void:
	_music_player.stop()
	_current_track = ""
