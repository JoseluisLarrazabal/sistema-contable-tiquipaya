"""Pasa a SQLite un .sql exportado con SQL Server Management Studio (UTF-16, un INSERT por fila).

  python3 -I scripts/anterior/leer.py base.sql salida.db

El archivo tiene datos personales: entrada y salida viven fuera del repositorio. Solo imprime cantidades.
"""
import re
import sqlite3
import sys

# Tablas internas del programa viejo: pesan mucho y no dicen nada del sindicato.
OMITIR = {"IN_HISTOPRECIO", "CT_MIGRAINVE", "CR_CTRANSAS", "CT_CIERRE_P", "CR_CRANFEC", "sub", "SI_MENUS", "SI_USER_MENUS", "SI_USUARIOS"}
CABEZA = re.compile(r"^\s*INSERT (?:INTO )?\[\w+\]\.\[([^\]]+)\] \((.*?)\) VALUES \(", re.S)
VALOR = re.compile(
    r"\s*(?:CAST\()?(?:N?'((?:[^']|'')*)'|(NULL)|(0x[0-9A-Fa-f]*)|(-?[\d.]+(?:E[+-]?\d+)?))(?: AS \w+(?:\(\d+(?:, ?\d+)?\))?\))?\s*(,|\))",
    re.S | re.I)


def leer_fila(texto):
    """(tabla, columnas, valores) de un INSERT, o None si todavía está incompleto."""
    m = CABEZA.match(texto)
    if not m:
        return None
    columnas, valores, p = re.findall(r"\[([^\]]+)\]", m[2]), [], m.end()
    while True:
        t = VALOR.match(texto, p)
        if not t:
            return None
        if t[2]:
            valores.append(None)
        elif t[1] is not None:
            valores.append(t[1].replace("''", "'"))
        elif t[3]:
            valores.append(t[3])
        else:
            valores.append(float(t[4]) if "." in t[4] or "E" in t[4].upper() else int(t[4]))
        p = t.end()
        if t[5] == ")":
            return (m[1], columnas, valores) if len(valores) == len(columnas) else None


def convertir(entrada, salida):
    db = sqlite3.connect(salida)
    db.execute("pragma synchronous=off")
    db.execute("pragma journal_mode=off")
    columnas, lotes, filas, pendiente = {}, {}, 0, ""

    def grabar(tabla):
        db.executemany(f'insert into "{tabla}" values ({",".join("?" * len(columnas[tabla]))})', lotes[tabla])
        lotes[tabla].clear()

    for linea in entrada:
        # Un texto con saltos de línea parte el INSERT en varias líneas.
        if pendiente:
            pendiente += linea
        elif linea.startswith("INSERT "):
            pendiente = linea
        else:
            continue
        if len(pendiente) > 200_000:
            sys.exit(f"Detenido: un INSERT no termina (fila {filas + 1}).")
        if not pendiente.rstrip().endswith(")"):
            continue
        fila = leer_fila(pendiente)
        if fila is None:
            continue
        pendiente = ""
        tabla, cols, valores = fila
        if tabla in OMITIR:
            continue
        if tabla not in columnas:
            columnas[tabla], lotes[tabla] = cols, []
            db.execute(f'create table "{tabla}" (' + ",".join(f'"{c}"' for c in cols) + ")")
        elif cols != columnas[tabla]:
            sys.exit(f"Detenido: {tabla} cambia de columnas a mitad del archivo.")
        lotes[tabla].append(valores)
        filas += 1
        if len(lotes[tabla]) >= 5000:
            grabar(tabla)
    if pendiente:
        sys.exit("Detenido: el archivo termina a mitad de un INSERT.")
    for tabla in lotes:
        grabar(tabla)
    db.commit()
    return filas


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    with open(sys.argv[1], encoding="utf-16") as f:
        print("filas leídas:", convertir(f, sys.argv[2]))
