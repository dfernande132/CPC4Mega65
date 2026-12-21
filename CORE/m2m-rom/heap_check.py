#!/usr/bin/env python3
# CPC4MEGA65 (v1.7, auditoria A4-08): comprobacion del heap del menu (OSM) antes de sintetizar.
#
# Sustituye a .research/heap_check.ps1, que contaba mal (sumaba 0 en vez de CRTROM_MAN_NUM,
# usaba OPTM_STRUCTSIZE 19 en vez de 20 y apuntaba a una carpeta vieja). Lo llama synth_pre.tcl
# y para la build si el menu no cabe: si no, el core arranca y muere al abrir el menu con
# ERR_FATAL_HEAP1/2 (paso en la M5003).
#
# Las dos cuentas son las de M2M/rom/options.asm:
#   HEAP1: estructura = OPTM_STRUCTSIZE + caracteres de OPTM_ITEMS + 1 + N * OPTM_SIZE + 1 <= MENU_HEAP_SIZE
#          N = 3 arrays (items, grupos, lineas) + 1 si hay dependencias de menu (osm-deps).
#   HEAP2: demanda = (OPTM_DX + 2) * (unidades + submenus + CRTROM_MAN_NUM + 1)
#          <= MENU_HEAP_SIZE - estructura
#          (+2 por el marco de la ventana; es un poco mas de lo que pide el firmware, a proposito).
# Las cadenas de VHDL cuentan "\n" como dos caracteres, igual que las guarda el firmware.
#
# v1.7 (R5): tambien comprueba que cada C_MENU_* de vhdl/menu_pkg.vhd apunta a la linea de
# OPTM_ITEMS marcada con "<- C_MENU_*" (el foot-gun de los numeros de linea a mano).
#
# Uso: python3 heap_check.py [--min-margin N]    (desde CORE/m2m-rom; sale con 1 si no cabe)
import re, sys, os

here = os.path.dirname(os.path.abspath(__file__))
vhdl = os.path.join(here, '..', 'vhdl')
min_margin = 0
if '--min-margin' in sys.argv:
    min_margin = int(sys.argv[sys.argv.index('--min-margin') + 1])

def read(p):
    with open(p, encoding='latin-1') as f:
        return f.read()

def strip_comments(t):
    return '\n'.join(l.split('--')[0] for l in t.split('\n'))

cfg = read(os.path.join(vhdl, 'config.vhd'))
glb = read(os.path.join(vhdl, 'globals.vhd'))
asm = read(os.path.join(here, 'm2m-rom.asm'))
menu = read(os.path.join(here, '..', '..', 'M2M', 'rom', 'menu.asm'))

def const(text, name):
    m = re.search(r'constant\s+' + name + r'\s*:\s*natural\s*:=\s*(\d+)', text)
    if not m:
        sys.exit('heap_check: no encuentro %s' % name)
    return int(m.group(1))

def block(text, name):
    i = text.index('constant ' + name)
    j = text.index(';', i)
    return strip_comments(text[i:j + 1]) if False else text[i:j + 1]

size = const(cfg, 'OPTM_SIZE')
dx = const(cfg, 'OPTM_DX')
crtrom = const(glb, 'C_CRTROMS_MAN_NUM')

# OPTM_ITEMS: concatenacion de cadenas hasta el ';'
i = cfg.index('constant OPTM_ITEMS')
items_src = []
for line in cfg[i:].split('\n'):
    code = line.split('--')[0]
    items_src += re.findall(r'"([^"]*)"', code)
    if code.rstrip().endswith(';'):
        break
chars = sum(len(s) for s in items_src)
lines = sum(s.count('\\n') for s in items_src)

# OPTM_GROUPS: una entrada por linea del menu
i = cfg.index('constant OPTM_GROUPS')
groups = []
for n, line in enumerate(cfg[i:].split('\n')):
    code = line.split('--')[0]
    if n == 0:
        code = code.split(':=', 1)[1]
    if 'OPTM_G_' in code or 'OPTM_DEP' in code:
        groups.append(code.strip())
    if re.search(r'\)\s*;\s*$', code):
        break
vdrives = sum(1 for g in groups if 'OPTM_G_MOUNT_DRV' in g)
submenus = sum(1 for g in groups if 'OPTM_G_SUBMENU' in g) // 2
deps = any('OPTM_DEP' in g for g in groups)
narr = 4 if deps else 3

m = re.search(r'MENU_HEAP_SIZE\s+\.EQU\s+(\d+)', asm)
heap = int(m.group(1))
m = re.search(r'OPTM_STRUCTSIZE\s+\.EQU\s+(\d+)', menu)
structsize = int(m.group(1))

estructura = structsize + chars + 1 + narr * size + 1
libre = heap - estructura
demanda = (dx + 2) * (vdrives + submenus + crtrom + 1)
margen = libre - demanda

print('heap_check: OPTM_SIZE=%d lineas_items=%d grupos=%d chars=%d OPTM_DX=%d' % (size, lines, len(groups), chars, dx))
print('heap_check: unidades=%d submenus=%d CRT/ROM=%d deps=%s MENU_HEAP_SIZE=%d' % (vdrives, submenus, crtrom, deps, heap))
print('heap_check: HEAP1 estructura=%d   HEAP2 demanda=%d de %d   margen=%d palabras' % (estructura, demanda, libre, margen))
ok = True
if lines != size or len(groups) != size:
    print('heap_check: ERROR: OPTM_SIZE=%d pero OPTM_ITEMS tiene %d lineas y OPTM_GROUPS %d entradas' % (size, lines, len(groups)))
    ok = False
if estructura > heap:
    print('heap_check: ERROR: ERR_FATAL_HEAP1, la estructura no cabe en MENU_HEAP_SIZE')
    ok = False
if margen < min_margin:
    print('heap_check: ERROR: ERR_FATAL_HEAP2 (o margen menor que %d)' % min_margin)
    ok = False

# v1.7 (R5): cada C_MENU_* de menu_pkg.vhd tiene que apuntar a la linea de OPTM_ITEMS marcada
# con "<- C_MENU_*" en su comentario. Los alias (FLOPPY_TEST/WB, solo para el firmware) no
# llevan marca y se saltan.
pkg = read(os.path.join(vhdl, 'menu_pkg.vhd'))
consts = {m.group(1): int(m.group(2))
          for m in re.finditer(r'^constant\s+(C_MENU_\w+)\s*:\s*natural\s*:=\s*(\d+)', pkg, re.M)}
marks = {}
n = 0
i = cfg.index('constant OPTM_ITEMS')
for line in cfg[i:].split('\n'):
    code, _, comment = line.partition('--')
    found = re.findall(r'"([^"]*)"', code)
    for m in re.finditer(r'<-\s*(C_MENU_\w+)', comment):
        if m.group(1) in marks:
            print('heap_check: ERROR: %s marcada en dos lineas de OPTM_ITEMS' % m.group(1))
            ok = False
        marks[m.group(1)] = n
    n += sum(t.count('\\n') for t in found)
    if code.rstrip().endswith(';'):
        break
checked = 0
for name, line_no in sorted(marks.items()):
    if name not in consts:
        print('heap_check: ERROR: OPTM_ITEMS marca %s (linea %d), que no existe en menu_pkg.vhd' % (name, line_no))
        ok = False
    elif consts[name] != line_no:
        print('heap_check: ERROR: %s = %d en menu_pkg.vhd, pero su linea en OPTM_ITEMS es la %d' % (name, consts[name], line_no))
        ok = False
    else:
        checked += 1
unmarked = sorted(set(consts) - set(marks))
print('heap_check: menu: %d indices C_MENU_* comprobados; sin marca (alias): %s' % (checked, ', '.join(unmarked) or '-'))
sys.exit(0 if ok else 1)
