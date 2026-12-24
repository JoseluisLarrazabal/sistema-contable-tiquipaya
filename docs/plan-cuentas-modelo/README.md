# Plan de cuentas modelo V1.1 (DEC-01)

Plan de cuentas propuesto por QUIVO para el sindicato: propuesta V1.0 del CEO (18-dic-2026) con las correcciones de dirección técnica. La contadora lo revisa y se importa en el sistema vacío. No trae saldos ni datos personales.

## Archivos

| Archivo | Qué es |
|---|---|
| `plan_cuentas_modelo.csv` | El plan completo: 397 filas, 268 cuentas de movimiento (162 activas y 106 inactivas). Es el archivo que se importa |
| `mapa_conceptos.csv` | Cada concepto de cobro y operación de caja actual, con su cuenta nueva, la alternativa, qué falta validar y las seis columnas de configuración: `serie`, `quien_cobra`, `fondo`, `precio_estable`, `importe_libre`, `pide_persona` (117 filas) |
| `asientos_guia.csv` | Asientos de ejemplo de las págs. 24 a 27 del plan V1.0 con códigos V1.1, una fila por línea: `caso`, `linea`, `cuenta`, `debe`, `haber`, `moneda`, `control`. Incluye 5 casos sin asiento |
| `cambios.md` | Qué se corrigió de la V1.0, qué falta en el sistema y las preguntas abiertas |

## Cómo se importa (CFG-01c)

1. Crear un plan en borrador (`crear_plan`).
2. Subir `plan_cuentas_modelo.csv`. Las columnas son las claves de `public.importar_plan_cuentas`.
3. Conversión de CSV a JSON: `imputable`, `requiere_auxiliar` y `activa` a booleano; `nivel` a número; `padre` y `rubro_eeff` vacíos a `null`. El `codigo` se queda como texto.
4. Ejecutar con `p_aplicar = false` para ver errores. Sin errores, repetir con `p_aplicar = true`.
5. Activar el plan desde un día 1 de mes. Para operar el 28-dic-2026 tiene que regir desde el **1-dic-2026** o antes.

Para activar una cuenta inactiva con `cambiar_estado_cuenta`, primero se activan sus grupos.

## Validación (18-dic-2026)

En una base local con el esquema de `main` y una organización ficticia:

- `importar_plan_cuentas`: 0 errores al validar y al aplicar; 393 cuentas cargadas (23-dic, con las cuatro cajas de CAJ-01: 397).
- `activar_plan`: correcto.
- `guardar_caja`: acepta ingresos Bs (`1110101`), ingresos $us (`1110104`) y ahorro Bs (`1110105`). Rechaza ahorro $us (`1110107`) mientras esté inactiva.
- `guardar_regla`: acepta la regla de la hoja en dos vigencias (`2150101` desde el 28-dic y `4110101` desde el 1-ene), la de nivelación y la de ahorro.
- Todas las cuentas de `mapa_conceptos.csv` existen en el plan.

No verificado: asientos completos con este plan (QA-05) y la aprobación de la contadora (DEC-26).

## Comparación con el catálogo y las operaciones de caja (SIS-139)

- **Catálogo de ingresos** (`docs/PLAN DE CUENTAS INGRESOS.xls`): 47 filas numéricas. El mapa cubre los 46 conceptos únicos, más el 10051. La fila 10033 aparece dos veces en el archivo actualizado (`PRECIOS DE SERVICIOS Y AMTERIALES.xls`): alquiler de lavadero y multa por inasistencia a reunión de radiomóvil. Resuelto el 22-dic: 10033 queda solo para el lavadero y la multa va con el código propuesto 10051.
- **Cambios del CEO (22-dic):** 10013 es «Venta de línea» con la cuenta `4110304` (`4120102` queda inactiva) y 20000 (derecho de trabajo) queda en `no crear` hasta confirmarlo.
- **Artículos**: 48 códigos de letreros, panter, logos y libretas. No van en el mapa porque son inventario; se venden bajo 10017 (panters, letreros y logotipos) y 10018 (llantas).
- **Repetidos resueltos**: 10008 se unifica en 10002; 10036 en 10015; 10030 y 10032 en 10020. Esas cuatro filas quedan con estado `no crear`. 10031 ya estaba `no crear` por inactivo.
- **Fila 10000-01**: no está en el catálogo de ingresos y comparte concepto con 10010 (Nivelación de hojas). Se mantiene porque el plan V1.1 la acepta, pero conviene confirmar si reemplaza a 10010.
- **Operaciones de caja** (`PLAN DE CUENTAS EGRESOS.docx`, capturas de «Operaciones de Caja»): 69 filas de egreso y traspaso cubren las operaciones repetidas agrupadas por cuenta. Las cuentas del mapa existen en el plan V1.1 y son imputables.
- **Valores por defecto**: `fondo` queda `por validar` en todas las filas, salvo la hoja (10000), que es `reparto`. Depende de DEC-25. Las demás columnas se completaron con la información del catálogo, los escenarios y las respuestas de la contadora; los casos que dependen de una definición llevan `por validar`.

## Observaciones de los asientos guía (SIS-140)

- Los ejemplos no traen código en varias cuentas de caja/banco: «Caja real» se resolvió como `1110101`, «banco real» como `1110301`, la caja de ahorro como `1110105` y el faltante de stock con `1130106` (el documento dice `1.1.3.01.xx`). Están anotados en `control`.
- Dos cuentas usadas por los ejemplos están **inactivas** en la V1.1: `1110102` (caja chica Administración) y `6110105` (indemnizaciones). Existen en el plan; hay que activarlas o validar la alternativa antes de usarlas. `1120103` (nivelaciones reconocidas) y `1120104` (frecuencias anuales reconocidas) se activaron para la deuda de hojas (KAR-08, `docs/plan-deuda-hojas.md`).
- Los ajustes por moneda extranjera de la pág. 24 muestran el importe en Bs pero usan cuentas en USD (`1110104`, `1120102`, `2120105`). Se puso `BOB` en `moneda` y se anotó la partida en USD en `control`.
- Se aplicaron los seis cambios de código de la V1.1: `2120105` (préstamo M/E; V1.0 `2120102`) y `2120203` (intereses por pagar; V1.0 `2120201`).
