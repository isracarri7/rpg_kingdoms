extends Node

# ============================================================
# GAME MANAGER — Singleton/Autoload
# Estado global del juego, guardado y carga
# ============================================================

const SAVE_PATH := "user://reinos_save.json"
const GAME_VERSION := "0.1.0"

# Estado del jugador
var player_name: String = ""
var player_stats: Dictionary = {
	"VIT": 10,  # Vitalidad (vida máxima = VIT * 10)
	"FUE": 5,   # Fuerza (daño cuerpo a cuerpo, carga)
	"DES": 5,   # Destreza (velocidad ataque, crítico)
	"INT": 5,   # Intelecto (magia, pociones)
	"CAR": 5,   # Carisma (precios, relaciones más rápido)
	"SIG": 5    # Sigilo (robo, evasión, contrabando)
}
var player_level: int = 1
var player_experience: int = 0
var player_gold: int = 50
var player_inventory: Array = []
var player_current_kingdom: String = "tierras_libres"
var player_current_location: String = "Cruce de Caminos"

# Camino de vida del jugador (puede tener múltiples)
var player_paths: Dictionary = {
	"warrior_rank": 0,    # 0=ninguno, 1=guardia, 2=soldado, 3=capitán, 4=general
	"scholar_rank": 0,    # 0=ninguno, 1=aprendiz, 2=mago, 3=consejero, 4=archimago
	"merchant_rank": 0,   # 0=ninguno, 1=buhonero, 2=comerciante, 3=magnate, 4=consejero económico
	"settler_rank": 0,    # 0=ninguno, 1=colono, 2=agricultor, 3=señor de aldea
	"noble_rank": 0,      # 0=ninguno, 1=pretendiente, 2=consorte, 3=mano_del_rey, 4=heredero
	"shadow_rank": 0      # 0=ninguno, 1=ladrón, 2=espía, 3=maestro_espía
}

# Social tier alcanzado por reino
var social_tiers: Dictionary = {
	"valdhelm": 0,
	"sorvenna": 0,
	"kelmara": 0,
	"ashenmoor": 0,
	"tierras_libres": 1  # Empieza con acceso al nivel 1 en zona neutral
}

# Estado del juego
var game_started: bool = false
var current_week: int = 1
var current_season: String = "spring"  # spring, summer, autumn, winter
var play_time_seconds: float = 0.0

signal player_stats_changed(stat_name: String, new_value: int)
signal player_gold_changed(new_amount: int)
signal player_level_up(new_level: int)
signal game_saved()
signal game_loaded()

func _ready() -> void:
	print("[GameManager] Inicializado. Versión: ", GAME_VERSION)

func _process(delta: float) -> void:
	if game_started:
		play_time_seconds += delta

# ============================================================
# GESTIÓN DE STATS
# ============================================================

func get_max_hp() -> int:
	return player_stats["VIT"] * 10

func get_stat(stat: String) -> int:
	return player_stats.get(stat, 0)

func modify_stat(stat: String, amount: int) -> void:
	if stat in player_stats:
		player_stats[stat] = max(1, player_stats[stat] + amount)
		player_stats_changed.emit(stat, player_stats[stat])

func add_experience(amount: int) -> void:
	player_experience += amount
	var xp_needed := _xp_for_next_level()
	while player_experience >= xp_needed:
		player_experience -= xp_needed
		player_level += 1
		player_level_up.emit(player_level)
		xp_needed = _xp_for_next_level()

func _xp_for_next_level() -> int:
	return player_level * 100

# ============================================================
# GESTIÓN DE ORO
# ============================================================

func add_gold(amount: int) -> void:
	player_gold += amount
	player_gold_changed.emit(player_gold)

func spend_gold(amount: int) -> bool:
	if player_gold >= amount:
		player_gold -= amount
		player_gold_changed.emit(player_gold)
		return true
	return false

func has_gold(amount: int) -> bool:
	return player_gold >= amount

# ============================================================
# GESTIÓN DE CAMINO DE VIDA
# ============================================================

func get_path_rank(path: String) -> int:
	return player_paths.get(path, 0)

func advance_path(path: String) -> void:
	if path in player_paths:
		player_paths[path] += 1
		print("[GameManager] Jugador avanzó en camino '%s' al rango %d" % [path, player_paths[path]])

func get_social_tier(kingdom: String) -> int:
	return social_tiers.get(kingdom, 0)

func unlock_social_tier(kingdom: String, tier: int) -> void:
	if kingdom in social_tiers:
		social_tiers[kingdom] = max(social_tiers[kingdom], tier)
		print("[GameManager] Tier social desbloqueado en %s: nivel %d" % [kingdom, tier])

# ============================================================
# GUARDADO Y CARGA
# ============================================================

func save_game() -> void:
	var save_data := {
		"version": GAME_VERSION,
		"timestamp": Time.get_datetime_string_from_system(),
		"player": {
			"name": player_name,
			"stats": player_stats,
			"level": player_level,
			"experience": player_experience,
			"gold": player_gold,
			"inventory": player_inventory,
			"current_kingdom": player_current_kingdom,
			"current_location": player_current_location,
			"paths": player_paths,
			"social_tiers": social_tiers
		},
		"world": {
			"week": current_week,
			"season": current_season,
			"play_time": play_time_seconds
		},
		"economy": EconomyManager.get_save_data(),
		"diplomacy": DiplomacyManager.get_save_data(),
		"relations": RelationManager.get_save_data(),
		"quests": QuestManager.get_save_data()
	}

	var json_string := JSON.stringify(save_data, "\t")
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file:
		file.store_string(json_string)
		file.close()
		game_saved.emit()
		print("[GameManager] Juego guardado en: ", SAVE_PATH)
	else:
		push_error("[GameManager] Error al guardar en: " + SAVE_PATH)

func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		print("[GameManager] No existe archivo de guardado.")
		return false

	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not file:
		push_error("[GameManager] No se pudo abrir archivo de guardado.")
		return false

	var json_string := file.get_as_text()
	file.close()

	var json := JSON.new()
	var error := json.parse(json_string)
	if error != OK:
		push_error("[GameManager] Error parseando guardado: " + json.get_error_message())
		return false

	var data: Dictionary = json.get_data()

	# Cargar datos del jugador
	var p: Dictionary = data.get("player", {})
	player_name = p.get("name", "")
	player_stats = p.get("stats", player_stats)
	player_level = p.get("level", 1)
	player_experience = p.get("experience", 0)
	player_gold = p.get("gold", 50)
	player_inventory = p.get("inventory", [])
	player_current_kingdom = p.get("current_kingdom", "tierras_libres")
	player_current_location = p.get("current_location", "Cruce de Caminos")
	player_paths = p.get("paths", player_paths)
	social_tiers = p.get("social_tiers", social_tiers)

	# Cargar estado del mundo
	var w: Dictionary = data.get("world", {})
	current_week = w.get("week", 1)
	current_season = w.get("season", "spring")
	play_time_seconds = w.get("play_time", 0.0)

	# Cargar otros managers
	if data.has("economy"):
		EconomyManager.load_save_data(data["economy"])
	if data.has("diplomacy"):
		DiplomacyManager.load_save_data(data["diplomacy"])
	if data.has("relations"):
		RelationManager.load_save_data(data["relations"])
	if data.has("quests"):
		QuestManager.load_save_data(data["quests"])

	game_loaded.emit()
	print("[GameManager] Juego cargado correctamente.")
	return true

func has_save_file() -> bool:
	return FileAccess.file_exists(SAVE_PATH)

func delete_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
		print("[GameManager] Guardado eliminado.")
