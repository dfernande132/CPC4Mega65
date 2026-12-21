#!/usr/bin/env python3
# CPC4MEGA65 (v1.7): ROM de prueba del Dandanator (32 KB, slots 0 y 1) para la simulacion completa.
#
# Slot 0 (arranca en &0000): programa el CRTC y el Gate Array sin firmware, pinta la pantalla
# entera con la pluma 1 en amarillo, copia a &8000 una rutina y salta a ella. La rutina manda
# el comando del Dandanator FD FD FD + LD (IY+0),B con B = 1 (zona 0 al slot 1) y salta a &0010,
# que ahora es el slot 1. El slot 1 cambia la tinta de la pluma 1 a verde y se queda en un bucle.
# Resultado esperado en video: pantalla amarilla y luego verde (borde azul).
#   python3 make_dan_test.py salida.rom
import sys

def crtc(r, v):
    # LD BC,&BC00+r ; OUT (C),C ; LD B,&BD ; LD A,v ; OUT (C),A
    return [0x01, r, 0xBC, 0xED, 0x49, 0x06, 0xBD, 0x3E, v, 0xED, 0x79]

def ga(v):
    # LD BC,&7F00 ; LD A,v ; OUT (C),A
    return [0x01, 0x00, 0x7F, 0x3E, v, 0xED, 0x79]

s0 = [0xF3, 0x31, 0xF0, 0xBF]                      # DI ; LD SP,&BFF0
for r, v in [(0, 63), (1, 40), (2, 46), (3, 0x8E), (4, 38), (5, 0), (6, 25), (7, 30),
             (8, 0), (9, 7), (12, 0x30), (13, 0)]:
    s0 += crtc(r, v)
s0 += ga(0x10) + ga(0x44)                          # borde: azul
s0 += ga(0x00) + ga(0x44)                          # pluma 0: azul
s0 += ga(0x01) + ga(0x4A)                          # pluma 1: amarillo
s0 += ga(0x8D)                                     # modo 1, ROMs del CPC fuera
# LD HL,&C000 ; LD DE,&C001 ; LD BC,&3FFF ; LD (HL),&F0 ; LDIR
s0 += [0x21, 0x00, 0xC0, 0x11, 0x01, 0xC0, 0x01, 0xFF, 0x3F, 0x36, 0xF0, 0xED, 0xB0]
# pausa de ~16 cuadros: LD DE,&C000 ; bucle: DEC DE ; LD A,D ; OR E ; JR NZ
s0 += [0x11, 0x00, 0xC0, 0x1B, 0x7A, 0xB3, 0x20, 0xFB]
routine = [0xFD, 0x21, 0x00, 0x90,                 # LD IY,&9000
           0x06, 0x01,                             # LD B,1   (bit 5 = 0: zona encendida)
           0xFD, 0xFD, 0xFD, 0xFD, 0x70, 0x00,     # FD FD FD + LD (IY+0),B
           0xC3, 0x10, 0x00]                       # JP &0010 (slot 1)
# copia la rutina: LD HL,src ; LD DE,&8000 ; LD BC,len ; LDIR ; JP &8000
src = len(s0) + 11 + 3
s0 += [0x21, src & 0xFF, src >> 8, 0x11, 0x00, 0x80, 0x01, len(routine), 0x00, 0xED, 0xB0]
s0 += [0xC3, 0x00, 0x80]
assert len(s0) == src
s0 += routine

s1 = [0x00] * 0x10
s1 += ga(0x01) + ga(0x52)                          # pluma 1: verde
s1 += [0x18, 0xFE]                                 # JR $

rom = bytearray([0xFF] * 32768)
rom[0:len(s0)] = bytes(s0)
rom[16384:16384 + len(s1)] = bytes(s1)
open(sys.argv[1], 'wb').write(rom)
print('make_dan_test: %s, slot 0 = %d bytes, slot 1 = %d bytes' % (sys.argv[1], len(s0), len(s1)))
