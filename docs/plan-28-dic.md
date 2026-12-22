# Plan hasta el 28-dic: alcance completo

| | |
|---|---|
| Fecha | 18-dic-2026 |
| Decisión | El alcance completo de P1 se entrega el 28-dic. No se recorta (CTO, 18-dic) |
| Punto de partida | 54 de 164 puntos construidos: 24 cerrados y 30 en tareas abiertas |
| Reemplaza | El orden de «Siguiente paso concreto» del handoff |

## Ampliación del 21-dic: nada queda para enero

Decisión del CTO, 21-dic por la noche: «nada queda planificado para enero, todo será para el 28». Deja sin efecto las fechas de P2 (enero) y P3 (febrero) del backlog y todo «se deja para enero» de los demás planes. Se interpreta que incluye P3, que tenía fechas entre el 25-ene y el 20-feb.

**Lo que falta, en puntos:** P1 45, P2 83, P3 77. Son **205**, más lo pedido el 21-dic, que no está estimado (correlativos anuales, nivelación de varias gestiones, pase automático a banco).

**Riesgo, avisado al CTO:** entre el 18 y el 21-dic se construyeron 65 puntos, unos 16 por día. Entre el 22 y el 27 harían falta 34 por día, el doble. A ese ritmo entran unos 96: P1 completo y algo más de la mitad de P2. Por eso el orden de abajo importa: si algo no llega, es lo último de la lista. Los controles y las pruebas no se recortan para ganar tiempo.

| Orden | Bloque | Historias |
|---|---|---|
| 1 | En curso: cuentas por cobrar y pagar, correlativos anuales, nivelación y frecuencias | CXC-01/02, CXP-01/02 |
| 2 | Lo que se usa el primer día y para cerrar diciembre: cierre del día y pase automático a banco, asiento manual y cierre de mes, apertura, devolución de ahorros con su consulta | CTB-04, CTB-03, AHO-02, AHO-03 |
| 3 | Resto de P1: inventario y venta de materiales, dólares y comprobantes, monitoreo, contingencia | INV-01, AUX-04/05, COM-01, DEV-03, CNT-01 |
| 4 | Corregir errores de días anteriores y entregar el Canastón | ROL-03, KAR-05, ARQ-06, CXC-05, CAN-01 |
| 5 | Estados financieros e informe a las bases | EF-10, EF-01, EF-02, EF-07, EF-08, CC-02 |
| 6 | Cartera, ficha del socio, aportes, conciliaciones | CXC-03/04, CXP-03/04, SOC-01/02, APO-01, CONC-01, BAN-02 a 05, KAR-04 |
| 7 | Inventario valorizado y moneda extranjera | INV-02/03, FX-02, EXT-01 a 04 |
| 8 | Cierre de gestión, activos y resto de estados financieros | CTB-09, CTB-05, EF-32, ACT-01 a 03, EF-03 a 06 ([`plan-cierre-gestion.md`](plan-cierre-gestion.md)) |
| 9 | Planillas y lo demás | PLA-01 a 03, CTB-07, COM-02, BEN-01, DASH-01, SEG-01, SEG-02, SEG-04 |
| 10 | Pruebas y entrega | QA-01 a 04, IMP-01, IMP-02, CAP-01. QA-01, QA-03, IMP-01 y CAP-01 conservan su fecha (26 y 27) |

**No depende solo del desarrollo:** planillas necesita la respuesta de DEC-09 (régimen, bono de antigüedad, formatos); el tipo de cambio automático, el acceso al servicio del BCB; el acta de IMP-02, la firma del sindicato. Se construye con parámetros y se deja listo para completar.

## Orden de trabajo de P1 (18-dic)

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
