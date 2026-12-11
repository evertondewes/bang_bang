# Especificações do Projeto: Jogo de Tiro Interativo

Documento de acompanhamento dos componentes, hardware e arquitetura definidos para o sistema de tiro eletrônico.

---

## 1. Hardware e Dispositivos Confirmados

| Componente | Modelo / Especificação | Função no Sistema |
| :--- | :--- | :--- |
| **Projetor** | **HY320** (Magcubic / 1080p) | Exibição da tela do jogo (área de projeção para o alvo). |
| **Câmera / Sensor** | **XWF-1080P** | Rastreamento óptico do feixe/ponto de disparo do laser. |

---

## 2. Topologia do Sistema (Projeção Interativa)

```mermaid
flowchart LR
    A["Arma (Diodo Laser / IR)"] -->|Disparo de Luz| B["Tela / Parede de Projeção"]
    C["Projetor HY320"] -->|Projeta Jogo| B
    B -->|Reflexo do Laser| D["Câmera XWF-1080P + Filtro IR"]
    D -->|Stream de Vídeo USB| E["Computador / Mini PC"]
    E -->|Detecção (X,Y) + Clique| F["Jogo (Unity / Godot / Engine)"]
    F -->|Vídeo HDMI| C
```

---

## 3. Próximos Componentes em Aberto

- [ ] **Tipo de Laser da Arma:** Laser Vermelho (visível) vs. Laser Infravermelho (invisível - recomendado para estética profissional).
- [ ] **Lente / Filtro da Câmera:** Filtro Passa-Banda IR (para filtrar a luz da projeção e enxergar apenas o disparo).
- [ ] **Sistema de Recuo da Arma:** Solenoide + MOSFET + Fonte de alimentação dedicada (12V/24V) ou recuo por vibração.
- [ ] **Processamento:** PC com Windows/Linux executando o software de calibração/OpenCV.
