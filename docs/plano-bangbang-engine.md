# Plano de Implementação: BangBang Engine (Plataforma Modular de Tiro a Laser)

Este plano define a arquitetura e as etapas para construir a **BangBang Engine** na pasta `D:\projetos\Engine_BangBang`. Trata-se de uma plataforma base genérica, modular e reutilizável para jogos de tiro interativo utilizando o projetor **HY320**, a câmera **XWF-1080P** e disparos via **laser pointer**.

---

## 1. Descrição do Objetivo

Criar uma engine base em Godot 4 (compatível com Windows e Android) integrada a um módulo de visão computacional em Python. A arquitetura é totalmente modular, permitindo que futuros jogos sejam construídos apenas plugando novos assets, cenários e regras de fase sobre este mesmo núcleo.

O teste inicial (Milestone 1) consiste em:
* Fundo azul sólido (tela limpa para testes).
* Quadrados brancos grandes se movimentando pela tela com comportamentos físicos variados.
* Detecção do tiro do laser pointer atingindo e destruindo os alvos com feedback visual/sonoro imediato e registro de pontuação.

---

## 2. Arquitetura Modular da Engine

```mermaid
flowchart TD
    subgraph "Camada de Input (Visão)"
        Cam[Câmera XWF-1080P] --> Tracker[laser_tracker.py - Frame Differencing]
        Tracker -->|Coordenadas Normalizadas + Clique| OS[Input do Sistema]
    end

    subgraph "BangBang Core Engine (Godot 4)"
        OS --> InputMgr[Input & Calibration Manager]
        InputMgr --> StageMgr[Stage / Game Manager]
        
        subgraph "Classes Base Reutilizáveis"
            TargetBase["BaseTarget (Classe Base de Alvo)"]
            TargetBase --> WhiteBoxTarget["WhiteBoxTarget (Teste Atual)"]
            TargetBase -.-> FutureTarget["Futuros Alvos / Inimigos Customizados"]
            
            StageConfig["StageConfig (Resource / Definição de Fase)"]
        end

        StageMgr --> TargetBase
        StageMgr --> HUD[HUD / Placar Modular]
    end
```

---

## 3. Estrutura Modular do Projeto em `D:\projetos\Engine_BangBang`

```
D:\projetos\Engine_BangBang\
├── tools/                        # Executável portátil do Godot 4
├── tracker/                      # Módulo de visão em Python
│   ├── laser_tracker.py          # Rastreador com Frame Differencing e calibração
│   ├── config.json               # Configurações de calibração salvas
│   └── calibrate.py              # Assistente de alinhamento dos 4 cantos
└── core_engine/                  # Projeto Godot 4
    ├── project.godot             # Configurado em 1080p, Compatibility (OpenGL ES 3)
    ├── core/
    │   ├── base_target.gd        # Classe abstrata para qualquer alvo futuro
    │   ├── stage_manager.gd      # Orquestrador de spawn, rounds e pontuação
    │   └── stage_config.gd       # Estrutura de dados para criar novas fases
    ├── stages/
    │   └── stage_test_blue.tscn  # Fase inicial (Fundo azul + Quadrados brancos)
    ├── targets/
    │   └── target_white_box.tscn # Alvo inicial (Quadrado branco com física e colisão)
    └── ui/
        └── debug_hud.tscn        # Contador de acertos, precisão e FPS
```

---

## 4. Detalhes das Classes Base da Engine

### `BaseTarget.gd` (Alvo Genérico)
* Propriedades configuráveis: `speed`, `health`, `points`, `lifetime`, `movement_pattern` (linear, senoidal, quicando nas bordas).
* Métodos virtuais: `on_hit(hit_position)`, `on_destroyed()`, `on_escaped()`.
* Permite que qualquer elemento futuro seja criado herdando apenas dessa classe.

### `StageConfig.gd` (Configurador de Fase)
* Recursos exportáveis para o Godot Inspector:
  * Cor de fundo ou Sprite de fundo.
  * Tipos de alvos permitidos e frequência de spawn.
  * Quantidade máxima de alvos simultâneos.
  * Regras de vitória/derrota (tempo limite ou quantidade de alvos).

---

## 5. Plano de Execução

1. **Passo 1: Instalação e Preparação do Ambiente**
   * Baixar e configurar o Godot 4.x (versão portátil para Windows) para `D:\projetos\Engine_BangBang\tools`.
2. **Passo 2: Construção do Rastreador Robusto (`tracker/`)**
   * Implementar o algoritmo de *Frame Differencing* com thread de alta prioridade.
   * Salvar a matriz de homografia (mapeamento do retângulo da parede para $1920 \times 1080$).
3. **Passo 3: Criação da Base Engine no Godot (`core_engine/`)**
   * Configurar o projeto com o renderizador *Compatibility*.
   * Criar a classe `BaseTarget` e o `target_white_box.tscn` (quadrado branco com movimento e efeito de impacto).
   * Criar a cena com fundo azul sólido.
4. **Passo 4: Verificação Ponta a Ponta**
   * Projetar a tela no HY320.
   * Ligar o rastreador e atirar com o laser pointer nos quadrados brancos se movendo na parede.
