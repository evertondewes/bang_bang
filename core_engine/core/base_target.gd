class_name BaseTarget
extends Area2D

signal on_hit(target: Area2D, hit_position: Vector2)
signal on_destroyed(target: Area2D)
signal on_escaped(target: Area2D)

@export var speed: float = 220.0
@export var points: int = 100
@export var health: int = 1
@export var lifetime: float = 18.0
@export var hitbox_half_size: float = 72.0
@export var circular_hitbox: bool = false
@export var latency_window_ms: int = 260
static var measured_latency_ms: int = 260
static var last_shot_is_mouse: bool = false

var direction: Vector2 = Vector2.RIGHT
var is_active: bool = true
var time_alive: float = 0.0

# Histórico temporal de posições ajustado automaticamente pelo Autoteste de latência Miracast
var position_history: Array[Dictionary] = []

func _ready() -> void:
	input_pickable = true
	latency_window_ms = measured_latency_ms
	record_position()

func _process(delta: float) -> void:
	if not is_active:
		return
	
	time_alive += delta
	if time_alive >= lifetime:
		escape()
		return
	
	move(delta)
	record_position()

func record_position() -> void:
	var now = Time.get_ticks_msec()
	position_history.append({"t": now, "pos": global_position})
	while position_history.size() > 0 and (now - position_history[0]["t"]) > latency_window_ms:
		position_history.pop_front()

func _matches_point(shot_pos: Vector2, center_pos: Vector2, effective_half: float) -> bool:
	var dx: float = absf(shot_pos.x - center_pos.x)
	var dy: float = absf(shot_pos.y - center_pos.y)
	if dx > effective_half or dy > effective_half:
		return false
	if circular_hitbox:
		return (dx * dx + dy * dy) <= (effective_half * effective_half)
	return true

func is_hit_by(shot_pos: Vector2, tolerance_bonus: float = 0.0) -> bool:
	if not is_active:
		return false
	var effective_half: float = hitbox_half_size + tolerance_bonus

	# Clique local de mouse (debug) ou alvo parado / conexão sem delay (<140ms)
	if last_shot_is_mouse or speed <= 1.0 or latency_window_ms < 140:
		if _matches_point(shot_pos, global_position, effective_half):
			return true
		if last_shot_is_mouse or speed <= 1.0:
			return false

	# Alvo em movimento no projetor Wi-Fi (Miracast):
	# Compara apenas contra a janela temporal realmente visível na parede (~50% a 100% da latência medida),
	# eliminando a área fantasma adiantada na frente do alvo!
	var now: int = Time.get_ticks_msec()
	var min_age_ms: int = int(float(latency_window_ms) * 0.50) if latency_window_ms >= 140 else 0
	var checked_any: bool = false
	for entry in position_history:
		var age: int = now - int(entry["t"])
		if age >= min_age_ms and age <= latency_window_ms:
			checked_any = true
			if _matches_point(shot_pos, entry["pos"], effective_half):
				return true

	if not checked_any and position_history.size() > 0:
		return _matches_point(shot_pos, position_history[0]["pos"], effective_half)
	return false

func get_min_distance_to(shot_pos: Vector2) -> float:
	if last_shot_is_mouse or speed <= 1.0 or position_history.is_empty():
		return shot_pos.distance_to(global_position)
	var now: int = Time.get_ticks_msec()
	var min_age_ms: int = int(float(latency_window_ms) * 0.50) if latency_window_ms >= 140 else 0
	var min_d: float = 999999.0
	for entry in position_history:
		var age: int = now - int(entry["t"])
		if age >= min_age_ms and age <= latency_window_ms:
			var d = shot_pos.distance_to(entry["pos"])
			if d < min_d:
				min_d = d
	if min_d >= 999998.0:
		min_d = shot_pos.distance_to(position_history[0]["pos"])
	return min_d

func move(delta: float) -> void:
	position += direction * speed * delta
	check_screen_bounds()

func check_screen_bounds() -> void:
	var viewport_rect = get_viewport_rect()
	var margin = 90.0
	
	if position.x < margin and direction.x < 0:
		direction.x *= -1
	elif position.x > viewport_rect.size.x - margin and direction.x > 0:
		direction.x *= -1
		
	if position.y < margin and direction.y < 0:
		direction.y *= -1
	elif position.y > viewport_rect.size.y - margin and direction.y > 0:
		direction.y *= -1

func receive_hit(hit_pos: Vector2) -> void:
	if not is_active:
		return
	health -= 1
	on_hit.emit(self, hit_pos)
	if health <= 0:
		destroy()

func destroy() -> void:
	is_active = false
	on_destroyed.emit(self)
	play_destruction_effect()

func escape() -> void:
	is_active = false
	on_escaped.emit(self)
	queue_free()

func play_destruction_effect() -> void:
	var tween = create_tween()
	tween.tween_property(self, "scale", Vector2(1.5, 1.5), 0.1)
	tween.parallel().tween_property(self, "modulate:a", 0.0, 0.15)
	tween.tween_callback(queue_free)
