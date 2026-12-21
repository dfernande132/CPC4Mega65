#!/bin/bash
# CPC4MEGA65 (v1.7): prueba de extremo a extremo del Dandanator en la simulacion completa.
# Arranca el 6128, carga en el cuadro 40 la ROM de make_dan_test.py por el CSR de cpc_cart (como
# el menu), y comprueba en el video que el programa del slot 0 pinta la pantalla de amarillo y
# que, tras el comando FD FD FD + LD (IY+0),B, el slot 1 la pone verde. Pasa por cpc_cart (carga
# en bruto a la HyperRAM), page_cache/cpc_dan (rellenos) y cpc_roms (cache en la BRAM).
#   bash CORE/sim/fullsys/run_dan_test.sh        (tras build.sh; ~12 min)
set -eu
CORE=${CORE:-$(cd "$(dirname "$0")/../.." && pwd)}
OUT=${OUT:-/tmp/cpc_fullsys}
D=$OUT/dan_test; rm -rf "$D"; mkdir -p "$D"
python3 -I "$CORE/sim/fullsys/make_dan_test.py" "$D/dantest.rom"
"$OUT/obj/Vfullsys" --roms "$CORE/Amstrad_MiSTer/releases/boot.rom" --dan "$D/dantest.rom" \
   --load-at 40 --frames 66 --dump 50-65 --out "$D" | tee "$D/run.log" | grep -v "^cuadro [0-9]*: 768x273"
python3 -I - "$D" <<'PY'
import sys
d = sys.argv[1]
def centre(n):
    with open('%s/frame_%04d.ppm' % (d, n), 'rb') as f:
        assert f.readline() == b'P6\n'
        w, h = map(int, f.readline().split()); f.readline()
        px = f.read()
    i = ((h // 2) * w + w // 2) * 3
    return tuple(px[i:i + 3])
y, g = centre(50), centre(65)
print('centro cuadro 50:', y, ' cuadro 65:', g)
ok = y[0] > 200 and y[1] > 200 and y[2] < 64 and g[0] < 64 and g[1] > 200 and g[2] < 64
print('FULLSYS_DAN', 'PASADO' if ok else 'FALLO')
sys.exit(0 if ok else 1)
PY
