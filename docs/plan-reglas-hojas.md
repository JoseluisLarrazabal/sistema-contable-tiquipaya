# Plan: reglas de hojas y frecuencias del 22-dic, feriados y firmas

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Aprobado | CTO, 22-dic: las cinco reglas de la contadora. CEO, 22-dic: puntos 3a, 4, 5 y 9 ([`fuentes/aclaraciones-ceo-2026-12-22.md`](fuentes/aclaraciones-ceo-2026-12-22.md)) |
| Rama | `feat/reglas-hojas`, migración `20270111100000_reglas_hojas.sql`, prueba `127_reglas_hojas` |
| Límite | Antes del 28-dic: ese día se cobra la nivelación de 2026 |
| Reemplaza | «Es la misma ley para todos» (CTO, 21-dic) y la parte C de [`plan-nivelacion-frecuencias-2.md`](plan-nivelacion-frecuencias-2.md) |

## A. Cuánto se exige por gestión

| Modalidad | Paga | Mínimo de la gestión | Canastón |
|---|---|---|---|
| Hoja de ruta | por semana | Le faltan hasta 12 para 52: **48**. Le faltan más: **52** | Sí |
| Radiomóvil | por semana | **52** | Sí |
| Camioneta | por semana, con concepto y tarifa propios | **52** | **No** |
| Volqueta | **una vez por gestión** | 1 pago | **No** |

1. Las faltantes se miden sobre las semanas **pagadas** (previas incluidas), sin contar la nivelación, como hoy se decide entre 48 y 52. Compró 40: paga 8. Compró 39: paga 13. Compró 30: paga 22. Ninguna: paga 52.
2. El 12 es un parámetro de la gestión, junto a los mínimos, no un número en el código. También el mínimo de cada modalidad.
3. Vale para todas las gestiones que se deban, no solo 2026.
4. El Canastón exige el mínimo de esa misma tabla: quien compró 39 y no nivela a 52 dentro del plazo no lo recibe. Camioneta y volqueta salen como «no corresponde».
5. **Volqueta:** vuelve el pago anual (uso `frecuencia_anual`, `cobrar_frecuencia_anual`), que se quitó el 21-dic; está en la historia (`f6fa60c`). Una gestión se paga una sola vez y en orden: primero la más antigua que se deba. No se le exigen semanas ni semanas de retorno. El concepto `frecuencia_volqueta` deja de usarse.
6. **Camioneta:** uso nuevo `frecuencia_camioneta`. No se sabe si los Bs 70 son por semana o por mes. Se construye por semana y queda **sin precio cargado**: no se le puede cobrar hasta tener la respuesta.

## B. Precio de cada gestión

7. La nivelación de la gestión G se cobra al precio vigente el **último día de G**, no al de hoy. Lo mismo la frecuencia anual y la nivelación de frecuencias.
8. Si no hay tarifa que cubra esa fecha, no se cobra y el mensaje dice qué gestión y qué concepto falta cargar. Nunca se usa otro precio en silencio.
9. La contadora puede cargar tarifas con fecha pasada mientras no haya operaciones del concepto en ese tramo. Comprobar que `guardar_tarifa` lo admite y que la pantalla lo explica.
10. Un cobro de varias gestiones muestra una línea por gestión, con su cantidad y su precio, en la pantalla, el recibo, el kardex y los reportes.
11. Las semanas atrasadas de la gestión en curso siguen al precio de hoy: es la misma gestión.

**Trampas de esta parte.** `app.registrar_operacion` pone el precio de la tarifa de hoy: el de la gestión tiene que llegar a la línea sin que nadie pueda mandarlo desde fuera. Y el asiento reparte por fondo con importes fijos que suman el precio: con un precio viejo no cuadran. Se usa el reparto de la regla vigente el mismo día que la tarifa (cambiar una tarifa ya crea la regla con su reparto). Si no hay una que sume, el cobro se registra y su asiento queda pendiente con el motivo; nunca se prorratea en silencio.

## C. Faltante o sobrante de caja

12. La contadora registra y aprueba el ajuste ella sola, con motivo y respaldo. Se quita la exigencia de dos personas y `app.puede_autorizar_ajuste()` incluye CON. Un solo paso en la pantalla, no «preparar» y «autorizar» por separado.
13. Sigue igual: el importe sale del arqueo, se puede cerrar con el faltante en investigación, queda en la bitácora a la vista de los fiscalizadores, y lo preparado antes no se pierde.

## D. Feriados

14. Tabla `app.feriado` (organización, fecha, nombre), auditada. La carga la contadora en Configuración; se puede borrar uno futuro.
15. `app.fecha_pase` avanza hasta el primer día que no sea feriado ni, si está configurado, domingo. Revisar todo lo que supone que el pase es D+1 o D+2.
16. No se carga ningún feriado en producción por migración. La pantalla ofrece agregar los nacionales y el departamental de un año, calculados (los móviles, desde Pascua), para que la contadora los revise y guarde.
17. Un feriado no impide cobrar: solo mueve la fecha del pase.

## E. Arqueo impreso

18. Dos firmas: «Responsable de caja» (contadora o auxiliar) y «Supervisor de arqueo» (delegado). Se quita la del fiscalizador.

## F. Tarifario modelo

19. En `docs/plan-cuentas-modelo/`: 10013 pasa a «Venta de línea», con cuenta `4110304`; `4120102` queda inactiva; 20000 (derecho de trabajo) en «no crear» hasta confirmarlo; 10033, solo lavadero, y la multa de radiomóvil con un código libre.

## Verificación

- pgTAP: cada modalidad con 0, 1, 30, 39, 40, 47, 48, 51 y 52 semanas, con y sin previas; Canastón de las cuatro; volqueta con una y tres gestiones debidas, orden, doble cobro y anulación; precio distinto por gestión, cambio de precio a mitad de gestión, gestión sin tarifa; ajuste por una sola persona y AUX, VEN y FIS rechazados; feriado simple, feriado con domingo, dos seguidos, cruce de año y de mes cerrado.
- Las pruebas 104, 117, 121 y 122 cambian por regla: cada cambio con su motivo.
- Concurrencia: dos cobros anuales de la misma gestión a la vez.
- Navegador a 1366 y 390 px: cobrar una nivelación de tres gestiones con tres precios, una anual de volqueta, un faltante, un feriado y el arqueo impreso.
