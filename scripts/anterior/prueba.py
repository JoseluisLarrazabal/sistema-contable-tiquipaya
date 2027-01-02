"""Prueba del lector y del preparador con una base inventada: python3 -I scripts/anterior/prueba.py"""
import importlib.util
import io
import json
import os
import sqlite3
import tempfile

AQUI = os.path.dirname(os.path.abspath(__file__))


def modulo(nombre):
    spec = importlib.util.spec_from_file_location(nombre, f"{AQUI}/{nombre}.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


leer, prep = modulo("leer"), modulo("preparar")

# --- lector: comillas dobladas, saltos dentro de un texto, CAST, NULL y negativos
m = leer.leer_fila("INSERT [dbo].[T] ([A], [B], [C], [D]) VALUES (N'O''Hara,\n(x)', CAST(-1.50 AS Decimal(18, 2)), NULL, CAST(N'2026-01-02T00:00:00.000' AS DateTime))")
assert m == ("T", ["A", "B", "C", "D"], ["O'Hara,\n(x)", -1.5, None, "2026-01-02T00:00:00.000"]), m
assert leer.leer_fila("INSERT [dbo].[T] ([A]) VALUES (N'a medias)") is None

# --- reglas sueltas
assert prep.placa("(0) 1234-abc") == prep.placa("1234 ABC") == "1234ABC" and prep.placa("0") is None
assert prep.gestion_de("10000", "F", 2025, "2026-12-01") == 2026 and prep.gestion_de("10000", "F", 2025, "2025-12-01") == 2025
assert prep.gestion_de("10000", "C", 2027, "2026-12-29") == 2027
c = [("2026-03-01", 10000), ("2026-02-01", 10000), ("2026-04-01", 10000)]
assert prep.cuotas_pendientes(c, 15000) == ([("2026-03-01", 5000), ("2026-04-01", 10000)], 0)
assert prep.cuotas_pendientes(c, 30500) == ([], 500)

# --- de punta a punta, con tres bases inventadas
ESQUEMA = {
    "IN_PROVEEDOR": "PR_IDSUB PR_NOMBRE PR_CODIGO", "OI_DETALLE": "DE_ID DE_IDCO DE_COD DE_DESC DE_CANTI DE_IMPORTE_T",
    "OI_COBRANZA": "CO_ID CO_IDSUB CO_CLIENTE CO_FECHA_VE CO_DOC CO_DOCUMEN CO_ESTADO CO_TOTFAC CO_TOTCOB CO_DETALLE CO_GESTION CO_MND",
    "CT_CAJACHICA": "CA_ID CA_FECHA CA_CUENTA CA_DESC CA_PROVEE CA_NROFAC CA_PAGO CA_MN CA_IDCO",
    "CT_CONTABIL": "CN_SERIE CN_CTA CN_NOM", "CT_DOCUMENT": "DC_SERIE DC_TIP DC_NUM DC_FECHA DC_GLOSA DC_NULO",
    "CT_TRANSA": "TR_ID TR_CORR TR_SERCTA TR_GLOSA TR_MN",
    "OI_DEVOLUAHORRO": "DE_ID DE_IDSOC DE_FECHA DE_MONTO DE_DETALLE DE_ESTADO DE_NRO",
    "OI_KARDEX": "KA_IDCO KA_IDAUX KA_OP KA_FECHA KA_MN", "IN_INVENTARIO": "IN_CODIGO IN_NOMBRE IN_UNIDAD IN_STOCK IN_PRECOSTO IN_PREVENTA"}
asiento = {"CT_CONTABIL": [(1, "111", "Caja"), (2, "411", "Ingreso")], "CT_DOCUMENT": [(9, "CI", 1, "2025-01-05", "Cobro", 0)],
           "CT_TRANSA": [(9, 1, 1, "x", 90.0), (9, 2, 2, "x", -90.0)]}
socio = [(1, "SOCIO DE PRUEBA", "(0) 1234-ABC"), (2, "OTRO DE PRUEBA", "5678DEF")]
datos = [
    {"IN_PROVEEDOR": socio, "OI_COBRANZA": [(1, 1, "SOCIO DE PRUEBA", "2022-06-01", "HR", 1, "C", 90.0, 90.0, "", None, 0)],
     "OI_DETALLE": [(1, 1, "10000", "HOJA", 1.0, 90.0)], "CT_CAJACHICA": [(1, "2022-06-01", "Ventas", "", "", "1", "E", 90.0, 1)]},
    # En enero el primer socio tenía otra placa, y el código 2 era de otra persona.
    {"IN_PROVEEDOR": [(1, "SOCIO DE  PRUEBA (baja)", "9999ZZZ"), (2, "TERCERO DE PRUEBA", "4444XYZ")], **asiento,
     "OI_COBRANZA": [(3, 2, "TERCERO DE PRUEBA", "2026-01-10", "HR", 9, "C", 90.0, 90.0, "", 2026, 0), (1, 1, "SOCIO DE PRUEBA", "2026-01-10", "HR", 1, "C", 90.0, 90.0, "", 2026, 0),
                                                      (2, 1, "SOCIO DE PRUEBA", "2026-01-10", "AH", 1, "C", 10.0, 10.0, "", 2026, 0)],
     "OI_DETALLE": [(3, 3, "10000", "HOJA", 1.0, 90.0), (1, 1, "10000", "HOJA", 1.0, 90.0), (2, 2, "40000", "AHORRO", 1.0, 10.0)],
     "CT_CAJACHICA": [(1, "2026-01-10", "Ventas", "", "", "1", "E", 90.0, 1), (2, "2026-01-10", "Ventas", "", "", "1", "E", 10.0, 2),
                      (3, "2026-01-10", "Ventas", "", "", "9", "E", 90.0, 3)]},
    {"IN_PROVEEDOR": socio, **asiento,
     "OI_COBRANZA": [(1, 1, "SOCIO DE PRUEBA", "2026-05-02", "HP", 1, "F", 180.0, 180.0, "", 2025, 0),  # pasadas: son de 2026
                     (2, 1, "SOCIO DE PRUEBA", "2026-12-29", "HR", 2, "C", 90.0, 90.0, "", 2027, 0),
                     (3, 1, "SOCIO DE PRUEBA", "2026-05-02", "HR", 3, "N", 90.0, 90.0, "", 2026, 0),  # anulado: no cuenta
                     (4, 2, "OTRO DE PRUEBA", "2026-05-02", "CC", 1, "C", 300.0, 0.0, "", 2026, 0),  # a crédito, en tres cuotas
                     (5, 2, "OTRO DE PRUEBA", "2026-05-03", "AH", 2, "C", 20.0, 20.0, "", 2026, 0)],
     "OI_DETALLE": [(1, 1, "10000", "HOJA", 2.0, 180.0), (2, 2, "10000", "HOJA", 1.0, 90.0), (3, 3, "10000", "HOJA", 1.0, 90.0),
                    (4, 4, "10012", "PLAN DE PAGOS", 1.0, 300.0), (5, 5, "40000", "AHORRO", 1.0, 20.0)],
     "CT_CAJACHICA": [(1, "2026-05-02", "Ventas", "", "", "1", "E", 180.0, 1), (2, "2026-12-29", "Ventas", "", "", "2", "E", 90.0, 2),
                      (3, "2026-06-01", "Cobranza CxC", "", "OTRO DE PRUEBA", "1", "E", 150.0, 0), (4, "2026-06-02", "LUZ", "Mes de mayo", "EMPRESA", "7", "B", -50.0, 0),
                      (5, "2026-05-03", "Ventas", "", "", "3", "E", 20.0, 5)],
     "OI_DEVOLUAHORRO": [(1, 2, "2026-12-01", 5.0, "", "R", 1), (2, 2, "2026-12-01", 15.0, "", "N", 2)],
     "OI_KARDEX": [(4, 2, "C", "2026-06-01", 100.0), (4, 2, "C", "2026-07-01", 100.0), (4, 2, "C", "2027-01-01", 100.0), (4, 2, "A", "2026-06-01", -150.0)],
     "IN_INVENTARIO": [("M1", "LETRERO", "PZA", 3, 10.0, 15.0), ("M2", "AGOTADO", "PZA", 0, 10.0, 15.0)]}]
with tempfile.TemporaryDirectory() as d:
    rutas = []
    for n, tablas in enumerate(datos, 1):
        rutas.append(f"{d}/{n}.db")
        db = sqlite3.connect(rutas[-1])
        for t, cols in ESQUEMA.items():
            cols = [c for c in cols.split() if not (n == 1 and c == "CO_GESTION")]
            db.execute(f"create table {t} ({','.join(cols)})")
            for f in tablas.get(t, []):
                f = f[:10] + f[11:] if n == 1 and t == "OI_COBRANZA" else f
                db.execute(f"insert into {t} values ({','.join('?' * len(f))})", f)
        db.commit()
        db.close()
    import contextlib
    with contextlib.redirect_stdout(io.StringIO()):
        prep.main(rutas, f"{d}/sale")
    v, k = (json.load(open(f"{d}/sale/{x}.json")) for x in ("vivo", "control"))
    filas = list(prep.csv.reader(open(f"{d}/sale/movimientos.csv", encoding="utf-8")))
assert v["semanas"] == {"1234ABC": {"hoja": 3}, "4444XYZ": {"hoja": 1}}, v["semanas"]
assert v["adelantadas"] == {"1234ABC": [{"cobra": "hoja", "semanas": 1, "fecha": "2026-12-29", "recibo": "HR-2"}]}
assert [(a["placa"], a["2026"], a["2027"]) for a in v["ahorro"]] == [("5678DEF", 15.0, 0.0)], v["ahorro"]
assert [x["cuotas"] for x in v["deudas"]] == [[{"vence": "2026-07-01", "importe": 50.0}, {"vence": "2027-01-01", "importe": 100.0}]]
assert [x["codigo"] for x in v["material"]] == ["M1"]
# La venta a crédito no suma; su pago sí. El anulado queda en el historial y fuera del total.
assert k["2026 cobro"] == {"filas": 8, "bs": 630.0} and k["2026 egreso"]["bs"] == 50.0, k
assert sum(cobros[0] for cobros in k["caja"].values()) == 90 + 630.0
assert k["2025 asiento"]["filas"] == 1, "la tercera base repite el asiento de la segunda"
assert sum(f[8] == "True" for f in filas) == 2 and len({tuple(f[:4]) for f in filas}) == len(filas)
print("bien")
