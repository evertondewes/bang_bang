extends "res://core/base_stage.gd"

@export var target_scene: PackedScene = preload("res://targets/target_white_box.tscn")
@export var max_concurrent_targets: int = 3
@export var spawn_interval: float = 1.6

@onready var background: ColorRect = $Background
@onready var hud: CanvasLayer = $DebugHUD
@onready var targets_container: Node2D = $TargetsContainer
@onready var shot_fx_layer: Node2D = $ShotFxLayer
@onready var spawn_timer: Timer = $SpawnTimer

var score: int = 0
var hits: int = 0
var total_shots: int = 0
var active_targets: int = 0

func _on_stage_ready() -> void:
	if background:
		background.color = OPTIC_SAFE_BG_COLOR
	targets_container.visible = false
	spawn_timer.wait_time = spawn_interval
	spawn_timer.timeout.connect(_on_spawn_timer_timeout)
	update_hud()

func _on_calibration_finished() -> void:
	if background:
		background.color = OPTIC_SAFE_BG_COLOR
	targets_container.visible = true
	if spawn_timer.is_stopped():
		spawn_timer.start()
		for i in range(2):
			spawn_target()

func process_shot(shot_pos: Vector2) -> void:
	flash_screen_on_shot(shot_fx_layer)
	var hit_target: Area2D = find_hit_target(targets_container, shot_pos, 0.0)
	if hit_target != null:
		hit_target.receive_hit(shot_pos)
	else:
		total_shots += 1
		spawn_shot_marker(shot_fx_layer, shot_pos, false)
		update_hud()

func _on_spawn_timer_timeout() -> void:
	if not is_calibrating and active_targets < max_concurrent_targets:
		spawn_target()

func spawn_target() -> void:
	if not target_scene:
		return

	var target = target_scene.instantiate()
	var viewport_size = get_viewport_rect().size
	var spawn_pos = Vector2(
		randf_range(160, max(220.0, viewport_size.x - 160)),
		randf_range(160, max(220.0, viewport_size.y - 160))
	)
	target.position = spawn_pos

	target.on_hit.connect(_on_target_hit)
	target.on_destroyed.connect(_on_target_destroyed)
	target.on_escaped.connect(_on_target_escaped)

	targets_container.add_child(target)
	active_targets += 1
	update_hud()

func _on_target_hit(_target: Area2D, hit_pos: Vector2) -> void:
	total_shots += 1
	hits += 1
	spawn_shot_marker(shot_fx_layer, hit_pos, true)
	update_hud()

func _on_target_destroyed(target: Area2D) -> void:
	score += int(target.get("points"))
	active_targets = max(0, active_targets - 1)
	update_hud()
	if active_targets == 0 and not is_calibrating:
		call_deferred("spawn_target")

func _on_target_escaped(_target: Area2D) -> void:
	active_targets = max(0, active_targets - 1)
	update_hud()

func update_hud() -> void:
	if hud and hud.has_method("update_stats"):
		hud.update_stats(score, hits, total_shots, active_targets)
