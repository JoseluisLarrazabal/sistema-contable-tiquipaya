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
2. **Se puede cargar por partes.** El 28-dic, efectivo y ahorros; en enero, el resto. Lo que falta es el saldo de la puente, siempre a la vista: «Queda por cuadrar Bs X». Eso es la apertura provisional; la autoriza la contadora al registrarla.
3. **Reutiliza el motor.** El saldo de una caja sale de sus operaciones, así que caja, banco y ahorro entran como **operaciones**; las cuentas comunes y las deudas, en **un asiento de tipo `apertura`** por carga. Nada escribe un saldo suelto.
4. **Conceptos propios**, que crea el sistema: «Saldo de apertura» (`aporte_patrimonial`) y «Ahorro de apertura» (`ahorro`, con el mismo pasivo que el concepto de ahorro), ambos con la serie interna `AP`. No gastan números de recibo de ventanilla, no salen en las listas de cobro y no se usan fuera de esta función.
5. **Un banco** solo se mueve con traspasos: su saldo de apertura es la única excepción.
6. **Filas del archivo** (CSV de Excel, plantilla descargable):

   | `tipo` | `codigo` | `persona` | Importe |
   |---|---|---|---|
   | `cuenta` | cuenta contable | si la cuenta lleva auxiliar | `debe` o `haber` |
   | `caja` | código de caja o banco | — | `debe` |
   | `ahorro` | — | código del socio | `haber` |
   | `deuda` | cuenta de deudas | código de la persona | `debe` si es por cobrar, `haber` si es por pagar; `vencimiento` y `detalle` |

   En dólares se llena `dolares` y los bolivianos se calculan con la tasa registrada de la fecha. Si además vienen bolivianos y no coinciden, la fila se rechaza.
7. **Se rechaza en una fila `cuenta`:** caja, banco, deudas, ahorro, inventario, ingreso, gasto y la puente. Cada mensaje dice qué tipo de fila usar.
8. **Revisar y registrar usan la misma validación en la base.** Revisar devuelve todos los errores por número de fila, no solo el primero, y no escribe nada. Registrar es todo o nada, con clave de reintento.
9. **Fecha configurable:** hasta hoy, en un mes abierto y en un día no cerrado.
10. **Anular la carga entera**, con motivo: revierte operaciones y asiento con fecha de hoy. Si algo ya se usó (una deuda con pagos, dinero que ya salió), se rechaza y dice qué. No se anulan partes sueltas desde otras pantallas.
11. **Permisos:** la contadora y QUIVO. La auxiliar, nada.
12. **Reportes:** estos importes no son ingresos. Caja y banco van en «Otras entradas»; el ahorro, en su caja.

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

- La fila `ahorro` entra en la caja de ahorro y acredita el pasivo del socio; no pasa por la puente. Ese dinero no se repite en una fila de banco: el pase del cierre del día lo lleva al banco.
- **Tope: 500 filas por carga.** Medido en local con 800 ahorros: revisar 0,1 s, registrar 1,9 s + 0,8 s de comprobaciones al confirmar, anular 4,1 s + 2,0 s (la API corta a los 8 s). Con 500: registrar 1,5 s, anular 3,4 s. Con 800 deudas todo queda por debajo de 1,5 s. Lo que crece es la comprobación de caja negativa en cada anulación.
- Un saldo que ya está en una carga vigente (cuenta, caja, ahorro de la persona o deuda idéntica) se rechaza. Dos deudas distintas de la misma persona se distinguen en `detalle`.
- Una fila en dólares sin `debe` ni `haber` toma el lado natural de la cuenta. Un importe en cero cuenta como vacío.
- La persona de una fila `ahorro` no necesita ser socia.
- Inventario se reconoce por el rubro `Inventarios` de la cuenta.
- La carga no se anula si el plan de cuentas cambió desde que se registró.
- «Queda por cuadrar» es el saldo entero de la cuenta puente: incluye lo que esa cuenta ya tuviera por otros asientos.
- Las cargas de caja salen en «Otras entradas» del reporte de ingresos; el banco no aparece porque ese reporte solo cubre las cajas de ingresos.
- Las operaciones de la carga se arman directo, sin regla contable para los conceptos `AP-*`.

**Roles (ROL-04, ya en `main`):** ADM y CON registran y anulan; VEN y FIS ven la pantalla en solo lectura (cargas y lo que queda por cuadrar, por `apertura_estado` y RLS), sin formulario ni plantilla ni anular; AUX y SEC, nada. Las 5 funciones están en la matriz de `124_roles_matriz.test.sql`.

**Funciones existentes tocadas** (reemplazo puntual de texto, con error si el texto no está): `app.operacion_hija_validar` y `app.operacion_tesoreria`. Además, `operacion_origen_check` admite `apertura` y hay triggers nuevos en `app.operacion`, `app.asiento` y `app.concepto`.

**Por confirmar con la contadora:** si el ahorro histórico está hoy en el banco y no en efectivo, y qué se hace con el ahorro de quien ya no es socio.
