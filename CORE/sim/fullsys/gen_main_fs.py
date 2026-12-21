#!/usr/bin/env python3
# CPC4MEGA65 (v1.7, A2-17): prepara main.vhd para "ghdl --synth".
#
# main.vhd instancia tres modulos Verilog con "entity work.X" (Amstrad_motherboard, color_mix y
# u765). Vivado los resuelve porque mezcla lenguajes; GHDL no. Este script copia main.vhd,
# cambia esas instancias por instancias de componente y anade las declaraciones de componente
# sacadas de las cabeceras Verilog. GHDL deja entonces esos modulos como cajas negras en el
# Verilog que genera, y Verilator los une con los fuentes Verilog de verdad.
#
#   python3 gen_main_fs.py <CORE> <salida.vhd>
import re, sys, os

core, out = sys.argv[1], sys.argv[2]
rtl = os.path.join(core, 'Amstrad_MiSTer', 'rtl')
MODS = {
    'Amstrad_motherboard': os.path.join(rtl, 'Amstrad_motherboard.v'),
    'color_mix':           os.path.join(rtl, 'color_mix.sv'),
    'u765':                os.path.join(rtl, 'u765', 'u765.sv'),
}

def header(path, name):
    src = open(path, encoding='latin-1').read()
    src = re.sub(r'//[^\n]*', '', src)
    src = re.sub(r'/\*.*?\*/', '', src, flags=re.S)
    m = re.search(r'\bmodule\s+' + name + r'\s*(#\s*\((.*?)\))?\s*\((.*?)\)\s*;', src, re.S)
    params = []
    if m.group(2):
        for p in m.group(2).split(','):
            p = p.replace('parameter', '').strip()
            if p:
                params.append(p.split('=')[0].strip())
    ports = []
    for item in m.group(3).split(','):
        item = ' '.join(re.sub(r'=.*', '', item).replace('[', ' [').split())
        mm = re.match(r'(input|output|inout)\s+(?:wire\s+|reg\s+|logic\s+)?(?:reg\s+)?(\[\s*(\d+)\s*:\s*(\d+)\s*\]\s*)?(\w+)$', item)
        if not mm and ports and re.match(r'^\w+$', item):
            ports.append((item, ports[-1][1], ports[-1][2]))   # "output a, b": misma declaracion
            continue
        if not mm:
            raise SystemExit('no entiendo el puerto "%s" de %s' % (item, name))
        d, rng, hi, lo, n = mm.groups()
        ports.append((n, 'in' if d == 'input' else 'out' if d == 'output' else 'inout',
                      None if rng is None else (int(hi), int(lo))))
    return params, ports

comps = []
for name, path in MODS.items():
    params, ports = header(path, name)
    c = '   component %s is\n' % name
    if params:
        c += '      generic (\n' + ';\n'.join('         %s : integer := 0' % p for p in params) + '\n      );\n'
    pl = []
    for n, d, r in ports:
        t = 'std_logic' if r is None else 'std_logic_vector(%d downto %d)' % r
        pl.append('         %s : %s %s' % (n, d, t))
    c += '      port (\n' + ';\n'.join(pl) + '\n      );\n   end component;\n'
    comps.append(c)

src = open(os.path.join(core, 'vhdl', 'main.vhd'), encoding='latin-1').read()
for name in MODS:
    src, k = re.subn(r':\s*entity\s+work\.' + name + r'\b', ': ' + name, src)
    assert k == 1, name
# los componentes, justo antes del "begin" de la arquitectura
m = re.search(r'\n(architecture\s+\w+\s+of\s+main\s+is\b.*?)\nbegin\b', src, re.S)
pos = m.end(1)
src = src[:pos] + '\n-- fullsys: modulos Verilog como cajas negras\n' + ''.join(comps) + src[pos:]
open(out, 'w', encoding='latin-1').write(src)
print('gen_main_fs: %s (%s)' % (out, ', '.join(MODS)))
