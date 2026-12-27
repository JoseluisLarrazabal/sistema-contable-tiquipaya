# Respuestas del CEO al informe contable (23-dic-2026, 16:39 a 21:02)

El CTO le pasó el [informe contable](../entrega/informe-logica-contable.md) y transmitió sus comentarios el 24-dic, con 14 capturas. Las capturas no se versionan. La especificación que adjuntó está en [`especificacion-libro-diario-ceo-v2.md`](especificacion-libro-diario-ceo-v2.md). Plan de cambios: [`plan-28-dic.md`](../plan-28-dic.md).

## Contraste con el sistema

Comprobado en el código y en la base local de pruebas el 24-dic.

| # | Lo que dijo | Cómo está hoy | Qué se hace |
|---|---|---|---|
| 1 | Un solo registro alimenta todo: no solo Balance y Resultados, también los **cinco estados financieros y el informe económico bimestral** | Una sola fuente, sí. Construidos: Balance, Resultados (preliminares) e informe económico (rama lista). **Faltan** flujo de efectivo, cambios en el patrimonio y notas | EF-03, EF-04 y EF-05 pasan a prioridad alta. El informe se corrige |
| 2 | Delegado: habilitarle el ahorro para casos futuros; por ahora «mantené su rol como solo poder ver» | **Vende hojas** y tiene caja de ingresos. No puede cobrar ahorro ni con otra configuración | ROL-06: solo mira. Cobrar (hojas y ahorro, con sus dos cajas) queda apagado y se habilita en Configuración |
| 3 | Garantía de alquiler: «no es que no lleve, es que no es un ingreso» | El registro es correcto: Debe Caja, Haber `2140103`, sin fondo. El texto del informe se prestaba a confusión | Se corrige el texto |
| 4 | Retención por daños: Debe Garantías 1.000; Haber Caja 800 e Ingreso por daños 200 | Hay que armarlo en dos pasos sueltos, y **nada impide devolver más de lo recibido** ni dice qué garantías siguen abiertas | OPE-06 |
| 5 | «Subcuenta = cuenta auxiliar» para nuestro software; Mayor de un socio y de su vehículo | El Mayor es por cuenta. No filtra por persona ni por vehículo | REP-09 (Mayor por persona y vehículo) y CTB-11 (código propio) |
| 6 | ¿El asiento automático de caja a banco considera feriados? | **Sí:** salta sábado, domingo y los feriados cargados en Configuración. El informe no lo decía | Se agrega al informe. Falta cargar los feriados de 2027 (CFG-03) |
| 7 | Excepciones de fuerza mayor: poder modificar el asiento automático si el país para dos días | Se puede anular el pase y hacer el traspaso a mano con la fecha real: dos pasos y sin vínculo. Un asiento registrado no se edita (lo pide también su especificación, §6) | CAJ-02: «Cambiar la fecha del pase» en una sola acción |
| 8 | La tabla «Cuentas que no admiten asiento manual» pasa a «Cuentas de movimiento restringido y ajustes contables controlados»; no limitar a la contadora, limitar la inconsistencia | Ver la tabla de abajo: varias correcciones legítimas **no tienen por dónde registrarse** | CTB-13, BAN-06, INV-03 |
| 9 | ¿Bastaría una alerta de que es un asiento manual de excepción? | No | Ver «Por qué no alcanza con una alerta» |
| 10 | El Diario limitado a 31 días no va: auditores y fiscalizadores pueden pedir todo un año | Tope de 31 días. No tiene otro propósito que el volumen | REP-08: de un día a la gestión completa |
| 11 | Formato del Diario: título, gestión, periodo, «Expresado en bolivianos (Bs)», diez columnas, subtotal por asiento, total general y asientos que se distingan a la vista | Otro formato: el total va en la primera fila, sin subtotal, y todos los asientos se ven iguales | REP-08 |
| 12 | Glosa completa: «Por concepto de venta de hoja de ruta, semana 2, gestión 2027, placa…, según recibo…» | «HR-1 Hoja de ruta». En un egreso tampoco sale la glosa que escribió la contadora | CTB-12. **Antes del 28-dic:** la glosa se graba con el asiento y después no se cambia |
| 13 | Mayor: tarjeta de la cuenta con su naturaleza, cuatro totales, columna Fondo opcional, filas alternas y aviso de saldo consistente | Tiene los datos, con otra presentación | REP-09 |

### Ajustes por cuenta: qué se puede hoy

| Cuenta | Ajuste que pide | Hoy |
|---|---|---|
| Caja | Sobrantes y faltantes, saldo inicial, correcciones | Se puede |
| Bancos | Comisiones, intereses, conciliaciones, regularizaciones | **No se puede.** El banco no admite egreso, ingreso ni asiento manual. Una comisión de Bs 15 no tiene cómo registrarse |
| Por cobrar | Castigos, reclasificaciones, correcciones | Castigo sí (condonación con su gasto). Reclasificar, no. Corregir, solo si no tiene pagos |
| Por pagar | Regularizaciones, condonaciones, correcciones | Condonar sí. Lo demás, solo si no tiene pagos |
| Ahorro | Saldo inicial, correcciones justificadas | Saldo inicial sí. Pasar un ahorro mal cargado de un socio a otro, solo anulando y volviendo a cobrar |
| Inventarios | Faltantes, sobrantes, deterioro, valoración | **No se puede** |
| Garantías | Correcciones, reclasificaciones, saldos iniciales | Se puede con asiento manual, sin control del saldo por persona |
| Activos fijos | Depreciación, deterioro, correcciones | Se puede con asiento manual. La automática es ACT-02 |

### Por qué no alcanza con una alerta

El CEO tiene razón en que el Mayor cuadra: Debe y Haber son iguales. Lo que se rompe es el detalle. Ejemplo: un asiento manual que baja Bs 500 de `1120101` Cuentas por cobrar socios cuadra en el Mayor, pero no dice **qué socio** dejó de deber. En su ficha el socio sigue debiendo los Bs 500 y la ventanilla se los vuelve a cobrar. Una alerta avisa, pero la diferencia queda.

Por eso el ajuste no se prohíbe, se completa: la contadora elige la cuenta y el sistema le pide además el socio, la deuda, el artículo o el banco. Con eso cuadran los dos. Es lo mismo que dice su especificación, §6: «impedir asientos manuales libres, pero permitir ajustes controlados».

## Lo que choca y hay que resolver

1. **Firma del arqueo.** El 22-dic: «supervisor de arqueo, solo el delegado». El 23-dic: el delegado no hace nada. Si no hace nada, falta decir quién firma como supervisor. Va en DEC-43. Mientras tanto queda la línea de firma, sin nombre de cargo fijo. **Resuelto el 24-dic:** firma el delegado, en el papel ([respuestas](respuestas-contadora-2026-12-24.md)).
2. **Traspasos entre fondos** (SIS-147): también se le avisan al delegado y los firma. Mismo asunto.
3. **Diez columnas.** La tabla que pide no incluye Persona ni Dólares, que hoy están. Se conservan dentro de la fila: la persona bajo la cuenta, y los dólares con su tasa.
4. **Ejemplos del Mayor y del Diario.** Muestran a la auxiliar recibiendo una garantía y pagando gastos. Son ilustrativos (lo dice la especificación): se mantiene que los alquileres y los egresos son de la contadora.
5. **Número de comprobante.** El ejemplo usa `ING-2027-000001`. Se conservan las series aprobadas por la contadora (`HR`, `AH`, `EG`, `RC`…) con el año: `HR-2027-000001` (NUM-03). El número del Diario tiene que ser el que está en el recibo.
6. **Colores.** Pide usar los del sistema, no los de la propuesta: se usan los que ya tiene.

## Cómo quedó cada punto (25-dic)

Comprobado en `main` y aplicado en producción. La columna «Cómo está hoy» de arriba describe el sistema **antes** de los cambios.

| # | Qué hace ahora el sistema | Dónde se ve | Prueba |
|---|---|---|---|
| 1 | Un solo registro alimenta los cinco estados financieros y el informe económico | Contabilidad, «Estados financieros»; Reportes | 138, 157, 165 |
| 2 | El delegado solo mira; cobrar se habilita en Configuración | Configuración | 161 |
| 3 | La garantía recibida es pasivo, sin fondo; el informe ya lo explica | «Cuentas», garantías | 163 |
| 4 | Devolver 800 y retener 200 en un solo asiento; no se devuelve más de lo recibido | Ficha de la garantía | 163 |
| 5 | Mayor por persona y por vehículo; código propio de cada subcuenta | Mayor; «Subcuentas» | 159, 167 |
| 6 | El pase a banco salta sábado, domingo y feriados cargados. Faltan los de 2027 (Anett, SIS-185) | Configuración, feriados | 122, 162 |
| 7 | Cambiar la fecha del pase por fuerza mayor, en una acción y con motivo | «Movimientos del banco» | 162 |
| 8 | Ajustes controlados de bancos, deudas, ahorro, inventario y garantías | En la ficha de cada uno | 160, 163, 164 |
| 9 | En lugar de una alerta, el ajuste pide el socio, la deuda, el artículo o el banco | «¿No encuentras una cuenta?» del asiento manual | 164 |
| 10 | El Diario va de un día a la gestión completa | Libro Diario | 159 |
| 11 | Título, gestión, periodo, diez columnas, subtotal por asiento y total general | Libro Diario, Excel e impresión | 159 |
| 12 | Glosa completa en los asientos automáticos, grabada con el asiento | Libro Diario | 158 |
| 13 | Tarjeta de la cuenta, cuatro totales, fondo opcional y aviso de saldo | Libro Mayor | 159 |

De la tabla «Ajustes por cuenta»: el deterioro de un activo fijo y sus correcciones van por asiento manual; la depreciación, la venta y la baja las calcula el sistema.

**Falta para darlo por aceptado:** que la contadora compruebe el Diario y el Mayor con cuentas hechas a mano (QA-10, SIS-216). El documento V3 llegó el 25-dic y manda sobre este en lo que toca a los tres libros: [`especificacion-libros-ceo-v3.md`](especificacion-libros-ceo-v3.md), contrastado en [`respuestas-ceo-2026-12-23-grupo.md`](respuestas-ceo-2026-12-23-grupo.md).

## Pendiente de la contadora

La especificación pide validar con ella nomenclatura, numeración, requisitos formales y fechas antes de aprobar el formato. Va en DEC-43 y no frena la construcción.
