"""
Utilitário Win32/DirectShow para listar as câmeras exatamente na ordem de índice usada pelo OpenCV (cv2.CAP_DSHOW)
e retornar o índice exato da XWF-1080P pelo nome/VID_1BCF, sem jamais tocar na câmera virtual do celular (Phone Link)
ou na webcam interna do notebook!
"""

import ctypes
import uuid
from ctypes import POINTER, byref, c_void_p, c_ulong, c_long, c_wchar_p, Structure
from ctypes.wintypes import DWORD, WORD, BYTE, LPCOLESTR


class GUID(Structure):
    _fields_ = [("Data1", DWORD), ("Data2", WORD), ("Data3", WORD), ("Data4", BYTE * 8)]

    def __init__(self, guid_str: str):
        u = uuid.UUID(guid_str)
        b = u.bytes_le
        self.Data1 = int.from_bytes(b[0:4], "little")
        self.Data2 = int.from_bytes(b[4:6], "little")
        self.Data3 = int.from_bytes(b[6:8], "little")
        for i in range(8):
            self.Data4[i] = b[8 + i]


class VARIANT(Structure):
    _fields_ = [
        ("vt", WORD),
        ("r1", WORD),
        ("r2", WORD),
        ("r3", WORD),
        ("bstrVal", c_wchar_p),
        ("pad", c_void_p),
    ]


def list_dshow_video_devices():
    """Retorna lista [(index, friendly_name, device_path), ...] na ordem exata do cv2.VideoCapture(idx, cv2.CAP_DSHOW)."""
    devices = []
    ole32 = ctypes.windll.ole32
    oleaut32 = ctypes.windll.oleaut32
    ole32.CoInitialize(None)

    CLSID_SystemDeviceEnum = GUID("{62BE5D10-60EB-11d0-BD3B-00A0C911CE86}")
    IID_ICreateDevEnum = GUID("{29840822-5B84-11D0-BD3B-00A0C911CE86}")
    CLSID_VideoInputDeviceCategory = GUID("{860BB310-5D01-11d0-BD3B-00A0C911CE86}")
    IID_IPropertyBag = GUID("{55272A00-42CB-11CE-8135-00AA004BB851}")

    pDevEnum = c_void_p()
    if ole32.CoCreateInstance(byref(CLSID_SystemDeviceEnum), None, 1, byref(IID_ICreateDevEnum), byref(pDevEnum)) != 0 or not pDevEnum:
        return devices

    vt_devenum = ctypes.cast(ctypes.cast(pDevEnum, POINTER(c_void_p))[0], POINTER(c_void_p))
    CreateClassEnumerator = ctypes.WINFUNCTYPE(c_long, c_void_p, POINTER(GUID), POINTER(c_void_p), DWORD)(vt_devenum[3])
    pEnum = c_void_p()
    if CreateClassEnumerator(pDevEnum, byref(CLSID_VideoInputDeviceCategory), byref(pEnum), 0) != 0 or not pEnum:
        return devices

    vt_enum = ctypes.cast(ctypes.cast(pEnum, POINTER(c_void_p))[0], POINTER(c_void_p))
    Next = ctypes.WINFUNCTYPE(c_long, c_void_p, c_ulong, POINTER(c_void_p), POINTER(c_ulong))(vt_enum[3])

    idx = 0
    while True:
        pMoniker = c_void_p()
        fetched = c_ulong(0)
        if Next(pEnum, 1, byref(pMoniker), byref(fetched)) != 0 or fetched.value == 0:
            break
        vt_mon = ctypes.cast(ctypes.cast(pMoniker, POINTER(c_void_p))[0], POINTER(c_void_p))
        BindToStorage = ctypes.WINFUNCTYPE(c_long, c_void_p, c_void_p, c_void_p, POINTER(GUID), POINTER(c_void_p))(vt_mon[9])
        pPropBag = c_void_p()
        name = ""
        dev_path = ""
        if BindToStorage(pMoniker, None, None, byref(IID_IPropertyBag), byref(pPropBag)) == 0 and pPropBag:
            vt_bag = ctypes.cast(ctypes.cast(pPropBag, POINTER(c_void_p))[0], POINTER(c_void_p))
            Read = ctypes.WINFUNCTYPE(c_long, c_void_p, LPCOLESTR, POINTER(VARIANT), c_void_p)(vt_bag[3])
            v = VARIANT()
            if Read(pPropBag, "FriendlyName", byref(v), None) == 0 and v.bstrVal:
                name = str(v.bstrVal)
                oleaut32.VariantClear(byref(v))
            v2 = VARIANT()
            if Read(pPropBag, "DevicePath", byref(v2), None) == 0 and v2.bstrVal:
                dev_path = str(v2.bstrVal)
                oleaut32.VariantClear(byref(v2))
        devices.append((idx, name, dev_path))
        idx += 1

    return devices


def resolve_xwf_dshow_index(target_name="XWF-1080P", target_vid="vid_1bcf"):
    """Retorna o índice DirectShow exato da câmera USB XWF-1080P sem abrir nenhuma outra câmera (como a do celular)."""
    devs = list_dshow_video_devices()
    for idx, name, path in devs:
        if target_name.lower() in name.lower() or target_vid.lower() in path.lower():
            return idx, name, devs
    return None, None, devs


if __name__ == "__main__":
    idx, name, all_devs = resolve_xwf_dshow_index()
    for i, n, p in all_devs:
        print(f"Indice DirectShow {i}: '{n}' | {p[:65]}")
    print(f"=> XWF-1080P encontrada exatamente no indice: {idx} ('{name}')")
