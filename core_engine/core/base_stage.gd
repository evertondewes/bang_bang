class_name BaseStage
extends Node2D

## Classe base genérica para qualquer jogo ou estágio da BangBang Engine.
## Centraliza:
## - Recepção UDP de disparos sub-pixel (49555) e comandos de calibração (49556)
## - Ciclo de vida automático do processo Python (laser_tracker.py)
## - Auto-calibração de 4 cantos luminosos ao iniciar e via tecla 'C'
## - Cantoneiras discretas de referência estilo Sinden
## - Resolução de impacto em alvos com compensação de latência Miracast Wi-Fi
## - Feedback visual de tiro (flash ciano R=0 e marcadores de impacto seguros para a câmera)

const AssetLoaderScript = preload("res://core/asset_loader.gd")
const BaseTargetScript = preload("res://core/base_target.gd")
const UDP_PORT: int = 49555
const CALIB_CMD_PORT: int = 49556
const OPTIC_SAFE_BG_COLOR: Color = Color(0.0, 0.102, 0.2, 1.0) # #001a33 (R=0)
const CALIB_BG_COLOR: Color = Color(0.0, 0.0, 0.0, 1.0)
## Tela padrão do projetor, em numeração do Windows (3 = "Tela 3" = índice 2).
## Se ela não existir, cai para a Tela 1.
const DEFAULT_SCREEN_NUMBER: int = 3

enum WeaponType {
	NORMAL = 0,
	MACHINE_GUN = 1,
	FLAMETHROWER = 2,
}

@export var allow_mouse_debug: bool = false
@export var enable_shot_screen_flash: bool = true
@export var enable_shot_sound: bool = true
@export var shot_marker_duration_sec: float = 0.30
@export var shot_marker_screen_ratio: float = 0.0115 # Proporção +15% maior (~1.15% da tela)
## Arma inicial padrão (sempre NORMAL por padrão; pode ser alterada no Inspetor ou via código/F9).
@export var weapon_type: WeaponType = WeaponType.NORMAL
@export var machine_gun_burst_count: int = 4
@export var machine_gun_burst_interval_sec: float = 0.065
@export var machine_gun_spread_px: float = 28.0
@export var flamethrower_trail_count: int = 10
@export var flamethrower_trail_duration_sec: float = 0.55
@export var flamethrower_radius_px: float = 52.0
## Tela fixa (0-based) onde o jogo deve abrir. -1 = usa BANGBANG_SCREEN ou a Tela 3 padrão.
## No Windows, "Tela 3" das Configurações de Vídeo equivale ao índice 2.
@export var preferred_screen_index: int = -1

var udp: PacketPeerUDP = PacketPeerUDP.new()
var cmd_udp: PacketPeerUDP = PacketPeerUDP.new()
var tracker_pid: int = -1
var is_calibrating: bool = false
var calib_overlay: Node2D = null
var calib_shapes_node: Node2D = null
var calib_status_label: Label = null
var corner_frame_layer: Node2D = null
var _gunshot_stream: AudioStream = null
var _flamethrower_stream: AudioStream = null
var _flamethrower_player: AudioStreamPlayer = null
var _flamethrower_stop_ms: int = 0
var _flamethrower_fading: bool = false
var _heartbeat_accum: float = 0.0
var _selftest_banner: Label = null
var _corner_canvas_layer: CanvasLayer = null
var _calib_canvas_layer: CanvasLayer = null
var _weapon_fx_canvas_layer: CanvasLayer = null
var _weapon_fx_layer: Node2D = null
var _last_flame_pos: Vector2 = Vector2(-1, -1)
var _last_flame_time_ms: int = 0
var _last_mouse_hold_fire_ms: int = 0
var _last_mouse_trail_ms: int = 0
var test_mode: bool = false
var _screen_override: int = -1
var _screen_watch_accum: float = 0.0
var _last_screen_count: int = -1
var _screens_ready: bool = false

func _ready() -> void:
	randomize()
	test_mode = OS.get_cmdline_user_args().has("--autotest")
	var mouse_mode: bool = (
		OS.get_cmdline_user_args().has("--mouse")
		or OS.get_cmdline_args().has("--mouse")
		or OS.get_environment("BANGBANG_MOUSE").strip_edges() == "1"
	)
	if mouse_mode:
		allow_mouse_debug = true
	var windowed_mode: bool = (
		OS.get_cmdline_user_args().has("--windowed")
		or OS.get_cmdline_args().has("--windowed")
	)
	var err = udp.bind(UDP_PORT, "127.0.0.1")
	if err == OK:
		print("[BangBang BaseStage] Receptor de Laser UDP ativo em 127.0.0.1:", UDP_PORT)
	else:
		print("[BangBang BaseStage] Aviso: Porta UDP ", UDP_PORT, " retornou código ", err)

	cmd_udp.set_dest_address("127.0.0.1", CALIB_CMD_PORT)

	build_weapon_fx_layer()
	build_corner_reference_markers()
	build_calibration_overlay()
	_apply_weapon_env_override()
	if ResourceLoader.exists("res://sounds/gunshot.wav") or FileAccess.file_exists("res://sounds/gunshot.wav"):
		_gunshot_stream = AssetLoaderScript.load_wav("res://sounds/gunshot.wav")
	elif ResourceLoader.exists("res://assets/original_sounds/shot.wav") or FileAccess.file_exists("res://assets/original_sounds/shot.wav"):
		_gunshot_stream = AssetLoaderScript.load_wav("res://assets/original_sounds/shot.wav")
	if ResourceLoader.exists("res://sounds/flamethrower.wav") or FileAccess.file_exists("res://sounds/flamethrower.wav"):
		_flamethrower_stream = AssetLoaderScript.load_wav("res://sounds/flamethrower.wav")
	else:
		_flamethrower_stream = _build_flamethrower_stream()
	_flamethrower_player = AudioStreamPlayer.new()
	_flamethrower_player.stream = _flamethrower_stream
	_flamethrower_player.volume_db = -2.0
	add_child(_flamethrower_player)
	_on_stage_ready()
	if test_mode:
		# Modo de teste automatizado: sem câmera/tracker/projetor; o piloto automático injeta os disparos
		is_calibrating = false
		if calib_overlay:
			calib_overlay.visible = false
		await get_tree().process_frame
		_on_calibration_finished()
		return
	if windowed_mode:
		if OS.get_name() != "Windows":
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
	else:
		await move_window_to_preferred_screen()
	if mouse_mode:
		is_calibrating = false
		if calib_overlay:
			calib_overlay.visible = false
		await get_tree().process_frame
		_on_calibration_finished()
		return
	run_startup_calibration()

## Leva a janela para a tela do projetor de forma determinística e sem "pulos" automáticos:
## padrão = Tela 3 do Windows (índice 2); se ela não existir, cai para a Tela 1 (índice 0).
## Pode ser sobrescrito por `BANGBANG_SCREEN` (env), `-- --screen N` ou `preferred_screen_index`.
func move_window_to_preferred_screen() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var requested: int = get_requested_screen_index()
	var timeout: float = get_screen_wait_timeout()

	# O Miracast pode levar vários segundos para virar uma "tela" no Windows.
	var waited: float = 0.0
	var next_log: int = 0
	while requested >= 0 and DisplayServer.get_screen_count() <= requested and not _has_projector_candidate() and waited < timeout:
		if int(waited) >= next_log:
			print("[BangBang BaseStage] Aguardando Tela ", requested + 1, " aparecer... (", int(waited), "s de ", int(timeout), "s) | ativas: ", DisplayServer.get_screen_count())
			next_log += 2
		await get_tree().create_timer(0.25).timeout
		waited += 0.25

	var screen_count: int = DisplayServer.get_screen_count()

	for i in range(screen_count):
		print("[BangBang BaseStage] Tela ", i, " (Windows ", i + 1, "): pos=", DisplayServer.screen_get_position(i),
			" size=", DisplayServer.screen_get_size(i), " dpi=", DisplayServer.screen_get_dpi(i),
			" hz=", DisplayServer.screen_get_refresh_rate(i))

	var target_screen: int = resolve_target_screen(screen_count)
	_screen_log("escolhida=" + str(target_screen) + " pedida=" + str(requested) + " telas=" + str(screen_count))
	apply_fullscreen_on_screen(target_screen)

	# Alguns drivers (principalmente em modo Duplicar/Estender) resetam a janela no primeiro frame.
	await get_tree().process_frame
	if DisplayServer.window_get_current_screen() != target_screen:
		print("[BangBang BaseStage] Driver reposicionou a janela; reaplicando tela ", target_screen, " (Windows ", target_screen + 1, ")")
		apply_fullscreen_on_screen(target_screen)
	_last_screen_count = DisplayServer.get_screen_count()
	_screens_ready = true

func resolve_target_screen(screen_count: int) -> int:
	var sizes: Array = []
	for i in range(screen_count):
		sizes.append(DisplayServer.screen_get_size(i))
	var primary: int = DisplayServer.get_primary_screen()
	var requested: int = get_requested_screen_index()
	var chosen: int = pick_screen_index(sizes, primary, requested, _screen_override)
	if chosen != requested:
		printerr("[BangBang BaseStage] Tela ", requested + 1, " indisponível/suspeita (", screen_count, " ativa(s)); usando índice ", chosen, " ", sizes[chosen] if chosen < sizes.size() else "")
	else:
		print("[BangBang BaseStage] Usando Tela ", chosen + 1, " (índice ", chosen, ") de ", screen_count, " ativa(s).")
	return chosen

## Decisão pura (testável): qual índice de tela usar.
## sizes = resoluções da DisplayServer; primary = índice primário; requested = pedido (0-based);
## override = escolha manual via M (-1 = nenhuma).
## Regra: respeita o pedido se ele existir e não for suspeito (primária ou < 720p);
## caso contrário usa o "projetor provável" (não primária e >= 720p) e, por fim, a Tela 1.
static func pick_screen_index(sizes: Array, primary: int, requested: int, override: int = -1) -> int:
	var count: int = sizes.size()
	if count <= 0:
		return 0
	if override >= 0 and override < count:
		return override

	# Candidato a projetor: qualquer tela não primária "de verdade" (>= 800x600).
	var candidate: int = -1
	for i in range(count):
		if i == primary:
			continue
		var sz: Vector2i = sizes[i]
		if sz.x >= 800 and sz.y >= 600:
			candidate = i

	if requested >= 0 and requested < count:
		var rsz: Vector2i = sizes[requested]
		# Tela 1 (índice 0) é sempre respeitada quando pedida de propósito.
		var suspicious: bool = false
		if requested > 0:
			suspicious = requested == primary or rsz.x < 800 or rsz.y < 600
		if not suspicious:
			return requested
		if candidate >= 0:
			return candidate
		return requested

	if candidate >= 0:
		return candidate
	return 0

## Existe alguma tela não primária plausível como projetor (Miracast pode vir em 1024x768)?
func _has_projector_candidate() -> bool:
	var count: int = DisplayServer.get_screen_count()
	var primary: int = DisplayServer.get_primary_screen()
	for i in range(count):
		if i == primary:
			continue
		var sz: Vector2i = DisplayServer.screen_get_size(i)
		if sz.x >= 800 and sz.y >= 600:
			return true
	return false

func get_screen_wait_timeout() -> float:
	var raw: String = OS.get_environment("BANGBANG_SCREEN_WAIT").strip_edges()
	if raw.is_valid_float():
		return clampf(float(raw), 0.0, 60.0)
	if OS.get_name() != "Windows":
		return 0.0
	return 12.0

func _screen_log(tag: String) -> void:
	var f := FileAccess.open("user://display.log", FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open("user://display.log", FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line(Time.get_datetime_string_from_system() + " | " + tag)
	for i in range(DisplayServer.get_screen_count()):
		f.store_line("   tela " + str(i) + " pos=" + str(DisplayServer.screen_get_position(i)) + " size=" + str(DisplayServer.screen_get_size(i)))
	f.close()

## Tela pedida, em numeração do Windows (1-based; devolve 0-based).
## Ordem: BANGBANG_SCREEN (env) > preferred_screen_index (Inspetor) > `-- --screen N` > Tela 3 padrão.
func get_requested_screen_index() -> int:
	if _screen_override >= 0:
		return _screen_override

	var raw_env: String = OS.get_environment("BANGBANG_SCREEN").strip_edges()
	if raw_env.is_valid_int():
		return int(raw_env) - 1

	if preferred_screen_index >= 0:
		return preferred_screen_index

	for args in [OS.get_cmdline_user_args(), OS.get_cmdline_args()]:
		for i in range(args.size()):
			var arg: String = args[i]
			var raw: String = ""
			if arg == "--screen" and i + 1 < args.size():
				raw = args[i + 1]
			elif arg.begins_with("--screen="):
				raw = arg.substr(9)
			if raw != "":
				if not raw.is_valid_int():
					printerr("[BangBang BaseStage] Valor inválido para --screen/BANGBANG_SCREEN: ", raw)
					break
				return int(raw) - 1

	if OS.get_name() != "Windows":
		return -1
	return DEFAULT_SCREEN_NUMBER - 1

## Chamado quando o tracker pede SWAP_MONITOR: volta para a tela ideal calculada, nunca para outra.
func ensure_preferred_screen() -> void:
	var count: int = DisplayServer.get_screen_count()
	if count <= 0:
		return
	var sizes: Array = []
	for i in range(count):
		sizes.append(DisplayServer.screen_get_size(i))
	var desired: int = pick_screen_index(sizes, DisplayServer.get_primary_screen(), get_requested_screen_index(), _screen_override)
	if desired < 0 or desired >= count:
		return
	if DisplayServer.window_get_current_screen() == desired:
		print("[BangBang BaseStage] SWAP_MONITOR ignorado: já estamos na tela ideal (", desired, ").")
		return
	print("[BangBang BaseStage] SWAP_MONITOR: voltando para a tela ideal (índice ", desired, ").")
	apply_fullscreen_on_screen(desired)

func apply_fullscreen_on_screen(screen_idx: int) -> void:
	if screen_idx < 0 or screen_idx >= DisplayServer.get_screen_count():
		return
	var screen_pos = DisplayServer.screen_get_position(screen_idx)
	var screen_size = DisplayServer.screen_get_size(screen_idx)
	if OS.get_name() == "Windows":
		# No Windows, colocar primeiro em modo janela sem borda e forçar posição + tamanho exato da tela secundária
		# evita que o driver volte a janela para o monitor primário ao ativar fullscreen
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_current_screen(screen_idx)
		DisplayServer.window_set_position(screen_pos)
		DisplayServer.window_set_size(screen_size)
	else:
		# No Linux (Wayland/X11), sair de fullscreen e ajustar tamanho ao monitor alvo evita
		# que a janela 1920x1048 transborde um projetor 1024x768 e volte para screen=0.
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
		var cur_screen = DisplayServer.window_get_current_screen()
		if screen_idx != cur_screen and screen_pos != DisplayServer.screen_get_position(cur_screen):
			DisplayServer.window_set_current_screen(screen_idx)
			DisplayServer.window_set_position(screen_pos)
		DisplayServer.window_set_size(screen_size)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		DisplayServer.window_move_to_foreground()
	print("[BangBang BaseStage] Janela posicionada no projetor: pos=", DisplayServer.window_get_position(), " size=", DisplayServer.window_get_size(), " screen=", DisplayServer.window_get_current_screen())

func cycle_monitor() -> void:
	var count = DisplayServer.get_screen_count()
	if count <= 1:
		return
	var next_screen = (DisplayServer.window_get_current_screen() + 1) % count
	_screen_override = next_screen
	print("[BangBang BaseStage] Alternando jogo para tela índice ", next_screen, " (Windows ", next_screen + 1, ")")
	apply_fullscreen_on_screen(next_screen)
	if not test_mode and not is_calibrating:
		trigger_recalibration()

## Watchdog: quando o layout de telas muda (ex.: projetor Miracast conecta depois do
## boot), recalcula a tela ideal e move a janela para ela. Respeita a escolha manual (M).
func keep_window_on_preferred_screen() -> void:
	if not _screens_ready:
		return
	var count: int = DisplayServer.get_screen_count()
	if count == _last_screen_count:
		return
	_last_screen_count = count

	var sizes: Array = []
	for i in range(count):
		sizes.append(DisplayServer.screen_get_size(i))
	var primary: int = DisplayServer.get_primary_screen()
	var requested: int = get_requested_screen_index()
	var desired: int = pick_screen_index(sizes, primary, requested, _screen_override)
	if desired < 0 or desired >= count:
		return
	if DisplayServer.window_get_current_screen() != desired:
		print("[BangBang BaseStage] Layout de telas mudou (", count, " ativa(s)); movendo para o índice ", desired, " (Windows ", desired + 1, ").")
		apply_fullscreen_on_screen(desired)
	else:
		print("[BangBang BaseStage] Layout de telas mudou (", count, " ativa(s)); já estamos na tela ideal (", desired, ").")

## Sobrescrever nos jogos filhos para inicialização própria
func _on_stage_ready() -> void:
	pass

## Sobrescrever nos jogos filhos quando a calibração terminar
func _on_calibration_finished() -> void:
	pass

## Sobrescrever nos jogos filhos para processar cada disparo recebido (do laser ou debug)
func process_shot(_shot_pos: Vector2) -> void:
	pass

func build_corner_reference_markers() -> void:
	_corner_canvas_layer = CanvasLayer.new()
	_corner_canvas_layer.layer = 90
	add_child(_corner_canvas_layer)

	corner_frame_layer = Node2D.new()
	_corner_canvas_layer.add_child(corner_frame_layer)
	var marker_color = Color(0.0, 0.88, 0.98, 0.9)
	var corners = [
		Rect2(0, 0, 38, 8), Rect2(0, 0, 8, 38),
		Rect2(1920 - 38, 0, 38, 8), Rect2(1920 - 8, 0, 8, 38),
		Rect2(1920 - 38, 1080 - 8, 38, 8), Rect2(1920 - 8, 1080 - 38, 8, 38),
		Rect2(0, 1080 - 8, 38, 8), Rect2(0, 1080 - 38, 8, 38)
	]
	for r in corners:
		var cr = ColorRect.new()
		cr.position = r.position
		cr.size = r.size
		cr.color = marker_color
		cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		corner_frame_layer.add_child(cr)

func build_calibration_overlay() -> void:
	_calib_canvas_layer = CanvasLayer.new()
	_calib_canvas_layer.layer = 100
	add_child(_calib_canvas_layer)

	calib_overlay = Node2D.new()
	_calib_canvas_layer.add_child(calib_overlay)

	var bg_black = ColorRect.new()
	bg_black.position = Vector2.ZERO
	bg_black.size = Vector2(1920, 1080)
	bg_black.color = CALIB_BG_COLOR
	bg_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	calib_overlay.add_child(bg_black)

	var c_color = Color(0.0, 1.0, 0.95, 1.0)
	var blocks = [
		Rect2(0, 0, 140, 140),
		Rect2(1920 - 140, 0, 140, 140),
		Rect2(1920 - 140, 1080 - 140, 140, 140),
		Rect2(0, 1080 - 140, 140, 140),
		Rect2(0, 0, 1920, 20),
		Rect2(0, 1080 - 20, 1920, 20),
		Rect2(0, 0, 20, 1080),
		Rect2(1920 - 20, 0, 20, 1080)
	]
	for b in blocks:
		var cr = ColorRect.new()
		cr.position = b.position
		cr.size = b.size
		cr.color = c_color
		cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		calib_overlay.add_child(cr)

	# 3 Formas Geométricas de Autoteste (Quadrado Esq 520,560 | Triângulo Topo 960,320 | Círculo Dir 1400,560)
	calib_shapes_node = Node2D.new()
	calib_overlay.add_child(calib_shapes_node)

	# 1. Quadrado Ciano-Verde à esquerda (520, 560)
	var sq = Polygon2D.new()
	sq.color = Color(0.0, 1.0, 0.75, 1.0)
	sq.polygon = PackedVector2Array([
		Vector2(520 - 85, 560 - 85),
		Vector2(520 + 85, 560 - 85),
		Vector2(520 + 85, 560 + 85),
		Vector2(520 - 85, 560 + 85)
	])
	calib_shapes_node.add_child(sq)

	# 2. Triângulo Ciano no topo central (960, 320)
	var tri = Polygon2D.new()
	tri.color = Color(0.0, 0.95, 1.0, 1.0)
	tri.polygon = PackedVector2Array([
		Vector2(960, 320 - 95),
		Vector2(960 + 95, 320 + 75),
		Vector2(960 - 95, 320 + 75)
	])
	calib_shapes_node.add_child(tri)

	# 3. Círculo Ciano-Azul à direita (1400, 560)
	var circ = Polygon2D.new()
	circ.color = Color(0.0, 0.88, 1.0, 1.0)
	var c_pts = PackedVector2Array()
	for i in range(24):
		var a = (float(i) / 24.0) * TAU
		c_pts.append(Vector2(1400, 560) + Vector2(cos(a), sin(a)) * 88.0)
	circ.polygon = c_pts
	calib_shapes_node.add_child(circ)

	calib_status_label = Label.new()
	calib_status_label.position = Vector2(360, 820)
	calib_status_label.size = Vector2(1200, 90)
	calib_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	calib_status_label.add_theme_font_size_override("font_size", 32)
	calib_status_label.add_theme_color_override("font_color", Color(0.0, 1.0, 0.9, 1.0))
	calib_status_label.text = "AUTOTESTE OPTICO: Verificando Projecao, Formas e Camera..."
	calib_overlay.add_child(calib_status_label)

	_selftest_banner = Label.new()
	_selftest_banner.position = Vector2(460, 46)
	_selftest_banner.size = Vector2(1000, 48)
	_selftest_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_selftest_banner.add_theme_font_size_override("font_size", 24)
	_selftest_banner.add_theme_color_override("font_color", Color(0.0, 1.0, 0.65, 0.95))
	_selftest_banner.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	_selftest_banner.add_theme_constant_override("outline_size", 5)
	_selftest_banner.visible = false
	_calib_canvas_layer.add_child(_selftest_banner)

func run_startup_calibration() -> void:
	is_calibrating = true
	if calib_overlay:
		calib_overlay.visible = true
	if calib_shapes_node:
		calib_shapes_node.visible = true
	start_laser_tracker()

	# Mantém o padrão na parede até o tracker confirmar (CALIBRATED), em vez de
	# escondê-lo no meio do autoteste (Miracast + câmera podem levar >10s).
	await wait_until_calibrated(20.0)
	if is_calibrating:
		printerr("[BangBang BaseStage] Autoteste não confirmou em 20s; liberando o jogo com a calibração anterior.")
		if calib_status_label:
			calib_status_label.text = "AUTOTESTE NAO CONFIRMADO - pressione T para recalibrar"
		await get_tree().create_timer(2.0).timeout
		finish_calibration()

func trigger_recalibration() -> void:
	if is_calibrating:
		return
	is_calibrating = true
	if calib_overlay:
		calib_overlay.visible = true
	if calib_shapes_node:
		calib_shapes_node.visible = true
	if calib_status_label:
		calib_status_label.text = "RE-EXECUTANDO AUTOTESTE E AUTOFIX..."
	await get_tree().create_timer(0.45).timeout
	cmd_udp.put_packet("SELFTEST".to_utf8_buffer())
	await wait_until_calibrated(25.0)
	if is_calibrating:
		finish_calibration()

## Aguarda o CALIBRATED do tracker, com limite de segurança.
func wait_until_calibrated(timeout_sec: float) -> void:
	var waited: float = 0.0
	while is_calibrating and waited < timeout_sec:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25

func finish_calibration() -> void:
	if not is_calibrating:
		return
	is_calibrating = false
	if calib_overlay:
		calib_overlay.visible = false
	_on_calibration_finished()

func start_laser_tracker() -> void:
	# Se já houver uma instância anterior escutando na porta de controle, pede encerramento limpo via UDP
	cmd_udp.put_packet("QUIT".to_utf8_buffer())
	
	var tracker_path = ProjectSettings.globalize_path("res://../tracker/laser_tracker.py")
	if not FileAccess.file_exists(tracker_path) and OS.get_name() == "Windows":
		tracker_path = "D:/projetos/Engine_BangBang/tracker/laser_tracker.py"

	if FileAccess.file_exists(tracker_path):
		print("[BangBang BaseStage] Iniciando Rastreador de Laser: ", tracker_path)
		var py_bin: String = "python" if OS.get_name() == "Windows" else "python3"
		tracker_pid = OS.create_process(py_bin, [tracker_path])
		if tracker_pid > 0:
			print("[BangBang BaseStage] Rastreador iniciado com PID: ", tracker_pid)
	else:
		print("[BangBang BaseStage] Aviso: laser_tracker.py não encontrado em: ", tracker_path)

func stop_laser_tracker() -> void:
	cmd_udp.put_packet("QUIT".to_utf8_buffer())
	if tracker_pid > 0:
		OS.kill(tracker_pid)
		tracker_pid = -1

func exit_game() -> void:
	stop_laser_tracker()
	get_tree().quit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		exit_game()

func _exit_tree() -> void:
	udp.close()
	stop_laser_tracker()

func _process(delta: float) -> void:
	# Envia PING de heartbeat a cada 2.5s para o watchdog do Python manter a câmera aberta apenas enquanto o jogo viver
	_heartbeat_accum += delta
	if _heartbeat_accum >= 2.5:
		_heartbeat_accum = 0.0
		cmd_udp.put_packet("PING".to_utf8_buffer())

	_screen_watch_accum += delta
	if _screen_watch_accum >= 1.0:
		_screen_watch_accum = 0.0
		keep_window_on_preferred_screen()

	if _flamethrower_player and _flamethrower_player.playing:
		var now_ft: int = Time.get_ticks_msec()
		if now_ft >= _flamethrower_stop_ms:
			_flamethrower_fading = true
			_flamethrower_player.volume_db = move_toward(_flamethrower_player.volume_db, -42.0, delta * 95.0)
			if _flamethrower_player.volume_db <= -40.0:
				_flamethrower_player.stop()
				_flamethrower_fading = false
		elif _flamethrower_fading:
			_flamethrower_fading = false
			_flamethrower_player.volume_db = -2.0

	while udp.get_available_packet_count() > 0:
		var pkt = udp.get_packet().get_string_from_utf8().strip_edges()
		if pkt.begins_with("STATUS:"):
			if calib_status_label:
				calib_status_label.text = pkt.substr(7)
			continue
		elif pkt == "SWAP_MONITOR":
			print("[BangBang Autofix] Tracker pediu troca de tela; revertendo para a tela preferida (sem pular para o monitor do notebook).")
			ensure_preferred_screen()
			continue
		elif pkt == "HIDE_SHAPES":
			if calib_shapes_node:
				calib_shapes_node.visible = false
			continue
		elif pkt.begins_with("SELFTEST_OK|"):
			_apply_selftest_report(pkt)
			continue
		elif pkt == "CALIBRATED":
			print("[BangBang BaseStage] Autoteste e calibracao concluidos!")
			finish_calibration()
			continue
		elif pkt == "NO_CAMERA":
			print("[BangBang BaseStage] Nenhuma camera detectada; ativando fallback de mouse.")
			allow_mouse_debug = true
			if _selftest_banner:
				_selftest_banner.text = "SEM CAMERA — MODO MOUSE ATIVADO"
				_selftest_banner.visible = true
				_selftest_banner.modulate.a = 1.0
				var tw_mc = create_tween()
				tw_mc.tween_interval(4.5)
				tw_mc.tween_property(_selftest_banner, "modulate:a", 0.0, 0.6)
				tw_mc.tween_callback(func(): _selftest_banner.visible = false)
			finish_calibration()
			continue
		if is_calibrating:
			continue
		var parts = pkt.split(",")
		if parts.size() >= 2:
			var sx = float(parts[0])
			var sy = float(parts[1])
			BaseTargetScript.last_shot_is_mouse = false
			_fire_weapon_shot(Vector2(sx, sy))

func _apply_selftest_report(pkt: String) -> void:
	print("[BangBang Autoteste] ", pkt)
	# Extrai latência medida para auto-ajustar compensação Miracast nos alvos
	var fields = pkt.split("|")
	var display_info: PackedStringArray = PackedStringArray()
	for f in fields:
		if f.begins_with("lat="):
			var ms_val = int(f.replace("lat=", "").replace("ms", ""))
			if ms_val >= 40 and ms_val <= 600:
				BaseTargetScript.measured_latency_ms = ms_val
			display_info.append("Feedback: " + f.substr(4))
		elif f.begins_with("shapes="):
			display_info.append("Formas: " + f.substr(7))
		elif f.begins_with("thr="):
			display_info.append("RuidoFix: " + f.substr(4))
	if _selftest_banner:
		_selftest_banner.text = "AUTOTESTE OK | " + " | ".join(display_info)
		_selftest_banner.visible = true
		_selftest_banner.modulate.a = 1.0
		var tw = create_tween()
		tw.tween_interval(4.5)
		tw.tween_property(_selftest_banner, "modulate:a", 0.0, 0.6)
		tw.tween_callback(func(): _selftest_banner.visible = false)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			exit_game()
		elif event.keycode == KEY_F9 and not event.echo:
			cycle_weapon_type()
		elif event.keycode == KEY_F10 and not event.echo:
			cycle_audio_output()
		elif event.keycode == KEY_F11 or event.keycode == KEY_F:
			toggle_fullscreen()
		elif event.keycode == KEY_M:
			cycle_monitor()
		elif event.keycode == KEY_C or event.keycode == KEY_T:
			trigger_recalibration()
	elif allow_mouse_debug and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not is_calibrating:
			BaseTargetScript.last_shot_is_mouse = true
			_fire_weapon_shot(get_viewport().get_mouse_position())
	elif allow_mouse_debug and event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		if not is_calibrating:
			_handle_mouse_drag_weapon(get_viewport().get_mouse_position())

func build_weapon_fx_layer() -> void:
	if _weapon_fx_canvas_layer != null:
		return
	_weapon_fx_canvas_layer = CanvasLayer.new()
	_weapon_fx_canvas_layer.layer = 80
	add_child(_weapon_fx_canvas_layer)
	_weapon_fx_layer = Node2D.new()
	_weapon_fx_layer.name = "WeaponFXLayer"
	_weapon_fx_canvas_layer.add_child(_weapon_fx_layer)

func _apply_weapon_env_override() -> void:
	var raw: String = OS.get_environment("BANGBANG_WEAPON").strip_edges().to_lower()
	if raw == "":
		return
	if raw in ["normal", "0", "pistola", "padrao"]:
		weapon_type = WeaponType.NORMAL
	elif raw in ["metralhadora", "machine_gun", "mg", "1"]:
		weapon_type = WeaponType.MACHINE_GUN
	elif raw in ["lanca_chamas", "lancachamas", "chamas", "fogo", "flamethrower", "flame", "2"]:
		weapon_type = WeaponType.FLAMETHROWER

func get_weapon_name(w: WeaponType = weapon_type) -> String:
	match w:
		WeaponType.MACHINE_GUN:
			return "METRALHADORA"
		WeaponType.FLAMETHROWER:
			return "LANCA-CHAMAS"
		_:
			return "TIRO NORMAL"

func set_weapon_type(new_type: WeaponType, show_banner: bool = true) -> void:
	weapon_type = new_type
	_last_flame_pos = Vector2(-1, -1)
	if weapon_type != WeaponType.FLAMETHROWER:
		_stop_flamethrower_sound()
	print("[BangBang Weapon] Arma ativa -> ", get_weapon_name(weapon_type))
	if show_banner:
		_show_status_banner("ARMA: " + get_weapon_name(weapon_type), 2.2)

func cycle_weapon_type() -> void:
	var next_idx: int = (int(weapon_type) + 1) % 3
	set_weapon_type(next_idx as WeaponType, true)

func _fire_weapon_shot(shot_pos: Vector2) -> void:
	match weapon_type:
		WeaponType.MACHINE_GUN:
			_fire_machine_gun_burst(shot_pos)
		WeaponType.FLAMETHROWER:
			_fire_flamethrower(shot_pos, true)
		_:
			process_shot(shot_pos)

func _handle_mouse_drag_weapon(pos: Vector2) -> void:
	var now_ms: int = Time.get_ticks_msec()
	if weapon_type == WeaponType.FLAMETHROWER:
		if now_ms - _last_mouse_trail_ms >= 35:
			_last_mouse_trail_ms = now_ms
			var do_hit: bool = (now_ms - _last_mouse_hold_fire_ms >= 90)
			if do_hit:
				_last_mouse_hold_fire_ms = now_ms
			BaseTargetScript.last_shot_is_mouse = true
			_fire_flamethrower(pos, do_hit)
	elif weapon_type == WeaponType.MACHINE_GUN:
		if now_ms - _last_mouse_hold_fire_ms >= 85:
			_last_mouse_hold_fire_ms = now_ms
			BaseTargetScript.last_shot_is_mouse = true
			var jitter: Vector2 = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * (machine_gun_spread_px * 0.55)
			process_shot(pos + jitter)

func _fire_machine_gun_burst(shot_pos: Vector2) -> void:
	var burst: int = maxi(1, machine_gun_burst_count)
	var interval: float = maxf(0.025, machine_gun_burst_interval_sec)
	var spread: float = maxf(0.0, machine_gun_spread_px)
	for i in range(burst):
		if not is_inside_tree():
			return
		var target_pos: Vector2 = shot_pos
		if i > 0 and spread > 0.0:
			var ang: float = randf_range(0.0, TAU)
			var dist: float = randf_range(spread * 0.25, spread)
			target_pos += Vector2(cos(ang), sin(ang)) * dist
		process_shot(target_pos)
		if i < burst - 1:
			await get_tree().create_timer(interval).timeout

func _fire_flamethrower(shot_pos: Vector2, trigger_hit: bool) -> void:
	var now_ms: int = Time.get_ticks_msec()
	var prev_pos: Vector2 = _last_flame_pos
	var connected: bool = prev_pos.x >= 0.0 and (now_ms - _last_flame_time_ms) <= 1200
	_last_flame_pos = shot_pos
	_last_flame_time_ms = now_ms

	_spawn_flame_trail(shot_pos, prev_pos if connected else Vector2(-1, -1))
	play_flamethrower_sound()
	if trigger_hit:
		process_shot(shot_pos)

## Gera rastro de fogo opticamente seguro (R <= G) para evitar auto-disparo no detector de laser vermelho.
func _spawn_flame_trail(pos: Vector2, prev_pos: Vector2) -> void:
	if _weapon_fx_layer == null:
		build_weapon_fx_layer()
	if _weapon_fx_layer == null:
		return

	var base_r: float = maxf(18.0, flamethrower_radius_px)
	var duration: float = maxf(0.20, flamethrower_trail_duration_sec)
	var count: int = maxi(3, flamethrower_trail_count)

	if prev_pos.x >= 0.0 and prev_pos.distance_to(pos) > 4.0:
		# Conecta o disparo anterior ao atual formando um rastro contínuo de fogo
		for i in range(count):
			var t: float = float(i) / float(maxi(1, count - 1))
			var p: Vector2 = prev_pos.lerp(pos, t) + Vector2(randf_range(-10.0, 10.0), randf_range(-10.0, 10.0))
			_spawn_flame_puff(p, base_r * randf_range(0.55, 0.95), duration * randf_range(0.65, 1.05))
	else:
		# Disparo isolado: pluma flamejante curta ao redor do ponto atingido
		for i in range(count):
			var drift: Vector2 = Vector2(randf_range(-base_r * 0.45, base_r * 0.45), -float(i) * (base_r * 0.22) + randf_range(-8.0, 8.0))
			var size_scale: float = lerpf(1.0, 0.42, float(i) / float(maxi(1, count - 1)))
			_spawn_flame_puff(pos + drift, base_r * size_scale, duration * randf_range(0.65, 1.15))

func _spawn_flame_puff(pos: Vector2, radius: float, duration: float) -> void:
	var puff := Node2D.new()
	puff.position = pos
	puff.z_index = 60
	_weapon_fx_layer.add_child(puff)

	# Paleta de fogo com R <= G (zero excesso vermelho puro para a câmera XWF-1080P):
	# externo dourado-esverdeado, meio amarelo quente, núcleo branco-ciano incandescente.
	var outer := Polygon2D.new()
	outer.color = Color(0.84, 0.88, 0.06, 0.72)
	outer.polygon = _make_flame_poly(radius, 10)
	puff.add_child(outer)

	var mid := Polygon2D.new()
	mid.color = Color(0.95, 0.98, 0.22, 0.82)
	mid.polygon = _make_flame_poly(radius * 0.62, 8)
	puff.add_child(mid)

	var core := Polygon2D.new()
	core.color = Color(0.92, 1.0, 0.78, 0.90)
	core.polygon = _make_flame_poly(radius * 0.30, 6)
	puff.add_child(core)

	var rise_vec := Vector2(randf_range(-18.0, 18.0), -randf_range(35.0, 85.0))
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(puff, "position", pos + rise_vec, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(puff, "scale", Vector2(0.35, 1.45), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(puff, "modulate:a", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(puff.queue_free)

func _make_flame_poly(radius: float, sides: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(sides):
		var ang: float = (float(i) / float(sides)) * TAU
		var r: float = radius * randf_range(0.70, 1.18)
		pts.append(Vector2(cos(ang), sin(ang)) * r)
	return pts

var _banner_tween: Tween = null

func _show_status_banner(text: String, duration: float = 2.8) -> void:
	if _selftest_banner == null:
		return
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	_selftest_banner.text = text
	_selftest_banner.visible = true
	_selftest_banner.modulate.a = 1.0
	_banner_tween = create_tween()
	_banner_tween.tween_interval(duration)
	_banner_tween.tween_property(_selftest_banner, "modulate:a", 0.0, 0.5)
	_banner_tween.tween_callback(func(): _selftest_banner.visible = false)

func cycle_audio_output() -> void:
	if OS.get_name() == "Windows":
		print("[BangBang Audio] Troca de saida via F10 disponivel apenas no Linux (PipeWire).")
		_show_status_banner("AUDIO: F10 disponivel apenas no Linux (PipeWire)")
		return
	var script_path: String = ProjectSettings.globalize_path("res://../audio_modo.sh")
	if not FileAccess.file_exists(script_path):
		print("[BangBang Audio] audio_modo.sh nao encontrado em: ", script_path)
		_show_status_banner("AUDIO: audio_modo.sh nao encontrado")
		return
	var output: Array = []
	var code: int = OS.execute("bash", [script_path, "next"], output, true)
	var combined: String = "\n".join(output).strip_edges()
	if code != 0:
		printerr("[BangBang Audio] Falha ao trocar saida (code=", code, "): ", combined)
		_show_status_banner("AUDIO: falha ao trocar saida")
		return
	var mode_label: String = "ALTERNADO"
	for line in combined.split("\n"):
		var clean: String = line.strip_edges()
		if clean.begins_with("[Audio] Modo ativo:"):
			mode_label = clean.substr("[Audio] Modo ativo:".length()).strip_edges()
			break
	print("[BangBang Audio] Saida alternada -> ", mode_label)
	_show_status_banner("AUDIO: " + mode_label)

func toggle_fullscreen() -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

## Busca o alvo ativo mais próximo que foi atingido pelo disparo (considerando o histórico de latência Wi-Fi)
func find_hit_target(container: Node, shot_pos: Vector2, tolerance_bonus: float = 0.0) -> Area2D:
	if container == null:
		return null
	var hit_target: Area2D = null
	var best_dist: float = 999999.0
	for child in container.get_children():
		if child is Area2D and child.get("is_active"):
			if child.has_method("is_hit_by") and child.is_hit_by(shot_pos, tolerance_bonus):
				var d = child.get_min_distance_to(shot_pos) if child.has_method("get_min_distance_to") else shot_pos.distance_to(child.global_position)
				if d < best_dist:
					best_dist = d
					hit_target = child
	return hit_target

## Reproduz som de tiro imediatamente ao detectar o disparo do laser (ou jato de fogo no lança-chamas)
func play_shot_sound() -> void:
	if not enable_shot_sound:
		return
	if weapon_type == WeaponType.FLAMETHROWER:
		play_flamethrower_sound()
		return
	if _gunshot_stream == null:
		return
	var sfx = AudioStreamPlayer.new()
	sfx.stream = _gunshot_stream
	sfx.volume_db = 0.0
	sfx.pitch_scale = randf_range(0.96, 1.04)
	add_child(sfx)
	sfx.finished.connect(sfx.queue_free)
	sfx.play()

## Mantém ativo um rugido contínuo de lança-chamas com fade-out suave ao parar de disparar
func play_flamethrower_sound(hold_ms: int = 460) -> void:
	if not enable_shot_sound or _flamethrower_player == null or _flamethrower_stream == null:
		return
	_flamethrower_stop_ms = Time.get_ticks_msec() + hold_ms
	_flamethrower_fading = false
	_flamethrower_player.volume_db = -2.0
	_flamethrower_player.pitch_scale = randf_range(0.94, 1.06)
	if not _flamethrower_player.playing:
		_flamethrower_player.play()

func _stop_flamethrower_sound() -> void:
	if _flamethrower_player and _flamethrower_player.playing:
		_flamethrower_player.stop()
	_flamethrower_fading = false
	_flamethrower_stop_ms = 0

## Sintetiza um loop procedural de lança-chamas (22050 Hz, 16-bit mono, 2.0s) sem exigir arquivo externo
func _build_flamethrower_stream() -> AudioStreamWAV:
	var sample_rate: int = 22050
	var duration_sec: float = 2.0
	var num_samples: int = int(sample_rate * duration_sec)
	var data := PackedByteArray()
	data.resize(num_samples * 2)

	var lp_low: float = 0.0
	var lp_mid: float = 0.0
	var lp_prev: float = 0.0
	var crackle: float = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 6502

	for i in range(num_samples):
		var t: float = float(i) / float(sample_rate)
		var white: float = rng.randf_range(-1.0, 1.0)
		# Rugido grave/médio turbulento (jato de gás + fogo)
		lp_low = lp_low * 0.94 + white * 0.06
		lp_mid = lp_mid * 0.72 + white * 0.28
		var band: float = lp_mid - lp_prev * 0.65
		lp_prev = lp_mid
		# Oscilação orgânica da chama (flutter)
		var flutter: float = 0.78 + 0.22 * sin(t * TAU * 7.0) * sin(t * TAU * 2.5 + 0.7)
		# Pequenos estalos de combustão (crackle)
		if rng.randf() < 0.0025:
			crackle = rng.randf_range(0.35, 0.85)
		else:
			crackle *= 0.985
		var sample: float = (lp_low * 2.6 + band * 0.95) * flutter + white * crackle * 0.28
		# Crossfade curto nas pontas para loop sem clique
		if i < 256:
			sample *= float(i) / 256.0
		elif i > num_samples - 256:
			sample *= float(num_samples - i) / 256.0
		var s16: int = clampi(int(sample * 24000.0), -32767, 32767)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = num_samples
	wav.data = data
	return wav

## Flash ciano discreto (R=0) + som de tiro que dão feedback imediato ao detectar o laser
func flash_screen_on_shot(fx_parent: Node) -> void:
	play_shot_sound()
	if not enable_shot_screen_flash or fx_parent == null:
		return
	var flash = ColorRect.new()
	flash.position = Vector2.ZERO
	flash.size = Vector2(1920, 1080)
	flash.color = Color(0.0, 0.85, 1.0, 0.10)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_parent.add_child(flash)
	var t = create_tween()
	t.tween_property(flash, "modulate:a", 0.0, 0.08)
	t.tween_callback(flash.queue_free)

## Cria desenho de furo de bala circulado por respingo tipo sangue por 300ms (~1% da tela)
func spawn_shot_marker(fx_parent: Node, pos: Vector2, _hit_target: bool) -> void:
	if fx_parent == null:
		return
	var marker = Node2D.new()
	marker.position = pos
	marker.z_index = 50
	fx_parent.add_child(marker)

	# Proporção de ~1% do tamanho da tela (em 1920x1080: diâmetro total ~24px -> raio base ~12px)
	var vp_size: Vector2 = get_viewport_rect().size
	var ref_span: float = (vp_size.x + vp_size.y) * 0.5
	if ref_span <= 0.0:
		ref_span = 1500.0
	var outer_radius: float = maxf(8.0, ref_span * shot_marker_screen_ratio * 0.8) # ~12px de raio (~24px diâmetro)
	var hole_radius: float = outer_radius * 0.36

	# 1. Respingo irregular tipo sangue ao redor do furo (vermelho carmesim escuro, dentro do cooldown da câmera)
	var blood_main = Polygon2D.new()
	blood_main.color = Color(0.68, 0.04, 0.07, 0.94)
	var splash_pts = PackedVector2Array()
	var num_pts: int = 18
	for i in range(num_pts):
		var ang = (float(i) / float(num_pts)) * TAU
		var r_jit = outer_radius * randf_range(0.68, 1.18)
		splash_pts.append(Vector2(cos(ang), sin(ang)) * r_jit)
	blood_main.polygon = splash_pts
	marker.add_child(blood_main)

	# 2. Gotículas satélites de sangue ao redor da borda
	for d in range(5):
		var drop = Polygon2D.new()
		drop.color = Color(0.58, 0.02, 0.05, 0.90)
		var drop_ang = randf_range(0.0, TAU)
		var drop_dist = outer_radius * randf_range(0.95, 1.38)
		var drop_r = outer_radius * randf_range(0.12, 0.22)
		var center_d = Vector2(cos(drop_ang), sin(drop_ang)) * drop_dist
		var d_pts = PackedVector2Array()
		for k in range(8):
			var ka = (float(k) / 8.0) * TAU
			d_pts.append(center_d + Vector2(cos(ka), sin(ka)) * drop_r)
		drop.polygon = d_pts
		marker.add_child(drop)

	# 3. Halo interno escuro de impacto/queimadura ao redor do furo
	var rim = Polygon2D.new()
	rim.color = Color(0.28, 0.02, 0.03, 0.96)
	var rim_pts = PackedVector2Array()
	for i in range(14):
		var ang = (float(i) / 14.0) * TAU
		var rr = hole_radius * randf_range(1.20, 1.55)
		rim_pts.append(Vector2(cos(ang), sin(ang)) * rr)
	rim.polygon = rim_pts
	marker.add_child(rim)

	# 4. Rachaduras finas saindo do furo de bala
	for c_idx in range(4):
		var crack = Line2D.new()
		crack.width = 1.3
		crack.default_color = Color(0.12, 0.01, 0.02, 0.9)
		var ca = (float(c_idx) / 4.0) * TAU + randf_range(-0.35, 0.35)
		crack.points = PackedVector2Array([
			Vector2(cos(ca), sin(ca)) * (hole_radius * 0.8),
			Vector2(cos(ca), sin(ca)) * (outer_radius * 0.92)
		])
		marker.add_child(crack)

	# 5. Cavidade central preta do furo de bala
	var hole = Polygon2D.new()
	hole.color = Color(0.03, 0.03, 0.04, 1.0)
	var hole_pts = PackedVector2Array()
	for i in range(12):
		var ang = (float(i) / 12.0) * TAU
		var hr = hole_radius * randf_range(0.88, 1.08)
		hole_pts.append(Vector2(cos(ang), sin(ang)) * hr)
	hole.polygon = hole_pts
	marker.add_child(hole)

	# Permanece visível por exatos 300ms (0.30s) e remove imediatamente
	await get_tree().create_timer(shot_marker_duration_sec).timeout
	if is_instance_valid(marker):
		marker.queue_free()
