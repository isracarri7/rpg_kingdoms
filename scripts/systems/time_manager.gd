extends Node

# ============================================================
# TIME MANAGER — Singleton/Autoload
# Controla el ciclo de tiempo: horas, días, semanas, estaciones
# ============================================================

# Constantes de tiempo
const HOURS_PER_DAY := 24
const DAYS_PER_WEEK := 7
const WEEKS_PER_SEASON := 4
const SEASONS := ["spring", "summer", "autumn", "winter"]

# Segundos reales que dura 1 hora in-game (ajustable)
@export var real_seconds_per_game_hour: float = 60.0

# Estado actual
var current_hour: int = 6       # Empieza a las 6am
var current_day: int = 1
var current_week: int = 1
var current_season_index: int = 0
var current_year: int = 1

# Pausas
var time_paused: bool = false
var _hour_accumulator: float = 0.0

# Señales
signal hour_changed(hour: int)
signal day_changed(day: int, day_name: String)
signal week_changed(week: int)
signal season_changed(season: String)
signal year_changed(year: int)
signal weekly_tick()  # Para que EconomyManager y otros actualicen

# Nombres de días
const DAY_NAMES := ["Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado", "Domingo"]

# Descripción de hora
const TIME_OF_DAY := {
	"night": [0, 5],
	"dawn": [5, 7],
	"morning": [7, 12],
	"noon": [12, 14],
	"afternoon": [14, 18],
	"evening": [18, 21],
	"night_late": [21, 24]
}

func _ready() -> void:
	print("[TimeManager] Inicializado. Semana %d, %s" % [current_week, get_current_season()])

func _process(delta: float) -> void:
	if time_paused:
		return

	_hour_accumulator += delta
	if _hour_accumulator >= real_seconds_per_game_hour:
		_hour_accumulator -= real_seconds_per_game_hour
		_advance_hour()

# ============================================================
# AVANCE DE TIEMPO
# ============================================================

func _advance_hour() -> void:
	current_hour += 1
	hour_changed.emit(current_hour)

	if current_hour >= HOURS_PER_DAY:
		current_hour = 0
		_advance_day()

func _advance_day() -> void:
	current_day += 1
	day_changed.emit(current_day, get_day_name())

	if current_day > DAYS_PER_WEEK:
		current_day = 1
		_advance_week()

func _advance_week() -> void:
	current_week += 1
	week_changed.emit(current_week)
	weekly_tick.emit()  # Disparado para EconomyManager, EventManager, etc.

	if current_week > WEEKS_PER_SEASON:
		current_week = 1
		_advance_season()

func _advance_season() -> void:
	current_season_index = (current_season_index + 1) % SEASONS.size()
	season_changed.emit(get_current_season())

	if current_season_index == 0:
		current_year += 1
		year_changed.emit(current_year)

# ============================================================
# GETTERS
# ============================================================

func get_current_season() -> String:
	return SEASONS[current_season_index]

func get_day_name() -> String:
	return DAY_NAMES[(current_day - 1) % DAY_NAMES.size()]

func get_time_of_day() -> String:
	for period in TIME_OF_DAY:
		var range_arr: Array = TIME_OF_DAY[period]
		if current_hour >= range_arr[0] and current_hour < range_arr[1]:
			return period
	return "night"

func is_daytime() -> bool:
	return current_hour >= 6 and current_hour < 21

func get_formatted_time() -> String:
	return "%02d:00" % current_hour

func get_date_string() -> String:
	return "%s, Día %d, Semana %d — %s Año %d" % [
		get_day_name(), current_day, current_week,
		get_current_season().capitalize(), current_year
	]

func pause_time() -> void:
	time_paused = true

func resume_time() -> void:
	time_paused = false

# ============================================================
# GUARDADO
# ============================================================

func get_save_data() -> Dictionary:
	return {
		"hour": current_hour,
		"day": current_day,
		"week": current_week,
		"season_index": current_season_index,
		"year": current_year
	}

func load_save_data(data: Dictionary) -> void:
	current_hour = data.get("hour", 6)
	current_day = data.get("day", 1)
	current_week = data.get("week", 1)
	current_season_index = data.get("season_index", 0)
	current_year = data.get("year", 1)
