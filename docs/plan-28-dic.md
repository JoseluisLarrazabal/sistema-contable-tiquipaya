# Plan hasta el 28-dic: alcance completo de P1

| | |
|---|---|
| Fecha | 18-dic-2026 |
| Decisión | El alcance completo de P1 se entrega el 28-dic. No se recorta (CTO, 18-dic) |
| Punto de partida | 54 de 164 puntos construidos: 24 cerrados y 30 en tareas abiertas |
| Reemplaza | El orden de «Siguiente paso concreto» del handoff |

## Orden de trabajo

Lo que la contadora marcó como indispensable va primero. Cada bloque termina mergeado, con CI verde y revisado.

| Días | Bloque | Issues |
|---|---|---|
| 18–19 | Cerrar lo que está en revisión: calendario, configuración inicial, egresos (en ese orden) | OPE-02, CFG-01a |
| 19–20 | Reparto por fondo, nivelación, frecuencias; conceptos, reglas y tarifas | CC-01, KAR-03, AUX-02, CFG-01b |
| 20–21 | Otros ingresos y reposición, anulación del mismo día, apertura y arqueo; usuarios y carga del plan de cuentas | OPE-01, AUX-03, ROL-02, ARQ-01 a 05, CFG-01c |
| 22 | Producción y respaldo con restauración probada; ticket térmico de ahorro | DEV-03, SEG-03, AHO-01 |
| 22–23 | Los cuatro reportes diarios; tipo de cambio; bancos y traspasos | REP-01 a 04, FX-01, BAN-01, COM-01, NUM-02 |
| 23–24 | Inventario y venta de materiales; cuentas por cobrar y por pagar | INV-01, AUX-04/05, CXC-01/02, CXP-01/02 |
| 25–26 | Libro diario, mayor, sumas y saldos; apertura; kardex y Canastón | CTB-06, CTB-03, KAR-01/02 |
| 26 | Día completo con datos ficticios, prueba con la contadora y contingencia. **Desde la noche solo entran correcciones** | QA-01, QA-03, QA-05, IMP-01, CNT-01 |
| 27 | Ensayo en producción con la base vacía, capacitación, series y primer número | CAP-01 |
| 28 | Arranque | |

Los correlativos anuales tienen que estar antes del 1-ene.

## Lo que no depende del desarrollo

| Qué | Quién | Hasta |
|---|---|---|
| Proyecto de Supabase y de Vercel para producción (uno de cada uno; el staging es local). Detalle: [`plan-produccion.md`](plan-produccion.md) | CTO | 21-dic |
| Anticipo de hojas y reparto por fondo (DEC-24, DEC-25) | Contadora, por Anett | 22-dic |
| Revisión del plan de cuentas (DEC-26) | Contadora, por Anett | 23-dic |
| Hoja de ruta preimpresa en blanco | CEO o contadora | 23-dic |
| Impresoras: modelo de la térmica de 8 cm y de la de hojas | Contadora, por Anett | 22-dic |
| Prueba (26-dic) y capacitación (27-dic): hora y participantes | CEO | 22-dic |

Sin respuesta en la fecha se usa la propuesta escrita en cada issue, y se ajusta por configuración.

## Reglas para llegar

- Como máximo tres ramas a la vez. Dos ramas no reescriben la misma función de base de datos: el 18-dic, calendario y egresos chocaron en `imprimir_recibos` sin que git avisara.
- Los controles no se recortan. La revisión del 18-dic encontró fallos graves en egresos y en configuración que las pruebas no habían detectado.
- Cada corte deja el handoff al día, con rama y siguiente paso, para retomar desde cualquier sesión.
- Si un bloque se atrasa más de un día, se avisa al CTO ese mismo día.
