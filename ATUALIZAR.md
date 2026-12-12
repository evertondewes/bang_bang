# ATUALIZAR — BangBang Engine (base para outros projetos)

**Última atualização:** 2026-12-11 · commit `5dbfa02`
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
