import cv2
import time

def main():
    import sys
    sys.path.insert(0, r"D:\projetos\Engine_BangBang\tracker")
    from laser_tracker import find_xwf_camera_index
    camera_index, cap = find_xwf_camera_index(2, 1920, 1080)
    
    if not cap.isOpened():
        print(f"Erro: Não foi possível abrir a câmera no índice {camera_index}.")
        return

    actual_w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
    actual_h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    print(f"Câmera XWF-1080P aberta: {actual_w}x{actual_h}")
    print("Pressione 'q' ou 'ESC' na janela da câmera para fechar.")

    window_name = "Camera XWF-1080P - Preview (Pressione 'q' para sair)"
    cv2.namedWindow(window_name, cv2.WINDOW_NORMAL)
    cv2.resizeWindow(window_name, 1280, 720)

    prev_time = time.time()
    fps = 0

    while True:
        ret, frame = cap.read()
        if not ret:
            print("Falha ao capturar quadro da câmera.")
            break

        # Cálculo de FPS real
        curr_time = time.time()
        fps = 0.9 * fps + 0.1 * (1.0 / (curr_time - prev_time + 1e-6))
        prev_time = curr_time

        # Exibe informações na tela
        info_text = f"XWF-1080P: {actual_w}x{actual_h} | FPS: {fps:.1f} | Sair: [Q]"
        cv2.putText(frame, info_text, (20, 50), cv2.FONT_HERSHEY_SIMPLEX, 1.0, (0, 255, 0), 2, cv2.LINE_AA)

        cv2.imshow(window_name, frame)

        key = cv2.waitKey(1) & 0xFF
        if key == ord('q') or key == 27:
            break

    cap.release()
    cv2.destroyAllWindows()
    print("Janela da câmera encerrada com sucesso.")

if __name__ == "__main__":
    main()
