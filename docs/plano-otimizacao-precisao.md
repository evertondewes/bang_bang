# Otimização de Precisão e Cores (Câmera Distante)

Este documento registra as alterações implementadas para garantir alta precisão mesmo com a câmera **XWF-1080P** posicionada longe da projeção do **HY320**.

---

## 1. Ajuste Óptico de Cores
* **Fundo:** **Azul Escuro / Petróleo (`#001a33`)**
  * Não emite luz no canal vermelho ($R=0$).
  * Para o sensor da câmera no espectro vermelho, a tela atua como uma escuridão quase total.
* **Alvos (Quadrados):** **Preto Puro (`#000000`)**
  * O projetor desliga a emissão de luz dentro dos quadrados, gerando "ilhas escuras" onde o feixe do laser vermelho atinge a parede com contraste absoluto.
* **Ao acertar o tiro:** O quadrado congela, vira **Verde Vivo (`#00ff33`)** e aguarda **1 segundo** antes de desaparecer.

---

## 2. Compensações Algorítmicas no Rastreador (Python)
1. **Precisão Sub-pixel (Centro de Massa Ponderado):**
   * Em vez de aproximar a coordenada do laser para números inteiros na imagem da câmera, o algoritmo agora calcula o baricentro ponderado pelas intensidades de luz em ponto flutuante ($X_{\text{sub}}, Y_{\text{sub}}$).
   * A matriz de perspectiva converte essa fração diretamente para frações de pixel na tela do jogo ($1920 \times 1080$).
2. **Sensibilidade Ajustada para Feixe Pequeno:**
   * Área mínima de detecção ajustada para **1 pixel** (o feixe fica compacto com a câmera distante).
   * Limiar de corte dinâmico ajustado para captar feixes com luminosidade relativa menor sem gerar falsos positivos.
3. **Hitbox com Tolerância Ampliada:**
   * O raio de colisão dos quadrados no Godot foi ampliado para **105 px**, compensando pequenos desvios angulares da projeção.
