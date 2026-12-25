# Plan: saldos de apertura (CTB-03)

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Historia | CTB-03 (SIS-48), 5 puntos |
| Rama | `feat/apertura`, migración `20270110100000_apertura.sql`, prueba `126_apertura` |
| Decide | Dirección técnica, con potestad delegada por el CTO |
| Fuera | Existencias de materiales (se cargan en su pantalla contra la misma cuenta puente), hojas de 2026 por vehículo (ya existe) y cuentas de ingreso y gasto |

## Objetivo

La contadora sube un archivo con sus saldos conciliados, corrige las filas con error y los registra todos juntos. Al terminar, cada auxiliar (caja, banco, ahorro por socio, deuda) es igual al mayor. El sistema se entrega vacío: esta función se prueba con saldos ficticios.

## Decisiones

1. **Cuenta puente.** Cada saldo entra contra una cuenta patrimonial que elige la contadora (en el modelo, `3110101`). Si el archivo cuadra, la puente queda en cero. La primera carga vigente la fija y las siguientes usan la misma.
2. **Se puede cargar por partes.** El 28-dic, efectivo y ahorros; en enero, el resto. Lo que falta es el saldo de la puente, siempre a la vista: «Queda por cuadrar Bs X». Eso es la apertura provisional; la autoriza la contadora al registrarla, en la casilla de confirmación que sale siempre.
3. **Reutiliza el motor.** El saldo de una caja sale de sus operaciones, así que caja, banco y ahorro entran como **operaciones**; las cuentas comunes y las deudas, en **un asiento de tipo `apertura`** por carga. Nada escribe un saldo suelto.
4. **Conceptos propios**, que crea el sistema: «Saldo de apertura» (`aporte_patrimonial`) y «Ahorro de apertura» (`ahorro`, con el mismo pasivo que el concepto de ahorro), ambos con la serie interna `AP`. No gastan números de recibo de ventanilla, no salen en las listas de cobro y no se usan fuera de esta función.
5. **Un banco** no recibe cobros: se mueve con traspasos, egresos por cheque o transferencia y sus propias comisiones e intereses (BAN-06). Su saldo de apertura entra aparte.
6. **Filas del archivo** (CSV de Excel, plantilla descargable):

   | `tipo` | `codigo` | `persona` | Importe |
   |---|---|---|---|
   | `cuenta` | cuenta contable | si la cuenta lleva auxiliar | `debe` o `haber` |
   | `caja` | código de caja o banco | — | `debe` |
   | `ahorro` | — | código del socio | `haber` |
   | `deuda` | cuenta de deudas | código de la persona | `debe` si es por cobrar, `haber` si es por pagar; `vencimiento` y `detalle` |

   En dólares se llena `dolares` y los bolivianos se calculan con la tasa registrada de la fecha. Si además vienen bolivianos y no coinciden, la fila se rechaza.
7. **Se rechaza en una fila `cuenta`:** caja, banco, deudas, ahorro, inventario, ingreso, gasto y la puente. Cada mensaje dice qué tipo de fila usar.
8. **Revisar y registrar usan la misma validación en la base.** Revisar devuelve todos los errores por número de fila, no solo el primero, y no escribe nada. Registrar es todo o nada, con clave de reintento, y solo escribe lo que se confirmó: revisar devuelve avisos y una huella (`revision`) que registrar recalcula con los candados tomados.
9. **Fecha configurable:** hasta hoy, en un mes abierto y en un día no cerrado.
10. **Anular la carga entera**, con motivo: revierte operaciones y asiento con fecha de hoy. Si algo ya se usó (una deuda con pagos, dinero que ya salió, ahorro que el socio ya retiró), se rechaza y dice qué y cómo corregirlo. No se anulan partes sueltas desde otras pantallas.
11. **Permisos:** la contadora y QUIVO. La auxiliar, nada.
12. **Reportes:** estos importes no son ingresos. En el reporte de ingresos salen en su renglón «Saldos de apertura (no suma al total)», fuera del «Total general» (como las deudas).

## Pantalla

`/contabilidad/apertura`, enlazada desde Contabilidad: descargar plantilla, elegir fecha y cuenta puente, subir, tabla con los errores por fila y los totales, registrar, cargas anteriores con anular, y lo que queda por cuadrar. Sin plan de cuentas activo lo dice y no deja cargar.

## Verificación

- pgTAP: un archivo completo que deja la puente en cero; carga por partes; cada error de fila; dólares; auxiliares iguales al mayor después de cada caso; repetir la clave; otra organización; roles; mes cerrado y día en precierre; anular antes y después de usar un saldo.
- Concurrencia: dos cargas a la vez, carga con cierre del día, carga con cobro.
- Tiempo con 800 ahorros en una carga. El tope de filas sale de esa medida, con margen sobre el límite de tiempo de la API.
- Navegador a 1366 y 390 px con un archivo ficticio con errores y otro correcto.

## Al integrar

- Roles: clasificar las funciones nuevas; delegado y fiscalizadores ven las cargas.
- Inventario: la cuenta de existencias también se rechaza en una fila `cuenta`; la existencia inicial propone la cuenta puente.

## Cómo quedó (22-dic)

Migración `20270110100000_apertura.sql`, pantalla `/contabilidad/apertura`, pruebas `126_apertura.test.sql`, `concurrencia_apertura.sh` (en CI) y `src/lib/apertura-csv.test.ts`.

**Precisiones y desvíos sobre las decisiones de arriba:**

- La fila `ahorro` entra en la caja de ahorro y acredita el pasivo del socio; no pasa por la puente. **El ahorro que ya está en el banco:** se cargan solo las filas `ahorro` de cada socio y después se registra el traspaso de la caja de ahorro a su banco (CAJ-01). **No cargar además ese banco como fila `caja`:** el dinero quedaría dos veces, la cobertura pasaría de 100 % y la puente no cuadraría.
- **Tope: 200 filas por carga.** Medido en local antes de las comprobaciones de anulación: con 800 ahorros, anular tardó 4,1 s + 2,0 s al confirmar (la API corta a los 8 s); con 500, 3,4 s. Con 200 ahorros y las comprobaciones de anulación ya puestas: registrar 0,8 s y anular 1,1 s, contando lo que se comprueba al confirmar.
- **Avisos al revisar:** saldo actual y resultante de cada caja o banco que ya tenga movimientos; cuentas con persona que no están marcadas como de deudas (con saldo ya no se pueden marcar); lo que queda por cuadrar. La casilla de confirmación se desmarca con cada revisión y el registro se rechaza si algo de eso cambió.
- Una fila `caja` o `ahorro` se rechaza si su caja tiene un conteo sin cerrar o un ajuste de arqueo preparado y sin autorizar. Un conteo anterior a una carga viva de su caja queda superado (`app.conteo_superado`): su diferencia ya no se ajusta, hay que contar de nuevo. Las cajas se cargan con la ventanilla parada, porque un cobro obliga a revisar otra vez.
- **Anular** mira el libro sin la carga y sin lo anulado: se rechaza si algún socio de la carga quedaría con ahorro negativo, o si el saldo de alguna de sus cajas habría quedado negativo, al partir (todo lo anterior a la carga) o en alguna operación posterior (no solo el saldo final).
- **Límite del saldo corrido:** va por orden de registro. Si un cobro de hoy se registró antes que el pase del cierre de ayer, ese cobro cuenta como si cubriera el pase y la anulación se admite aunque el pase se haya llevado el dinero cargado.
- El cierre del día solo frena las cargas que traen filas `caja` o `ahorro`, al registrar y al anular. El periodo contable abierto se exige siempre.
- **Importes del archivo:** el formato se decide por archivo. Si algún importe usa punto decimal (`10.50`), un «123.456» se rechaza por ambiguo; si no, es miles. Lo que empieza en `0.` nunca es miles.
- Una cuenta reservada por cualquier módulo se rechaza en una fila `cuenta`.
- **Límite: cambio de plan entre cargas.** Si la puente fijada deja de servir en el plan nuevo (no existe, inactiva o de otro tipo), no se puede cargar más: la pantalla y la validación lo dicen. Lo que falte se registra con asientos manuales. Tampoco se anula una carga de un plan anterior.
- Un saldo que ya está en una carga vigente (cuenta, caja, ahorro de la persona o deuda idéntica) se rechaza. Dos deudas distintas de la misma persona se distinguen en `detalle`.
- Una fila en dólares sin `debe` ni `haber` toma el lado natural de la cuenta. Un importe en cero cuenta como vacío.
- La persona de una fila `ahorro` no necesita ser socia.
- Inventario se reconoce por tener un artículo en la cuenta (`app.cuenta_reservada`) o por el rubro `Inventarios`. La existencia inicial propone la cuenta puente en cuanto hay una carga vigente.
- La carga no se anula si el plan de cuentas cambió desde que se registró.
- «Queda por cuadrar» es el saldo entero de la cuenta puente: incluye lo que esa cuenta ya tuviera por otros asientos.
- En el reporte de ingresos, lo cargado a cajas de ingresos sale en «Saldos de apertura (no suma al total)», fuera del total (pantalla y Excel usan el total de la base); banco y ahorro no aparecen porque ese reporte solo cubre las cajas de ingresos.
- Los recibos `AP` no se imprimen (`imprimir_recibos` los rechaza antes de anotar la impresión).
- El código de caja admite minúsculas: en el archivo manda el exacto; sin él vale sin distinguirlas, y si así hay dos cajas la fila se rechaza.
- Los recibos `AP` no se anulan sueltos: `recibos_anulables` lo dice («se anula la carga completa»).
- Las operaciones de la carga se arman directo, sin regla contable para los conceptos `AP-*`.

**Roles (ROL-04, ya en `main`):** ADM y CON registran y anulan; VEN y FIS ven la pantalla en solo lectura (cargas y lo que queda por cuadrar, por `apertura_estado` y RLS), sin formulario ni plantilla ni anular; AUX y SEC, nada. Las 5 funciones están en la matriz de `124_roles_matriz.test.sql`.

**Funciones existentes tocadas** (reemplazo puntual de texto, con error si el texto no está): `app.operacion_hija_validar`, `app.operacion_tesoreria`, `app.filas_ingresos`, `app.ingresos_json`, `public.recibos_anulables` y `app.conteo_superado`. Además, `operacion_origen_check` admite `apertura` y hay triggers nuevos en `app.operacion`, `app.asiento` y `app.concepto`.

**Por confirmar con la contadora:** si el ahorro histórico está hoy en el banco y no en efectivo, y qué se hace con el ahorro de quien ya no es socio.
