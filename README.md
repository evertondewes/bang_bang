# BangBang Engine — Plataforma Modular de Jogos de Tiro a Laser (Projetor + Visão Computacional)

> **Documento de Contexto & Handoff Técnico (AI / Dev Ready):** Este arquivo descreve integralmente a arquitetura, hardware, protocolo UDP, regras ópticas, classes base e estado atual da **BangBang Engine** (`D:\projetos\Engine_BangBang`), permitindo que qualquer modelo ou desenvolvedor dê continuidade imediata ao motor ou crie novos jogos sobre ele.

---

## 1. Visão Geral do Projeto

A **BangBang Engine** é uma engine modular 2D para jogos de tiro estilo *Light Gun / Arcade* projetados na parede, onde o jogador atira usando um **Laser Pointer vermelho real (650nm)** (ou pistola laser) sem utilizar o mouse do sistema operacional.

O sistema funciona em **malha fechada óptica**:
1. O **Godot 4.7** (renderizador `gl_compatibility`) projeta o jogo na parede em `1920x1080` através de um projetor **Magcubic HY320** (conectado via Wi-Fi Miracast — modos *Second screen only* ou *Extend* — ou HDMI).
2. Uma câmera USB Full HD (**XWF-1080P**, `VID_1BCF&PID_2281`) apontada para a parede captura a área projetada a `1920x1080`.
3. O serviço Python (**`tracker/laser_tracker.py`**) é iniciado e encerrado automaticamente pelo próprio Godot, executa um **Autoteste Óptico + Autofix (< 2.5s)** na abertura, isola o pulso puntiforme do laser vermelho com **precisão sub-pixel**, converte da perspectiva da câmera para `1920x1080` via homografia e envia os disparos via **UDP local (`127.0.0.1:49555`)** para o Godot.

---

## 2. Hardware Alvo & Métricas Reais Validadas em Campo

| Componente | Especificação / Estado Validado |
| :--- | :--- |
| **Host / OS** | Windows 11 + NVIDIA GeForce RTX 3050 Ti Laptop GPU + Godot `v4.7.2.stable` + Python 3 (OpenCV / NumPy) |
| **Projetor** | **Magcubic HY320** (Android 11, resolução nativa `1920x1080`, transmissão sem fio Miracast `Projector-9783`) |
| **Câmera de Rastreamento** | **XWF-1080P** USB (`USB\VID_1BCF&PID_2281`), operando em `1920x1080` via DirectShow (`cv2.CAP_DSHOW`, `EXPOSURE = -4`) |
| **Emissor (Arma/Mira)** | Laser Pointer Vermelho `650nm` (acionamento momentâneo por clique) |
| **Latência Miracast Medida** | `~348–351 ms` (medida automaticamente em malha fechada a cada boot e compensada no histórico de hitbox dos alvos) |
| **Precisão Espacial** | Erro de alinhamento das formas na parede: `~7.6 px` em `1920x1080` \| Erro sub-pixel do detector de laser: `< 0.8 px` |

> **Compatibilidade de sistemas:** o Windows 11 com DirectShow + Miracast é a plataforma validada em campo. A engine também tem suporte Linux (V4L2 + X11/Wayland), com câmera automática, `python3` e seleção automática de tela externa; a validação física em Linux depende da câmera/projetor instalados.

---

## 3. Estrutura de Diretórios

```text
D:\projetos\Engine_BangBang\
├── README.md                          # Este documento de contexto e arquitetura
├── iniciar_jogo.bat                   # Launcher principal (abre Godot; o Godot gerencia o Python automaticamente)
├── iniciar_tudo.bat                   # Launcher alternativo equivalente
├── iniciar_rastreador.bat             # Abre apenas o laser_tracker.py isolado para diagnóstico
├── calibrar_cantos.bat                # Abre calibrate.py (calibração manual visual de 4 cantos com mouse)
├── view_camera.py                     # Preview rápido da câmera XWF-1080P com contador de FPS
│
├── tracker\                           # Subsistema Python de Visão Computacional & Autofix
│   ├── laser_tracker.py               # Daemon principal: Autoteste, Autofix, Homografia e Detecção Sub-pixel UDP
│   ├── dshow_devices.py               # Enumerador COM/Win32 DirectShow para achar a XWF-1080P por Hardware ID (VID_1BCF)
│   ├── calibrate.py                   # Assistente GUI para ajuste manual dos 4 cantos (salva calibration.json)
│   ├── calibration.json               # Persistência de câmera, resolução, quad_corners e detection_threshold
│   ├── selftest_report.json           # Último relatório diagnóstico gerado automaticamente no boot do jogo
│   └── last_*.jpg                     # Capturas automáticas de diagnóstico (raw, calib, shapes_warped, shot_debug)
│
├── core_engine\                       # Projeto Godot 4.7 (Núcleo Reutilizável + Estágio de Validação)
│   ├── project.godot                  # Viewport 1920x1080, Borderless, GL Compatibility
│   ├── core\                          # CLASSES BASE GENÉRICAS DA ENGINE (herde destas para criar novos jogos)
│   │   ├── base_stage.gd              # (class_name BaseStage) Gerencia UDP, Python lifecycle, Autoteste, Telas e FX
│   │   ├── base_target.gd             # (class_name BaseTarget) Area2D com compensação temporal de latência Miracast
│   │   └── asset_loader.gd            # (class_name AssetLoader) Loader runtime PNG/MP3/WAV + filtro óptico R <= G
│   ├── sounds\
│   │   └── gunshot.wav                # Efeito sonoro padrão de disparo (polifônico com variação de pitch)
│   ├── stages\
│   │   ├── stage_test_blue.gd         # Estágio de referência/validação herdando de BaseStage
│   │   └── stage_test_blue.tscn
│   ├── targets\
│   │   ├── target_white_box.gd        # Alvo de validação herdando de BaseTarget
│   │   └── target_white_box.tscn
│   └── ui\
│       ├── debug_hud.gd               # HUD de pontuação, acertos, precisão (%) e FPS
│       └── debug_hud.tscn
│
└── docs\                              # Histórico de engenharia, diagnósticos ópticos e planos anteriores
    ├── walkthrough.md
    ├── diagnostico-e-autoteste-autofix.md
    ├── plano-bangbang-engine.md
    ├── plano-otimizacao-precisao.md
    └── especificacoes-hardware.md
```

---

## 4. Arquitetura Técnica & Regras Invioláveis de Engenharia

Qualquer modificação futura na engine ou criação de novos jogos **DEVE** respeitar as 6 regras abaixo (descobertas e validadas empiricamente no hardware real):

### 4.1. Regra Óptica de Cores ($R \le G$) e Proteção Anti-Eco
* **Por que existe:** A câmera detecta o laser vermelho (`650nm`) através do canal de **excesso vermelho puro**:
  $$\text{pure\_red} = R_{\text{clean}} - \max(G_{\text{clean}}, 0.5 \cdot B_{\text{clean}})$$
* Se o projetor emitir fundos claros com componente vermelho ou sprites vermelhos/laranjas em movimento ($R > G$), o movimento do sprite na parede pode gerar falsos disparos ou saturar o sensor CMOS.
* **Como a Engine resolve:**
  1. Fundo padrão seguro: **Azul Petróleo Escuro (`#001a33`, $R=0$)** (`OPTIC_SAFE_BG_COLOR`).
  2. `AssetLoader.load_texture(path, true)` aplica automaticamente `sanitize_image_for_red_laser(img)`, convertendo qualquer pixel com $R > G$ para equivalentes ciano/esmeralda/dourado-esverdeado ($R \le G$). Assim, **100% do cenário e dos sprites têm `pure_red == 0`** para a câmera!
  3. **Exceção controlada (Furo de Bala com Sangue):** `BaseStage.spawn_shot_marker()` desenha um pequeno furo de bala com respingo carmesim (`~1%` da tela, duração `300 ms`). Para evitar auto-disparo (loop óptico), `laser_tracker.py` aplica uma **máscara anti-eco espacial** (`self._recent_impacts`, raio `24 px` por `550 ms`) na coordenada exata de cada tiro recém-disparado.

### 4.2. Seleção Determinística da Câmera (DirectShow no Windows, V4L2 no Linux)
* O Windows altera frequentemente a ordem dos índices (`0`, `1`, `2`) entre a webcam interna do notebook (`HD User Facing`, 720p), câmeras virtuais (*Phone Link / OBS*) e a câmera USB externa (**`XWF-1080P`**).
* **Nunca** abra `cv2.VideoCapture(0)` fixo nem faça varredura cega abrindo todas as câmeras (abrir o índice da câmera virtual do Windows Phone Link aciona a câmera do celular do usuário).
* `dshow_devices.resolve_xwf_dshow_index("XWF-1080P", "vid_1bcf")` lê a tabela COM `CLSID_VideoInputDeviceCategory` sem abrir nenhum stream e descobre o índice exato da **XWF-1080P** antes de chamar `cv2.VideoCapture(exact_idx, cv2.CAP_DSHOW)`.
* No Linux, `_list_linux_v4l2_candidates()` lê `/sys/class/video4linux/video*`, ignora câmeras IR/virtuais/OBS e prioriza **XWF-1080P / VID `1bcf` → USB externa → integrada**. A abertura usa `cv2.CAP_V4L2`, `MJPG` e exposição automática (`CAP_PROP_AUTO_EXPOSURE = 3`), sem aplicar o ajuste `-4` exclusivo do DirectShow.
* Com duas ou mais câmeras físicas no Linux, `auto_discover_linux_camera()` testa cada uma contra a moldura e as 3 formas ciano do autoteste e escolhe a que realmente enxerga a projeção.
* Se nenhuma câmera abrir, o tracker envia `"NO_CAMERA"` e o `BaseStage` ativa o modo mouse automaticamente, sem travar na calibração.

### 4.3. Controle de Ruído ISO CMOS (Sem Veto Global Estreito)
* No escuro, o auto-ganho da XWF-1080P gera granulação térmica quadro-a-quadro.
* **Armadilha histórica corrigida:** Nunca coloque um veto global baixo como `np.count_nonzero(laser_delta > 16) < 180` — isso bloqueava 100% dos quadros no escuro.
* O tracker aplica suavização `GaussianBlur((3, 3), 0.6)` e mede o ruído **somente dentro da máscara da projeção dilatada**. `measure_and_autofix_noise_floor` usa o percentil `99.98` e a **mediana dos picos** (imune a um quadro isolado de ajuste de exposição) para calibrar `adaptive_threshold` no intervalo **`26..36`**. O veto global amplo (`> 3500 px`) continua reservado para clarões bruscos de luz ambiente.

### 4.4. Protocolo UDP Bidirecional (Zero Hijack de Mouse)
* O rastreador **não move nem clica com o mouse do Windows**. Toda comunicação entre Python e Godot ocorre via UDP localhost:
  * **Porta `49555` (Python $\rightarrow$ Godot):**
    * `"<sx>,<sy>"` (ex: `"960.4,540.2"`): Coordenada sub-pixel do disparo laser já mapeada para `1920x1080`.
    * `"STATUS:<texto>"`: Atualiza mensagem na tela de calibração inicial.
    * `"SWAP_MONITOR"`: Solicita ao Godot alternar de monitor caso a câmera não enxergue o padrão na parede.
    * `"HIDE_SHAPES"`: Solicita apagar as 3 formas internas para cronometrar a latência óptica real do Miracast.
    * `"SELFTEST_OK|cam=...|calib=...|shapes=...|lat=...ms|thr=...|laser=..."`: Relatório final do autoteste.
    * `"CALIBRATED"`: Encerra o overlay de calibração e libera o início da partida.
    * `"NO_CAMERA"`: Nenhuma câmera disponível; ativa `allow_mouse_debug`, mostra o aviso `"SEM CAMERA — MODO MOUSE ATIVADO"` e encerra a calibração.
  * **Porta `49556` (Godot $\rightarrow$ Python):**
    * `"PING"`: Enviado a cada `2.5s` pelo `BaseStage`. Se o Python ficar `> 12s` sem receber `PING` (ex: crash ou fechamento forçado do jogo), o *watchdog* encerra o processo e libera a câmera USB.
    * `"SELFTEST"` ou `"CALIBRATE"`: Re-executa o autoteste e recalibração sob demanda (teclas `T` ou `C`).
    * `"QUIT"`: Encerra o daemon Python imediatamente de forma limpa (sem usar `taskkill`, evitando erro de console `0x800700e8`).

### 4.5. Gerenciamento de Telas (Second Screen Only vs Extend)
* O usuário utiliza o projetor Miracast (`Win + K` $\rightarrow$ `Projector-9783`) frequentemente no modo **"Second screen only"** (*Apenas segunda tela*, onde o Windows reporta apenas 1 monitor ativo `1920x1080`, que já é o projetor) ou no modo **"Extend"** (2 ou mais monitores ativos).
* `BaseStage` escolhe a tela nesta ordem: **`BANGBANG_SCREEN` (env)** $\rightarrow$ **`preferred_screen_index` (Inspetor)** $\rightarrow$ **`-- --screen N`** $\rightarrow$ **padrão Tela 3** (numeração do Windows, 1-based: `3` = índice `2` no Godot). Se a Tela 3 não estiver ativa, cai para a **Tela 1** (índice `0`) — e o jogo nunca "pula" para o monitor do notebook durante a calibração.
* Como o Miracast demora a virar "tela" no Windows, o jogo espera até **`BANGBANG_SCREEN_WAIT`** segundos (padrão `12`) pela tela pedida — mas **só quando não há nenhuma tela não primária plausível**; se o projetor já está ativo, a janela vai direto para ele.
* Se o índice pedido existir mas for suspeito (primária ou < 800x600), a engine usa o **projetor provável** (tela não primária `>= 800x600`) e só então a Tela 1. Isso cobre a numeração do Windows diferente do índice do Godot e o Miracast em `1024x768`.
* Hardware real validado: o projetor aparece como `Miracast display port driver V3` (`\\.\DISPLAY7`, `1024x768`) e não como "Tela 3"; o monitor LG `GSM5BDF` é a primária `1920x1080`. Validação em campo: **2026-12-11 23:19** — jogo abriu no projetor. Detalhes no [`docs/walkthrough.md`](docs/walkthrough.md).
* Diagnóstico: `%APPDATA%\Godot\app_userdata\BangBang Engine\display.log` registra telas, resoluções e escolha a cada boot.
* `SWAP_MONITOR` vindo do tracker apenas **confirma/retorna** a janela para a tela preferida quando ela ainda está ativa; se já estiver nela, é ignorado. Um *watchdog* de 1s reafirma a tela preferida caso driver/Miracast devolvam a janela ao monitor principal.
* O tracker espera até **4.5s** pelo primeiro quadro iluminado do projetor antes de julgar a calibração (o Miracast demora a acender), em vez de desistir no escuro.
* **Linux (X11/Wayland):** sem override explícito (`BANGBANG_SCREEN`, `preferred_screen_index` ou `--screen`), a tela é escolhida automaticamente (prioriza monitor externo/estendido e cai para tela única/espelhada). O timeout de espera do Miracast é `0` fora do Windows, salvo valor explícito em `BANGBANG_SCREEN_WAIT`. A janela sai de fullscreen, é movida para a tela alvo e só então entra em fullscreen, fluxo compatível com o compositor.
* Com 3 telas ativas, escolha determinística: Tela 3. Se a numeração mudar no Windows, edite `BANGBANG_SCREEN=3` no `.bat`.
* Observação: o Godot consome `--screen` e o remove de `OS.get_cmdline_args()` (e loga `out of bounds` quando o índice excede a quantidade de telas ativas, como no modo "Apenas segunda tela"); por isso a variável de ambiente é a fonte de verdade.
* A tecla **`M`** alterna manualmente de monitor durante a partida; **`F`/`F11`** alterna janela/tela cheia.

### 4.6. Compensação de Latência Miracast nos Alvos (`BaseTarget`)
* Como o espelhamento Wi-Fi Miracast tem `~350 ms` de atraso entre o Godot desenhar um quadro e a luz chegar à parede/câmera, um alvo em movimento no Godot já andou para frente quando o jogador atira na imagem projetada na parede.
* `BaseTarget` grava `position_history` e recebe `BaseTarget.measured_latency_ms` medido ao vivo no autoteste.
* Ao validar um impacto (`is_hit_by`), `BaseTarget` compara o tiro contra a faixa temporal **`[50% .. 100%]` da latência medida** (onde o alvo realmente estava desenhado na parede no instante do disparo), evitando tanto erros por atraso quanto "hitboxes fantasmas" adiantadas na frente do alvo.

### 4.7. Detecção Sub-pixel do Laser (Excesso Vermelho + Salto Seletivo R−G)
* `LaserTracker.compute_pair_delta()` combina duas medidas complementares do pulso de 650 nm entre dois quadros:
  * `red_excess_delta = pure_red(t) − pure_red(t−1)` — ótimo no escuro/ambiente controlado;
  * `selective_red_jump = ΔR − ΔG`, habilitado **apenas** nos pixels com dominância real de vermelho (`pure_red ≥ 12` ou `r_clean ≥ 240 & pure_red ≥ 8`) — capta o laser mesmo sobre **vídeo FMV claro**, onde a cena inteira muda e o excesso vermelho puro sozinho não separa o pulso do movimento.
* Delta final: `max(red_excess_delta, gated_jump, min(ΔR, pure_red))`. (Em 2026-12-21, a amplificação `bright_boost 2×` foi removida para eliminar falsos positivos em céu claro/alvos brancos; veja [`ATUALIZAR.md`](ATUALIZAR.md).)
* O portão de dominância é o que mantém a regra $R \le G$ segura: sobre conteúdo FMV que respeita a paleta, o salto seletivo é zerado.
* Validado com quadros sintéticos: um spot de `3x3 px` com `R=240, G=B=35` é detectado com erro sub-pixel < 1 px (`score=1050`), e transições claras `R ≤ G` / flashes brancos `220→250` geram zero falso positivo.
* `compute_pure_red()` devolve `(r, r_clean, g_clean, pure_red)`, e `detect_laser_in_pair(prev_r_clean, prev_g_clean, prev_pure_red, ...)` carrega os três canais entre pares de quadros.
* `detect_laser_in_pair()` aceita também o ramo `bright_ok` em superfícies muito claras (`peak_pure_red ≥ 14`, `pure_prominence ≥ 12`, `spatial_prominence ≥ 10`, `peak_delta ≥ thresh_val`).
* A máscara da projeção é dilatada em **6 px** (`kernel 13×13`), preservando tiros junto às bordas; `map_to_screen()` continua limitando a coordenada à tela.
* **Origem:** desenvolvido no projeto *Mad Dog McCree* (FMV claro em tela cheia) e portado de volta para a engine em 2026-12-12.

### 4.8. Independência de Resolução, Mouse/Fallback e Modo Janela
* `is_valid_screen_quad(corners, frame_w, frame_h)` valida largura/altura da projeção como fração do frame real (`20%..92%` da largura, `25%..95%` da altura), em vez de pixels fixos de 1080p. A detecção usa contornos de `4%..85%` da área e até os 5 maiores candidatos, sem o recorte fixo `highpass[:, :520] = 0`.
* Se a câmera abrir em resolução diferente da salva em `calibration.json`, `run()` reescala `quad_corners`, atualiza `camera_width`/`camera_height`, reconstrói a máscara e salva a configuração. A ROI de feedback também é limitada dinamicamente ao tamanho real do frame.
* **Depuração sem câmera:** `-- --mouse` (ou `BANGBANG_MOUSE=1`) ativa o mouse imediatamente e pula a calibração; `"NO_CAMERA"` faz o mesmo automaticamente se o tracker não abrir câmera.
* **Janela:** `-- --windowed` pula o posicionamento em tela cheia; útil para desenvolvimento ou para forçar uma janela.
* **Processo Python:** `BaseStage` usa `python` no Windows e `python3` nos demais sistemas; o fallback de caminho `D:/...` só é usado no Windows.

---

## 5. Como Criar um Novo Jogo na BangBang Engine

Para criar qualquer novo jogo (ex: *Duck Hunt*, *Mad Dog McCree*, *Wild Gunman*, *Point Blank*):

1. **Crie a cena e script do Alvo herdando de `BaseTarget` (`res://core/base_target.gd`):**
   * Configure `@export var speed`, `points`, `health`, `lifetime`, `hitbox_half_size` e `circular_hitbox`.
   * Sobrescreva `move(delta)` para trajetórias customizadas e `play_destruction_effect()` para animações de morte/queda.
   * Conecte os sinais prontos: `on_hit(target, hit_position)`, `on_destroyed(target)` e `on_escaped(target)`.

2. **Crie a cena e script da Fase/Jogo herdando de `BaseStage` (`res://core/base_stage.gd`):**
   * **Não** reimplemente sockets UDP, spawn do Python ou calibração — `BaseStage` já faz tudo sozinho no `_ready()`.
   * Sobrescreva apenas os 3 *hooks* virtuais:
     * `func _on_stage_ready() -> void:` — configure UI, áudio e esconda alvos enquanto calibra.
     * `func _on_calibration_finished() -> void:` — inicie os rounds / timers de spawn dos alvos.
     * `func process_shot(shot_pos: Vector2) -> void:` — chame `flash_screen_on_shot(shot_fx_layer)`, busque colisão com `find_hit_target(targets_container, shot_pos)` e chame `hit_target.receive_hit(shot_pos)` ou `spawn_shot_marker(shot_fx_layer, shot_pos, false)`.

3. **Carregue Sprites e Sons via `AssetLoader` (`res://core/asset_loader.gd`):**
   * Use `AssetLoader.load_texture("res://...", true)` para garantir sanitização óptica automática ($R \le G$).
   * Use `AssetLoader.load_mp3(...)` ou `AssetLoader.load_wav(...)` para carregar áudios diretamente sem depender de `.import` prévio do editor Godot.

---

## 6. Comandos Úteis, Atalhos e Notas para Agentes de IA

### Como Executar
* **Pelo Usuário (Desktop Real):** Executar `D:\projetos\Engine_BangBang\iniciar_jogo.bat`.
* **Linux (X11 ou Wayland), a partir da raiz do projeto:** `./iniciar_jogo.sh` (ou `./iniciar_jogo_mouse.sh`, `./iniciar_rastreador.sh`, `./calibrar_cantos.sh`; áudio PipeWire gerenciado por `./audio_modo.sh`). Também aceita `godot --path core_engine`, `-- --mouse` (`BANGBANG_MOUSE=1`), `-- --windowed` e `-- --autotest`.
* **Flags de depuração:** `-- --mouse` / `BANGBANG_MOUSE=1` para fallback de mouse; `-- --windowed` para não ocupar a tela inteira; `-- --autotest` para CI/testes headless; `-- --screen N` (ou `BANGBANG_SCREEN=N`) para escolher a tela.
* **Áudio Linux (`project.godot` + `audio_modo.sh`):** `driver/mix_rate=48000`; `BANGBANG_AUDIO=moonlight|projetor|fone|sync` e `BANGBANG_AUDIO_MATCH=<nome>` para jogos derivados.
* **Validação Headless de Compilação GDScript + Python (para Agentes de IA):**
  ```powershell
  godot --headless --path "D:\projetos\Engine_BangBang\core_engine" --quit
  python -m py_compile "D:\projetos\Engine_BangBang\tracker\laser_tracker.py" "D:\projetos\Engine_BangBang\tracker\calibrate.py" "D:\projetos\Engine_BangBang\tracker\dshow_devices.py"
  ```
* **Nota Crítica sobre Sandboxes de Agentes no Windows:** Ferramentas de execução de comandos de agentes de IA que rodam em desktops isolados (`exebox-*` / sessão não-interativa) **não projetam janelas visíveis no monitor físico/Miracast do usuário**, embora consigam ler a câmera USB normalmente. Para testes visuais reais de calibração na parede, peça ao usuário iniciar pelo `iniciar_jogo.bat` no desktop dele e inspecione os artefatos gerados em `tracker/selftest_report.json`, `tracker/last_calib_debug.jpg`, `tracker/last_selftest_shapes_warped.jpg` e `tracker/last_shot_debug.jpg`.

### Atalhos de Teclado Integrados em Todo Jogo (`BaseStage`)
* **`T` ou `C`:** Re-executa o Autoteste Óptico + Autofix (recalibra cantos, ruído e latência Miracast).
* **`M`:** Alterna o jogo entre monitores conectados.
* **`F9`:** Alterna ciclicamente o tipo de arma (`WeaponType`): Tiro Normal (padrão) → Metralhadora (rajada) → Lança-chamas (rastro de fogo $R \le G$) → Tiro Normal.
* **`F10`:** Alterna ciclicamente a saída de áudio no Linux (`audio_modo.sh next`): Notebook (`fone`) → Projetor (`HDMI1`) → Sunshine + Moonlight (`sink-sunshine-stereo`) → Notebook.
* **`F` ou `F11`:** Alterna entre modo Janela e Tela Cheia.
* **`ESC`:** Encerra o jogo limpamente e envia `"QUIT"` via UDP para liberar a câmera USB imediatamente.

---

## 7. Próximos Passos Naturais / Ideias de Evolução

* **Catálogo de jogos clássicos (pesquisa pronta):** [`docs/catalogo-jogos-classicos-tiro.md`](docs/catalogo-jogos-classicos-tiro.md) — ~100 jogos de fliperama/console classificados por viabilidade na engine (🟢 A direto · 🟡 B médio · 🟠 C pesado · 🔴 D inviável), com Top 12 priorizado, 7 adaptações de engine (recarga sem botão, tiro contínuo, cobertura, "abaixar a arma", 2 jogadores, FMV, janelas) e roadmap em 4 fases.
* **Modo Multiplayer para 2 Jogadores (2 Cores de Laser):**
  * **P1:** Laser Vermelho (`650nm`, canal $R \gg G, B$) \| **P2:** Laser Verde (`532nm`, canal $G \gg R, B$).
  * Ajustar fundo/paleta para tons predominantemente azuis (`#001033`) e estender o pacote UDP para `"<player_id>,<sx>,<sy>"`.
* **Seletor de Jogos (Arcade Launcher Menu):**
  * Criar uma cena inicial `LauncherMenu` herdando de `BaseStage` onde o próprio jogador escolhe qual jogo abrir (*Alvos de Precisão*, *Duck Hunt*, *Mad Dog*, etc.) atirando com o laser nos cards do menu.
* **Suporte a TVs/Monitores LCD:**
  * Caso usado fora de projetores, requer película fosca antirreflexo ou película de retroprojeção transparente aplicada sobre a tela para criar reflexão difusa do ponto laser.
