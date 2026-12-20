"""
BangBang Engine - Assistente Visual de Calibração
Permite clicar nos 4 cantos da projeção na imagem da câmera para ajustar a perspectiva.
Ordem dos cliques:
1. Superior Esquerdo (Top-Left)
2. Superior Direito (Top-Right)
3. Inferior Direito (Bottom-Right)
4. Inferior Esquerdo (Bottom-Left)
"""

import cv2
import json
import os
import numpy as np

CONFIG_FILE = os.path.join(os.path.dirname(__file__), "calibration.json")

clicked_points = []

def mouse_callback(event, x, y, flags, param):
    global clicked_points
    if event == cv2.EVENT_LBUTTONDOWN:
        if len(clicked_points) < 4:
            clicked_points.append([x, y])
            print(f"Ponto {len(clicked_points)}/4 adicionado: ({x}, {y})")

def main():
    global clicked_points
    
    with open(CONFIG_FILE, "r", encoding="utf-8") as f:
        config = json.load(f)

    from laser_tracker import find_xwf_camera_index
    cam_idx, cap = find_xwf_camera_index(config.get("camera_index", 2), config.get("camera_width", 1920), config.get("camera_height", 1080))
    if cap is None or not cap.isOpened():
        print("Erro: Nao foi possivel abrir a camera para calibracao.")
        return
    config["camera_index"] = cam_idx

    window_name = "Calibracao dos 4 Cantos (Clique: TL, TR, BR, BL | 'R'=Reset | 'S'=Salvar)"
    cv2.namedWindow(window_name, cv2.WINDOW_NORMAL)
    cv2.resizeWindow(window_name, 1280, 720)
    cv2.setMouseCallback(window_name, mouse_callback)

    clicked_points = [list(pt) for pt in config.get("quad_corners", [])]

    while True:
        ret, frame = cap.read()
        if not ret:
            break

        # Desenha os pontos já selecionados
        labels = ["1. Superior-Esq", "2. Superior-Dir", "3. Inferior-Dir", "4. Inferior-Esq"]
        for i, pt in enumerate(clicked_points):
            cv2.circle(frame, (pt[0], pt[1]), 8, (0, 0, 255), -1)
            cv2.putText(frame, labels[i], (pt[0] + 10, pt[1] - 10),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.7, (0, 255, 255), 2)

        if len(clicked_points) == 4:
            pts = np.array(clicked_points, np.int32).reshape((-1, 1, 2))
            cv2.polylines(frame, [pts], True, (0, 255, 0), 2)
            cv2.putText(frame, "Pressione 'S' para SALVAR e sair | 'R' para REINICIAR",
                        (40, 60), cv2.FONT_HERSHEY_SIMPLEX, 1.0, (0, 255, 0), 2)
        else:
            cv2.putText(frame, f"Clique no: {labels[len(clicked_points)]}",
                        (40, 60), cv2.FONT_HERSHEY_SIMPLEX, 1.0, (0, 200, 255), 2)

        cv2.imshow(window_name, frame)
        key = cv2.waitKey(1) & 0xFF
        if key == ord('s') and len(clicked_points) == 4:
            config["quad_corners"] = clicked_points
            with open(CONFIG_FILE, "w", encoding="utf-8") as f:
                json.dump(config, f, indent=2)
            print("Calibração salva com sucesso em:", CONFIG_FILE)
            break
        elif key == ord('r'):
            clicked_points = []
            print("Pontos reiniciados. Clique novamente nos 4 cantos.")
        elif key == ord('q') or key == 27:
            print("Calibração cancelada sem salvar.")
            break

    cap.release()
    cv2.destroyAllWindows()

if __name__ == "__main__":
    main()
