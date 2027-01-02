"""De las tres bases viejas (ya en SQLite, en orden) a los archivos que se cargan.

  python3 -I scripts/anterior/preparar.py 1.db 2.db 3.db carpeta_salida

Escribe movimientos.csv, asientos.csv (historial), vivo.json (lo que sigue operando) y control.json (totales para comparar).
Todo lleva datos personales menos control.json: la carpeta vive fuera del repositorio. Solo imprime cantidades.
"""
import csv
import json
import os
import re
import sqlite3
import sys
from collections import Counter, defaultdict

GESTION = 2026  # la última que se vendió entera en el sistema viejo
# Lo que paga cada modalidad por semana. 10010 es «cobro de nivelación hojas»; las «hojas de rutas pasadas» son el estado F.
COBRA = {"10000": "hoja", "10010": "hoja", "10001": "frecuencia_semanal", "10002": "frecuencia_camioneta",
         "10008": "frecuencia_camioneta", "10003": "frecuencia_volqueta"}


def placa(texto):
    """«(0) 1234-ABC» y «1234 ABC» son la misma placa; None si no es una placa."""
    limpia = re.sub(r"[^0-9A-Z]", "", re.sub(r"\(.*?\)", "", (texto or "").upper()))
    return limpia if re.fullmatch(r"\d{3,4}[A-Z]{3}", limpia) else None


def gestion_de(codigo, estado, gestion, fecha):
    """La gestión que de verdad paga una semana. Las F y la nivelación cobradas en 2026 son de 2026 aunque digan otra:
    en 2024 y 2025 la F llevaba el año en curso, y en 2026 ese parámetro quedó sin actualizar."""
    if fecha >= f"{GESTION}-01-16" and (estado == "F" or codigo == "10010"):
        return GESTION
    return gestion


def cuotas_pendientes(cargos, pagado):
    """Lo ya pagado cubre las cuotas de la más antigua a la más nueva. cargos: [(fecha, centavos)]."""
    resto, salida = pagado, []
    for fecha, importe in sorted(cargos):
        cubre = min(resto, importe)
        resto -= cubre
        if importe > cubre:
            salida.append((fecha, importe - cubre))
    return salida, resto  # resto > 0: pagó de más


def dia(x):
    return (x or "")[:10] or None


def texto(x, n=300):
    """Sin saltos ni caracteres de control, recortado; None si queda vacío."""
    return re.sub(r"\s+", " ", re.sub(r"[\x00-\x1f\x7f-\x9f]", " ", str(x if x is not None else ""))).strip()[:n] or None


def mismo_nombre(a, b):
    """Las notas entre paréntesis y los espacios no cuentan."""
    limpio = [re.sub(r"[^A-ZÑ]", "", re.sub(r"\(.*?\)", "", (x or "").upper())) for x in (a, b)]
    return limpio[0] != "" and limpio[0] == limpio[1]


def cent(x):
    return round((x or 0) * 100)


def columnas(db, tabla):
    return {f[1] for f in db.execute(f'pragma table_info("{tabla}")')}


def movimientos(base, db):
    """Las líneas del historial de una base."""
    ficha = {i: (texto(n), texto(c, 40)) for i, n, c in db.execute("select PR_IDSUB, PR_NOMBRE, PR_CODIGO from IN_PROVEEDOR")}
    gestion = "CO_GESTION" if "CO_GESTION" in columnas(db, "OI_COBRANZA") else "null"
    lineas = defaultdict(list)
    for f in db.execute("select DE_IDCO, DE_COD, DE_DESC, DE_CANTI, DE_IMPORTE_T from OI_DETALLE order by DE_IDCO, DE_ID"):
        lineas[f[0]].append(f[1:])
    for i, sub, cliente, fecha, doc, num, estado, total, cobrado, det, g in db.execute(
            f"select CO_ID, CO_IDSUB, CO_CLIENTE, CO_FECHA_VE, CO_DOC, CO_DOCUMEN, CO_ESTADO, CO_TOTFAC, CO_TOTCOB, CO_DETALLE, {gestion} from OI_COBRANZA"):
        if dia(fecha) < "2000" and not cobrado and not total:  # tres recibos vacíos, sin fecha ni importe
            continue
        nombre, cod = ficha.get(sub, (None, None))
        suyas = lineas.get(i) or [(None, det or "Sin detalle", None, cobrado)]
        credito = cent(cobrado) == 0 and cent(total) > 0  # lo cobrado después entra como «Cobranza CxC»
        for n, (codigo, desc, cant, importe) in enumerate(suyas, 1):
            notas = [texto(det), "Hoja de rutas pasadas" if estado == "F" else None,
                     f"Venta a crédito por Bs {importe:.2f}" if credito else None]
            yield [base, "cobro", i, n, dia(fecha), g or None, texto(doc, 10), texto(num, 20), estado == "N", texto(cliente) or nombre, cod,
                   texto(codigo, 20), texto(desc) or "Sin concepto", " · ".join(x for x in notas if x) or None, cant,
                   0 if credito else cent(importe) / 100, None]
    for i, fecha, cuenta, desc, prov, recibo, medio, mn in db.execute(
            "select CA_ID, CA_FECHA, CA_CUENTA, CA_DESC, CA_PROVEE, CA_NROFAC, CA_PAGO, CA_MN from CT_CAJACHICA where CA_MN < 0 or coalesce(CA_IDCO, 0) = 0"):
        cobro = mn > 0
        # El pago de una deuda no es una venta: su número viene de la caja, y en negativo no choca con el de un recibo.
        yield [base, "cobro" if cobro else "egreso", -i if cobro else i, 1, dia(fecha), None, "IG" if cobro else "EG", texto(recibo, 20), False,
               texto(prov), None, None, texto(cuenta) or "Sin concepto", texto(desc), None, abs(cent(mn)) / 100,
               {"E": "efectivo", "B": "banco", "D": "depósito"}.get(medio)]
    if columnas(db, "OI_DEVOLUAHORRO"):
        for i, sub, fecha, monto, det, estado, num in db.execute(
                "select DE_ID, DE_IDSOC, DE_FECHA, DE_MONTO, DE_DETALLE, DE_ESTADO, DE_NRO from OI_DEVOLUAHORRO"):
            nombre, cod = ficha.get(sub, (None, None))
            yield [base, "devolucion_ahorro", i, 1, dia(fecha), None, "DV", texto(num or None, 20), estado == "N", nombre, cod, None,
                   "Devolución de ahorro", texto(det), None, cent(monto) / 100, None]


def asientos(base, db, vistos):
    plan = {s: (texto(c, 20), texto(n)) for s, c, n in db.execute("select CN_SERIE, CN_CTA, CN_NOM from CT_CONTABIL")}
    lineas = defaultdict(list)
    for i, cta, glosa, mn in db.execute("select TR_ID, TR_SERCTA, TR_GLOSA, TR_MN from CT_TRANSA where coalesce(TR_MN, 0) <> 0 order by TR_ID, TR_CORR"):
        c, nom = plan.get(cta, (None, None))
        lineas[i].append({"cuenta": c, "nombre": nom, "glosa": texto(glosa), "debe": max(mn, 0), "haber": max(-mn, 0)})
    hechos = set()
    for i, tipo, num, fecha, glosa, nulo in db.execute("select DC_SERIE, DC_TIP, DC_NUM, DC_FECHA, DC_GLOSA, DC_NULO from CT_DOCUMENT"):
        if (i, dia(fecha)) in vistos or i in hechos:  # la tercera base repite los asientos de la segunda
            continue
        hechos.add(i)
        vistos.add((i, dia(fecha)))
        suyas = lineas.get(i, [])
        yield [base, i, dia(fecha), texto(tipo, 10), texto(num, 20), texto((glosa or "") + (" (anulado)" if nulo else "")) or "Sin glosa",
               sum(cent(x["debe"]) for x in suyas) / 100, sum(cent(x["haber"]) for x in suyas) / 100, json.dumps(suyas, ensure_ascii=False)]


def vivo(bases):
    """Lo que sigue operando, por placa: semanas de 2026 y 2027, ahorro y deudas. El material no: las tres existencias que guarda la base no cuadran entre sí, se cuenta."""
    semanas, adelantadas, ahorro, devuelto = defaultdict(Counter), defaultdict(list), defaultdict(Counter), Counter()
    sin_placa, fichas_sin_placa = Counter(), Counter()
    fichas = {i: (texto(n), placa(c), texto(c, 40)) for i, n, c in bases[-1][1].execute("select PR_IDSUB, PR_NOMBRE, PR_CODIGO from IN_PROVEEDOR")}
    for base, db in bases:
        if "CO_GESTION" not in columnas(db, "OI_COBRANZA"):
            continue
        ficha = {i: (texto(n), placa(c), texto(c, 40)) for i, n, c in db.execute("select PR_IDSUB, PR_NOMBRE, PR_CODIGO from IN_PROVEEDOR")}
        # Quien cambió de vehículo conserva su ficha: sus semanas van con la placa de hoy. Un código reutilizado para otra persona, no.
        ficha = {i: fichas[i] if i in fichas and fichas[i][1] and mismo_nombre(f[0], fichas[i][0]) else f for i, f in ficha.items()}
        for sub, g, estado, fecha, doc, num, cod, cant, imp in db.execute(
                "select CO_IDSUB, CO_GESTION, CO_ESTADO, CO_FECHA_VE, CO_DOC, CO_DOCUMEN, DE_COD, DE_CANTI, DE_IMPORTE_T "
                "from OI_COBRANZA join OI_DETALLE on DE_IDCO = CO_ID where CO_ESTADO <> 'N'"):
            fecha, pl = dia(fecha), ficha.get(sub, (None, None, None))[1]
            if cod in COBRA:
                real = gestion_de(cod, estado, g, fecha)
                if real < GESTION:
                    continue
                n = 52 if cod == "10003" else round(cant)
                if not pl:
                    sin_placa[COBRA[cod]] += n
                    fichas_sin_placa[ficha.get(sub, (None,))[0]] += n
                elif real == GESTION:
                    semanas[pl][COBRA[cod]] += n
                else:
                    adelantadas[pl].append({"cobra": COBRA[cod], "semanas": n, "fecha": fecha, "recibo": f"{doc}-{num}"})
            elif cod == "40000" and base == 3 and g >= GESTION:  # la segunda base cerró su ahorro: lo devolvió en enero
                ahorro[(sub, pl)][g] += cent(imp)
        if base == 3:
            for sub, monto in db.execute("select DE_IDSOC, sum(DE_MONTO) from OI_DEVOLUAHORRO where DE_ESTADO = 'R' group by 1"):
                devuelto[sub] += cent(monto)
    db = bases[-1][1]
    deudas, a_favor = [], []
    porco = defaultdict(list)
    for f in db.execute("select KA_IDCO, KA_IDAUX, KA_OP, KA_FECHA, KA_MN from OI_KARDEX"):
        porco[f[0]].append(f)
    for co, filas in sorted(porco.items()):
        pagado = -sum(cent(f[4]) for f in filas if f[2] == "A")
        pend, sobra = cuotas_pendientes([(dia(f[3]), cent(f[4])) for f in filas if f[2] == "C"], pagado)
        cab = db.execute("select CO_FECHA_VE, CO_DOC, CO_DOCUMEN, CO_MND from OI_COBRANZA where CO_ID = ?", (co,)).fetchone()
        concepto = " + ".join(texto(d[0]) for d in db.execute("select DE_DESC from OI_DETALLE where DE_IDCO = ? order by DE_ID", (co,)))
        nombre, pl, cod = fichas.get(filas[0][1], (None, None, None))
        d = {"origen": co, "nombre": nombre, "placa": pl, "ficha": cod, "fecha": dia(cab[0]), "recibo": f"{cab[1]}-{cab[2]}", "dolares": bool(cab[3]),
             "concepto": concepto, "total": sum(cent(f[4]) for f in filas if f[2] == "C") / 100, "pagado": pagado / 100}
        if sobra > 0:
            a_favor.append({**d, "sobra": sobra / 100})
        elif pend:
            deudas.append({**d, "cuotas": [{"vence": f, "importe": c / 100} for f, c in pend]})
    ahorros = []
    for (sub, pl), por in ahorro.items():
        viejo = por[GESTION] - devuelto.pop(sub, 0)
        if viejo or por[GESTION + 1]:
            nombre, _, cod = fichas.get(sub, (None, None, None))
            ahorros.append({"nombre": nombre, "placa": pl, "ficha": cod, str(GESTION): viejo / 100, str(GESTION + 1): por[GESTION + 1] / 100})
    return {"semanas": {p: dict(c) for p, c in semanas.items()}, "adelantadas": dict(adelantadas), "ahorro": ahorros, "deudas": deudas,
            "a_favor": a_favor, "sin_placa": dict(sin_placa), "fichas_sin_placa": [{"nombre": k or "(sin nombre)", "semanas": n} for k, n in fichas_sin_placa.items()],
            "fichas": [{"nombre": n, "placa": p, "ficha": c} for n, p, c in fichas.values()]}


def main(rutas, carpeta):
    d = os.path.realpath(carpeta)
    while d != os.path.dirname(d):
        if os.path.exists(f"{d}/.git"):
            sys.exit("la carpeta tendrá datos personales: elige una fuera de cualquier repositorio")
        d = os.path.dirname(d)
    os.umask(0o077)
    os.makedirs(carpeta, exist_ok=True)
    bases = [(n, sqlite3.connect(f"file:{r}?mode=ro", uri=True)) for n, r in enumerate(rutas, 1)]
    control, vistos = defaultdict(lambda: [0, 0]), set()
    with open(f"{carpeta}/movimientos.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        for n, db in bases:
            for m in movimientos(n, db):
                w.writerow(m)
                if not m[8]:
                    c = control[f"{m[4][:4]} {m[1]}"]
                    c[0] += 1
                    c[1] += cent(m[15])
    with open(f"{carpeta}/asientos.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        for n, db in bases:
            for a in asientos(n, db, vistos):
                w.writerow(a)
                control[f"{a[2][:4]} asiento"][0] += 1
    v = vivo(bases)
    with open(f"{carpeta}/vivo.json", "w", encoding="utf-8") as f:
        json.dump(v, f, ensure_ascii=False, indent=1)
    salida = {k: {"filas": n, "bs": c / 100} for k, (n, c) in sorted(control.items())}
    # La caja vieja, contada por otro camino: cobros y egresos tienen que dar lo mismo.
    salida["caja"] = {str(n): [round(x or 0, 2) for x in db.execute("select sum(case when CA_MN > 0 then CA_MN end), -sum(case when CA_MN < 0 then CA_MN end) from CT_CAJACHICA").fetchone()] for n, db in bases}
    salida["vivo"] = {"vehiculos_con_semanas": len(v["semanas"]), "semanas": dict(sum((Counter(c) for c in v["semanas"].values()), Counter())),
                      "adelantadas": sum(x["semanas"] for l in v["adelantadas"].values() for x in l), "deudas": len(v["deudas"]),
                      "deudas_bs": round(sum(c["importe"] for d in v["deudas"] for c in d["cuotas"]), 2), "a_favor": len(v["a_favor"]),
                      "ahorro_bs": [round(sum(a[str(g)] for a in v["ahorro"]), 2) for g in (GESTION, GESTION + 1)],
                      "sin_placa": v["sin_placa"]}
    with open(f"{carpeta}/control.json", "w", encoding="utf-8") as f:
        json.dump(salida, f, ensure_ascii=False, indent=1)
    print(json.dumps(salida, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    main(sys.argv[1:4], sys.argv[4])
