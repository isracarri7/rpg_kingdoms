extends Node

# ============================================================
# EVENT MANAGER — Singleton/Autoload
# Gestiona eventos del mundo (económicos, diplomáticos, etc.)
# ============================================================

var _event_definitions: Array = []
var _active_events: Array = []       # [{event_data, weeks_remaining}]
var _event_cooldowns: Dictionary = {} # { event_id: weeks_until_available }

signal event_started(event_id: String, event_name: String)
signal event_ended(event_id: String)

func _ready() -> void:
	_load_event_definitions()
	TimeManager.weekly_tick.connect(_on_weekly_tick)
	TimeManager.season_changed.connect(_on_season_changed)
	print("[EventManager] Inicializado con %d eventos posibles." % _event_definitions.size())

func _load_event_definitions() -> void:
	var file := FileAccess.open("res://data/events.json", FileAccess.READ)
	if not file:
		push_error("[EventManager] No se pudo cargar events.json")
		return
	var json := JSON.new()
	json.parse(file.get_as_text())
	file.close()
	_event_definitions = json.get_data().get("world_events", [])

func _on_weekly_tick() -> void:
	_update_cooldowns()
	_update_active_events()
	_check_random_events()
	_check_condition_events()

func _on_season_changed(season: String) -> void:
	_check_seasonal_events(season)

# ============================================================
# EVENTOS ALEATORIOS
# ============================================================

func _check_random_events() -> void:
	for event_def in _event_definitions:
		if event_def.get("trigger", "") != "random":
			continue
		if _is_on_cooldown(event_def["id"]):
			continue
		if _is_active(event_def["id"]):
			continue

		var probability: float = event_def.get("probability_per_week", 0.01)
		if randf() < probability:
			_start_event(event_def)

func _check_condition_events() -> void:
	for event_def in _event_definitions:
		if event_def.get("trigger", "") != "condition":
			continue
		if _is_active(event_def["id"]):
			continue

		var condition: String = event_def.get("condition", "")
		if _evaluate_condition(condition):
			_start_event(event_def)

func _check_seasonal_events(season: String) -> void:
	for event_def in _event_definitions:
		if event_def.get("trigger", "") != "seasonal":
			continue
		if event_def.get("season", "") != season:
			continue
		if _is_active(event_def["id"]):
			continue
		_start_event(event_def)

func _evaluate_condition(condition: String) -> bool:
	# Evaluar condiciones simples como "valdhelm_ashenmoor_relation < -60"
	if condition.contains("_relation < "):
		var parts := condition.split("_relation < ")
		if parts.size() == 2:
			var kingdoms := parts[0].split("_")
			if kingdoms.size() == 2:
				var threshold := int(parts[1])
				var relation := DiplomacyManager.get_relation(kingdoms[0], kingdoms[1])
				return relation < threshold
	return false

# ============================================================
# GESTIÓN DE EVENTOS
# ============================================================

func _start_event(event_def: Dictionary) -> void:
	var duration_min: int = event_def.get("duration_weeks_min", 1)
	var duration_max: int = event_def.get("duration_weeks_max", 3)
	var duration: int = randi_range(duration_min, duration_max)

	var active_event := {
		"id": event_def["id"],
		"name": event_def.get("name", "Evento"),
		"data": event_def,
		"weeks_remaining": duration
	}
	_active_events.append(active_event)

	# Aplicar efectos económicos
	var economic_effects: Dictionary = event_def.get("economic_effects", {})
	var affected_kingdom: String = event_def.get("affected_kingdom", "")
	_apply_economic_effects(economic_effects, affected_kingdom, duration)

	# Aplicar efectos diplomáticos
	var diplomacy_effects: Dictionary = event_def.get("diplomacy_effects", {})
	_apply_diplomacy_effects(diplomacy_effects)

	event_started.emit(event_def["id"], event_def.get("name", ""))
	print("[EventManager] 🌍 Evento iniciado: '%s' (duración: %d semanas)" % [event_def.get("name", ""), duration])

	# Cooldown
	var cooldown: int = event_def.get("cooldown_weeks", 10)
	_event_cooldowns[event_def["id"]] = cooldown

func _apply_economic_effects(effects: Dictionary, kingdom: String, duration: int) -> void:
	for resource_id in effects:
		if resource_id == "all":
			# Afecta todos los recursos del reino
			continue
		var effect: Dictionary = effects[resource_id]
		var price_mod: float = effect.get("price_multiplier", 1.0)
		if price_mod != 1.0 and kingdom != "":
			EconomyManager.add_price_modifier(resource_id, kingdom, price_mod, duration)

func _apply_diplomacy_effects(effects: Dictionary) -> void:
	for key in effects:
		if key.contains("_"):
			var kingdoms := key.split("_")
			if kingdoms.size() == 2:
				DiplomacyManager.modify_relation(kingdoms[0], kingdoms[1], effects[key])

func _update_active_events() -> void:
	var to_remove := []
	for event in _active_events:
		event["weeks_remaining"] -= 1
		if event["weeks_remaining"] <= 0:
			to_remove.append(event)
			event_ended.emit(event["id"])
			print("[EventManager] Evento terminado: '%s'" % event["name"])

	for event in to_remove:
		_active_events.erase(event)

func _update_cooldowns() -> void:
	for event_id in _event_cooldowns.keys():
		_event_cooldowns[event_id] -= 1
		if _event_cooldowns[event_id] <= 0:
			_event_cooldowns.erase(event_id)

# ============================================================
# DISPARAR EVENTO MANUALMENTE (para misiones/scripts)
# ============================================================

func trigger_event(event_id: String) -> bool:
	for event_def in _event_definitions:
		if event_def["id"] == event_id:
			if not _is_active(event_id):
				_start_event(event_def)
				return true
	return false

# ============================================================
# UTILIDADES
# ============================================================

func _is_active(event_id: String) -> bool:
	for event in _active_events:
		if event["id"] == event_id:
			return true
	return false

func _is_on_cooldown(event_id: String) -> bool:
	return _event_cooldowns.has(event_id)

func get_active_events() -> Array:
	return _active_events.duplicate()

func get_active_event_names() -> Array[String]:
	var names: Array[String] = []
	for event in _active_events:
		names.append(event["name"])
	return names

func get_save_data() -> Dictionary:
	return {
		"active_events": _active_events.duplicate(true),
		"cooldowns": _event_cooldowns.duplicate()
	}

func load_save_data(data: Dictionary) -> void:
	_active_events = data.get("active_events", [])
	_event_cooldowns = data.get("cooldowns", {})
