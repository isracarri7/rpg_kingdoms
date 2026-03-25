extends Node

# ============================================================
# QUEST MANAGER — Singleton/Autoload
# Gestiona misiones activas, completadas y disponibles
# ============================================================

enum QuestStatus { AVAILABLE, ACTIVE, COMPLETED, FAILED }

var _active_quests: Dictionary = {}    # { quest_id: quest_instance }
var _completed_quests: Array = []
var _failed_quests: Array = []

signal quest_started(quest_id: String, quest_name: String)
signal quest_completed(quest_id: String, quest_name: String)
signal quest_failed(quest_id: String)
signal quest_objective_updated(quest_id: String, objective_id: String, progress: int, required: int)

func _ready() -> void:
	print("[QuestManager] Inicializado.")

# ============================================================
# GESTIÓN DE MISIONES
# ============================================================

func start_quest(quest_data: Dictionary) -> bool:
	var quest_id: String = quest_data.get("id", "")
	if quest_id == "" or is_quest_active(quest_id) or is_quest_completed(quest_id):
		return false

	var quest_instance := {
		"id": quest_id,
		"name": quest_data.get("name", "Misión"),
		"description": quest_data.get("description", ""),
		"giver_npc": quest_data.get("giver_npc", ""),
		"kingdom": quest_data.get("kingdom", ""),
		"objectives": quest_data.get("objectives", []).duplicate(true),
		"rewards": quest_data.get("rewards", {}),
		"time_limit_weeks": quest_data.get("time_limit_weeks", -1),
		"weeks_elapsed": 0
	}

	# Inicializar progreso de objetivos
	for objective in quest_instance["objectives"]:
		objective["current"] = 0

	_active_quests[quest_id] = quest_instance
	quest_started.emit(quest_id, quest_instance["name"])
	print("[QuestManager] Misión iniciada: '%s'" % quest_instance["name"])
	return true

func update_objective(quest_id: String, objective_id: String, amount: int = 1) -> void:
	if not is_quest_active(quest_id):
		return

	var quest: Dictionary = _active_quests[quest_id]
	for objective in quest["objectives"]:
		if objective.get("id", "") == objective_id:
			objective["current"] = min(objective.get("current", 0) + amount, objective.get("required", 1))
			quest_objective_updated.emit(quest_id, objective_id, objective["current"], objective["required"])
			break

	if _all_objectives_complete(quest_id):
		complete_quest(quest_id)

func complete_quest(quest_id: String) -> void:
	if not is_quest_active(quest_id):
		return

	var quest: Dictionary = _active_quests[quest_id]
	_active_quests.erase(quest_id)
	_completed_quests.append(quest_id)

	# Entregar recompensas
	_deliver_rewards(quest.get("rewards", {}), quest.get("giver_npc", ""))

	quest_completed.emit(quest_id, quest["name"])
	print("[QuestManager] ✅ Misión completada: '%s'" % quest["name"])

func fail_quest(quest_id: String) -> void:
	if not is_quest_active(quest_id):
		return
	_active_quests.erase(quest_id)
	_failed_quests.append(quest_id)
	quest_failed.emit(quest_id)

func _deliver_rewards(rewards: Dictionary, giver_npc: String) -> void:
	var gold: int = rewards.get("gold", 0)
	if gold > 0:
		GameManager.add_gold(gold)

	var xp: int = rewards.get("experience", 0)
	if xp > 0:
		GameManager.add_experience(xp)

	var relation_bonus: int = rewards.get("relation_bonus", 0)
	if relation_bonus > 0 and giver_npc != "":
		RelationManager.modify_relation(giver_npc, relation_bonus)

	var items: Array = rewards.get("items", [])
	for item in items:
		GameManager.player_inventory.append(item)

func _all_objectives_complete(quest_id: String) -> bool:
	if not is_quest_active(quest_id):
		return false
	var quest: Dictionary = _active_quests[quest_id]
	for objective in quest["objectives"]:
		if objective.get("current", 0) < objective.get("required", 1):
			return false
	return true

# ============================================================
# TIEMPO DE MISIONES
# ============================================================

func _on_weekly_tick() -> void:
	var to_fail := []
	for quest_id in _active_quests:
		var quest: Dictionary = _active_quests[quest_id]
		if quest.get("time_limit_weeks", -1) > 0:
			quest["weeks_elapsed"] += 1
			if quest["weeks_elapsed"] >= quest["time_limit_weeks"]:
				to_fail.append(quest_id)
	for quest_id in to_fail:
		fail_quest(quest_id)

# ============================================================
# GETTERS
# ============================================================

func is_quest_active(quest_id: String) -> bool:
	return quest_id in _active_quests

func is_quest_completed(quest_id: String) -> bool:
	return quest_id in _completed_quests

func get_active_quests() -> Array:
	return _active_quests.values()

func get_quest_count() -> int:
	return _active_quests.size()

# ============================================================
# GUARDADO
# ============================================================

func get_save_data() -> Dictionary:
	return {
		"active_quests": _active_quests.duplicate(true),
		"completed_quests": _completed_quests.duplicate(),
		"failed_quests": _failed_quests.duplicate()
	}

func load_save_data(data: Dictionary) -> void:
	_active_quests = data.get("active_quests", {})
	_completed_quests = data.get("completed_quests", [])
	_failed_quests = data.get("failed_quests", [])
