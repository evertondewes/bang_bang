# Revisão Técnica: Diagnóstico da Câmera, Causa Raiz e Sistema de Autoteste + Autofix

Seguindo exatamente o roteiro solicitado (**1. Revisar primeiro teste $\rightarrow$ 2. Achar o erro $\rightarrow$ 3. Documentar $\rightarrow$ 4. Criar autoteste otimizado com Autofix**), abaixo está a prova técnica exata do que travou a detecção do laser no seu último teste (`01:07:40`) e a correção definitiva.

---

## 1. Revisão do Teste Real (`01:07:40`)

A câmera **XWF-1080P** abriu corretamente no índice `2` (`1920x1080`) e enxergou o projetor perfeitamente! A foto bruta salva em `01:07:40` (`last_calib_raw.jpg`) mostra o jogo já aberto no projetor HY320 com a moldura luminosa nos 4 cantos.

Contudo, **nenhum tiro foi enviado para o jogo** durante toda a partida (`last_shot_debug.jpg` não foi atualizado).

````carousel
![Erro no teste de 01:07:40 — O ruído ISO da câmera fez a calibração abraçar a parede inteira (linha verde nas bordas da foto)](D:/projetos/Engine_BangBang/tracker/last_calib_debug.jpg)
<!-- slide -->
![Correção validada na mesma imagem — Contorno fechado + limiar dinâmico cravando os 4 cantos exatos da projeção](C:/Users/Everton/.gemini/antigravity/brain/2988b1a8-86d5-441a-b453-3a385827ea35/fixed_calib_verification.jpg)
````

---

## 2. Os 3 Erros de Causa Raiz Encontrados (Comprovados por Medição)

### Erro 1 (Bloqueio de 100% dos tiros): Auto-ganho ISO alto + Veto Global de 180 Pixels
Medimos agora ao vivo o ruído quadro-a-quadro do sensor CMOS da **XWF-1080P** no quarto escuro:
* Com `detection_threshold = 15` e auto-ganho ligado, o ruído térmico/ISO da câmera gera **7.923 pixels por frame** oscilando acima de `15` (pico de ruído = `33`).
* Na linha `268` do `laser_tracker.py` havia a trava:
  ```python
  if np.count_nonzero(laser_delta > thresh_val) < 180:
  ```
* Como `7.923` é sempre maior que `180`, **o rastreador descartava 100% dos frames achando que a cena inteira estava mudando**, ficando completamente surdo ao laser!
* **Medição por limiar:** Em `thresh = 28`, apenas `6` pixels passam no quadro inteiro; com filtro espacial `3x3` + medição automática do piso de ruído (*Noise-Floor Autofix*), o ruído cai para **zero pixels**, deixando passar exclusivamente o feixe do laser!

### Erro 2 (Desalinhamento de Tela): `np.where` pegava grãos de ruído na parede
* Em `try_auto_calibrate`, usar `threshold = 14` com `np.where(thresh > 0)` juntou os grãos de ruído da parede escura inteira num `convexHull` gigante `[[537, 13], [1899, 7], [1896, 1079], [538, 1079]]` em vez da moldura projetada `[[739, 160], [1554, 137], [1602, 880], [735, 866]]`.
* **Correção:** Extrair o **maior contorno fechado conectado** com limiar dinâmico (`38%` do pico da moldura, mínimo `40`).

### Erro 3 (Processos Python Zumbis Segurando a Câmera USB)
* Ao fechar a janela em execuções anteriores, ficaram **2 processos `python.exe` órfãos** (PIDs `20784` e `9248`) segurando o driver DirectShow da câmera. Quando um processo segura a XWF-1080P, a próxima abertura falha ou retorna quadros pretos (`0x0`).
* **Correção:** *Watchdog* automático no Python (fecha sozinho se o jogo fechar ou parar de enviar *heartbeat*) + limpeza prévia de instâncias antigas via arquivo de PID (`tracker.pid`).

*(Nota adicional sobre o travamento do teste via terminal do assistente: comandos lançados diretamente pela ferramenta interna rodam num desktop isolado do Windows `exebox-*`, por isso a janela de teste aberta por mim não apareceu no seu projetor — enquanto o seu `iniciar_jogo.bat` roda no seu desktop real e aparece normalmente no projetor, como provou a foto de `01:07:40`!)*

---

## 3. Arquitetura do Novo Autoteste Inicial Otimizado com Autofix (< 2.5 segundos)

Toda vez que o jogo iniciar (ou ao apertar **`T`** / **`C`**), a engine executa um **Self-Test & Autofix em Malha Fechada (Projetor $\rightarrow$ Parede $\rightarrow$ Câmera $\rightarrow$ Jogo)** dividido em 3 etapas rápidas com HUD visual na tela:

```mermaid
sequenceDiagram
    participant G as Godot (BaseStage no Projetor)
    participant P as Parede / HY320
    participant C as Python Tracker (XWF-1080P)

    Note over G,C: Fase 1 - Autofix de Câmera & Piso de Ruído (0.4s)
    C->>C: Encerra PIDs antigos + localiza XWF 1920x1080
    C->>C: Mede piso de ruído CMOS (P99.95) e auto-ajusta threshold ótimo

    Note over G,C: Fase 2 - Leitura de Moldura + 3 Formas Geométricas (0.8s)
    G->>P: Projeta Moldura Ciano + 3 Formas (Quadrado Esq, Triângulo Topo, Círculo Dir)
    P->>C: Câmera captura quadro estabilizado
    C->>C: Extrai 4 cantos exatos + retifica 1920x1080 + lê posição das 3 formas
    C->>C: Autofix: Se monitor errado ou erro > 35px, solicita troca de tela (SWAP_MONITOR)

    Note over G,C: Fase 3 - Feedback Loop & Simulação de Tiro (0.4s)
    G->>P: Apaga formas internas (mede latência real Miracast em ms)
    C->>C: Injeta pulso laser sintético no frame real e valida detecção sub-pixel
    C->>G: Envia SELFTEST_OK (Cantos, Formas 3/3, Latência ms, Threshold Autofix)
    G->>P: Exibe selo verde "SISTEMA OK" e inicia os alvos!
```

### O que o Autofix corrige sozinho sem intervenção manual:
1. **Autofix de Porta USB (`Camera Index`):** Se a XWF mudar do índice `0` para `1`, `2` ou `3`, acha a câmera `1920x1080` automaticamente.
2. **Autofix de Processos Travados (`PID Cleanup`):** Mata qualquer `laser_tracker.py` anterior antes de abrir o driver DirectShow.
3. **Autofix de Monitor/Projetor (`Display Swap`):** Se o jogo abrir no monitor do notebook em vez do projetor (a câmera não enxerga as 3 formas piscarem na parede), o tracker envia `SWAP_MONITOR` para o Godot pular automaticamente para a tela do projetor e refaz a leitura!
4. **Autofix de Piso de Ruído (`Adaptive Noise Gate`):** Mede o ruído real da sala/câmera nos primeiros quadros e calibra o `detection_threshold` acima do ruído térmico (`noise_peak + 10`), eliminando 100% o bloqueio de frames e falsos disparos.
5. **Autofix de Latência Wi-Fi (`Miracast Delay`):** Mede quantos milissegundos o projetor levou para apagar as formas na parede e envia esse valor para o Godot ajustar a janela de histórico dos alvos!
