# ATUALIZAR — BangBang Engine (base para outros projetos)

**Última atualização:** 2026-12-21 · Calibração óptica `convexHull`/`merged_hull`, V4L2 30 FPS manual (`exp=330, gain=4`), zero falsos positivos em fundo claro, Linux multi-monitor/Wayland + `--screen 1`, guarda de instância única, áudio 48 kHz + PipeWire (`audio_modo.sh`) e modo `--autotest`.
Para projetos que usam este repositório como base. Leia antes de copiar/mergear o núcleo.

## 0. Novidades da Engine (2026-12-21)

- **`tracker/laser_tracker.py`:**
  - **Exposição V4L2 30 FPS reais (`exp=330, gain=4`, fallback auto `<40`)**: elimina queda para 15 FPS e clipping branco (`255`) em webcams de notebook no Linux.
  - **Calibração óptica robusta (`cv2.convexHull` + `MORPH_CLOSE 15x15` + `merged_hull` com prefixos `sig_contours[:k]` + blur `241x241`)**: imune a frestas abertas na moldura ciano e a luz lateral/fresta de porta — garante `calib=OK | shapes=3/3` em vez de cair em `calib=CACHE`.
  - **Zero falsos positivos em céu claro / alvos brancos**: removido `bright_boost * 2`, piso de threshold elevado (`26..36`), exigência de `peak_pure_red >= 14` e `pure_prominence >= 12`, e suporte ao alias `--debug`.
- **`core_engine/core/base_stage.gd`:**
  - **Wayland/X11 multi-monitor:** `window_set_size(screen_size)` antes de `WINDOW_MODE_FULLSCREEN` + `window_move_to_foreground()` (evita transbordo para tela errada e recupera foco de teclado).
  - **`[M]` recalibra automaticamente** ao alternar de tela.
  - **`CanvasLayer` dedicados** (camadas `90` e `100`) para marcadores de canto, overlay de calibração e banner com contorno — sempre acima de qualquer HUD/FMV do jogo filho.
  - **Modo `--autotest`** (`test_mode`): permite CI/testes headless automatizados sem câmera/projetor em qualquer jogo filho.
- **`core_engine/project.godot`:** `[audio] driver/mix_rate=48000` (elimina resample/engasgos no PipeWire).
- **Launchers Linux & Áudio PipeWire:** novos `iniciar_jogo.sh` (com **guarda de instância única** que fecha Godot/tracker órfãos antes de abrir + `--screen 1` automático quando HDMI/DP está conectado), `iniciar_jogo_mouse.sh`, `iniciar_rastreador.sh`, `calibrar_cantos.sh` e `audio_modo.sh` (`moonlight | projetor | fone | sync | status`).

## 1. Arquivos que mudaram

| Arquivo | O que fazer no seu projeto |
| :--- | :--- |
| `core_engine/core/base_stage.gd` | Substituir (seleção de tela + espera de calibração) |
| `tracker/laser_tracker.py` | Substituir (detecção da moldura + espera do projetor) |
| `core_engine/project.godot` | Remover a linha `config/icon="res://icon.svg"` (arquivo inexistente) |
| `iniciar_jogo.bat` / `iniciar_tudo.bat` | Adicionar `set BANGBANG_SCREEN=3` antes do `godot` |
| `tracker/calibration.json` | Opcional: será regravado pela calibração no boot |
| `docs/walkthrough.md` §4 | Referência de hardware/telas |

## 2. O que mudou

**Seleção de tela (fix definitivo da tela errada):**
- Padrão = **Tela 3** do Windows; se não existir, usa o *projetor provável* (tela não primária ≥ 800x600) e só então a Tela 1.
- `BANGBANG_SCREEN` (env) > `preferred_screen_index` (Inspetor) > `-- --screen N` > Tela 3.
- Espera até `BANGBANG_SCREEN_WAIT` (12 s) o projetor aparecer; o teste só espera quando não há telas extras.
- `SWAP_MONITOR` nunca move para o notebook; watchdog reposiciona quando o layout de telas muda.
- Log: `%APPDATA%\Godot\app_userdata\BangBang Engine\display.log`.

**Calibração (a causa real da mira deslocada):**
- Overlay de calibração agora dura **até `CALIBRATED`** (limite 20 s), não 8,5 s fixos.
- Tracker espera até 4,5 s por projetor aceso usando `max(frame) > 120` (o fundo de calibração é preto).
- Detecção da moldura ciano: limiar `max(18, 0,25 × pico)` + fechamento morfológico `9x9` — a moldura chega fragmentada com exposição baixa e antes era reprovada.
- Se a calibração falhar, o jogo usa a homografia anterior → **mira deslocada**. Por isso o overlay não é mais escondido no meio do teste.

## 3. Impacto nos jogos filhos

- **Nenhuma mudança de assinatura** nos hooks: `_on_stage_ready()`, `_on_calibration_finished()`, `process_shot(shot_pos)`, `find_hit_target()`, `spawn_shot_marker()`, `flash_screen_on_shot()`.
- Se você **sobrescreveu** `move_window_to_preferred_screen()` ou `apply_fullscreen_on_screen()`, remova o override ou porte para a nova lógica.
- Novos: `@export preferred_screen_index`, envs `BANGBANG_SCREEN` / `BANGBANG_SCREEN_WAIT`, log `display.log`.
- Nada a alterar em `stages/`, `targets/`, `ui/`, assets ou `AssetLoader`.

## 4. Checklist de adoção

1. Copiar/substituir os arquivos do item 1.
2. `godot --headless --path core_engine --check-only --script res://core/base_stage.gd` → exit 0.
3. `python -m py_compile tracker/laser_tracker.py` → exit 0.
4. Rodar o jogo: o console deve mostrar `SELFTEST_OK|calib=OK|shapes=3/3`.
5. Conferir `display.log` (tela escolhida e resoluções).
6. Se a mira deslocar: reenquadrar a câmera (a projeção inteira deve caber no sensor) e/ou pressionar `T` para recalibrar.

## 5. Riscos conhecidos / pendências

- Mudar a janela de tela/tamanho **depois** da calibração invalida a homografia; recalibre com `T`.
- `calibration.json` é estado de runtime (câmera, threshold e cantos); não use como configuração fixa.
- Projetor em `1024x768` funciona, mas 1920x1080 deixa a moldura o dobro da espessura e a imagem sem anamorfismo.

## 6. Atualização 2026-12-12 — detector sub-pixel R−G

**Arquivo:** `tracker/laser_tracker.py` · **portado do projeto *Mad Dog McCree*** (que roda FMV claro em tela cheia, onde o excesso vermelho puro sozinho não separa o laser do movimento da cena).

O que muda no comportamento da detecção do **tiro** (não da calibração):

- `compute_pure_red()` agora devolve `(r, r_clean, g_clean, pure_red)` — inclui o canal verde suavizado.
- **Novo** `compute_pair_delta(prev_r_clean, prev_g_clean, prev_pure_red, r_clean, g_clean, pure_red)`:
  - `red_excess_delta = pure_red(t) − pure_red(t−1)` (como antes);
  - `selective_red_jump = ΔR − ΔG`, habilitado **só** onde há dominância real de vermelho (`pure_red ≥ 10` ou `R ≥ 205`);
  - delta final `max(red_excess_delta, gated_jump, min(ΔR, pure_red))`.
- **Assinatura alterada:** `detect_laser_in_pair(prev_r_clean, prev_g_clean, prev_pure_red, frame, current_time)` — devolve `(res, r_clean, g_clean, pure_red)`.
- `measure_and_autofix_noise_floor()`, `run_synthetic_laser_selftest()` e o laço de `run()` carregam `g_clean` entre pares de quadros.

**Se você sobrescreveu** `detect_laser_in_pair` ou `compute_pure_red` em um projeto derivado, precisa portar a nova assinatura — senão quebra em tempo de execução.

**Validação feita aqui:** spot sintético `3x3` com `R=240` detectado em `(100.5, 120.5)` para um spot em `(100, 120)` (erro < 1 px, `score=1030`); cena clara `R=200/G=190` gera delta máx. `10`, abaixo do piso de threshold `22` — sem falso positivo sobre FMV que respeita $R \le G$.

## 7. Atualização 2026-12-19 — Linux V4L2/Wayland, alvos claros e resiliência

**Origem:** repositório `evertondewes/MadDogII`, commit de código `7625ed4c55313d01bb7427c270b9fd4121be1ae6` e handoff `ENGINE_HANDOFF_LINUX_LASER.md` (commit `9b55bff`). Só foram incorporadas as melhorias genéricas de `base_stage.gd`, `laser_tracker.py` e `calibrate.py`; nenhuma lógica, cena, asset ou script `.sh` específico do jogo veio junto.

### Arquivos alterados nesta atualização

- `core_engine/core/base_stage.gd`
- `tracker/laser_tracker.py`
- `tracker/calibrate.py`
- `README.md` e este `ATUALIZAR.md`

### 1. `BaseStage` — Linux, flags de execução e fallback de mouse

- Fora do Windows, o tracker é iniciado com `python3` e o fallback de caminho `D:/projetos/Engine_BangBang/...` não é mais aplicado.
- `get_screen_wait_timeout()` retorna `0.0` fora do Windows (salvo `BANGBANG_SCREEN_WAIT` definido); `get_requested_screen_index()` retorna `-1` (automático) fora do Windows quando não há `BANGBANG_SCREEN`, `preferred_screen_index` ou `--screen`, priorizando tela externa e caindo para tela única/espelhada.
- `apply_fullscreen_on_screen()` mantém o fluxo DirectShow/Windows e, no Linux (Wayland/X11), sai de fullscreen, move a janela para o monitor alvo quando necessário e só então aplica fullscreen.
- Novas flags: `-- --mouse` / `BANGBANG_MOUSE=1` (ativa `allow_mouse_debug` e pula a calibração) e `-- --windowed` (não move para tela cheia).
- Novo pacote UDP `"NO_CAMERA"`: ativa `allow_mouse_debug`, mostra `"SEM CAMERA — MODO MOUSE ATIVADO"` no banner e libera o jogo via `finish_calibration()`.
- Assinaturas dos hooks (`_on_stage_ready`, `_on_calibration_finished`, `process_shot`, `find_hit_target`, etc.) não mudaram.

### 2. `laser_tracker.py` — V4L2 automático, resolução variável e laser em superfície clara

- **Câmera Linux:** `_list_linux_v4l2_candidates()` enumera `/sys/class/video4linux/video*`, descarta IR/virtual/OBS e prioriza `XWF-1080P`/VID `1bcf`, depois USB externa, depois integrada. `_open_linux_v4l2_capture()` usa `CAP_V4L2`, `MJPG` e `CAP_PROP_AUTO_EXPOSURE = 3`. `auto_discover_linux_camera()` testa os candidatos com a moldura e as 3 formas do autoteste e escolhe o melhor; `run()` usa esse caminho fora do Windows.
- **Windows preservado:** `find_xwf_camera_index()` mantém DirectShow e `CAP_PROP_EXPOSURE = -4` somente no Windows; `dshow_devices` passou a ser importado apenas dentro desse caminho, para não quebrar o import no Linux.
- **Sem câmera:** envia `STATUS:ERRO - Nenhuma camera encontrada!` e `"NO_CAMERA"` antes de retornar.
- **Independência de resolução:** `is_valid_screen_quad(corners, frame_w=1920, frame_h=1080)` usa frações reais do frame (`20%..92%` da largura e `25%..95%` da altura). A área de contorno passou a `4%..85%` da área do frame, com até 5 candidatos; foi removido o recorte fixo `highpass[:, :520] = 0`. Se a câmera entregar resolução diferente da configuração, `run()` reescala os cantos proporcionalmente, atualiza `camera_width`/`camera_height`, reconstrói a máscara e salva. A ROI de feedback usa o tamanho efetivo do frame.
- **Máscara:** `update_matrix()` dilata a máscara em 6 px (`kernel 13×13`); `detect_laser_in_pair()` se protege contra formato divergente e reconstrói a máscara. O `map_to_screen()` continua aplicando clamp à tela.
- **Ruído:** `measure_and_autofix_noise_floor()` mede somente dentro da máscara, usa a **mediana dos picos** em vez de `max()` e calibra `adaptive_threshold` em `20..34` (antes `22..44`).
- **Superfície branca/clara:** `compute_pair_delta()` ganhou o pulso seletivo amplificado em 2× quando `r_clean ≥ 235`, `raw_r_delta ≥ 7` e `pure_red ≥ 6`; `detect_laser_in_pair()` ganhou o ramo `bright_ok` (`local_bg_r ≥ 200`, `peak_r ≥ 242`, `peak_pure_red ≥ 6`, `pure_prominence ≥ 6`, `spatial_prominence ≥ 6`, `peak_delta ≥ max(16, 0.65 × threshold)`).
- **Preservado da base:** os limiares do ramo normal continuam os mais rigorosos desta engine (`peak_pure_red ≥ 18` ou `peak_r ≥ 210`, `pure_prominence ≥ 16`, `spatial_prominence ≥ 20`, `peak_r ≥ 48`), assim como os `DEFAULT_VALID_CORNERS` medidos aqui, a latência de fallback de `250 ms` e a interface `--gui`.

### 3. `calibrate.py`

- Verifica `cap is None or not cap.isOpened()` antes de entrar no loop de captura e retorna com mensagem clara se nenhuma câmera abrir, em vez de falhar dentro do loop.

### O que ficou de fora de propósito

- `core_engine/stages/stage_mad_dog2.gd`, `tracker/run_autotests.py`, `iniciar_mad_dog2*.sh`, `iniciar_rastreador.sh`, `calibrar_cantos.sh` (específicos do jogo e seus caminhos/fluxos de dublagem/hitbox).
- `test_mode` (`--autotest`) e o fallback de áudio `assets/original_sounds/shot.wav` do filho não foram adicionados à base.

### Validação executada nesta base

- `python -B` — parsing AST de `laser_tracker.py`, `calibrate.py`, `dshow_devices.py` e `view_camera.py`: OK.
- `godot --headless --path core_engine --check-only --script res://core/base_stage.gd`: exit `0`.
- Testes sintéticos do tracker: quadrilátero válido em `640x480` e `1920x1080`, margem de 6 px da máscara, pulso branco ampliado de `15` para `30` e detectado, spot `3x3` em fundo escuro detectado, piso de ruído com pico outlier `94` resultando em mediana `10` e threshold `20`, e roteamento Linux sem importar DirectShow: todos OK.
- Não houve teste físico com câmera/projetor real em Linux nesta execução; a validação de campo continua sendo a do Windows/Miracast já documentada.
