# Plan de cuentas modelo (DEC-01)

Propuesta de QUIVO para el Sindicato Mixto de Transportistas Tiquipaya. La contadora la revisa y la importa en el sistema vacío (0 km) desde la pantalla de importación. No hay migración del plan anterior.
Datos de ejemplo del sistema, sin saldos ni datos personales.

## Archivos

| Archivo | Qué es |
|---|---|
| `plan_cuentas_modelo.csv` | El plan completo: 196 filas (116 cuentas imputables). Es el archivo que se importa. |
| `equivalencias_referencia.csv` | Código del plan actual → código del modelo, con el motivo. Solo es una tabla de consulta para la contadora. No se usa para migrar. |
| `cambios.md` | Lo que cambió frente al plan actual, qué cuenta recibe cada concepto y las preguntas abiertas. |

## Cómo se importa (CFG-01c)

1. Crear un plan en borrador (`crear_plan`).
2. En la pantalla de importación, subir `plan_cuentas_modelo.csv`. Cada columna es una clave del formato de `public.importar_plan_cuentas`:
   `codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff, padre, nivel, activa`.
3. Convertir CSV a JSON sin otros cambios que estos: `imputable`, `requiere_auxiliar` y `activa` pasan de `true`/`false` a booleano. `nivel` pasa a número. `padre` y `rubro_eeff` vacíos pasan a `null`. El `codigo` se queda como texto.
4. Ejecutar primero con `p_aplicar = false` (solo valida y lista errores). Si no hay errores, repetir con `p_aplicar = true`.
5. Activar el plan desde un día 1 de mes.

La importación reemplaza todas las cuentas del borrador. Después de activar, las cuentas no se eliminan: se inactivan.

## Validación

Script propio, fuera del repo. Resultado:

- 196 filas, 0 errores. Códigos únicos; todo padre existe con el prefijo correcto; solo las cuentas hoja son imputables; naturaleza coherente con la clase (las depreciaciones acumuladas son activo con naturaleza acreedora); columnas presentes; toda hoja tiene rubro.
- Importación real en una base local con el esquema del repo (organización ficticia): `importar_plan_cuentas` con `p_aplicar = false` → 0 errores; con `p_aplicar = true` → 0 errores y 196 cuentas cargadas, 7 raíces.

| Clase | Filas | Imputables |
|---|---|---|
| Activo | 58 | 35 |
| Pasivo | 34 | 19 |
| Patrimonio | 9 | 4 |
| Ingreso | 32 | 20 |
| Gasto (costo, gastos y otros gastos) | 63 | 38 |

La clase 5 (costo de venta) y la 6 (gastos) usan clase `gasto`. La raíz `7` agrupa ingresos (`71`) y gastos (`72`) de diferencia de cambio.

## Por confirmar

Las 19 preguntas de `cambios.md`. Nada de esto está aprobado por la contadora.
