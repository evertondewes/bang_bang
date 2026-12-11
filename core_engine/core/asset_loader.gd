class_name AssetLoader
extends RefCounted

## Utilitário genérico da BangBang Engine para carregamento direto de Texturas e Áudios MP3
## sem depender de importação prévia do editor, incluindo filtro óptico automático (R <= G)
## para garantir que nenhum sprite projetado interfira na detecção do laser vermelho (650nm).

static var _tex_cache: Dictionary = {}
static var _audio_cache: Dictionary = {}

static func load_texture(res_path: String, laser_safe_palette: bool = true) -> Texture2D:
	var cache_key = res_path + ("_safe" if laser_safe_palette else "_raw")
	if _tex_cache.has(cache_key):
		return _tex_cache[cache_key]
	var abs_path = ProjectSettings.globalize_path(res_path)
	var img = Image.new()
	var err = img.load(abs_path)
	if err != OK:
		print("Erro ao carregar imagem: ", abs_path, " (erro ", err, ")")
		return null
	if laser_safe_palette:
		sanitize_image_for_red_laser(img)
	var tex = ImageTexture.create_from_image(img)
	_tex_cache[cache_key] = tex
	return tex

static func sanitize_image_for_red_laser(img: Image) -> void:
	## Garante que nenhum pixel do sprite tenha excesso vermelho (R > G),
	## convertendo tons vermelhos/laranjas para equivalentes ciano/esmeralda/dourado-esverdeado
	## de mesma luminância para zerar falsos positivos na câmera XWF-1080P.
	var w = img.get_width()
	var h = img.get_height()
	for y in range(h):
		for x in range(w):
			var c = img.get_pixel(x, y)
			if c.a > 0.01 and c.r > c.g:
				var excess = c.r - c.g
				var new_g = minf(1.0, c.g + excess * 0.75)
				var new_b = minf(1.0, c.b + excess * 0.45)
				var new_r = minf(c.r, new_g)
				img.set_pixel(x, y, Color(new_r, new_g, new_b, c.a))

static func load_mp3(res_path: String, loop_audio: bool = false) -> AudioStreamMP3:
	var key = res_path + ("_loop" if loop_audio else "")
	if _audio_cache.has(key):
		return _audio_cache[key]
	var abs_path = ProjectSettings.globalize_path(res_path)
	var f = FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		print("Erro ao abrir audio MP3: ", abs_path)
		return null
	var stream = AudioStreamMP3.new()
	stream.data = f.get_buffer(f.get_length())
	stream.loop = loop_audio
	_audio_cache[key] = stream
	return stream

static func load_wav(res_path: String) -> AudioStreamWAV:
	if _audio_cache.has(res_path):
		return _audio_cache[res_path]
	var abs_path = ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(abs_path):
		print("Erro ao abrir audio WAV: ", abs_path)
		return null
	var stream = AudioStreamWAV.load_from_file(abs_path)
	if stream != null:
		_audio_cache[res_path] = stream
	return stream
