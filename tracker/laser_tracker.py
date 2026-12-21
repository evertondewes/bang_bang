"""
BangBang Engine - Laser Tracker Universal com Autoteste Inicial Otimizado & Autofix
Suporte cross-platform: Windows 11 (DirectShow / VID_1BCF) e Linux (V4L2 30 FPS manual exp=330, gain=4, fallback auto).
Fluxo de Inicialização (< 2.5s):
1. [AUTOFIX PID & USB] Encerra instâncias órfãs anteriores e localiza a câmera:
   - Windows: diretamente a XWF-1080P (VID_1BCF) via COM DirectShow, sem acionar câmeras virtuais (Phone Link / OBS).
   - Linux: enumera `/sys/class/video4linux/video*` via V4L2, ignora IR/virtuais e prioriza XWF-1080P / USB externa.
2. [AUTOFIX NOISE FLOOR] Mede o piso de ruído térmico/ISO real do sensor CMOS dentro da máscara e calibra o detection_threshold ótimo (26..36).
3. [AUTOTESTE DE PROJEÇÃO & FORMAS] Lê a moldura ciano (`convexHull` / `merged_hull`, imune a frestas e luz lateral) e verifica as 3 formas
   geométricas projetadas pelo Godot (Quadrado Esquerdo, Triângulo Topo, Círculo Direito) no espaço 1920x1080.
   - Se a projeção não estiver visível na parede, envia SWAP_MONITOR para o Godot pular para a tela do projetor!
4. [AUTOTESTE DE FEEDBACK & TIRO SINTÉTICO] Solicita desligamento das formas internas para medir a latência real
   do Miracast/Projetor em ms, injeta um pulso sintético de laser vermelho sobre o frame real para validar o pipeline
   sub-pixel e envia SELFTEST_REPORT completo para o Godot liberar a partida!
"""

import cv2
import numpy as np
import json
import time
import socket
import os
import sys
import signal

TRACKER_DIR = os.path.dirname(os.path.abspath(__file__))
CONFIG_FILE = os.path.join(TRACKER_DIR, "calibration.json")
PID_FILE = os.path.join(TRACKER_DIR, "tracker.pid")
REPORT_FILE = os.path.join(TRACKER_DIR, "selftest_report.json")
DEBUG_SHOT_FILE = os.path.join(TRACKER_DIR, "last_shot_debug.jpg")
DEBUG_CALIB_FILE = os.path.join(TRACKER_DIR, "last_calib_debug.jpg")
DEBUG_CALIB_RAW_FILE = os.path.join(TRACKER_DIR, "last_calib_raw.jpg")
DEBUG_WARPED_SHAPES_FILE = os.path.join(TRACKER_DIR, "last_selftest_shapes_warped.jpg")

UDP_IP = "127.0.0.1"
UDP_PORT = 49555
CALIB_LISTEN_PORT = 49556

DEFAULT_VALID_CORNERS = [
    [745, 161],
    [1556, 137],
    [1607, 878],
    [740, 865]
]

# Posições esperadas das 3 formas geométricas de autoteste projetadas pelo BaseStage (em 1920x1080)
EXPECTED_TEST_SHAPES = [
    ("QUADRADO_ESQ", 520.0, 560.0),
    ("TRIANGULO_TOPO", 960.0, 320.0),
    ("CIRCULO_DIR", 1400.0, 560.0),
]


def cleanup_previous_instance():
    """[AUTOFIX 1] Garante que nenhum processo python antigo segure o driver USB da câmera."""
    my_pid = os.getpid()
    # 1. Envia QUIT via UDP caso uma instância esteja escutando
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.sendto(b"QUIT", (UDP_IP, CALIB_LISTEN_PORT))
        s.close()
    except Exception:
        pass

    # 2. Se existir PID salvo, encerra forçadamente no Windows se não for o próprio processo
    if os.path.exists(PID_FILE):
        try:
            with open(PID_FILE, "r", encoding="utf-8") as f:
                old_pid = int(f.read().strip())
            if old_pid > 0 and old_pid != my_pid:
                os.kill(old_pid, signal.SIGTERM)
                time.sleep(0.15)
        except Exception:
            pass

    try:
        with open(PID_FILE, "w", encoding="utf-8") as f:
            f.write(str(my_pid))
    except Exception:
        pass


def order_points(pts):
    rect = np.zeros((4, 2), dtype="float32")
    s = pts.sum(axis=1)
    rect[0] = pts[np.argmin(s)]      # Top-Left
    rect[2] = pts[np.argmax(s)]      # Bottom-Right
    diff = np.diff(pts, axis=1)
    rect[1] = pts[np.argmin(diff)]   # Top-Right
    rect[3] = pts[np.argmax(diff)]   # Bottom-Left
    return rect.astype(int).tolist()


def is_valid_screen_quad(corners, frame_w=1920, frame_h=1080):
    """Garante que o quadrilátero detectado é a tela projetada real (e não a parede inteira ou metade da tela)."""
    if not corners or len(corners) != 4:
        return False
    tl, tr, br, bl = corners
    top_w = tr[0] - tl[0]
    bot_w = br[0] - bl[0]
    left_h = bl[1] - tl[1]
    right_h = br[1] - tr[1]
    min_w = int(frame_w * 0.20)
    max_w = int(frame_w * 0.92)
    min_h = int(frame_h * 0.25)
    max_h = int(frame_h * 0.95)
    if not (min_w <= top_w <= max_w and min_w <= bot_w <= max_w):
        return False
    if not (min_h <= left_h <= max_h and min_h <= right_h <= max_h):
        return False
    if min(top_w, bot_w) / float(max(top_w, bot_w)) < 0.65:
        return False
    return True


def _configure_v4l2_exposure(cap):
    """Ajusta V4L2 para 30 FPS reais sem estourar o branco da projecao (exp=330, gain=4);
    reverte para auto se a camera ficar escura demais (<40)."""
    try:
        cap.set(cv2.CAP_PROP_AUTO_EXPOSURE, 1)  # V4L2 manual
        cap.set(cv2.CAP_PROP_EXPOSURE, 330)     # ~33ms -> mantem 30 FPS reais e parede sem clipping
        cap.set(cv2.CAP_PROP_GAIN, 4)
        for _ in range(5):
            cap.read()
        ret, f = cap.read()
        if not ret or f is None or int(f.max()) < 40:
            cap.set(cv2.CAP_PROP_GAIN, 0)
            cap.set(cv2.CAP_PROP_AUTO_EXPOSURE, 3)  # fallback auto
            for _ in range(5):
                cap.read()
    except Exception:
        pass


def _list_linux_v4l2_candidates(preferred_idx=0):
    """Lista dispositivos V4L2 fisicos (priorizando XWF-1080P / USB externa sobre camera integrada)."""
    import glob

    v4l_dirs = glob.glob("/sys/class/video4linux/video*")
    v4l_dirs.sort(key=lambda p: int(os.path.basename(p).replace("video", "")) if os.path.basename(p).replace("video", "").isdigit() else 999)

    xwf = []
    usb_ext = []
    integrated = []
    for d in v4l_dirs:
        base = os.path.basename(d)
        idx_str = base.replace("video", "")
        if not idx_str.isdigit():
            continue
        idx = int(idx_str)
        name = ""
        uevent = ""
        try:
            with open(os.path.join(d, "name"), "r", encoding="utf-8", errors="ignore") as f:
                name = f.read().strip()
        except Exception:
            pass
        try:
            with open(os.path.join(d, "device", "uevent"), "r", encoding="utf-8", errors="ignore") as f:
                uevent = f.read().lower()
        except Exception:
            pass

        lname = name.lower()
        if "ir camera" in lname or "virtual" in lname or "obs" in lname:
            continue
        if "xwf-1080p" in lname or "1bcf" in uevent:
            xwf.append((idx, name))
        elif "integrated" in lname or "hp hd camera" in lname or "laptop" in lname or "built-in" in lname:
            integrated.append((idx, name))
        else:
            usb_ext.append((idx, name))

    ordered = xwf + usb_ext + integrated
    if not ordered and preferred_idx is not None:
        ordered = [(preferred_idx, f"video{preferred_idx}")]
    return ordered


def _open_linux_v4l2_capture(idx, req_w=1920, req_h=1080):
    cap = cv2.VideoCapture(idx, cv2.CAP_V4L2)
    if not cap.isOpened():
        cap.release()
        return None
    cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, req_w)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, req_h)
    ret, frame = cap.read()
    if ret and frame is not None:
        return cap
    cap.release()
    return None


def _find_linux_v4l2_camera(preferred_idx=0, req_w=1920, req_h=1080):
    """Localiza a primeira camera V4L2 valida no Linux."""
    for idx, name in _list_linux_v4l2_candidates(preferred_idx):
        cap = _open_linux_v4l2_capture(idx, req_w, req_h)
        if cap is not None:
            w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
            h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
            print(f"[AUTOFIX CAMERA V4L2] '{name}' aberta no /dev/video{idx} ({w}x{h})")
            return idx, cap
    return preferred_idx, None


def find_xwf_camera_index(preferred_idx=2, req_w=1920, req_h=1080):
    """[AUTOFIX 2] Localiza e abre a camera XWF-1080P (DirectShow no Windows, V4L2 no Linux)."""
    if not sys.platform.startswith("win"):
        return _find_linux_v4l2_camera(preferred_idx, req_w, req_h)

    from dshow_devices import resolve_xwf_dshow_index
    exact_idx, exact_name, all_devs = resolve_xwf_dshow_index("XWF-1080P", "vid_1bcf")
    if exact_idx is not None:
        cap = cv2.VideoCapture(exact_idx, cv2.CAP_DSHOW)
        if cap.isOpened():
            cap.set(cv2.CAP_PROP_FRAME_WIDTH, req_w)
            cap.set(cv2.CAP_PROP_FRAME_HEIGHT, req_h)
            w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
            h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
            print(f"[AUTOFIX CAMERA] '{exact_name}' aberta diretamente por hardware ID no indice {exact_idx} ({w}x{h}) — ignorando {len(all_devs)-1} outras cameras.")
            return exact_idx, cap
        cap.release()

    # Fallback seguro: testa apenas dispositivos USB físicos (ignora Virtual Camera / Phone Link / OBS)
    usb_indices = [
        i for (i, name, path) in all_devs
        if "virtual" not in name.lower() and "phone" not in name.lower() and "swd#vcam" not in path.lower()
    ]
    if not usb_indices:
        usb_indices = [preferred_idx]

    for idx in usb_indices:
        cap = cv2.VideoCapture(idx, cv2.CAP_DSHOW)
        if not cap.isOpened():
            cap.release()
            continue
        cap.set(cv2.CAP_PROP_FRAME_WIDTH, req_w)
        cap.set(cv2.CAP_PROP_FRAME_HEIGHT, req_h)
        w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
        h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
        ret, frame = cap.read()
        if ret and frame is not None and w >= 1920 and h >= 1080:
            print(f"[AUTOFIX CAMERA] Camera USB 1080p aberta no indice {idx} ({w}x{h})")
            return idx, cap
        cap.release()

    return preferred_idx, None


class LaserTracker:
    def __init__(self, config_path=CONFIG_FILE):
        cleanup_previous_instance()
        self.config_path = config_path
        self.load_config()
        self.matrix = None
        self.inv_matrix = None
        self.screen_poly = None
        self.mask = None
        self.update_matrix()
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self._recent_impacts = []
        self.noise_floor_p999 = 12.0
        self.noise_max_observed = 20.0
        self.adaptive_threshold = 28

        self.cmd_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.cmd_sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            self.cmd_sock.bind((UDP_IP, CALIB_LISTEN_PORT))
            self.cmd_sock.setblocking(False)
        except Exception as e:
            print("Aviso ao abrir porta UDP de controle:", e)

    def load_config(self):
        default_config = {
            "camera_index": 2,
            "camera_width": 1920,
            "camera_height": 1080,
            "screen_width": 1920,
            "screen_height": 1080,
            "quad_corners": DEFAULT_VALID_CORNERS,
            "detection_threshold": 28,
            "min_spot_area": 1,
            "max_spot_area": 350,
            "cooldown_ms": 170
        }
        if os.path.exists(self.config_path):
            with open(self.config_path, "r", encoding="utf-8") as f:
                self.config = json.load(f)
            if not is_valid_screen_quad(self.config.get("quad_corners"), self.config.get("camera_width", 1920), self.config.get("camera_height", 1080)):
                print("[AUTOFIX CONFIG] Substituindo quad_corners invalido pelos cantos reais da parede.")
                self.config["quad_corners"] = DEFAULT_VALID_CORNERS
                self.save_config()
        else:
            self.config = default_config
            self.save_config()

    def save_config(self):
        with open(self.config_path, "w", encoding="utf-8") as f:
            json.dump(self.config, f, indent=2)

    def update_matrix(self):
        src = np.array(self.config["quad_corners"], dtype=np.float32)
        self.screen_poly = np.array(self.config["quad_corners"], dtype=np.int32)
        dst = np.array([
            [0, 0],
            [self.config["screen_width"], 0],
            [self.config["screen_width"], self.config["screen_height"]],
            [0, self.config["screen_height"]]
        ], dtype=np.float32)
        self.matrix = cv2.getPerspectiveTransform(src, dst)
        self.inv_matrix = cv2.getPerspectiveTransform(dst, src)
        self.mask = np.zeros((self.config["camera_height"], self.config["camera_width"]), dtype=np.uint8)
        cv2.fillPoly(self.mask, [self.screen_poly], 255)
        # Margem de 6px na mascara para nao cortar tiros colados nas bordas (ex.: alvos proximos as bordas).
        # O clamp de map_to_screen() mantem a coordenada dentro de [0..screen_width-1, 0..screen_height-1].
        self.mask = cv2.dilate(self.mask, np.ones((13, 13), np.uint8), iterations=1)

    def send_udp(self, text):
        try:
            self.sock.sendto(text.encode("utf-8"), (UDP_IP, UDP_PORT))
        except Exception:
            pass

    def send_laser_shot(self, sx, sy):
        self.send_udp(f"{sx:.1f},{sy:.1f}")

    def map_to_screen(self, cam_x, cam_y):
        pt = np.array([[[float(cam_x), float(cam_y)]]], dtype=np.float32)
        warped = cv2.perspectiveTransform(pt, self.matrix)
        sx = float(warped[0][0][0])
        sy = float(warped[0][0][1])
        sx = max(0.0, min(float(self.config["screen_width"] - 1), sx))
        sy = max(0.0, min(float(self.config["screen_height"] - 1), sy))
        return sx, sy

    def map_screen_to_camera(self, sx, sy):
        pt = np.array([[[float(sx), float(sy)]]], dtype=np.float32)
        cam_pt = cv2.perspectiveTransform(pt, self.inv_matrix)
        return float(cam_pt[0][0][0]), float(cam_pt[0][0][1])

    def compute_pure_red(self, frame):
        """Extrai canais suavizados levemente (3x3) para esmagar granulação ISO de 1 pixel sem apagar o laser."""
        b, g, r = cv2.split(frame)
        # Suavização leve 3x3 reduz o ruído térmico ISO pela metade preservando o pico do laser
        r_clean = cv2.GaussianBlur(r, (3, 3), 0.6)
        g_clean = cv2.GaussianBlur(g, (3, 3), 0.6)
        b_clean = cv2.GaussianBlur(b, (3, 3), 0.6)
        bg_ref = cv2.max(g_clean, cv2.multiply(b_clean, 0.5))
        pure_red = cv2.subtract(r_clean, bg_ref)
        return r, r_clean, g_clean, pure_red

    def compute_pair_delta(self, prev_r_clean, prev_g_clean, prev_pure_red, r_clean, g_clean, pure_red):
        """Calcula o pulso temporal do laser 650nm combinando o excesso vermelho puro com o salto seletivo R-G
        (nos pixels onde R superou G), garantindo sensibilidade máxima tanto no escuro quanto sobre vídeo FMV claro!"""
        red_excess_delta = cv2.subtract(pure_red, prev_pure_red)
        raw_r_delta = cv2.subtract(r_clean, prev_r_clean)
        raw_g_delta = cv2.subtract(g_clean, prev_g_clean)
        selective_red_jump = cv2.subtract(raw_r_delta, raw_g_delta)
        # Só habilita o salto seletivo onde o pixel atingiu dominância real de vermelho (impossível no vídeo FMV R<=G)
        red_dom_mask = ((pure_red >= 12) | ((r_clean >= 240) & (pure_red >= 8))).astype(np.uint8) * 255
        gated_jump = cv2.bitwise_and(selective_red_jump, red_dom_mask)
        return cv2.max(red_excess_delta, cv2.max(gated_jump, cv2.min(raw_r_delta, pure_red)))

    def measure_and_autofix_noise_floor(self, cap, num_pairs=6):
        """[AUTOFIX 3] Mede o ruído quadro-a-quadro real da câmera e ajusta o threshold acima do piso térmico."""
        p999_list = []
        max_list = []
        ret, prev_f = cap.read()
        if not ret or prev_f is None:
            return
        _, prev_rc, prev_gc, prev_pr = self.compute_pure_red(prev_f)

        for _ in range(num_pairs):
            ret, cur_f = cap.read()
            if not ret or cur_f is None:
                continue
            _, cur_rc, cur_gc, cur_pr = self.compute_pure_red(cur_f)
            delta = self.compute_pair_delta(prev_rc, prev_gc, prev_pr, cur_rc, cur_gc, cur_pr)
            if self.mask is not None and self.mask.shape == delta.shape:
                delta = cv2.bitwise_and(delta, self.mask)
            p999_list.append(float(np.percentile(delta, 99.98)))
            max_list.append(float(delta.max()))
            prev_rc, prev_gc, prev_pr = cur_rc, cur_gc, cur_pr

        if max_list:
            self.noise_floor_p999 = float(np.median(p999_list))
            # Usa mediana dos picos para que um único frame de ajuste de exposição (ex.: PicoRuido=94)
            # não trave o adaptive_threshold no teto e cegue alvos claros/brancos.
            self.noise_max_observed = float(np.median(max_list))
            optimal_thresh = int(max(26.0, min(36.0, max(self.noise_floor_p999 + 12.0, self.noise_max_observed + 8.0))))
            self.adaptive_threshold = optimal_thresh
            self.config["detection_threshold"] = optimal_thresh
            self.save_config()
            print(f"[AUTOFIX NOISE] P99.98={self.noise_floor_p999:.1f} | MedianaPico={self.noise_max_observed:.1f} -> Threshold calibrado={optimal_thresh}")

    def detect_frame_and_shapes(self, frame):
        """
        Detecta os 4 cantos da moldura ciano usando o MAIOR CONTORNO CONECTADO (imune a ruído da parede)
        e lê as 3 formas geométricas internas projetadas pelo Godot para validar alinhamento real!
        """
        try:
            cv2.imwrite(DEBUG_CALIB_RAW_FILE, frame)
        except Exception:
            pass

        b, g, r = cv2.split(frame)
        cyan_sig = cv2.subtract(cv2.max(b, g), cv2.multiply(r, 0.5))
        wall_bg = cv2.blur(cyan_sig, (91, 91))
        highpass = cv2.subtract(cyan_sig, wall_bg)
        blur = cv2.GaussianBlur(highpass, (5, 5), 0)

        peak_val = float(blur.max())
        if peak_val < 26.0:
            return False, 0, 999.0, peak_val

        dyn_thresh = max(18, int(peak_val * 0.25))
        _, binary = cv2.threshold(blur, dyn_thresh, 255, cv2.THRESH_BINARY)
        # Fecha quebras da moldura fina causadas por exposição baixa/vinheta, para que
        # ela volte a ser um contorno fechado único em vez de vários segmentos soltos.
        binary = cv2.morphologyEx(binary, cv2.MORPH_CLOSE, np.ones((15, 15), np.uint8), iterations=2)

        contours, _ = cv2.findContours(binary, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        if not contours:
            return False, 0, 999.0, peak_val

        # Ordena pela area do convexHull: se a moldura ciano tiver pequena abertura lateral,
        # contourArea() mede so a espessura da linha (~9000px), enquanto o hull tem a area real da tela!
        contours = sorted(contours, key=lambda c: cv2.contourArea(cv2.convexHull(c)), reverse=True)
        detected_corners = None

        frame_area = float(frame.shape[0] * frame.shape[1])
        min_area = frame_area * 0.04
        max_area = frame_area * 0.85

        candidate_hulls = []
        for c in contours[:5]:
            hull = cv2.convexHull(c)
            h_area = cv2.contourArea(hull)
            if min_area <= h_area <= max_area:
                candidate_hulls.append(hull)

        # Sempre inclui o hull combinado dos contornos principais como candidato adicional:
        # se uma fenda >= 30px partiu a moldura em 2 metades, cada metade pode falhar ou
        # dar 0 formas, enquanto o hull combinado recupera os 4 cantos exatos!
        # Também testa prefixos [:k] (k=2..4) para ignorar frestas claras distantes na parede/porta.
        sig_contours = [c for c in contours[:12] if cv2.contourArea(c) >= 120]
        if len(sig_contours) >= 2:
            merged_hull = cv2.convexHull(np.vstack(sig_contours))
            m_area = cv2.contourArea(merged_hull)
            if min_area <= m_area <= max_area:
                candidate_hulls.append(merged_hull)
            for k in (2, 3, 4):
                if len(sig_contours) > k:
                    sub_hull = cv2.convexHull(np.vstack(sig_contours[:k]))
                    sub_area = cv2.contourArea(sub_hull)
                    if min_area <= sub_area <= max_area:
                        candidate_hulls.append(sub_hull)

        candidate_quads = []
        for hull in candidate_hulls:
            for eps in [0.015, 0.02, 0.03, 0.04, 0.05]:
                approx = cv2.approxPolyDP(hull, eps * cv2.arcLength(hull, True), True)
                if len(approx) == 4:
                    cand = order_points(approx.reshape(4, 2))
                    if is_valid_screen_quad(cand, frame.shape[1], frame.shape[0]):
                        if cand not in candidate_quads:
                            candidate_quads.append(cand)
                        break

        if not candidate_quads:
            return False, 0, 999.0, peak_val

        def _eval_quad(quad):
            src_q = np.array(quad, dtype=np.float32)
            dst_q = np.array([[0, 0], [1920, 0], [1920, 1080], [0, 1080]], dtype=np.float32)
            mat_q = cv2.getPerspectiveTransform(src_q, dst_q)
            w_img = cv2.warpPerspective(frame, mat_q, (1920, 1080))
            wb, wg, wr = cv2.split(w_img)
            w_sig = cv2.subtract(cv2.max(wb, wg), cv2.multiply(wr, 0.5))
            # Kernel 241x241 (> 170px do quadrado esquerdo) evita esvaziar o centro da forma
            w_bg = cv2.blur(w_sig, (241, 241))
            w_hp = cv2.subtract(w_sig, w_bg)
            w_thresh_val = max(18, int(float(w_hp[175:905, 175:1745].max()) * 0.42))
            _, w_bin = cv2.threshold(w_hp, w_thresh_val, 255, cv2.THRESH_BINARY)
            inner_mask = np.zeros_like(w_bin)
            inner_mask[175:1080 - 175, 175:1920 - 175] = 255
            shapes_bin = cv2.bitwise_and(w_bin, inner_mask)
            s_contours, _ = cv2.findContours(shapes_bin, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
            centers = []
            for sc in s_contours:
                a = cv2.contourArea(sc)
                if 2200 <= a <= 85000:
                    mm = cv2.moments(sc)
                    if mm["m00"] > 0:
                        cx = mm["m10"] / mm["m00"]
                        cy = mm["m01"] / mm["m00"]
                        centers.append((cx, cy))
                        cv2.drawContours(w_img, [sc], -1, (0, 255, 0), 3)
                        cv2.circle(w_img, (int(cx), int(cy)), 8, (0, 255, 255), -1)
            m_shapes = 0
            errs = []
            for _name, ex, ey in EXPECTED_TEST_SHAPES:
                best_d = 9999.0
                for (fx, fy) in centers:
                    d = float(np.hypot(fx - ex, fy - ey))
                    if d < best_d:
                        best_d = d
                if best_d <= 85.0:
                    m_shapes += 1
                    errs.append(best_d)
                    cv2.circle(w_img, (int(ex), int(ey)), 14, (255, 100, 0), 2)
            a_err = float(np.mean(errs)) if errs else 999.0
            return m_shapes, a_err, w_img

        best_quad = None
        best_res = None
        for q in candidate_quads:
            ms, ae, wi = _eval_quad(q)
            if best_res is None or (ms, -ae) > (best_res[0], -best_res[1]):
                best_quad = q
                best_res = (ms, ae, wi)
            if ms == 3 and ae <= 15.0:
                break

        detected_corners = best_quad
        matched_shapes, avg_err, warped = best_res

        # Atualiza matriz de perspectiva e resolucao real da camera com os 4 cantos cravados
        self.config["camera_width"] = int(frame.shape[1])
        self.config["camera_height"] = int(frame.shape[0])
        self.config["quad_corners"] = detected_corners
        self.save_config()
        self.update_matrix()

        try:
            dbg = frame.copy()
            poly = np.array(detected_corners, np.int32).reshape((-1, 1, 2))
            cv2.polylines(dbg, [poly], True, (0, 255, 0), 3)
            cv2.imwrite(DEBUG_CALIB_FILE, dbg)
        except Exception:
            pass

        try:
            cv2.imwrite(DEBUG_WARPED_SHAPES_FILE, warped)
        except Exception:
            pass

        return True, matched_shapes, avg_err, peak_val

    def detect_laser_in_pair(self, prev_r_clean, prev_g_clean, prev_pure_red, frame, current_time):
        """Executa o detector sub-pixel em um par de quadros e retorna (cx, cy, sx, sy, score) ou None."""
        raw_r, r_clean, g_clean, pure_red = self.compute_pure_red(frame)

        laser_delta = self.compute_pair_delta(prev_r_clean, prev_g_clean, prev_pure_red, r_clean, g_clean, pure_red)
        if self.mask is None or self.mask.shape != laser_delta.shape:
            self.config["camera_height"], self.config["camera_width"] = laser_delta.shape[:2]
            self.update_matrix()
        laser_delta = cv2.bitwise_and(laser_delta, self.mask)

        if self._recent_impacts:
            self._recent_impacts = [(ix, iy, exp) for (ix, iy, exp) in self._recent_impacts if exp > current_time]
            for (ix, iy, _) in self._recent_impacts:
                cv2.circle(laser_delta, (int(ix), int(iy)), 24, 0, -1)

        thresh_val = self.adaptive_threshold
        # Veto global amplo (3500 pixels) apenas contra clarões gigantes de luz na sala,
        # jamais bloqueando por granulação ISO do sensor!
        active_px = int(np.count_nonzero(laser_delta > thresh_val))
        if active_px == 0 or active_px > 3500:
            return None, r_clean, g_clean, pure_red

        _, thresh = cv2.threshold(laser_delta, thresh_val, 255, cv2.THRESH_BINARY)
        kernel = np.ones((3, 3), np.uint8)
        thresh_grouped = cv2.dilate(thresh, kernel, iterations=1)

        contours, _ = cv2.findContours(thresh_grouped, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        best_sub_spot = None
        best_score = 0

        if len(contours) > 25:
            return None, r_clean, g_clean, pure_red

        for c in contours:
            x, y, w, h = cv2.boundingRect(c)
            if w > 34 or h > 34:
                continue

            ry0, ry1 = max(0, y - 2), min(raw_r.shape[0], y + h + 2)
            rx0, rx1 = max(0, x - 2), min(raw_r.shape[1], x + w + 2)

            patch_delta = laser_delta[ry0:ry1, rx0:rx1]
            peak_delta = int(patch_delta.max())
            if peak_delta < thresh_val:
                continue

            patch_raw_r = raw_r[ry0:ry1, rx0:rx1]
            patch_pure = pure_red[ry0:ry1, rx0:rx1]
            peak_r = int(patch_raw_r.max())
            peak_pure_red = int(patch_pure.max())

            aprox_cy = int(y + h / 2)
            aprox_cx = int(x + w / 2)
            by0, by1 = max(0, aprox_cy - 13), min(raw_r.shape[0], aprox_cy + 14)
            bx0, bx1 = max(0, aprox_cx - 13), min(raw_r.shape[1], aprox_cx + 14)
            local_bg_r = float(np.median(raw_r[by0:by1, bx0:bx1]))
            local_bg_pure = float(np.median(pure_red[by0:by1, bx0:bx1]))
            spatial_prominence = peak_r - local_bg_r
            pure_prominence = peak_pure_red - local_bg_pure

            is_bright_surface = (local_bg_r >= 200.0 and peak_r >= 245)
            normal_ok = (
                peak_pure_red >= 14
                and (pure_prominence >= 12 or peak_delta >= thresh_val + 8)
                and spatial_prominence >= 18
                and peak_r >= 44
            )
            bright_ok = (
                is_bright_surface
                and peak_pure_red >= 14
                and pure_prominence >= 12
                and spatial_prominence >= 10
                and peak_delta >= thresh_val
            )
            if normal_ok or bright_ok:
                score = int(peak_delta * 2 + peak_pure_red * 2 + max(0.0, spatial_prominence))
                if score > best_score:
                    best_score = score
                    weights = patch_delta.astype(np.float32)
                    weights = np.maximum(0.0, weights - (thresh_val * 0.5))
                    total_w = weights.sum()
                    if total_w > 0:
                        gy, gx = np.indices(weights.shape)
                        sub_x = rx0 + float((gx * weights).sum() / total_w)
                        sub_y = ry0 + float((gy * weights).sum() / total_w)
                    else:
                        sub_x = float(aprox_cx)
                        sub_y = float(aprox_cy)
                    best_sub_spot = (sub_x, sub_y)

        if best_sub_spot is not None:
            cx, cy = best_sub_spot
            sx, sy = self.map_to_screen(cx, cy)
            return (cx, cy, sx, sy, best_score), r_clean, g_clean, pure_red

        return None, r_clean, g_clean, pure_red

    def run_synthetic_laser_selftest(self, base_frame):
        """Injeta um feixe de laser vermelho 650nm realista no meio do frame real da câmera e mede o erro sub-pixel."""
        target_sx, target_sy = 960.0, 540.0
        cam_x, cam_y = self.map_screen_to_camera(target_sx, target_sy)
        icx, icy = int(round(cam_x)), int(round(cam_y))
        if not (10 <= icx < base_frame.shape[1] - 10 and 10 <= icy < base_frame.shape[0] - 10):
            return False, 999.0

        _, prev_r_clean, prev_g_clean, prev_pr = self.compute_pure_red(base_frame)
        synth_frame = base_frame.copy()
        # Simula ponto de laser distante (núcleo 3x3 vermelho brilhante R=240, G=35, B=35)
        cv2.circle(synth_frame, (icx, icy), 2, (35, 35, 240), -1)

        res, _, _, _ = self.detect_laser_in_pair(prev_r_clean, prev_g_clean, prev_pr, synth_frame, time.time())
        if res is None:
            return False, 999.0
        _, _, det_sx, det_sy, _ = res
        err_px = float(np.hypot(det_sx - target_sx, det_sy - target_sy))
        return err_px <= 15.0, err_px

    def execute_startup_selftest(self, cap):
        """
        Orquestra o Autoteste Inicial + Autofix em malha fechada com o Godot:
        1. Estabiliza CMOS e calibra piso de ruído.
        2. Procura Moldura + 3 Formas na parede (se não achar, envia SWAP_MONITOR para o Godot trocar de tela!).
        3. Pede HIDE_SHAPES para medir o tempo de resposta (feedback) real do Miracast em ms.
        4. Valida tiro sintético sub-pixel e salva relatório JSON + envia SELFTEST_OK ao Godot.
        """
        t_start = time.time()
        self.send_udp("STATUS:Estabilizando camera XWF-1080P e medindo piso de ruido...")

        frame = None
        # Espera até 4.5s pelo primeiro quadro iluminado do projetor (Miracast pode
        # demorar a acender a tela). Evita desistir e pedir SWAP_MONITOR no escuro.
        bright_deadline = time.time() + 4.5
        while time.time() < bright_deadline:
            ret, f = cap.read()
            if ret and f is not None:
                frame = f
                # Basta haver luz projetada (a moldura ciano tem picos > 45 em exp=330); o
                # fundo de calibração é preto, então exigir brilho médio nunca dava certo.
                if f.max() > 45:
                    break
            time.sleep(0.03)

        self.measure_and_autofix_noise_floor(cap, num_pairs=5)

        self.send_udp("STATUS:Lendo moldura e 3 formas geometricas na projecao...")
        calib_ok = False
        shapes_found = 0
        shape_err = 999.0
        swapped_monitor = False

        # Tenta ler moldura + formas (com Autofix de troca de monitor se o jogo abriu na tela errada)
        for attempt in range(12):
            ret, f = cap.read()
            if not ret or f is None:
                time.sleep(0.08)
                continue
            frame = f
            ok, n_shapes, s_err, peak = self.detect_frame_and_shapes(frame)
            if ok and n_shapes >= 2:
                calib_ok = True
                shapes_found = n_shapes
                shape_err = s_err
                break
            elif ok:
                calib_ok = True
                shapes_found = max(shapes_found, n_shapes)
                shape_err = min(shape_err, s_err)

            # Só pede troca após ~7 leituras (dá tempo ao Miracast acender).
            if attempt == 7 and not calib_ok and not swapped_monitor:
                print("[AUTOFIX DISPLAY] Padrao nao visto na parede! Solicitando SWAP_MONITOR ao Godot...")
                self.send_udp("SWAP_MONITOR")
                swapped_monitor = True
                time.sleep(0.55)
            else:
                time.sleep(0.10)

        # Fase 3: Medição de Feedback em malha fechada (pede ao Godot para apagar as 3 formas e mede a queda óptica)
        feedback_ms = -1
        if frame is not None:
            cx_top, cy_top = self.map_screen_to_camera(960, 320)
            fh, fw = frame.shape[:2]
            ix, iy = int(np.clip(cx_top, 30, max(31, fw - 30))), int(np.clip(cy_top, 30, max(31, fh - 30)))
            roi_before = float(frame[iy - 20:iy + 20, ix - 20:ix + 20].mean())

            self.send_udp("HIDE_SHAPES")
            t_hide = time.time()
            for _ in range(18):
                ret_h, f_h = cap.read()
                if ret_h and f_h is not None:
                    frame = f_h
                    roi_now = float(f_h[iy - 20:iy + 20, ix - 20:ix + 20].mean())
                    if roi_before - roi_now > 14.0:
                        feedback_ms = int((time.time() - t_hide) * 1000)
                        break
                time.sleep(0.025)

        # Fase 4: Teste sintético de disparo laser sub-pixel
        synth_ok, synth_err = (False, 999.0)
        if frame is not None:
            synth_ok, synth_err = self.run_synthetic_laser_selftest(frame)
            if not synth_ok and self.adaptive_threshold > 22:
                self.adaptive_threshold = 22
                self.config["detection_threshold"] = 22
                self.save_config()
                synth_ok, synth_err = self.run_synthetic_laser_selftest(frame)

        elapsed_ms = int((time.time() - t_start) * 1000)
        latency_to_use = feedback_ms if 40 <= feedback_ms <= 600 else 350

        report = {
            "timestamp": time.strftime("%Y-%m-%d %H:%M:%S"),
            "camera_index": self.config["camera_index"],
            "quad_corners": self.config["quad_corners"],
            "projection_frame_detected": calib_ok,
            "shapes_detected_count": shapes_found,
            "shapes_alignment_error_px": round(shape_err, 1),
            "feedback_latency_ms": feedback_ms,
            "recommended_history_window_ms": latency_to_use,
            "noise_floor_p999": round(self.noise_floor_p999, 1),
            "noise_peak": round(self.noise_max_observed, 1),
            "autofix_threshold": self.adaptive_threshold,
            "autofix_swapped_monitor": swapped_monitor,
            "synthetic_laser_ok": synth_ok,
            "synthetic_laser_error_px": round(synth_err, 2),
            "selftest_duration_ms": elapsed_ms
        }
        try:
            with open(REPORT_FILE, "w", encoding="utf-8") as f:
                json.dump(report, f, indent=2, ensure_ascii=False)
        except Exception:
            pass

        summary = (
            f"SELFTEST_OK|cam={self.config['camera_index']}"
            f"|calib={'OK' if calib_ok else 'CACHE'}"
            f"|shapes={shapes_found}/3"
            f"|lat={latency_to_use}ms"
            f"|thr={self.adaptive_threshold}"
            f"|laser={'OK' if synth_ok else 'WARN'}"
        )
        print("[AUTOTESTE CONCLUIDO]", summary)
        self.send_udp(summary)
        self.send_udp("CALIBRATED")

    def auto_discover_linux_camera(self, req_w=1920, req_h=1080):
        """Testa todas as cameras fisicas disponiveis e escolhe a que enxerga os 3 alvos ciano do autoteste."""
        candidates = _list_linux_v4l2_candidates(self.config.get("camera_index", 0))
        opened = []
        for idx, name in candidates:
            cap = _open_linux_v4l2_capture(idx, req_w, req_h)
            if cap is not None:
                _configure_v4l2_exposure(cap)
                opened.append((idx, name, cap))

        if not opened:
            return self.config.get("camera_index", 0), None
        if len(opened) == 1:
            idx, name, cap = opened[0]
            print(f"[AUTOFIX CAMERA V4L2] Unica camera disponivel: '{name}' (/dev/video{idx})")
            return idx, cap

        self.send_udp("STATUS:Auto-descoberta: testando cameras disponiveis...")
        best_score = None
        best_entry = opened[0]
        for idx, name, cap in opened:
            cam_score = (0, 0, -999.0)
            for _ in range(4):
                ret, frame = cap.read()
                if not ret or frame is None:
                    time.sleep(0.03)
                    continue
                ok, n_shapes, s_err, _ = self.detect_frame_and_shapes(frame)
                cand_score = (1 if ok else 0, n_shapes, -s_err)
                if cand_score > cam_score:
                    cam_score = cand_score
                if ok and n_shapes >= 2:
                    break
            print(f"[AUTO-DESCOBERTA] /dev/video{idx} ('{name}'): quad={cam_score[0]} formas={cam_score[1]}/3")
            if best_score is None or cam_score > best_score:
                best_score = cam_score
                best_entry = (idx, name, cap)

        chosen_idx, chosen_name, chosen_cap = best_entry
        for idx, _, cap in opened:
            if idx != chosen_idx:
                cap.release()
        print(f"[AUTO-DESCOBERTA] Camera selecionada: '{chosen_name}' (/dev/video{chosen_idx})")
        return chosen_idx, chosen_cap

    def run(self, show_debug=False):
        pref_idx = self.config.get("camera_index", 2)
        if not sys.platform.startswith("win"):
            cam_idx, cap = self.auto_discover_linux_camera(self.config["camera_width"], self.config["camera_height"])
        else:
            cam_idx, cap = find_xwf_camera_index(pref_idx, self.config["camera_width"], self.config["camera_height"])
        if cap is None or not cap.isOpened():
            print("Erro critico: Nao foi possivel localizar ou abrir nenhuma camera.")
            self.send_udp("STATUS:ERRO - Nenhuma camera encontrada!")
            self.send_udp("NO_CAMERA")
            return

        actual_w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
        actual_h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
        old_w = int(self.config.get("camera_width", actual_w))
        old_h = int(self.config.get("camera_height", actual_h))
        if actual_w > 0 and actual_h > 0 and (actual_w != old_w or actual_h != old_h):
            sx_scale = actual_w / float(old_w)
            sy_scale = actual_h / float(old_h)
            self.config["quad_corners"] = [
                [int(round(pt[0] * sx_scale)), int(round(pt[1] * sy_scale))]
                for pt in self.config["quad_corners"]
            ]
            self.config["camera_width"] = actual_w
            self.config["camera_height"] = actual_h
            self.update_matrix()
            self.save_config()

        if cam_idx != self.config.get("camera_index"):
            self.config["camera_index"] = cam_idx
            self.save_config()

        if sys.platform.startswith("win"):
            try:
                cap.set(cv2.CAP_PROP_EXPOSURE, -4)
            except Exception:
                pass

        self.adaptive_threshold = max(26, int(self.config.get("detection_threshold", 28)))
        print("=== BangBang Engine Laser Tracker + Autoteste Inicial ===")

        # Executa o Autoteste Inicial Otimizado + Autofix
        self.execute_startup_selftest(cap)

        prev_r_clean = None
        prev_g_clean = None
        prev_pure_red = None
        last_shot_time = 0.0
        last_heartbeat = time.time()
        cooldown = self.config.get("cooldown_ms", 170) / 1000.0
        ignore_until = time.time() + 0.45

        window_name = "BangBang Laser Tracker - Debug"
        if show_debug:
            cv2.namedWindow(window_name, cv2.WINDOW_NORMAL)
            cv2.resizeWindow(window_name, 960, 540)

        while True:
            now_cmd = time.time()
            try:
                while True:
                    data, _ = self.cmd_sock.recvfrom(128)
                    cmd = data.decode("utf-8").strip()
                    last_heartbeat = now_cmd
                    if cmd == "QUIT":
                        print("Encerrando Laser Tracker via comando UDP...")
                        cap.release()
                        if show_debug:
                            cv2.destroyAllWindows()
                        return
                    elif cmd == "PING":
                        pass
                    elif cmd == "CALIBRATE" or cmd == "SELFTEST":
                        self.execute_startup_selftest(cap)
                        ignore_until = time.time() + 0.5
                        prev_r_clean = None
                        prev_g_clean = None
                        prev_pure_red = None
            except BlockingIOError:
                pass
            except Exception:
                pass

            # Watchdog: se o Godot fechou abruptamente (sem enviar PING por >12s no modo background), libera a câmera!
            if not show_debug and (now_cmd - last_heartbeat) > 12.0:
                print("[WATCHDOG] Jogo encerrado (sem heartbeat por 12s). Liberando camera XWF-1080P.")
                break

            ret, frame = cap.read()
            if not ret or frame is None:
                break

            current_time = time.time()
            detected_shot = None

            if prev_r_clean is not None and prev_g_clean is not None and prev_pure_red is not None and current_time >= ignore_until:
                res, r_clean, g_clean, pure_red = self.detect_laser_in_pair(prev_r_clean, prev_g_clean, prev_pure_red, frame, current_time)
                if res is not None and (current_time - last_shot_time) > cooldown:
                    cx, cy, sx, sy, best_score = res
                    last_shot_time = current_time
                    detected_shot = (cx, cy, sx, sy)
                    print(f"[LASER!] Cam({cx:.1f}, {cy:.1f}) -> Jogo({sx:.1f}, {sy:.1f}) | Score={best_score}")
                    self.send_laser_shot(sx, sy)
                    self._recent_impacts.append((cx, cy, current_time + 0.55))

                    try:
                        dbg = frame.copy()
                        pts = self.screen_poly.reshape((-1, 1, 2))
                        cv2.polylines(dbg, [pts], True, (0, 255, 255), 2)
                        cv2.circle(dbg, (int(cx), int(cy)), 22, (0, 255, 0), 2)
                        cv2.drawMarker(dbg, (int(cx), int(cy)), (0, 255, 255), cv2.MARKER_CROSS, 30, 2)
                        cv2.putText(dbg, f"Cam({cx:.0f},{cy:.0f}) -> Tela({sx:.0f},{sy:.0f})",
                                    (max(10, int(cx) - 120), max(30, int(cy) - 30)),
                                    cv2.FONT_HERSHEY_SIMPLEX, 0.7, (0, 255, 0), 2)
                        cv2.imwrite(DEBUG_SHOT_FILE, dbg)
                    except Exception:
                        pass
            else:
                _, r_clean, g_clean, pure_red = self.compute_pure_red(frame)

            prev_r_clean = r_clean
            prev_g_clean = g_clean
            prev_pure_red = pure_red

            if show_debug:
                pts = self.screen_poly.reshape((-1, 1, 2))
                cv2.polylines(frame, [pts], True, (0, 255, 255), 2)
                if detected_shot:
                    cx, cy, sx, sy = detected_shot
                    cv2.circle(frame, (int(cx), int(cy)), 20, (0, 255, 0), 2)
                    cv2.putText(frame, f"LASER: {sx:.0f},{sy:.0f}", (int(cx) + 25, int(cy)),
                                cv2.FONT_HERSHEY_SIMPLEX, 0.8, (0, 255, 0), 2)
                cv2.imshow(window_name, frame)
                key = cv2.waitKey(1) & 0xFF
                if key == ord('q') or key == 27:
                    break
            else:
                time.sleep(0.001)

        cap.release()
        if show_debug:
            cv2.destroyAllWindows()


if __name__ == "__main__":
    show_gui = "--gui" in sys.argv or "--debug" in sys.argv
    tracker = LaserTracker()
    tracker.run(show_debug=show_gui)
