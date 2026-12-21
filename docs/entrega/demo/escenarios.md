# DEMO-01 — Escenarios y resultados esperados

Todos los datos son ficticios. El cargador oficial es `pnpm db:demo` (`supabase/demo.sql`). La carga de escenarios de QA-03 se hace con `bash docs/entrega/demo/cargar-demo.sh` (usa RPC públicas y la función interna de registro del sistema; solo base local). Para dejar la base local vacía otra vez: `bash docs/entrega/demo/limpiar-demo.sh`.

Usuarios demo (contraseña `Demo-demo-2026`):

| Rol | Correo |
|---|---|
| ADM | admin.demo@example.test |
| CON | contadora.demo@example.test |
| AUX | auxiliar.demo@example.test |

## 1. Datos base cargados

| Entidad | Cantidad | Detalle ficticio |
|---|---:|---|
| Usuarios | 3 | ADM, CON y AUX |
| Líneas | 2 | LINEA-DEMO-01, LINEA-DEMO-02 |
| Socios | 6 | incluye 2 homónimos (DEMO-SOC-0001 y DEMO-SOC-0004), un socio con 2 vehículos (DEMO-SOC-0003) y un proveedor (DEMO-SOC-0005) |
| Vehículos | 5 | 4 vigentes y 1 dado de baja (DEMO-VEH-0005) |
| Plan de cuentas | 14 cuentas | plan `DEMO-V1`, vigente desde 2026-01-01 |
| Fondos | 1 | ADMIN |
| Cajas | 2 | ING (ingresos BOB) y AHO (ahorro BOB) |
| Conceptos | 8 | HOJA, AHORRO, FRECUENCIA (radiomóvil), REPOSICION, PANTER, LETRERO, ALQUILER, EGRESO |
| Tarifas | 6 | HOJA con dos vigencias; el resto con una |
| Operaciones | 11 | 6 recibos de cobro (5 HR + 1 AH) y 5 operaciones de otros ingresos/egreso |
| Asientos | 11 | todos contabilizados; 0 pendientes |

La frecuencia anual de volqueta es un concepto distinto de la frecuencia radiomóvil. Se documenta como caso adicional en la sección 6; se agregará al cargador cuando se pida en un issue.

## 2. Escenario: socios, vehículos, placas y titularidad (ID-01/ID-02)

| Qué prueba | Datos de entrada | Resultado esperado |
|---|---|---|
| Homónimos permitidos | DEMO-SOC-0001 y DEMO-SOC-0004 se llaman «Socio Demo Uno» y tienen documentos distintos | El sistema crea las dos personas y no las mezcla |
| Socio con varios vehículos | DEMO-SOC-0003 es titular inicial de DEMO-VEH-0003 y DEMO-VEH-0004 | Ambos vehículos aparecen ligados al socio; el kardex de hojas es independiente por vehículo |
| Cambio de placa | DEMO-VEH-0002 cambia de `ZZZ0002` a `ZZZ9002` desde 2025-01-15 | La placa vigente actual es `ZZZ9002`; la histórica `ZZZ0002` queda cerrada |
| Cambio de titular | DEMO-VEH-0004 se transfiere de DEMO-SOC-0003 a DEMO-SOC-0006 desde 2025-06-01 | El titular actual es DEMO-SOC-0006; DEMO-SOC-0003 conserva el historial anterior |
| Baja de vehículo | DEMO-VEH-0005 se da de baja el 2025-12-31 | El vehículo queda con baja y sin placa/titular vigentes; no se puede cobrar |

## 3. Escenario: catálogo, tarifas y roles (CAT-01 / DEC-03)

| Qué prueba | Datos de entrada | Resultado esperado |
|---|---|---|
| Precio por tarifa, no por línea/vehículo | HOJA, FRECUENCIA (radiomóvil), REPOSICION, PANTER y LETRERO tienen `importe_libre = false` | El precio sale de `app.tarifa` según la fecha; la línea no puede enviar otro precio |
| Cambio de vigencia | HOJA: 86.40 desde 2026-01-01 y 91.20 desde 2026-07-01 | Una operación de HOJA del 2026-12-16 usa 91.20; una del 2026-03-01 usaría 86.40 |
| AUX solo vende conceptos habilitados | HOJA, FRECUENCIA (radiomóvil), REPOSICION, PANTER y LETRERO tienen `roles_habilitados = {ADM,CON,AUX}` | AUX puede cobrar esos conceptos con tarifa; no puede cobrar AHORRO aparte, ALQUILER ni EGRESO |
| Importe libre | ALQUILER y EGRESO tienen `importe_libre = true` | Quien registra (ADM/CON) indica el importe; no llevan tarifa |
| Fondo analítico | Conceptos de ingreso/material usan el fondo ADMIN | Las líneas guardan el fondo ADMIN y el asiento lo conserva |
| Frecuencias con kardex | Radiomóvil: semanal, 52 por gestión, kardex propio, mínimo 52, tarifa configurable (ficticia en la demo). Volqueta: anual, en diciembre, un solo pago por gestión, importe fijado por la contadora (ficticio en la demo) | Radiomóvil no aplica mínimo 48, Canastón ni bloqueo. Volqueta bloquea el segundo pago de la gestión |
| Solo la contadora cambia precios | Precio estable o vigente | Solo CON cambia precios; un precio estable pide una confirmación adicional. ADM y AUX no cambian precios |

## 4. Escenario: cobro de hoja de ruta y ahorro (AUX-01)

La fecha de ejecución de la demo es la del día en que se corre. El 16-dic-2026 la cartera de semanas cobrables permite tomar 4 semanas para DEMO-VEH-0001 y 1 semana para DEMO-VEH-0002. Los importes de hoja usan la tarifa vigente (91.20).

| Qué prueba | Datos de entrada | Resultado esperado |
|---|---|---|
| Cobro de varias semanas + ahorro | DEMO-VEH-0001, 4 semanas, ahorro Bs 15.00, total visto Bs 379.80 | 4 recibos HR de Bs 91.20 (total Bs 364.80) y 1 recibo AH de Bs 15.00, todos con el mismo `grupo_id`; total Bs 379.80; 4 filas nuevas en `app.kardex_hoja` |
| Cobro sin ahorro | DEMO-VEH-0002, 1 semana, sin ahorro, total visto Bs 91.20 | 1 recibo HR de Bs 91.20; no crea recibo AH |
| Una hoja = un recibo | Cobro de 4 semanas | 4 números HR distintos, una semana del calendario operativo por recibo; no un solo recibo con 4 semanas |
| Semana repetida | Intentar cobrar otra vez la semana actual de DEMO-VEH-0001 | El sistema rechaza con «la semana X de 2026 ya está pagada» y muestra el recibo HR que la pagó |
| Total esperado desactualizado | Enviar un total distinto al de tarifa × semanas + ahorro | El sistema rechaza y no registra nada |
| Reimpresión | Imprimir dos veces el mismo recibo | La primera sale original; la segunda sale marcada `COPIA` y no crea un cobro nuevo |
| Contabilidad | Cobros de hoja y ahorro | 6 asientos generados (4 HR, 1 AH y 1 HR), sin operaciones pendientes |
| Hoja del 28-dic-2026 | Hoja de la gestión 2027 con fecha real 2026-12-28 | Es la semana 01 de 2027; la fecha real 2026-12-28 se conserva |
| Calendario de 52 semanas | Gestión 2027 | La semana 52 empieza el 20-dic-2027; su sábado 25-dic-2027 es el último día para nivelar el Canastón |
| Correlativos anuales | Primera operación del 01-ene-2027 | El primer asiento de 2027 es el número 1; los asientos de 2026 no cambian |

## 5. Escenario: día completo de caja (QA-03 / DEMO-01)

Fecha de referencia de la prueba: 16-dic-2026. Los resultados esperados se calculan antes de ejecutar y se comparan con la carga de DEMO-01.

| # | Operación | Caja | Importe esperado (Bs) | Recibo / serie |
|---|---|---|---:|---|
| 1-4 | 4 hojas de ruta DEMO-VEH-0001 | ING | 4 × 91.20 = 364.80 | 4 × HR |
| 5 | Ahorro DEMO-VEH-0001 | AHO | 15.00 | 1 × AH |
| 6 | 1 hoja de ruta DEMO-VEH-0002 | ING | 91.20 | 1 × HR |
| 7 | Frecuencia radiomóvil semanal DEMO-VEH-0002 | ING | 31.50 | 1 × MV |
| 8 | Reposición DEMO-VEH-0003 | ING | 17.25 | 1 × MV |
| 9 | 2 panter DEMO-VEH-0003 | ING | 2 × 44.60 = 89.20 | 1 × MV |
| 10 | Alquiler libre | ING | 60.00 | 1 × MV |
| 11 | Egreso a proveedor | ING | -40.00 | 1 × EG |

Totales esperados:

| Caja | Ingresos | Egresos | Saldo |
|---|---:|---:|---:|
| Ingresos BOB | 653.95 | 40.00 | 613.95 |
| Ahorro BOB | 15.00 | 0.00 | 15.00 |

Resultado obtenido al cargar DEMO-01 el 16-dic-2026: ING 613.95 y AHO 15.00 (coincide). La conciliación formal contra reportes (REP-04) queda pendiente de que exista el reporte; ver `docs/entrega/qa/QA-03-conciliacion.csv`. Pregunta abierta a la contadora: si el reporte general debe incluir el ahorro o mostrarlo aparte (regla de formato).

## 6. Casos de las entregas 01 y 02 (todos ficticios)

Estos casos se agregan a `docs/entrega/qa/QA-03-dia-esperado.csv` y a `docs/entrega/uat/matriz-uat.csv`. Son pruebas separadas del día base del 16-dic-2026; no se suman a sus totales.

| Caso | Datos ficticios | Resultado esperado |
|---|---|---|
| Semana operativa | Hoja del 28-dic-2026 | Es la semana 01 de 2027; la fecha real 2026-12-28 se conserva |
| Calendario de 52 semanas | Gestión 2027 | Semana 52 empieza el 20-dic-2027; sábado 25-dic-2027 es el último día para nivelar el Canastón |
| Primer asiento de 2027 | Operación del 01-ene-2027 | Asiento número 1 de 2027; los asientos de 2026 no cambian |
| Frecuencia radiomóvil | Semanal, 52 por gestión, Bs 31.50 ficticio | Kardex propio, mínimo 52 y lista de quién debe la semana; no aplica mínimo 48, Canastón ni bloqueo |
| Frecuencia volqueta | Anual, diciembre, Bs 75.00 ficticio | Un solo pago por gestión; el segundo intento se bloquea |
| Nivelación bloquea: 45 hojas | Vehículo con 45 hojas de 2026 | No puede comprar la semana 1 de 2027 hasta comprar 3 semanas de la gestión anterior |
| Nivelación bloquea: sin compras | Vehículo sin compras en todo el año | Debe pagar 52 hojas de la gestión anterior antes de comprar la nueva |
| Nivelación bloquea: vuelve en febrero | Vehículo que vuelve en febrero | Primero nivela la gestión anterior; después puede comprar |
| Abono de Bs 45 | Intento de abono parcial | Se rechaza: no cubre una hoja completa |
| Cobro parcial de CxC | CxC de Bs 270; cobro de Bs 90 | Saldo Bs 180; el cobro no aumenta ingreso |
| Interés mensual de préstamo | Interés ficticio de Bs 50 | Interés separado; el capital no baja |
| Recibo de ahorro en térmica | Ahorro Bs 15.00 ficticio | Ticket térmico 8 × 10 cm solo para AH; hoja y ahorro siguen separados |
| Ahorro: recepción y devolución | Recepción cierra el 30-nov y se reanuda en la semana 1 (28-dic-2026) | Devolución ordinaria: campaña de ~2 semanas fijada por la dirigencia con comunicado; recibo de la secretaria especial. Devolución anticipada: solo venta de línea o emergencia de salud, con carta, por la contadora. No son retiros parciales del ADM |
| Usuarios y permisos | Un usuario por persona | Perfiles: contadora, auxiliar, secretaria especial (ahorros), delegado que vende hojas pero no edita, comisión fiscalizadora de solo lectura y superadministrador. Nunca una cuenta compartida |
| Precios | Cambio de precio por rol | Solo la contadora cambia precios; un precio estable pide confirmación adicional; ADM y AUX no pueden |
| Impresión por lotes | Varios recibos con filtros | La contadora puede emitir varios recibos juntos con filtros, sin duplicar cobros |

## 7. Escenarios de módulos pendientes de implementación

Estos escenarios están documentados para que DEMO-01 crezca con cada módulo. No se cargan todavía porque las RPC del módulo no existen en `main`.

| Módulo | Escenario | Datos de entrada (ficticios) | Resultado esperado | Estado |
|---|---|---|---|---|
| Kardex y Canastón (KAR-01/02/03) | Vehículo con 45 hojas en 2026 intenta comprar la semana 1 de 2027 | 45 hojas de 2026 | No puede comprar hasta nivelar 3 semanas de 2026; el Canastón exige 48 hojas (o 52 si no trabajó todo el año) | Pendiente módulo |
| Frecuencia radiomóvil (KAR-01) | Semana 1 de 2027 | Bs 31.50 ficticio | Kardex propio, mínimo 52, lista de quién debe la semana; sin mínimo 48, Canastón ni bloqueo | Pendiente módulo |
| Frecuencia volqueta (CAT-01) | Diciembre de 2026 | Bs 75.00 ficticio | Un solo pago por gestión; segundo intento bloqueado | Pendiente módulo |
| Inventario y compras (INV-01/02, CXP-01) | Compra de 10 unidades a Bs 20 y luego 10 a Bs 25; venta de 4 | Ingresos: 10 × 20 = 200; 10 × 25 = 250 | Promedio ponderado móvil Bs 22.50; stock 20 valorado en 450; al vender 4: costo Bs 90 y stock final 16 valorado en 360 | Pendiente módulo |
| CxC / CxP (CXC-01/02, CXP-01/02) | Deuda de socio por Bs 270; cobro parcial de Bs 90. Compra a crédito por Bs 3.000; pagos de Bs 1.000 y Bs 500 | CxC 270; cobro 90; CxP 3.000; pagos 1.000 y 500 | Saldo CxC Bs 180; el cobro no aumenta ingreso. Saldo CxP Bs 1.500; los pagos no vuelven a reconocer gasto | Pendiente módulo |
| Préstamo en dólares (FX-02, CXP-01) | Préstamo de USD 1.000 con TC contable 6.96 y TC real 7.00; interés separado | Capital USD 1.000; interés USD 50 | Pasivo en USD 1.000, interés en cuenta separada, diferencia de cambio registrada y nada se recalcula después | Pendiente módulo |
| Banco y conciliación (BAN-01, CONC-01) | Depósito de Bs 500 de caja ING a banco y extracto bancario por Bs 500 | Depósito 500; extracto 500 | El depósito no es ingreso ni gasto; conserva referencia; diferencia de conciliación Bs 0 | Pendiente módulo |
| Planilla (PLA-01..03) | Sueldo ficticio de Bs 3.000 y bono de Bs 300, con descuentos de ley | Sueldo 3.000; bono 300; aportes y deducciones según plantilla | Planilla calcula líquido a pagar y genera el asiento de sueldo; parámetros por vigencia | Pendiente módulo |
| Activos fijos (ACT-01..03) | Equipo por Bs 6.000, vida útil 5 años, sin valor residual | Costo 6.000; vida 60 meses | Depreciación mensual de Bs 100; a los 12 meses depreciación acumulada Bs 1.200 y valor neto Bs 4.800 | Pendiente módulo |
| Cierre de gestión (EF-01..08, CTB-06) | Cerrar los 12 periodos de 2026 y consultar reportes | Gestión 2026 con operaciones del día demo | Periodos cerrados no aceptan operaciones; Sumas y Saldos con Debe = Haber; reportes cuadran con los saldos de cajas | Pendiente módulo |
