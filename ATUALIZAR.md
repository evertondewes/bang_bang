# ATUALIZAR — BangBang Engine (fonte oficial para projetos derivados)

**Última atualização:** 2026-12-21 · Referência única e sem contradições para sincronizar jogos filhos com a `Engine_BangBang`.
Leia este arquivo antes de copiar/mergear o núcleo.

---

## 1. Mapa de arquivos para sincronização

| Arquivo | Ação no jogo filho | Observação |
| :--- | :--- | :--- |
| `tracker/laser_tracker.py` | **Substituir** | Confira antes se o filho sobrescreve `detect_laser_in_pair` ou `compute_pure_red`. |
| `tracker/calibrate.py` | **Substituir** | Valida `cap is None or not cap.isOpened()` antes do loop. |
| `core_engine/core/base_stage.gd` | **Substituir** | Hooks mantêm a assinatura; atenção a overrides (ver §3). |
| `iniciar_jogo.sh` | **Copiar (`chmod +x`)** | Guarda de instância única restrita ao Godot/tracker deste projeto + `--screen 1` automático em HDMI/DP. |
| `iniciar_jogo_mouse.sh` | **Copiar (`chmod +x`)** | Atalho Linux em modo mouse. |
| `iniciar_rastreador.sh` | **Copiar (`chmod +x`)** | Atalho Linux para o tracker isolado. |
| `calibrar_cantos.sh` | **Copiar (`chmod +x`)** | Atalho Linux para calibração manual. |
| `audio_modo.sh` | **Copiar (`chmod +x`)** | Detecta streams pelo `config/name` do `core_engine/project.godot` (ou `BANGBANG_AUDIO_MATCH`). |
| `core_engine/project.godot` | **Mesclar (NÃO substituir)** | Adicionar `[audio]` / `driver/mix_rate=48000` e remover `config/icon="res://icon.svg"` se não existir. Preserve `config/name` e `run/main_scene`. |
| `iniciar_jogo.bat` / `iniciar_tudo.bat` | **Mesclar** | Garantir `set BANGBANG_SCREEN=3` antes do `godot` no Windows. |
| `tracker/calibration.json` | **Não sobrescrever** | Estado de runtime regravado pela calibração em cada máquina. |

---

## 2. Estado atual do núcleo (autoridade)

### `tracker/laser_tracker.py`
- **Câmera Windows:** DirectShow (`dshow_devices.py`, importado somente no Windows) + `CAP_PROP_EXPOSURE = -4`.
- **Câmera Linux (V4L2):** enumera `/sys/class/video4linux/video*`, ignora IR/virtuais/OBS e prioriza `XWF-1080P`/VID `1bcf` → USB externa → integrada.
  - Exposição manual **30 FPS reais**: `CAP_PROP_AUTO_EXPOSURE=1`, `EXPOSURE=330`, `GAIN=4`, com fallback automático para `auto (3)` se `frame.max() < 40`.
  - Se nenhuma câmera abrir, envia `STATUS:ERRO - Nenhuma camera encontrada!` e `"NO_CAMERA"`.
- **Espera pelo projetor:** até `4,5 s` aguardando `f.max() > 45` (compatível com `exp=330`).
- **Calibração óptica:** `cv2.convexHull` + `MORPH_CLOSE 15×15` + `merged_hull` sobre prefixos `sig_contours[:k]` (`k=2..4`) e avaliação de múltiplos candidatos (`_eval_quad`) com blur `241×241` — imune a frestas abertas na moldura ciano e a luz lateral.
- **Independência de resolução:** `is_valid_screen_quad(corners, frame_w, frame_h)` usa frações reais do frame (`20%..92%` largura, `25%..95%` altura); se a câmera abrir em resolução diferente da salva, `run()` reescala os cantos, reconstrói a máscara (dilatação 6 px / `kernel 13×13`) e salva.
- **Ruído e limiar:** `measure_and_autofix_noise_floor()` mede **somente dentro da máscara**, usa a **mediana dos picos** e calibra `adaptive_threshold` em **`26..36`**. `run()` também inicia com piso `max(26, ...)`. (Fallback de emergência em `execute_startup_selftest()` pode reduzir para `22` apenas se o autoteste sintético falhar.)
- **Detecção sub-pixel $R - G$ e zero falsos positivos em fundo claro:**
  - `compute_pure_red()` devolve `(r, r_clean, g_clean, pure_red)`.
  - `compute_pair_delta(prev_r_clean, prev_g_clean, prev_pure_red, r_clean, g_clean, pure_red)` **não** usa mais `bright_boost * 2`.
  - `red_dom_mask` mais estrito (`pure_red >= 12` ou `r_clean >= 240 & pure_red >= 8`).
  - Ramo `bright_ok`: `peak_pure_red >= 14`, `pure_prominence >= 12`, `spatial_prominence >= 10` e `peak_delta >= thresh_val`.
  - Fallback de latência padrão: **`350 ms`**.
- **CLI:** suporta `--gui` e o alias `--debug`.

### `core_engine/core/base_stage.gd`
- **Multi-monitor Windows:** `BANGBANG_SCREEN` (env) > `preferred_screen_index` (Inspetor) > `-- --screen N` > Tela 3 (ou projetor provável não primário ≥ 800×600). Espera até `BANGBANG_SCREEN_WAIT` (`12 s` padrão no Windows). Log em `user://display.log`.
- **Multi-monitor Linux (Wayland/X11):** sem override explícito, `get_requested_screen_index()` retorna `-1` (automático) e `get_screen_wait_timeout()` retorna `0.0`. `apply_fullscreen_on_screen()` aplica `window_set_size(screen_size)` antes de `WINDOW_MODE_FULLSCREEN` e chama `window_move_to_foreground()`.
- **`[M]` (`cycle_monitor()`):** dispara `trigger_recalibration()` automaticamente ao trocar de monitor (exceto em `test_mode` ou se já calibrando).
- **`CanvasLayer` dedicados:** `layer=80` (FX de armas / rastro de fogo), `layer=90` (marcadores de canto) e `layer=100` (overlay de calibração e banner com contorno `outline_size=5`), sempre acima de HUD/FMV do jogo filho.
- **Tipos de arma (`WeaponType`) e tecla `F9`:** todo jogo começa em `WeaponType.NORMAL` (padrão configurável via `@export var weapon_type`, `set_weapon_type()` ou env `BANGBANG_WEAPON`). A tecla **`F9`** alterna ciclicamente **Tiro Normal → Metralhadora (rajada) → Lança-chamas (rastro de fogo $R \le G$, opticamente seguro para a câmera) → Tiro Normal**, com aviso no banner. Em modo mouse, arrastar com o botão pressionado também dispara contínuo na metralhadora e no lança-chamas.
- **Overlay de calibração:** permanece visível até receber `CALIBRATED` (limite `20 s`).
- **Flags CLI / env:**
  - `-- --mouse` / `BANGBANG_MOUSE=1`: ativa `allow_mouse_debug` e pula a calibração.
  - `-- --windowed`: não move para tela cheia.
  - `-- --autotest` (`test_mode`): pula câmera/tracker/projetor e dispara `_on_calibration_finished()` após 1 frame (CI/testes headless).
- **Pacote UDP `"NO_CAMERA"`:** ativa `allow_mouse_debug`, exibe `"SEM CAMERA — MODO MOUSE ATIVADO"` e encerra a calibração.
- **Carregamento de som de tiro:** usa `ResourceLoader.exists(...) or FileAccess.file_exists("res://...")` (compatível com `.pck` exportado), tentando `res://sounds/gunshot.wav` e depois `res://assets/original_sounds/shot.wav`.
- **Python:** usa `python` no Windows e `python3` fora do Windows; fallback `D:/projetos/Engine_BangBang/...` existe apenas no Windows.

### Launchers Linux e Áudio
- **`iniciar_jogo.sh`:** fecha instâncias órfãs do Godot/tracker deste diretório (`godot.*--path <SCRIPT_DIR>/core_engine` e `python.*<SCRIPT_DIR>/tracker/laser_tracker.py`), sincroniza áudio via `audio_modo.sh` e passa `--screen 1` quando há HDMI/DP conectado (sobrescritível por `BANGBANG_SCREEN=<n>` ou `--screen <n>`).
- **`audio_modo.sh`:** modos `moonlight | projetor | fone | next | sync | status`. O modo `next` alterna ciclicamente `fone` (notebook) → `projetor` (`HDMI1`) → `moonlight` (`sink-sunshine-stereo`) → `fone`, pulando saídas ausentes. Em `find_game_streams()`, filtra streams por:
  1. `BANGBANG_AUDIO_MATCH` (env, termos separados por vírgula),
  2. `config/name` lido de `core_engine/project.godot`,
  3. fallback `"bangbang"`.
- **`core_engine/project.godot`:** `[audio]` / `driver/mix_rate=48000` (evita resample/engasgos no PipeWire).

---

## 3. Impacto nos jogos filhos (breaking / overrides)

- **Hooks sem mudança de assinatura:** `_on_stage_ready()`, `_on_calibration_finished()`, `process_shot(shot_pos)`, `find_hit_target()`, `spawn_shot_marker()`, `flash_screen_on_shot()`.
- **Overrides Python que QUEBRAM se não atualizados:** qualquer filho que sobrescreva `compute_pure_red()` ou `detect_laser_in_pair()` precisa portar as assinaturas com `g_clean`.
- **Overrides GDScript para revisar:** `move_window_to_preferred_screen()`, `apply_fullscreen_on_screen()` ou `cycle_monitor()`.
- **Camadas UI:** confirme que o HUD/pausa do jogo filho não depende de `CanvasLayer` ≥ `90` acima do overlay de calibração.
- **Alvos muito brancos em câmeras com autoexposição alta:** sem `bright_boost * 2` e com piso `26..36`, tiros comprimidos em branco quase saturado (`R≈235→255`) são filtrados para evitar falso positivo; valide em campo se o filho rodar no Windows/DirectShow.
- **Múltiplos monitores/espelhamento no Linux:** se `--screen 1` escolher a tela errada, use `BANGBANG_SCREEN=<n>` ou `--screen <n>`.

---

## 4. Checklist de adoção (em cada jogo filho)

1. Copiar/mesclar os arquivos da §1 e garantir `chmod +x *.sh`.
2. Validar Python:
   ```bash
   python3 -m py_compile tracker/laser_tracker.py tracker/calibrate.py
   ```
3. Validar sintaxe dos launchers Linux:
   ```bash
   bash -n iniciar_jogo.sh iniciar_jogo_mouse.sh iniciar_rastreador.sh calibrar_cantos.sh audio_modo.sh
   ```
4. Validar Godot (sem abrir janela):
   ```bash
   godot --headless --path core_engine --check-only --script res://core/base_stage.gd
   godot --headless --quit-after 3 --path core_engine -- --autotest
   ```
5. Rodar com hardware real e confirmar no log `SELFTEST_OK|calib=OK|shapes=3/3` e o áudio em `./audio_modo.sh status`.
6. Se a mira deslocar: reenquadrar a câmera (projeção inteira dentro do sensor) e/ou pressionar `T` para recalibrar.

---

## 5. Histórico resumido

- **2026-12-21 (atual):** `convexHull`/`merged_hull` (imune a frestas), V4L2 `exp=330, gain=4`, `f.max() > 45`, remoção de `bright_boost * 2`, threshold `26..36`, `CanvasLayer` `90`/`100`, `--autotest`, `window_set_size` no Wayland, `[M]` recalibra, `mix_rate=48000`, launchers `.sh`, `audio_modo.sh` genérico via `config/name`/`BANGBANG_AUDIO_MATCH` e `ResourceLoader.exists("res://...")`.
- **2026-12-19:** suporte Linux V4L2/Wayland, independência de resolução, `NO_CAMERA` → modo mouse, `--mouse`/`--windowed` e guarda de câmera em `calibrate.py`.
- **2026-12-12:** detector sub-pixel $R - G$ (`g_clean` em `compute_pure_red`/`detect_laser_in_pair`).
- **2026-12-11:** seleção determinística de tela (`BANGBANG_SCREEN`, `display.log`) e espera de calibração até `CALIBRATED`.
