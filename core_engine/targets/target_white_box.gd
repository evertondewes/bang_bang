extends "res://core/base_target.gd"

@onready var visual_box: ColorRect = $VisualBox
@onready var inner_box: ColorRect = $InnerBox
@onready var label: Label = $Label

func _ready() -> void:
	super._ready()
	# Inicializa com direção aleatória inclinada e velocidade moderada para facilitar testes no projetor Wi-Fi
	var angle = randf_range(0, TAU)
	direction = Vector2(cos(angle), sin(angle)).normalized()
	speed = randf_range(130.0, 220.0)
	hitbox_half_size = 72.0

func play_destruction_effect() -> void:
	# 1. Congela o movimento para permanecer visível exatamente onde foi atingido
	speed = 0.0
	direction = Vector2.ZERO
	input_pickable = false
	
	# 2. Marca o quadrado com a cor verde de acerto
	if visual_box:
		visual_box.color = Color(0.0, 1.0, 0.2) # Verde vivo
	if inner_box:
		inner_box.color = Color(0.1, 0.9, 0.3)
	if label:
		label.text = "ACERTO!"
		label.modulate = Color(1.0, 1.0, 1.0)
	
	# 3. Permanece verde e visível por exatamente 1 segundo
	await get_tree().create_timer(1.0).timeout
	
	# 4. Desaparece suavemente
	var tween = create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.15)
	tween.tween_callback(queue_free)
