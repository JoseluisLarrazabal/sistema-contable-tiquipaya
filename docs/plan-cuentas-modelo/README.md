# Plan de cuentas modelo V1.1 (DEC-01)

Plan de cuentas propuesto por QUIVO para el sindicato: propuesta V1.0 del CEO (18-dic-2026) con las correcciones de dirección técnica. La contadora lo revisa y se importa en el sistema vacío. No trae saldos ni datos personales.

## Archivos

| Archivo | Qué es |
|---|---|
| `plan_cuentas_modelo.csv` | El plan completo: 393 filas, 264 cuentas de movimiento (156 activas y 108 inactivas). Es el archivo que se importa |
| `mapa_conceptos.csv` | Cada concepto de cobro y operación de caja actual, con su cuenta nueva, la alternativa y qué falta validar (117 filas) |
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

- `importar_plan_cuentas`: 0 errores al validar y al aplicar; 393 cuentas cargadas.
- `activar_plan`: correcto.
- `guardar_caja`: acepta ingresos Bs (`1110101`), ingresos $us (`1110104`) y ahorro Bs (`1110105`). Rechaza ahorro $us (`1110107`) mientras esté inactiva.
- `guardar_regla`: acepta la regla de la hoja en dos vigencias (`2150101` desde el 28-dic y `4110101` desde el 1-ene), la de nivelación y la de ahorro.
- Todas las cuentas de `mapa_conceptos.csv` existen en el plan.

No verificado: asientos completos con este plan (QA-05) y la aprobación de la contadora (DEC-26).
