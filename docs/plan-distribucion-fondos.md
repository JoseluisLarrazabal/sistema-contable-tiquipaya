# Plan: distribución por fondo en una sola pantalla (CFG-02, SIS-147)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | Propuesta de Anett conversada con el CEO; versión corta aprobada por el CTO el 21-dic |
| Rama | `feat/distribucion-fondos`, sobre `feat/subcuentas` |
| Migración | `20270202100000_distribucion_fondos.sql`, prueba 168 |
| Estado | Hecho el 24-dic-2026; en `main` y en producción |
| Límite | Antes del 28-dic |

## Cómo quedó

- «Configuración», «Fondos», «Distribución por fondo»: todos los conceptos con su precio, a dónde van hoy y el próximo cambio. Contabilidad marca varios, elige un fondo, un reparto en bolivianos o ninguno, y la fecha. Los demás roles con acceso a Configuración solo la ven.
- El fondo de una operación es el que regía **en su fecha**. Lo ya registrado no cambia.
- `concepto.centro_costo_id` queda como el fondo con el que nació el concepto; cada cambio posterior es una fila de `app.concepto_fondo`. No hizo falta rellenar la tabla.
- El cambio rige desde hoy o después. Si el concepto ya tiene movimientos ese día y hay que cambiar su regla, pide una fecha posterior.
- Si hay otro cambio programado para más adelante, avisa y pide confirmar: desde ese día vuelve a mandar el programado.
- Administración sigue cambiando la cuenta contable y puede poner la primera regla de un concepto, pero no su fondo ni su reparto.
- Un fondo no se cierra si un concepto activo va a él después de la fecha de cierre.
- No salen en la lista los ahorros, traspasos, saldos iniciales y cobros o pagos de deudas, que no van a un fondo; si alguno tiene uno, sale para poder quitárselo.
- Para repartir varios conceptos a la vez, todos tienen que costar lo mismo ese día.
- Lo programado se guarda completo en su fecha, el fondo y la regla: un cambio puesto después para antes de ese día no lo altera, y ese día vuelve a mandar lo programado.
- Con movimientos sin contabilizar no se pasa de reparto a fondo único, ni al revés, desde esa fecha: quedarían sin fondo o en otro.
- Un concepto no se crea ni se reactiva con un fondo cerrado.
- Un recibo de contingencia usa el fondo del día del papel.
- **Excepción a la fecha de la operación:** el reconocimiento de una deuda de hojas usa el fondo y la regla que rigen el día que se registra, aunque el asiento lleve fecha del 31 de diciembre. Ya era así con la regla; mezclar la regla de hoy con el fondo de entonces daría un asiento incoherente.
- Límite: si se programa el fondo de un concepto que todavía no tiene cuenta y después se le pone una cuenta que reparte, manda el reparto. Se ve en la columna «Próximo cambio».

Revisado el 24-dic (dos revisiones independientes; hallazgos corregidos): 7.241 pruebas de base, 430 unitarias, compilación, uso simultáneo y navegador. No verificado: el cobro de contingencia de «Otros ingresos» en el navegador y el lector de pantalla.

El resto del documento es el diseño previo.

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
