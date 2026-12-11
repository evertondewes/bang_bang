class_name DebugHUD
extends CanvasLayer

@onready var lbl_score: Label = $Margin/HBox/VBoxLeft/LblScore
@onready var lbl_hits: Label = $Margin/HBox/VBoxLeft/LblHits
@onready var lbl_accuracy: Label = $Margin/HBox/VBoxRight/LblAccuracy
@onready var lbl_fps: Label = $Margin/HBox/VBoxRight/LblFPS
@onready var lbl_active: Label = $Margin/HBox/VBoxRight/LblActive

func update_stats(score: int, hits: int, total_shots: int, active_targets: int) -> void:
	if lbl_score:
		lbl_score.text = "PONTUAÇÃO: %05d" % score
	if lbl_hits:
		lbl_hits.text = "ACERTOS: %d / %d" % [hits, total_shots]
	if lbl_accuracy:
		var acc = (float(hits) / float(max(1, total_shots))) * 100.0
		lbl_accuracy.text = "PRECISÃO: %.1f%%" % acc
	if lbl_active:
		lbl_active.text = "ALVOS ATIVOS: %d" % active_targets

func _process(_delta: float) -> void:
	if lbl_fps:
		lbl_fps.text = "FPS: %d" % Engine.get_frames_per_second()
