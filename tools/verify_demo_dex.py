#!/usr/bin/env python3
"""Verifica el DEX demo incrustado en Sources/KitKatCore/DemoDex.swift.

Re-parsea el DEX desde cero: magic, checksum Adler32, firma SHA-1, tablas de
strings/tipos/métodos/clases y que existan MainActivity con onCreate/onClick.
Sale con código != 0 si algo no cuadra. Lo ejecuta CI antes de compilar.
"""
import base64
import hashlib
import re
import struct
import sys
import zlib
from pathlib import Path


def uleb(data, off):
    result = shift = 0
    while True:
        b = data[off]
        off += 1
        result |= (b & 0x7F) << shift
        if not b & 0x80:
            return result, off
        shift += 7


def main():
    swift = (Path(__file__).resolve().parent.parent
             / 'Sources' / 'KitKatCore' / 'DemoDex.swift').read_text()
    b64 = ''.join(re.findall(r'"([A-Za-z0-9+/=]{40,})"', swift))
    data = base64.b64decode(b64)
    errores = []

    if data[:8] != b'dex\n035\x00':
        errores.append(f'magic incorrecto: {data[:8]!r}')
    file_size, header_size = struct.unpack_from('<II', data, 32)
    if file_size != len(data):
        errores.append(f'file_size {file_size} != {len(data)}')
    if header_size != 0x70:
        errores.append(f'header_size {header_size:#x} != 0x70')
    checksum, = struct.unpack_from('<I', data, 8)
    if checksum != zlib.adler32(data[12:]) & 0xFFFFFFFF:
        errores.append('checksum Adler32 no coincide')
    if data[12:32] != hashlib.sha1(data[32:]).digest():
        errores.append('firma SHA-1 no coincide')

    def seccion(off):
        return struct.unpack_from('<II', data, off)

    n_strings, strings_off = seccion(56)
    n_types, types_off = seccion(64)
    _n_protos, _protos_off = seccion(72)
    _n_fields, _fields_off = seccion(80)
    n_methods, methods_off = seccion(88)
    n_classes, classes_off = seccion(96)

    strings = []
    for i in range(n_strings):
        off, = struct.unpack_from('<I', data, strings_off + 4 * i)
        _len, p = uleb(data, off)
        end = data.index(b'\x00', p)
        strings.append(data[p:end].decode('utf-8', 'replace'))
    if strings != sorted(strings):
        errores.append('string_ids no están ordenados')
    types = []
    for i in range(n_types):
        sidx, = struct.unpack_from('<I', data, types_off + 4 * i)
        types.append(strings[sidx])

    metodos = []
    for i in range(n_methods):
        class_idx, _proto_idx, name_idx = struct.unpack_from('<HHI', data, methods_off + 8 * i)
        metodos.append((types[class_idx], strings[name_idx]))

    clases = []
    for i in range(n_classes):
        class_idx, = struct.unpack_from('<I', data, classes_off + 32 * i)
        clases.append(types[class_idx])

    main_cls = 'Lcom/dreambyte/kitkatdemo/MainActivity;'
    if main_cls not in clases:
        errores.append(f'no está la clase {main_cls}: {clases}')
    for esperado in ('<init>', 'onCreate', 'onClick'):
        if (main_cls, esperado) not in metodos:
            errores.append(f'falta el método {esperado} en MainActivity')
    for texto in ('Hola desde Android 4.4.4', 'Contador (Dalvik)',
                  'Cámara del host', 'Micrófono del host'):
        if texto not in strings:
            errores.append(f'falta el string {texto!r}')

    if errores:
        for e in errores:
            print(f'ERROR: {e}', file=sys.stderr)
        return 1
    print(f'DEX demo OK: {len(data)} bytes, {n_strings} strings, '
          f'{n_types} tipos, {n_methods} métodos, {n_classes} clase(s)')
    return 0


if __name__ == '__main__':
    sys.exit(main())
