# ATUALIZAR — BangBang Engine (base para outros projetos)

**Última atualização:** 2026-12-12 · `tracker/laser_tracker.py` (detector sub-pixel R−G, portado do *Mad Dog McCree*)
Para projetos que usam este repositório como base. Leia antes de copiar/mergear o núcleo.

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
