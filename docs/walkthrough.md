# Walkthrough & Baseline Validada: BangBang Engine v1.0

Registro consolidado da arquitetura e dos parâmetros validados em campo na **BangBang Engine** (`D:\projetos\bang_bang`), usando **Projetor HY320 (Miracast)** + **Câmera USB XWF-1080P** + **Laser Pointer 650nm**.

---

## 1. Métricas Reais Validadas em Campo (`2026-12-10 01:36:06`)

Resultados medidos automaticamente pelo `selftest_report.json` durante a partida aprovada:

| Parâmetro Medido | Resultado Validado | Observação Técnica |
| :--- | :--- | :--- |
| **Câmera Selecionada** | `XWF-1080P` (Índice `2`, `VID_1BCF`) | Seleção direta via tabela COM DirectShow (`dshow_devices.py`), ignorando câmeras virtuais (Phone Link / OBS) e webcam interna. |
| **4 Cantos da Projeção** | `[[744, 162], [1555, 138], [1607, 879], [739, 866]]` | Detectados via contorno fechado + filtro passa-alta espacial. |
| **Leitura de Formas na Parede** | **`3 / 3` formas detectadas** | Quadrado Esquerdo, Triângulo Topo e Círculo Direito com erro médio de apenas **`7.6 px`** em `1920x1080`. |
| **Latência Real Miracast $\rightarrow$ Câmera** | **`348 ms`** | Medida em malha fechada ao apagar as formas; aplicada automaticamente ao histórico temporal dos alvos (`348 + 40 = 388 ms`). |
| **Piso de Ruído & Autofix Threshold** | `P99.98 = 20.0` / `Pico = 39.0` $\rightarrow$ **`Threshold = 44`** | Eliminou 100% do bloqueio de quadros e falsos disparos no escuro. |
| **Precisão Sub-pixel do Laser** | **`0.47 px` de erro** | Validado por injeção sintética sobre o quadro real da parede. |
| **Tempo Total do Autoteste Inicial** | **`1.90 s` (`1905 ms`)** | Inicialização completa antes de liberar os alvos. |

---

## 2. Pilares Técnicos Consolidados na Plataforma

### A. Seleção Determinística de Hardware (`tracker/dshow_devices.py`)
* Enumera `CLSID_VideoInputDeviceCategory` via COM antes de abrir qualquer stream de vídeo.
* Garante abertura exclusiva da **`XWF-1080P` (`VID_1BCF`)**, evitando acionamento acidental da câmera virtual do celular (*Windows Virtual Camera / Phone Link*).
* Limpeza automática de processos anteriores via `tracker.pid` + *watchdog* de *heartbeat* (`PING` a cada `2.5s`), liberando o driver USB sempre que o jogo fecha.

### B. Autoteste Inicial Otimizado + Autofix (`tracker/laser_tracker.py` & `core/base_stage.gd`)
* **Moldura + 3 Formas Geométricas:** Verifica presença da projeção, calibra perspectiva homográfica e confirma leitura espacial das 3 formas internas.
* **Autofix de Monitor (`SWAP_MONITOR`):** Caso a projeção não apareça na parede, o pedido de troca só **retorna** a janela para a tela preferida (Tela 3 padrão, com fallback para a Tela 1); nunca move o jogo para o monitor do notebook. A tecla `M` alterna manualmente.
* **Autofix de Ruído (`Adaptive Noise Gate`):** Ajusta `detection_threshold` acima do ruído ISO/térmico medido ao vivo e aplica suavização Gaussiana leve (`3x3`, $\sigma = 0.6$).
* **Autofix de Latência Wi-Fi:** Ajusta dinamicamente `BaseTarget.measured_latency_ms` conforme o atraso óptico real medido no Miracast.

### C. Feedback Audiovisual e Proteção Anti-Eco (`core/base_stage.gd`)
* **Som de Tiro (`sounds/gunshot.wav`):** Reproduzido instantaneamente a cada detecção de laser com leve variação de pitch (`0.96..1.04`) e polifonia independente.
* **Furo de Bala com Sangue (`300 ms`, `~1%` da tela):** Cavidade central escura, rachaduras radiais e respingo vermelho carmesim dimensionado em `1%` da tela (~`24 px` em `1080p`).
* **Máscara Anti-Eco Local (`550 ms`, raio `24 px`):** Suprime temporariamente apenas a coordenada recém-atingida na câmera para que o decalque vermelho projetado não gere auto-disparo.

---

## 3. Atalhos Rápidos Durante o Jogo
* **Iniciar tudo direto no projetor:** `D:\projetos\bang_bang\iniciar_jogo.bat`
* **`T` ou `C`:** Re-executa o Autoteste Óptico + Autofix a qualquer momento.
* **`M`:** Alterna manualmente o monitor/projetor.
* **`F` ou `F11`:** Alterna tela cheia / janela.
* **`ESC`:** Encerra o jogo e libera a câmera USB imediatamente.
