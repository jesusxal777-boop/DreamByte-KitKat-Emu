#!/usr/bin/env python3
"""Genera el DEX demo de DreamByte-KitKat-Emu ensamblando bytecode Dalvik a mano.

La demo es una Activity de Android 4.4.4 (API 19) que construye su UI por código:
un título, un TextView de estado y tres botones (contador Dalvik, cámara del
host y micrófono del host). El DEX resultante se incrusta en base64 en
Sources/KitKatCore/DemoDex.swift. Sin JIT: el intérprete Swift lo ejecuta.
"""
import base64
import hashlib
import struct
import zlib
from pathlib import Path

# ---------------------------------------------------------------- ensamblador
class Asm:
    """Mini-ensamblador Dalvik con etiquetas. Cada instrucción = lista de u16."""

    def __init__(self, dex):
        self.dex = dex
        self.items = []          # (units, label_ref) label_ref=(pos_en_units, etiqueta)
        self.labels = {}
        self.size = 0

    def label(self, name):
        self.labels[name] = self.size
        return self

    def _emit(self, units, branch=None):
        # branch: (índice del unit a parchear, etiqueta, formato '8'|'16')
        self.items.append((list(units), branch, self.size))
        self.size += len(units)
        return self

    # formatos básicos
    def op10x(self, op): return self._emit([op])
    def op11n(self, op, a, b): return self._emit([op | (a << 8) | ((b & 0xF) << 12)])
    def op11x(self, op, a): return self._emit([op | (a << 8)])
    def op12x(self, op, a, b): return self._emit([op | (a << 8) | (b << 12)])
    def op21c(self, op, a, idx): return self._emit([op | (a << 8), idx])
    def op22c(self, op, a, b, idx): return self._emit([op | (a << 8) | (b << 12), idx])
    def op21s(self, op, a, v): return self._emit([op | (a << 8), v & 0xFFFF])
    def op31i(self, op, a, v): return self._emit([op | (a << 8), v & 0xFFFF, (v >> 16) & 0xFFFF])
    def op22b(self, op, a, b, v): return self._emit([op | (a << 8), b | ((v & 0xFF) << 8)])
    def op23x(self, op, a, b, c): return self._emit([op | (a << 8), b | (c << 8)])
    def branch21t(self, op, a, lbl): return self._emit([op | (a << 8), 0], (1, lbl, '16'))
    def branch22t(self, op, a, b, lbl): return self._emit([op | (a << 8) | (b << 12), 0], (1, lbl, '16'))
    def goto(self, lbl): return self._emit([0x28], (0, lbl, '8'))

    def invoke(self, op, method_idx, regs):
        assert len(regs) <= 5
        g = regs[4] if len(regs) == 5 else 0
        w0 = op | (len(regs) << 8) | (g << 12)
        r = list(regs) + [0] * (4 - min(len(regs), 4))
        w2 = r[0] | (r[1] << 4) | (r[2] << 8) | (r[3] << 12)
        return self._emit([w0, method_idx, w2])

    # mnemónicos usados por la demo
    def const4(self, a, v): return self.op11n(0x12, a, v)
    def const_string(self, a, s): return self.op21c(0x1A, a, self.dex.string(s))
    def new_instance(self, a, t): return self.op21c(0x22, a, self.dex.type(t))
    def move_result(self, a): return self.op11x(0x0A, a)
    def move_result_object(self, a): return self.op11x(0x0C, a)
    def return_void(self): return self.op10x(0x0E)
    def iget(self, a, b, cls, name, typ): return self.op22c(0x52, a, b, self.dex.field(cls, name, typ))
    def iget_object(self, a, b, cls, name, typ): return self.op22c(0x54, a, b, self.dex.field(cls, name, typ))
    def iget_boolean(self, a, b, cls, name, typ): return self.op22c(0x55, a, b, self.dex.field(cls, name, typ))
    def iput(self, a, b, cls, name, typ): return self.op22c(0x59, a, b, self.dex.field(cls, name, typ))
    def iput_object(self, a, b, cls, name, typ): return self.op22c(0x5B, a, b, self.dex.field(cls, name, typ))
    def iput_boolean(self, a, b, cls, name, typ): return self.op22c(0x5C, a, b, self.dex.field(cls, name, typ))

    def inv(self, kind, cls, name, proto, regs):
        op = {'virtual': 0x6E, 'super': 0x6F, 'direct': 0x70, 'static': 0x71, 'interface': 0x72}[kind]
        return self.invoke(op, self.dex.method(cls, name, proto), regs)

    def build(self):
        units = []
        for us, branch, start in self.items:
            us = list(us)
            if branch:
                idx, lbl, fmt = branch
                off = self.labels[lbl] - start
                if fmt == '8':
                    assert -128 <= off <= 127, f"goto fuera de rango: {off}"
                    us[idx] = (us[idx] & 0x00FF) | ((off & 0xFF) << 8)
                else:
                    us[idx] = off & 0xFFFF
            units.extend(us)
        return units


def uleb(v):
    out = bytearray()
    while True:
        b = v & 0x7F
        v >>= 7
        if v:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


# ---------------------------------------------------------------- constructor DEX
class DexBuilder:
    def __init__(self):
        self.strings = set()
        self.types = set()
        self.protos = set()    # (retorno, tupla params)
        self.fields = set()    # (clase, nombre, tipo)
        self.methods = set()   # (clase, nombre, retorno, tupla params)
        self.classes = []      # dicts

    # registro de referencias (devuelve placeholder; los índices se resuelven al final)
    def string(self, s): self.strings.add(s); return ('s', s)
    def type(self, t): self.types.add(t); self.strings.add(t); return ('t', t)
    def field(self, cls, name, typ):
        self.type(cls); self.type(typ); self.strings.add(name)
        self.fields.add((cls, name, typ)); return ('f', (cls, name, typ))
    def method(self, cls, name, proto):
        ret, params = parse_proto(proto)
        self.type(cls); self.type(ret)
        for p in params: self.type(p)
        self.strings.add(name); self.strings.add(shorty(ret, params))
        self.protos.add((ret, tuple(params)))
        self.methods.add((cls, name, ret, tuple(params)))
        return ('m', (cls, name, ret, tuple(params)))

    def add_class(self, name, superclass, interfaces, instance_fields, methods):
        """methods: lista de (nombre, proto, access_flags, registers, ins, outs, Asm|None)"""
        self.type(name)
        if superclass: self.type(superclass)
        for i in interfaces: self.type(i)
        for fname, ftyp in instance_fields:
            self.field(name, fname, ftyp)
        for mname, proto, _acc, _r, _i, _o, _asm in methods:
            self.method(name, mname, proto)
        self.classes.append(dict(name=name, superclass=superclass, interfaces=interfaces,
                                 fields=instance_fields, methods=methods))

    def build(self):
        # Ordenación exigida por el formato DEX
        strings = sorted(self.strings)  # orden por code units aprox. (suficiente aquí)
        sidx = {s: i for i, s in enumerate(strings)}
        types = sorted(self.types, key=lambda t: sidx[t])
        tidx = {t: i for i, t in enumerate(types)}
        protos = sorted(self.protos, key=lambda p: (tidx[p[0]], [tidx[x] for x in p[1]]))
        pidx = {p: i for i, p in enumerate(protos)}
        fields = sorted(self.fields, key=lambda f: (tidx[f[0]], sidx[f[1]], tidx[f[2]]))
        fidx = {f: i for i, f in enumerate(fields)}
        methods = sorted(self.methods,
                           key=lambda m: (tidx[m[0]], sidx[m[1]], pidx[(m[2], m[3])]))
        midx = {m: i for i, m in enumerate(methods)}

        def resolve(ref):
            kind, val = ref
            return {'s': sidx, 't': tidx, 'f': fidx, 'm': midx}[kind][val]

        header_size = 0x70
        # Secciones en orden: header, string_ids, type_ids, proto_ids, field_ids,
        # method_ids, class_defs, data (string_data, type_lists, code, class_data, map)
        off = header_size
        string_ids_off = off; off += 4 * len(strings)
        type_ids_off = off; off += 4 * len(types)
        proto_ids_off = off; off += 12 * len(protos)
        field_ids_off = off; off += 8 * len(fields)
        method_ids_off = off; off += 8 * len(methods)
        class_defs_off = off; off += 32 * len(self.classes)
        data_off = off

        data = bytearray()
        def data_pos(): return data_off + len(data)
        def align4():
            while (data_off + len(data)) % 4: data.append(0)

        # string_data
        string_data_offs = []
        for s in strings:
            string_data_offs.append(data_pos())
            enc = s.encode('utf-8').replace(b'\x00', b'\xc0\x80')
            data += uleb(len(s.encode('utf-16-le')) // 2) + enc + b'\x00'
        align4()
        # type_lists (interfaces y parámetros de protos)
        type_list_offs = {}
        def type_list(ts):
            if not ts: return 0
            key = tuple(ts)
            if key in type_list_offs: return type_list_offs[key]
            align4()
            o = data_pos()
            data.extend(struct.pack('<I', len(ts)))
            for t in ts: data.extend(struct.pack('<H', tidx[t]))
            if len(ts) % 2: data.extend(struct.pack('<H', 0))
            type_list_offs[key] = o
            return o
        proto_param_offs = {p: type_list(list(p[1])) for p in protos}
        iface_offs = [type_list(c['interfaces']) for c in self.classes]

        # code_items y class_data
        class_data_offs = []
        for c in self.classes:
            code_offs = {}
            for (mname, proto, _acc, regs, ins, outs, asm) in c['methods']:
                if asm is None: continue
                align4()
                code_offs[(mname, proto)] = data_pos()
                units = []
                for us, branch, start in asm.items:
                    us = [resolve(u) if isinstance(u, tuple) else u for u in us]
                    if branch:
                        idx, lbl, fmt = branch
                        offv = asm.labels[lbl] - start
                        if fmt == '8':
                            us[idx] = (us[idx] & 0x00FF) | ((offv & 0xFF) << 8)
                        else:
                            us[idx] = offv & 0xFFFF
                    units.extend(us)
                data.extend(struct.pack('<HHHHI', regs, ins, outs, 0, 0))
                data.extend(struct.pack('<I', len(units)))
                for u in units: data.extend(struct.pack('<H', u))
            # class_data: sin campos/métodos estáticos en la demo
            direct = [(n, a, code_offs.get((n, p), 0))
                      for (n, p, a, _r, _i, _o, _asm) in c['methods']
                      if a & 0x0008 or n in ('<init>', '<clinit>') or a & 0x0002]
            virtual = [(n, a, code_offs.get((n, p), 0))
                       for (n, p, a, _r, _i, _o, _asm) in c['methods']
                       if not (a & 0x0008 or n in ('<init>', '<clinit>') or a & 0x0002)]
            # 'm' aquí es el nombre; reconstruimos la clave completa
            def mkey(entry, cls=c):
                name = entry[0]
                for (n, p, _a, _r, _i, _o, _asm) in cls['methods']:
                    if n == name:
                        ret, params = parse_proto(p)
                        return (cls['name'], name, ret, tuple(params))
                raise KeyError(name)
            direct = sorted(direct, key=lambda e: midx[mkey(e)])
            virtual = sorted(virtual, key=lambda e: midx[mkey(e)])
            ifields = sorted(c['fields'], key=lambda f: fidx[(c['name'], f[0], f[1])])
            class_data_offs.append(data_pos())
            data += uleb(0) + uleb(len(ifields)) + uleb(len(direct)) + uleb(len(virtual))
            prev = 0
            for fname, ftyp in ifields:
                i = fidx[(c['name'], fname, ftyp)]
                data += uleb(i - prev) + uleb(0x0001)  # public
                prev = i
            for group in (direct, virtual):
                prev = 0
                for entry in group:
                    i = midx[mkey(entry)]
                    data += uleb(i - prev) + uleb(entry[1]) + uleb(entry[2])
                    prev = i
        align4()
        map_off = data_pos()
        map_entries = [
            (0x0000, 1, 0), (0x0001, len(strings), string_ids_off),
            (0x0002, len(types), type_ids_off), (0x0003, len(protos), proto_ids_off),
            (0x0004, len(fields), field_ids_off), (0x0005, len(methods), method_ids_off),
            (0x0006, len(self.classes), class_defs_off), (0x1000, 1, map_off),
        ]
        data.extend(struct.pack('<I', len(map_entries)))
        for t, sz, o in map_entries:
            data.extend(struct.pack('<HHII', t, 0, sz, o))

        file_size = data_off + len(data)
        out = bytearray(file_size)
        out[0:8] = b'dex\n035\x00'
        struct.pack_into('<I', out, 32, file_size)
        struct.pack_into('<I', out, 36, header_size)
        struct.pack_into('<I', out, 40, 0x12345678)      # endian tag
        struct.pack_into('<II', out, 44, 0, 0)           # link_size, link_off
        struct.pack_into('<I', out, 52, map_off)
        struct.pack_into('<II', out, 56, len(strings), string_ids_off)
        struct.pack_into('<II', out, 64, len(types), type_ids_off)
        struct.pack_into('<II', out, 72, len(protos), proto_ids_off)
        struct.pack_into('<II', out, 80, len(fields), field_ids_off)
        struct.pack_into('<II', out, 88, len(methods), method_ids_off)
        struct.pack_into('<II', out, 96, len(self.classes), class_defs_off)
        struct.pack_into('<II', out, 104, len(data), data_off)
        for i, o in enumerate(string_data_offs):
            struct.pack_into('<I', out, string_ids_off + 4 * i, o)
        for i, t in enumerate(types):
            struct.pack_into('<I', out, type_ids_off + 4 * i, sidx[t])
        for i, (ret, params) in enumerate(protos):
            struct.pack_into('<III', out, proto_ids_off + 12 * i,
                             sidx[shorty(ret, params)], tidx[ret], proto_param_offs[(ret, params)])
        for i, (cls, name, typ) in enumerate(fields):
            struct.pack_into('<HHI', out, field_ids_off + 8 * i, tidx[cls], tidx[typ], sidx[name])
        for i, (cls, name, ret, params) in enumerate(methods):
            struct.pack_into('<HHI', out, method_ids_off + 8 * i,
                             tidx[cls], pidx[(ret, params)], sidx[name])
        for i, c in enumerate(self.classes):
            base = class_defs_off + 32 * i
            struct.pack_into('<I', out, base + 0, tidx[c['name']])
            struct.pack_into('<I', out, base + 4, 0x0001)  # public
            struct.pack_into('<I', out, base + 8,
                             tidx[c['superclass']] if c['superclass'] else 0xFFFFFFFF)
            struct.pack_into('<I', out, base + 12, iface_offs[i])
            struct.pack_into('<I', out, base + 16, 0xFFFFFFFF)  # source_file_idx
            struct.pack_into('<I', out, base + 20, 0)           # annotations_off
            struct.pack_into('<I', out, base + 24, class_data_offs[i])
            struct.pack_into('<I', out, base + 28, 0)           # static_values_off
        out[data_off:] = data
        # Firma SHA-1 de todo menos magic+checksum+firma; checksum Adler32 del resto
        out[12:32] = hashlib.sha1(bytes(out[32:])).digest()
        struct.pack_into('<I', out, 8, zlib.adler32(bytes(out[12:])) & 0xFFFFFFFF)
        return bytes(out)


def parse_proto(proto):
    assert proto[0] == '('
    i = 1
    params = []
    while proto[i] != ')':
        j = i
        while proto[j] == '[': j += 1
        if proto[j] == 'L':
            j = proto.index(';', j) + 1
        else:
            j += 1
        params.append(proto[i:j]); i = j
    return proto[i + 1:], params


def shorty(ret, params):
    def s(t): return t[0] if t[0] in 'VZBCSIJFD' else 'L'
    return s(ret) + ''.join(s(p) for p in params)


# ---------------------------------------------------------------- la demo
MAIN = 'Lcom/dreambyte/kitkatdemo/MainActivity;'
ACTIVITY = 'Landroid/app/Activity;'
CONTEXT = 'Landroid/content/Context;'
VIEW = 'Landroid/view/View;'
TEXTVIEW = 'Landroid/widget/TextView;'
BUTTON = 'Landroid/widget/Button;'
LINEAR = 'Landroid/widget/LinearLayout;'
BUNDLE = 'Landroid/os/Bundle;'
STRING = 'Ljava/lang/String;'
CHARSEQ = 'Ljava/lang/CharSequence;'


def boton(a, this, bid, texto):
    """Crea un Button en v2 con id y listener=this, y lo añade al layout v0."""
    a.new_instance(2, BUTTON)
    a.inv('direct', BUTTON, '<init>', f'({CONTEXT})V', [2, this])
    a.const4(3, bid)
    a.inv('virtual', VIEW, 'setId', '(I)V', [2, 3])
    a.const_string(3, texto)
    a.inv('virtual', TEXTVIEW, 'setText', f'({CHARSEQ})V', [2, 3])
    a.inv('virtual', VIEW, 'setOnClickListener',
          '(Landroid/view/View$OnClickListener;)V', [2, this])
    a.inv('virtual', 'Landroid/view/ViewGroup;', 'addView', f'({VIEW})V', [0, 2])


def build_demo():
    dex = DexBuilder()

    # <init>: v0 = this
    init = Asm(dex)
    init.inv('direct', ACTIVITY, '<init>', '()V', [0])
    init.return_void()

    # onCreate(Bundle): 12 registros, v10=this, v11=bundle
    oc = Asm(dex)
    oc.inv('super', ACTIVITY, 'onCreate', f'({BUNDLE})V', [10, 11])
    oc.new_instance(0, LINEAR)
    oc.inv('direct', LINEAR, '<init>', f'({CONTEXT})V', [0, 10])
    oc.const4(1, 1)  # VERTICAL
    oc.inv('virtual', LINEAR, 'setOrientation', '(I)V', [0, 1])
    # título
    oc.new_instance(2, TEXTVIEW)
    oc.inv('direct', TEXTVIEW, '<init>', f'({CONTEXT})V', [2, 10])
    oc.const_string(3, 'Hola desde Android 4.4.4')
    oc.inv('virtual', TEXTVIEW, 'setText', f'({CHARSEQ})V', [2, 3])
    oc.op31i(0x14, 3, struct.unpack('<I', struct.pack('<f', 22.0))[0])  # const 22.0f
    oc.inv('virtual', TEXTVIEW, 'setTextSize', '(F)V', [2, 3])
    oc.inv('virtual', 'Landroid/view/ViewGroup;', 'addView', f'({VIEW})V', [0, 2])
    # estado
    oc.new_instance(2, TEXTVIEW)
    oc.inv('direct', TEXTVIEW, '<init>', f'({CONTEXT})V', [2, 10])
    oc.const_string(3, 'Listo. Toca un botón.')
    oc.inv('virtual', TEXTVIEW, 'setText', f'({CHARSEQ})V', [2, 3])
    oc.iput_object(2, 10, MAIN, 'status', TEXTVIEW)
    oc.inv('virtual', 'Landroid/view/ViewGroup;', 'addView', f'({VIEW})V', [0, 2])
    # botones 1, 2, 3
    boton(oc, 10, 1, 'Contador (Dalvik)')
    boton(oc, 10, 2, 'Cámara del host')
    boton(oc, 10, 3, 'Micrófono del host')
    oc.inv('virtual', ACTIVITY, 'setContentView', f'({VIEW})V', [10, 0])
    oc.const_string(1, 'KitKatDemo')
    oc.const_string(2, 'onCreate ejecutado en Dalvik sin JIT')
    oc.inv('static', 'Landroid/util/Log;', 'i', f'({STRING}{STRING})I', [1, 2])
    oc.move_result(1)
    oc.const_string(2, 'KitKat sin JIT funcionando')
    oc.const4(3, 0)  # Toast.LENGTH_SHORT
    oc.inv('static', 'Landroid/widget/Toast;', 'makeText',
           f'({CONTEXT}{CHARSEQ}I)Landroid/widget/Toast;', [10, 2, 3])
    oc.move_result_object(1)
    oc.inv('virtual', 'Landroid/widget/Toast;', 'show', '()V', [1])
    oc.return_void()

    # onClick(View): 10 registros, v8=this, v9=view
    clk = Asm(dex)
    clk.inv('virtual', VIEW, 'getId', '()I', [9])
    clk.move_result(0)
    clk.const4(1, 1)
    clk.branch22t(0x33, 0, 1, 'no1')  # if-ne v0, v1
    # contador++
    clk.iget(2, 8, MAIN, 'count', 'I')
    clk.op22b(0xD8, 2, 2, 1)           # add-int/lit8 v2, v2, 1
    clk.iput(2, 8, MAIN, 'count', 'I')
    clk.new_instance(3, 'Ljava/lang/StringBuilder;')
    clk.inv('direct', 'Ljava/lang/StringBuilder;', '<init>', '()V', [3])
    clk.const_string(4, 'Toques: ')
    clk.inv('virtual', 'Ljava/lang/StringBuilder;', 'append',
            f'({STRING})Ljava/lang/StringBuilder;', [3, 4])
    clk.move_result_object(3)
    clk.inv('virtual', 'Ljava/lang/StringBuilder;', 'append',
            '(I)Ljava/lang/StringBuilder;', [3, 2])
    clk.move_result_object(3)
    clk.inv('virtual', 'Ljava/lang/StringBuilder;', 'toString', f'(){STRING}', [3])
    clk.move_result_object(4)
    clk.iget_object(5, 8, MAIN, 'status', TEXTVIEW)
    clk.inv('virtual', TEXTVIEW, 'setText', f'({CHARSEQ})V', [5, 4])
    clk.return_void()
    clk.label('no1')
    clk.const4(1, 2)
    clk.branch22t(0x33, 0, 1, 'no2')
    # cámara del host
    clk.inv('static', 'Landroid/hardware/Camera;', 'open',
            '()Landroid/hardware/Camera;', [])
    clk.move_result_object(2)
    clk.iput_object(2, 8, MAIN, 'camera', 'Landroid/hardware/Camera;')
    clk.inv('virtual', 'Landroid/hardware/Camera;', 'startPreview', '()V', [2])
    clk.iget_object(5, 8, MAIN, 'status', TEXTVIEW)
    clk.const_string(4, 'Cámara del host activa')
    clk.inv('virtual', TEXTVIEW, 'setText', f'({CHARSEQ})V', [5, 4])
    clk.return_void()
    clk.label('no2')
    clk.const4(1, 3)
    clk.branch22t(0x33, 0, 1, 'fin')
    clk.iget_boolean(2, 8, MAIN, 'recording', 'Z')
    clk.branch21t(0x39, 2, 'parar')    # if-nez v2
    # empezar a grabar
    clk.new_instance(3, 'Landroid/media/MediaRecorder;')
    clk.inv('direct', 'Landroid/media/MediaRecorder;', '<init>', '()V', [3])
    clk.const4(4, 1)                   # AudioSource.MIC
    clk.inv('virtual', 'Landroid/media/MediaRecorder;', 'setAudioSource', '(I)V', [3, 4])
    clk.const4(4, 2)                   # OutputFormat.MPEG_4
    clk.inv('virtual', 'Landroid/media/MediaRecorder;', 'setOutputFormat', '(I)V', [3, 4])
    clk.const4(4, 3)                   # AudioEncoder.AAC
    clk.inv('virtual', 'Landroid/media/MediaRecorder;', 'setAudioEncoder', '(I)V', [3, 4])
    clk.const_string(4, 'kitkat-demo.m4a')
    clk.inv('virtual', 'Landroid/media/MediaRecorder;', 'setOutputFile', f'({STRING})V', [3, 4])
    clk.inv('virtual', 'Landroid/media/MediaRecorder;', 'prepare', '()V', [3])
    clk.inv('virtual', 'Landroid/media/MediaRecorder;', 'start', '()V', [3])
    clk.iput_object(3, 8, MAIN, 'recorder', 'Landroid/media/MediaRecorder;')
    clk.const4(2, 1)
    clk.iput_boolean(2, 8, MAIN, 'recording', 'Z')
    clk.iget_object(5, 8, MAIN, 'status', TEXTVIEW)
    clk.const_string(4, 'Grabando con el micrófono del host…')
    clk.inv('virtual', TEXTVIEW, 'setText', f'({CHARSEQ})V', [5, 4])
    clk.return_void()
    clk.label('parar')
    clk.iget_object(3, 8, MAIN, 'recorder', 'Landroid/media/MediaRecorder;')
    clk.branch21t(0x38, 3, 'sinrec')   # if-eqz v3
    clk.inv('virtual', 'Landroid/media/MediaRecorder;', 'stop', '()V', [3])
    clk.inv('virtual', 'Landroid/media/MediaRecorder;', 'release', '()V', [3])
    clk.label('sinrec')
    clk.const4(2, 0)
    clk.iput_boolean(2, 8, MAIN, 'recording', 'Z')
    clk.iget_object(5, 8, MAIN, 'status', TEXTVIEW)
    clk.const_string(4, 'Grabación detenida')
    clk.inv('virtual', TEXTVIEW, 'setText', f'({CHARSEQ})V', [5, 4])
    clk.label('fin')
    clk.return_void()

    PUBLIC = 0x0001
    dex.add_class(
        MAIN, ACTIVITY, ['Landroid/view/View$OnClickListener;'],
        [('count', 'I'), ('status', TEXTVIEW), ('recording', 'Z'),
         ('camera', 'Landroid/hardware/Camera;'),
         ('recorder', 'Landroid/media/MediaRecorder;')],
        [('<init>', '()V', PUBLIC, 1, 1, 1, init),
         ('onCreate', f'({BUNDLE})V', PUBLIC, 12, 2, 3, oc),
         ('onClick', f'({VIEW})V', PUBLIC, 10, 2, 5, clk)])
    return dex.build()


def main():
    dex = build_demo()
    b64 = base64.b64encode(dex).decode()
    chunks = '\n'.join(f'        "{b64[i:i+96]}" +' for i in range(0, len(b64), 96))
    chunks = chunks.rstrip('+').rstrip()
    swift = f'''import Foundation

// DEX demo generado por tools/make_demo_dex.py (bytecode Dalvik ensamblado a mano).
// MainActivity construye su UI por código y usa cámara/micrófono del host.
public enum DemoDex {{
    public static let mainActivityClass = "Lcom/dreambyte/kitkatdemo/MainActivity;"
    public static var data: Data {{
        let b64 =
{chunks}
        return Data(base64Encoded: b64) ?? Data()
    }}
}}
'''
    out = Path(__file__).resolve().parent.parent / 'Sources' / 'KitKatCore' / 'DemoDex.swift'
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(swift)
    print(f'DEX demo: {len(dex)} bytes -> {out}')


if __name__ == '__main__':
    main()
