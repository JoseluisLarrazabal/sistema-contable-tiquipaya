# Plan — Propuesta del plan de cuentas v1 (DEC-01)

| | |
|---|---|
| Responsable | CTO (reasignado desde Anett, 10-dic-2026) |
| Prepara | QUIVO (dirección técnica). **Aprueba**: la contadora, que firma los EEFF. Primer revisor: CEO (Área Empresarial y Financiera) |
| Meta | Aprobado el **20-dic-2026**, para abrir 2027 directamente en v1 |
| Estado | **V1.1 lista para revisión (18-dic).** El CEO entregó su propuesta V1.0 (262 cuentas) y se adopta como base, con las correcciones de dirección técnica: [`plan-cuentas-modelo/`](plan-cuentas-modelo/README.md). Falta la aprobación de la contadora (DEC-26). Lo que sigue en este documento es el diagnóstico y el plan de trabajo originales; si algo no coincide, vale la V1.1 |

## Objetivo

Plan único y oficial que sirva para la ventanilla, los auxiliares (ahorro, CxC, CxP), el informe por fondo y los 5 EEFF, y que se pueda importar a CTB-01 sin retrabajo.

## Diagnóstico del plan actual

Fuente: capturas «Operaciones de Caja» de Contabilidad Visual (tabla operación → cuenta) y catálogo de conceptos (`PLAN DE CUENTAS INGRESOS.xls`, que en realidad es el catálogo de ~104 conceptos con precios, no un plan de cuentas). **Todavía no tenemos el catálogo completo de cuentas.**

- Codificación de 7 dígitos: clase · grupo · subgrupo · cuenta (2) · subcuenta (2). Ej.: `1110102` caja chica, `1110301` bancos, `1120602` préstamo al afiliado, `2120102` garantía de departamentos, `3110105` ajuste contable, `6110101` sueldos, `6130101` intereses.
- **Imputaciones a cuentas de agrupación**: honorarios profesionales → `122`; impuestos → `21304`; derecho de uso de frecuencia y retiro de excedente de cooperativa → `61150`; neumáticos → `11309`. Un plan sano solo admite movimientos en cuentas de último nivel.
- **Cajón de sastre**: `6115001` recibe gastos de radio móvil, representación, servicio de transporte, controles y tiqueos, aportes al seguro integrado y «devoluciones préstamos». Así no se puede analizar el gasto.
- **Errores de naturaleza**: «Devoluciones préstamos» va a gasto (`6115001`) y «Devolución préstamos» a pasivo (`2120201`); devolver un préstamo reduce el pasivo, no es gasto. «Devolución del FAS» va a gasto (`6115007`); si el FAS es dinero administrado, la devolución reduce un pasivo. Cuota mortuoria y comité consultivo comparten `6110117`.

Conclusión: el problema no es la estructura, sino las imputaciones. Por eso, **evolución y no reemplazo**.

## Criterios de diseño

1. **Conservar la codificación de 7 dígitos y todo código bien usado.** Así la contadora lo reconoce, la historia de 3 a 5 años se mapea casi 1:1 y el resumen diario REP-05 sigue sirviendo. Nunca se reutiliza un código con otro significado; lo erróneo se inactiva y se reemplaza.
2. **Solo se mueven cuentas de último nivel** (`imputable`). Cada una lleva naturaleza, clase, moneda, `requiere_auxiliar` y rubro de EEFF.
3. **Cuentas de control con auxiliar**: ahorros de socios por devolver (por socio), CxC a socios y terceros, préstamos a afiliados, CxP a proveedores y préstamos por pagar (por obligación).
4. **Fondos y proyectos no son cuentas**: van como dimensión (DEC-13). No se duplica cada cuenta de ingreso por fondo.
5. **Conceptos ≠ cuentas**: los ~104 conceptos se agrupan en unas 15 cuentas de ingreso por naturaleza (hojas, frecuencias, cuotas, afiliaciones, alquileres, venta de materiales, multas, otros). El detalle vive en el catálogo de conceptos.
6. **Separación por moneda** en cajas, bancos y préstamos ($us).
7. **Dinero de terceros en el pasivo**, no en ingresos: garantías recibidas, recaudaciones por cuenta de terceros (cuota mortuoria, excedentes de cooperativa, si la contadora lo confirma, DEC-16) y retenciones por pagar (desglose de `21304`).
8. Cuentas de diferencia de cambio (ingreso y gasto), costo de venta de materiales, depreciación acumulada por clase de activo, resultado de la gestión y resultados acumulados.

Estructura mínima esperada (sujeta a lo que muestre el catálogo real):

| Clase | Contenido |
|---|---|
| 1 Activo | Cajas (ingresos Bs/$us, ahorro Bs/$us, caja chica), bancos por cuenta, CxC socios, préstamos a afiliados, anticipos, inventario de materiales, terrenos, edificios, vehículos, muebles y equipo con su depreciación acumulada, intangibles |
| 2 Pasivo | CxP proveedores, ahorros de socios por devolver, garantías recibidas, recaudaciones por cuenta de terceros, préstamos por pagar $us, retenciones e impuestos por pagar, sueldos y cargas sociales por pagar, provisión de beneficios sociales |
| 3 Patrimonio | Fondo social, resultados acumulados, resultado de la gestión, ajustes (`3110105`) y reservas restringidas si la contadora las usa |
| 6 Gastos / 7 Otros | Gastos administrativos y operativos desglosados (sin «varios» como destino habitual), costo de venta, intereses, diferencia de cambio |
| Ingresos | Por naturaleza (criterio 5). Clase según la numeración que ya usa el sistema actual |

## Pasos

1. **Insumos (11–12 dic, contadora vía CEO)**. Son reportes que Contabilidad Visual imprime en minutos; no hace falta acceso a la base:
   - Catálogo completo de cuentas (Excel o PDF).
   - Balance de sumas y saldos 2025 y 2026 al 30-nov (muestra qué cuentas tienen movimiento).
   - EEFF 2025.
   - Tabla completa «Operaciones de Caja», ingresos y egresos.
2. **Borrador (13–16 dic, QUIVO)**: tres archivos que se usan también en el producto:
   - `plan_cuentas_v1.csv`: archivo de importación de CTB-01 (código, nombre, padre, nivel, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro EEFF).
   - `equivalencias_legado_v1.csv`: código del sistema actual → código v1. Lo usan CTB-07, la migración histórica (P5) y los comparativos.
   - `reglas_conceptos.csv`: cada concepto y operación de caja → cuentas Debe/Haber y fondo por defecto. Es la semilla de CAT-01 y CTB-02.
   - Además, una **lista de cambios** con el motivo de cada uno: es lo único que revisa la contadora, no el plan entero.
3. **Revisión interna (16 dic)**: crítica adversarial (subagente con contexto limpio) más el CEO.
4. **Sesión con la contadora (17–19 dic, unas 2 h)**: recorrer la lista de cambios y las preguntas 11, 17 y 25–26 de su guía.
5. **Aprobación (20 dic)**: v1 congelado y versionado en el repo. La apertura 2027 y las reglas de ventanilla desde el 1-ene van en v1.

## Verificación

- Toda cuenta con saldo en el balance de sumas y saldos tiene equivalencia; la suma por clase con códigos del legado = la suma por clase con códigos v1.
- Cada concepto y cada operación de caja apunta a una cuenta imputable y activa.
- El caso del cap. 9 se puede asentar completo con v1.
- El CSV pasa la prevalidación de CTB-01 (sin duplicados, padres existentes, solo hojas imputables).

## Trampas

- Renumerar «para que quede bonito» rompe la historia y la memoria de la contadora: no se hace.
- Clasificar dinero de terceros sin la contadora (DEC-16): se deja como pregunta, no como decisión.
- No hay certeza de que exista un plan obligatorio para sindicatos en Bolivia. Las exigencias de presentación del SIN las confirma la contadora (pregunta 25). No se inventan.
- Si los insumos no llegan el 12-dic, la meta del 20-dic no se cumple; rige el plan B de [`backlog.md`](backlog.md) (2027 arranca en v0 y CTB-07).

## CTB-10: cómo quedó (agregar cuentas a un plan en uso)

Pedido del CEO: el plan crece sin programar (cajas chicas, dólares, custodia). Lo hacen Contabilidad (CON) y Administración (ADM) en Configuración → Plan de cuentas; VEN, FIS, AUX y SEC no ven esa pantalla.

**Base** (`supabase/migrations/20270120100000_cuentas_del_plan.sql`, prueba `141_cuentas_del_plan.test.sql`):

- `agregar_cuenta`: rechaza un código repetido («ya existe la cuenta X, Nombre»). `guardar_cuenta` no cambió (crea o edita).
- `renombrar_cuenta`: solo nombre y rubro. El tipo de una cuenta de un plan en uso no cambia.
- El rubro «Disponibilidades» no se admite en un grupo (ni al agregar ni al renombrar): la base reserva por prefijo y el asiento manual trataría como extraordinario todo lo de dentro.
- `cambiar_estado_cuenta`: en un plan vigente o futuro no apaga una cuenta que usa una caja o banco, una regla vigente o programada de un concepto activo (incluye ahorro), una cuenta marcada de deudas, un inventario (concepto activo o con existencias), el arqueo, una operación que espera asiento (con la regla de su fecha, o en una retención) o la cuenta puente de una carga de apertura no anulada; tampoco con saldo distinto de cero (se suma por código entre versiones). El motivo queda en la bitácora.

**Pantalla:** cuentas del plan vigente plegadas por grupo, buscador, agregar (se elige la cuenta madre; código, tipo, naturaleza, moneda y rubro vienen propuestos), cambiar nombre y rubro, apagar y encender. Los pasos de crear, importar y activar quedan debajo. En Cajas, el campo «Cuenta contable» ahora sugiere las cuentas.

**Límites:**

- Una cuenta agregada al plan vigente no pasa sola a un plan futuro (la pantalla lo avisa).
- Una cuenta de ingreso o gasto con movimientos no se apaga hasta que el cierre de gestión la deje en cero.
- Una cuenta marcada de deudas que ya tiene líneas no se puede desmarcar, así que no se apaga.
- La regla de un concepto inactivo no impide apagar. Reactivar el concepto tampoco se rechaza: la fila de conceptos de Configuración lo marca con su cuenta, y sus operaciones quedan sin asiento hasta corregir la regla o encender la cuenta.
- La cuenta puente de la apertura no se puede apagar mientras haya una carga sin anular: no existe un «apertura terminada».
- Guardar una regla en el mismo instante en que se apaga su cuenta no está serializado; Configuración lo avisa después.
- Una cuenta con rubro «Disponibilidades» (la que se agrega junto a las cajas lo hereda) se trata como caja o banco: en el asiento manual sale con la alerta de uso extraordinario.
