# Plan: distribución por fondo en una sola pantalla (CFG-02, SIS-147)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | Propuesta de Anett conversada con el CEO; versión corta aprobada por el CTO el 21-dic |
| Rama | `feat/distribucion-fondos`, sin empezar: espera a que se libere una de las tres activas |
| Migración | `20270108100000_distribucion_fondos.sql` (si las anteriores ya entraron; si no, una fecha posterior a la última) |
| Límite | Antes del 28-dic |

## Alcance

1. Tabla con todos los conceptos y su fondo o reparto vigente, más el próximo cambio programado.
2. Cambiar varios a la vez, con fecha «desde» y una sola confirmación. Todo o nada.
3. Solo CON cambia fondo o reparto. ADM consulta.

Fuera: plantillas, vista previa, restablecer, volver a una versión anterior, porcentajes.

## Lo que se encontró en el código

- El reparto entre **varios** fondos vive en la regla contable: tiene fecha «desde» e historial.
- El fondo **único** es `concepto.centro_costo_id`: **no tiene fecha ni historial en pantalla**, rige de inmediato y solo queda en la bitácora. La línea de la operación guarda el fondo al cobrar, así que lo ya cobrado no cambia.
- El reparto exige de 2 a 20 fondos y un concepto con precio fijo.
- `guardar_concepto`, `guardar_regla_simple` y `guardar_regla` admiten ADM y CON.

## Diseño

1. `app.concepto_fondo (org_id, concepto_id, vigente_desde, centro_costo_id)`, con la misma forma, RLS, bitácora e inmutabilidad que `app.tarifa`. Se rellena con el fondo actual de cada concepto.
2. `app.fondo_de(org, concepto, fecha)` reemplaza cada lectura de `concepto.centro_costo_id` (alta de operaciones, ingresos, egresos, obligaciones, nivelación y configuración). Buscar todas, no una lista fija. La fecha es la de la operación.
3. `public.guardar_distribucion(p_conceptos text[], p_fondo text, p_fondos jsonb, p_vigente_desde date, p_confirmar boolean)`, solo CON:
   - fondo único: fila en `concepto_fondo`; si la regla vigente reparte, crea la versión sin reparto, con la misma cuenta;
   - varios fondos: versión de la regla con ese reparto. Se rechaza si no suma el precio de **cada** concepto, y el mensaje nombra cuáles;
   - bloquea los conceptos en orden de id. Un error deshace todo el lote.
4. `guardar_concepto` deja de cambiar el fondo de un concepto existente. `guardar_regla_simple` conserva el reparto cuando quien la llama es ADM y rechaza un cambio de reparto.
5. Pantalla `/configuracion/fondos/distribucion`, enlazada desde Conceptos y Fondos. Reusa `Reparto`, `FormAccion` y las tablas de configuración.

## Trampas

- Cierre de un fondo: la validación actual mira las reglas; tiene que mirar también `concepto_fondo`.
- Una tarifa futura con reparto propio: `app.verificar_reparto_futuro` tiene que seguir valiendo.
- Otros ingresos dejan elegir el fondo en cada operación: ese fondo sigue mandando sobre el habitual. En los egresos no se elige: es el del concepto (contadora, 24-dic).
- La hoja y la nivelación reparten 57/18/3/6/6 en bolivianos de Bs 90, no en porcentaje.

## Verificación

- pgTAP: cambio de hoy y programado; una operación anterior conserva su fondo; lote con un concepto inválido no cambia ninguno; ADM y AUX rechazados en la base, también por las funciones viejas; de reparto a fondo único y al revés; cierre de fondo en uso.
- Concurrencia: dos lotes con conceptos en común; un lote y un cobro a la vez.
- Mutación: leer el fondo de hoy en vez del de la fecha hace fallar una prueba.
- Navegador: cargar la tabla de SIS-147 sobre una base vacía, cobrar una frecuencia y ver el asiento en Bolsa Común.
- Gates: sensible (permisos y dinero) y UI.
