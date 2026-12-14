#!/usr/bin/env python3
"""CPC4MEGA65 (v1.5, M9): monta un cartucho .CPR de sistema del 6128+ a partir de ROMs sueltas.

En un CPC+ no hay ROMs internas: el firmware vive en el cartucho. El cartucho de sistema lleva
el OS en la pagina 0, el BASIC en la 1 y el AMSDOS en la 3 (Burnin' Rubber va en la 2 y la 4-7).
Ojo: el menu F1/F2 de arranque esta en el AMSDOS del Plus (v0.7, pagina 3 del cartucho real); con
el AMSDOS del 6128 (v0.5) no hay menu y arranca directo al disco. Mejor usar el cartucho real.
Este script junta las ROMs de 16 KB que se le pasen en un .CPR (RIFF "AMS!", bloques "cbNN")
que el core carga desde el menu (Cartridge).

   python make_plus_cpr.py --page 0 os6128plus.rom --page 1 basic6128plus.rom \\
                           --page 3 amsdos.rom -o sistema6128plus.cpr

Las ROMs que circulan con la cabecera AMSDOS de 128 bytes delante (16.512 bytes) se aceptan
y se les quita la cabecera.
"""
import argparse
import struct
import sys


def read_rom(path):
    data = open(path, "rb").read()
    if len(data) == 16384 + 128:
        data = data[128:]
    if len(data) != 16384:
        sys.exit(f"{path}: mide {len(data)} bytes, una pagina de cartucho son 16384")
    return data


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--page", nargs=2, action="append", metavar=("N", "ROM"), required=True,
                    help="pagina del cartucho (0..31) y fichero de 16 KB")
    ap.add_argument("-o", "--output", required=True, help="fichero .cpr de salida")
    args = ap.parse_args()

    pages = {}
    for n, path in args.page:
        n = int(n)
        if not 0 <= n <= 31:
            sys.exit(f"pagina {n}: un cartucho tiene las paginas 0..31 (512 KB)")
        pages[n] = read_rom(path)

    body = b"AMS!"
    for n in sorted(pages):
        body += f"cb{n:02d}".encode("ascii") + struct.pack("<I", 16384) + pages[n]
    with open(args.output, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", len(body)) + body)
    print(f"{args.output}: paginas {sorted(pages)}, {8 + len(body)} bytes")


if __name__ == "__main__":
    main()
