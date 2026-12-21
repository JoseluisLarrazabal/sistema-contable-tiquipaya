# Plan: kardex por vehículo, elegibilidad y consulta de la bitácora (KAR-01, KAR-02, AUD-01)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Historias | KAR-01 (SIS-25, 3), KAR-02 (SIS-54, 3), AUD-01 (SIS-5, 3) |
| Rama | `feat/kardex-bitacora` |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## Objetivo

- La contadora ve qué semanas compró cada vehículo, con recibo, fecha, usuario y precio de entonces, y qué vehículos tienen semanas sin comprar.
- Se sabe qué vehículos cumplen para el Canastón y cuánto les falta.
- ADM y CON consultan quién cambió qué, cuándo y por qué, sin leer datos técnicos.

## Principio

Todo es **solo lectura**: tres consultas sobre lo que ya existe. No se crea ninguna tabla ni se guarda un «cierre». Ejecutar dos veces no puede duplicar nada (T07) porque no escribe.

## Decisiones

### Kardex (KAR-01)

1. Una sola regla de cumplimiento: la que ya usa la ventanilla (`cobro_vehiculo` y las funciones de nivelación). No se escribe una segunda fórmula de hojas compradas, niveladas, previas o faltantes; si hace falta, se comparte la existente.
2. Un kardex por vehículo y gestión: las 52 semanas con estado, recibo, fecha, usuario y precio histórico de la línea. Las anuladas se ven como anuladas y no cuentan. Vale para hoja de ruta y para frecuencia.
3. Dos vehículos del mismo socio nunca se suman: la búsqueda por socio lista sus vehículos por separado.
4. Las hojas cargadas del sistema anterior y las niveladas se muestran como cantidades, aparte: no tienen semana.
5. Lista de **semanas sin comprar** de todos los vehículos de una gestión, con filtro por línea y modalidad. Solo informa: no es deuda (contadora, 17-dic).

### Elegibilidad del Canastón (KAR-02)

6. Se calcula por vehículo de hoja de ruta: compradas + niveladas + previas contra el mínimo de `parametro_gestion`, a la fecha de corte que se elija (por defecto, hoy). 45 de 48: no elegible, faltan 3, Bs 270 con la tarifa vigente.
7. Si la gestión tiene fecha límite de regularización, lo nivelado después no cuenta para el Canastón, aunque sí libera la venta de hojas.
8. No crea cuentas por cobrar.
9. Un vehículo que entró a mitad de gestión se marca con su fecha de alta. El mínimo individual se resuelve con la exención con motivo que ya existe; no se agrega otro mecanismo.
10. Un vehículo sin datos de la gestión sale como «sin datos», nunca como elegible ni como no elegible.

### Bitácora (AUD-01)

11. Se lee de `app.audit_log` con su RLS actual, que ya oculta a CON lo que no le corresponde. No se tocan los triggers.
12. Filtros por módulo, usuario y rango de fechas, en hora de Bolivia. Paginada por `id`, no por desplazamiento.
13. Cada cambio se lee en palabras: módulo, acción, qué registro, campos que cambiaron (antes y después) y motivo. Los identificadores internos se traducen a un nombre cuando se puede y nunca se muestran como dato principal. Los campos técnicos (`org_id`, `updated_at`) no se listan.
14. Las operaciones, los recibos y los asientos no pasan por la bitácora: son inmutables y llevan autor y fecha propios. La pantalla lo dice y enlaza a Caja y a los Libros.

## Pantallas

- `/kardex`: buscar por placa o socio; kardex del vehículo; pestañas «Semanas sin comprar» y «Canastón». Impresión y Excel de las tres vistas, con sus filtros.
- `/configuracion/bitacora`: consulta con filtros, para ADM y CON.
- Enlace al kardex desde la ficha del vehículo.
- AUX no entra a ninguna.

## Verificación

- 45 de 48: faltan 3, Bs 270; 48: elegible; 45 compradas + 3 niveladas a tiempo: elegible; niveladas tarde: no elegible y venta libre.
- El faltante del kardex es igual al que muestra la ventanilla, para todos los vehículos de demostración.
- Anular una hoja la saca del cumplimiento. Cambio de precio: cada semana conserva el suyo. Cambio de placa o de titular: el kardex sigue al vehículo.
- Dos vehículos del mismo socio, por separado. Exento, sin datos y alta a mitad de gestión.
- Bitácora: cada tabla auditada tiene nombre legible, con una prueba que falla si se agrega una tabla sin él; CON no ve lo que hoy no ve; otra organización, nada; un cambio a las 23:30 cae en su día de Bolivia.
- Volumen: 600 vehículos con 27.000 hojas y 100.000 filas de bitácora, por debajo de 1 s en cada consulta.
- 1366 y 390 px, teclado, impresión y Excel.

## Decisiones tomadas al construir (21-dic-2026)

1. **Regla única del faltante.** `app.faltante_hojas` pasa a ser un envoltorio de `app.faltante_hojas_a` (mismos parámetros más fecha de corte y fecha límite). Misma firma y columnas; la ventanilla la llama sin corte ni límite. La interna es `stable` (el envoltorio sigue `volatile`): la exige `db lint` para las consultas `stable`, y la concurrencia de cobro y nivelación se volvió a probar.
2. **Canastón: hoja de ruta y camioneta** (todo lo que cobra hojas), no solo hoja de ruta como dice el punto 6. Camionetas compran hojas y tienen el mismo mínimo. Si la contadora dice que no entran, es un filtro de una línea en `elegibilidad_canaston`.
3. **Semanas fuera de servicio** (antes del alta o mientras estuvo de baja, también si después se reactivó) salen como «No corresponde» y no cuentan como sin comprar. En servicio = alguna titularidad o placa cruza la semana (`app.semanas_en_servicio`); se miran las dos porque corregir el «desde» de una puede dejar un hueco.
4. **Las anulaciones se miran a hoy:** una hoja anulada después del corte tampoco cuenta para un corte anterior.
5. **La fecha límite compara la fecha contable** de la operación de nivelación.
6. **La volqueta no entra en «semanas sin comprar»** (paga por gestión); su pago se ve en su kardex.
7. **Nombres de la bitácora en el comentario de cada tabla** (`comment on table app.x is 'bitacora:{…}'`), no en una tabla de catálogo. **Para cualquier migración que agregue una tabla auditada:** si no lleva ese comentario, la prueba 118 falla a propósito.
8. **La consulta de la bitácora es `security definer`** y usa la misma lista de tablas ocultas que la política `audit_log_select`: `app.bitacora_ocultas` (la política se reescribió para llamarla; la visibilidad de ADM, CON y AUX no cambia, probado en 118). Una tabla que CON no deba ver se agrega solo ahí.
9. La paginación de la bitácora son los enlaces «Ver cambios más antiguos» (por `id`), sin código en el navegador.
10. **Cambiar la modalidad no esconde recibos:** el kardex muestra las hojas, frecuencias, nivelaciones y el pago anual de la gestión, sea cual sea la modalidad de hoy. Si una semana tiene hoja y frecuencia, sale una sola fila (el recibo de la modalidad de hoy).
11. **Canastón de una gestión sin empezar** (o con corte anterior a su inicio): se rechaza con «la gestión X empieza el dd/mm/aaaa». Con la gestión en curso, la cabecera dice cuántas semanas faltan.
12. **Nivelación tardía:** el kardex avisa cuántas hojas no cuentan para el Canastón.

## Preguntas para la contadora

- **Canastón y cambio de modalidad:** la elegibilidad usa la modalidad que el vehículo tiene hoy (quien pasó de hoja de ruta a radiomóvil o volqueta a mitad de gestión no aparece, y quien entró a hoja de ruta se mide con el mínimo completo). ¿Debe contarse la modalidad que tenía durante la gestión, o un mínimo proporcional?
- **Camionetas:** ¿entran al Canastón? (decisión 2).
