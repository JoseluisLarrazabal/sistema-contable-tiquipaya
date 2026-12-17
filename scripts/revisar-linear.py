#!/usr/bin/env python3
"""Revisa los issues asignados en Linear: comenta el resultado y marca Done solo los que cumplen.

Uso:
  LINEAR_API_KEY=lin_api_... python3 scripts/revisar-linear.py
  LINEAR_API_KEY=... python3 scripts/revisar-linear.py --dry-run

Es idempotente: si un issue ya tiene un comentario que empieza con
"Revisión de criterios —", no lo vuelve a publicar.
"""
import json
import os
import sys
import urllib.request

ENDPOINT = "https://api.linear.app/graphql"
KEY = os.environ.get("LINEAR_API_KEY", "")
DRY_RUN = "--dry-run" in sys.argv

# Issue -> (comentario, cumple_criterios)
REVISIONES = {
    "SIS-115": (
        """Revisión de criterios — **CUMPLE**.

Evidencia: `docs/entrega/decisiones/DEC-14-ahorro.md`.

- [x] Fecha de devolución 2026: 28–31 de diciembre de 2026.
- [x] Saldos al 28-dic: sí quedan; se devuelven el 28-dic.
- [x] Retiros parciales: sí, con autorización del Administrador (ADM).
- [x] Cobro conjunto hoja + ahorro: registran contadora y auxiliar.
- [x] Decisión de alcance marcada: AHO-03 se adelanta al MVP.

Pendiente solo formal: completar "Respondido por / Fecha / Validado por CTO / Evidencia adjunta" en el documento.""",
        True,
    ),
    "SIS-118": (
        """Revisión de criterios — **NO CUMPLE COMPLETO**.

Evidencia: `docs/entrega/decisiones/DEC-06-impresion-arqueo.md`.

Hecho:
- [x] Ancho de papel 8 cm × 10 cm, rollo térmico.
- [x] Denominaciones Bs y USD 100/50; confirmado que solo se usan billetes de USD 100 y 50.
- [x] Muestras de hoja de ruta, recibo de ahorro y venta de materiales existentes en `docs/Sindicato_Archivos/REPORTES/`.
- [x] Formato de arqueo: intuitivo en el sistema.

Falta:
- [ ] Modelo de impresora (sigue "Pendiente"; también marca, conexión, driver/SO).
- [ ] Confirmar firma de la contadora, supervisión del administrador y si banco/cheques van aparte en el arqueo.
- [ ] Bloque "Aprobación" vacío (respondido por, fecha, validado por CTO, evidencia).""",
        False,
    ),
    "SIS-117": (
        """Revisión de criterios — **NO CUMPLE AÚN**.

Evidencia: `docs/entrega/decisiones/DEC-03-tarifario.csv`, `docs/entrega/demo/conceptos.csv`, `docs/entrega/demo/tarifas.csv`.

Problema principal: el CSV `DEC-03-tarifario.csv` contiene precios y referencias reales del tarifario (montos por gestión 2025/2026, códigos y nombres de conceptos reales). El issue pide no copiar precios reales ni el tarifario vigente. Además la entrega pedida es una lista en este issue, y no está publicada aquí.

Hecho:
- [x] Lista de conceptos y tarifas ficticias para DEMO-01 en `docs/entrega/demo/`.

Falta:
- [ ] Reemplazar el CSV por la estructura y reglas: tipos de cobro, precio fijo o variable, si depende de línea o vehículo, vigencia, y quién cobra (AUX vs contadora).
- [ ] Eliminar precios y referencias reales del repositorio.
- [ ] Publicar la lista de conceptos ficticios y reglas en este issue (como pide la tarea).""",
        False,
    ),
    "SIS-134": (
        """Revisión de criterios — **NO CUMPLE AÚN**.

Evidencia: `docs/entrega/demo/` (CSVs y `cargar-demo.sh`).

Hecho:
- [x] Datos ficticios de usuarios de 3 roles, plan de cuentas, fondos, cajas, conceptos, tarifas, socios y vehículos.
- [x] Los datos básicos se crean con RPCs.
- [x] El script solo permite BD local y limpia/re-ejecuta la org demo.
- [x] Sin nombres, carnets ni placas reales.

Falta:
- [ ] `operaciones.csv` no se carga (el script lo deja pendiente de AUX-01/OPE-01): el comando único aún no deja operaciones.
- [ ] Usa inserciones directas en `auth.users`, `app.org` y `app.usuario_rol`, contra el criterio de crear los datos con las mismas funciones del sistema.
- [ ] No hay escenarios documentados por funcionalidad con resultado esperado (kardex/Canastón, inventario/compras, CxC/CxP, préstamo USD, banco/conciliación, planilla, activos, cierre).
- [ ] No hay segundo comando explícito para dejar la base vacía (solo limpieza al re-ejecutar).""",
        False,
    ),
    "SIS-56": (
        """Revisión de criterios — **NO CUMPLE AÚN**.

Evidencia: `docs/entrega/qa/QA-03-conciliacion.csv`, `docs/entrega/demo/operaciones.csv`.

Falta:
- [ ] No hay un día ficticio completo dentro de DEMO-01 con totales esperados calculados a mano antes de la prueba (`operaciones.csv` tiene solo 4 movimientos).
- [ ] La matriz usa las cifras reales de los reportes del 3-nov. El issue reorientado pide no cargar importes reales: solo la forma de referencia.
- [ ] No se compararon los totales del sistema nuevo porque REP-04 aún no existe.
- [ ] No consta la respuesta de la contadora sobre si el reporte general incluye el ahorro o lo muestra aparte.""",
        False,
    ),
    "SIS-23": (
        """Revisión de criterios — **NO CUMPLE AÚN**.

Evidencia: `docs/entrega/comprobantes/COM-01-comparacion.csv`.

Hecho:
- [x] Matriz campo a campo de hoja de ruta, ahorro y venta de materiales, con diferencias anotadas (usuario, origen y marca COPIA pendientes).

Falta:
- [ ] Todavía no hay recibos impresos por el sistema para comparar contra el formato de la contadora (depende de AUX-06); todas las filas están "Pendiente AUX-06".
- [ ] Ancho/impresora del ticket térmico por confirmar (modelo de impresora pendiente en DEC-06).
- [ ] Confirmar que el recibo muestra usuario y origen.""",
        False,
    ),
    "SIS-57": (
        """Revisión de criterios — **NO CUMPLE AÚN**.

Evidencia: `docs/entrega/uat/matriz-uat.csv` (solo encabezado) y `docs/entrega/uat/acta-caso.md` (plantilla vacía).

Falta:
- [ ] UAT por milestone desde la demo del 18-dic sobre entorno de pruebas con datos DEMO-01.
- [ ] Acta por caso con identificación del escenario ficticio, resultado y observaciones.
- [ ] Casos ejecutados (la matriz aún no tiene filas).""",
        False,
    ),
    "SIS-47": (
        """Revisión de criterios — **NO CUMPLE AÚN**.

Evidencia: `docs/entrega/capacitacion/CAP-01-guion.md`.

Hecho:
- [x] Guion del día simulado preparado.

Falta:
- [ ] Ejecutar la sesión: pasos y evaluación sin marcar, sin fecha ni firmas.
- [ ] Acordar fecha con la auxiliar y la contadora.
- [ ] Confirmar que el día simulado se corre sobre entorno de práctica y no deja datos en el sistema entregado.
- [ ] Depende de ARQ-05 y DEMO-01.""",
        False,
    ),
    "SIS-111": (
        """Revisión de criterios — **NO CUMPLE AÚN**.

Evidencia: `docs/entrega/manuales/IMP-02-manual.md`.

Hecho:
- [x] Índice/plantilla del manual por rol.

Falta:
- [ ] Manual completo con capturas y ejemplos de DEMO-01.
- [ ] Capítulo "Poner en marcha el sistema vacío" con el orden de CFG-01.
- [ ] Capacitación presencial preparada y ejecutada.
- [ ] Acta de aceptación firmada.
- [ ] Módulos cotizados probados con datos ficticios.""",
        False,
    ),
}


def gql(query, variables=None):
    if not KEY:
        raise SystemExit("Falta la variable de entorno LINEAR_API_KEY.")
    req = urllib.request.Request(
        ENDPOINT,
        data=json.dumps({"query": query, "variables": variables or {}}).encode(),
        headers={"Authorization": KEY, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req) as r:
        out = json.load(r)
    if "errors" in out:
        raise RuntimeError(out["errors"])
    return out["data"]


def main():
    data = gql(
        """query {
          viewer { id }
          issues(filter: { assignee: { isMe: { eq: true } } }, first: 50) {
            nodes { id identifier state { name } comments { nodes { body } } }
          }
          workflowStates(first: 50) { nodes { id name type } }
        }"""
    )
    issues = {n["identifier"]: n for n in data["issues"]["nodes"]}
    done_state = next(s for s in data["workflowStates"]["nodes"] if s["type"] == "completed")

    for ident, (body, cumple) in REVISIONES.items():
        issue = issues.get(ident)
        if not issue:
            print(f"{ident}: no asignado a este usuario; se omite")
            continue

        ya_comentado = any(
            c["body"].startswith("Revisión de criterios —") for c in issue["comments"]["nodes"]
        )
        print(f"{ident} [{issue['state']['name']}] cumple={cumple}")

        if DRY_RUN:
            continue

        if ya_comentado:
            print("  comentario ya existe; no se duplica")
        else:
            gql(
                "mutation($input: CommentCreateInput!) { commentCreate(input: $input) { success } }",
                {"input": {"issueId": issue["id"], "body": body}},
            )
            print("  comentario publicado")

        if cumple and issue["state"]["name"] != done_state["name"]:
            gql(
                "mutation($id: String!, $input: IssueUpdateInput!) { issueUpdate(id: $id, input: $input) { success } }",
                {"id": issue["id"], "input": {"stateId": done_state["id"]}},
            )
            print("  estado cambiado a Done")


if __name__ == "__main__":
    main()
