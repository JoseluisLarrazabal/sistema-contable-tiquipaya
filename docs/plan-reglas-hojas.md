# Plan: reglas de hojas y frecuencias del 22-dic, feriados y firmas

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Aprobado | CTO, 22-dic: las cinco reglas de la contadora. CEO, 22-dic: puntos 3a, 4, 5 y 9 ([`fuentes/aclaraciones-ceo-2026-12-22.md`](fuentes/aclaraciones-ceo-2026-12-22.md)) |
| Rama | `feat/reglas-hojas`, migración `20270108200000_reglas_hojas.sql`, prueba `127_reglas_hojas` |
| Límite | Antes del 28-dic: ese día se cobra la nivelación de 2026 |
| Reemplaza | «Es la misma ley para todos» (CTO, 21-dic) y la parte C de [`plan-nivelacion-frecuencias-2.md`](plan-nivelacion-frecuencias-2.md) |

## A. Cuánto se exige por gestión

**Desde la gestión 2027** (Anett, PR #140; CTO, 27-dic; `20270208600000_minimo_27_hojas.sql`, prueba `211`) cambia la hoja de ruta: completa 52 quien tiene **12 o más** por completar (`margen_hojas` = 11; con 40 compradas debe 12, no 8), y quien entró al sindicato **después del 1 de julio** de la gestión cumple con **27** (`minimo_hojas_nuevo`) y recibe **medio Canastón**; si llega al mínimo normal, el entero. La fecha de entrada es la más antigua de su placa o titular. Una baja y un alta con la misma placa no es un vehículo nuevo. Las hojas previas (también las condonadas al ingreso) cuentan para el 27. Las gestiones anteriores no cambian; la tabla de abajo es su regla.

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
6. **Camioneta:** uso nuevo `frecuencia_camioneta`. Bs 70 por semana, 52 al año (contadora y CTO, 22-dic). También puede pagar juntas las semanas del mes: hoy se juntan las atrasadas, la actual y la siguiente. El mes por adelantado quedó así (23-dic, `20270110200000_camioneta_mes.sql`, prueba `137_camioneta_mes`):
   - Además de lo que se vende a todos (hasta la semana siguiente), la camioneta paga las semanas de la **misma gestión** que la actual cuyo lunes es anterior al fin del mes siguiente **y** al 1-ene del año que viene. Entre dos gestiones, sin semana actual, no hay adelanto. Las demás modalidades no cambian.
   - No cruza de año ni de gestión porque una semana de enero cobrada en diciembre sería un anticipo (pasivo), no un ingreso de diciembre, y la contadora solo resolvió el caso de las hojas del 28 al 31-dic. **Cobrar enero en diciembre queda pendiente de la contadora (SIS-175)**; hasta entonces no se vende. La semana «siguiente» que ya se vendía sigue igual, aunque sea de enero o de la otra gestión.
   - «Marcar enero (4 semanas)» (tecla `M`): parte de la primera semana sin pagar y sin marcar, desde la actual, y marca las de su mes que falten; pulsado de nuevo ofrece el mes siguiente. Las atrasadas quedan para `P`, que también suma a lo marcado (todas las modalidades). El mes de una semana es el de su **lunes**.
   - Desde el 25-dic (contadora) ya no es un botón: la camioneta paga con una casilla por mes y las semanas sueltas quedan plegadas; `M` marca el siguiente mes con algo por pagar, incluidas sus atrasadas. La semana 1 que empieza en diciembre cuenta en enero ([`plan-28-dic.md`](plan-28-dic.md#ahorro-habitual-aho-06-y-camioneta-por-mes-cómo-quedó)).
   - Cada semana se cobra al precio vigente el día del cobro.
   - Con semanas pagadas más allá de la siguiente no se cambia la modalidad del vehículo (quedarían al precio de camioneta y, en hoja de ruta, sin hoja): primero se anula ese recibo (`app.exigir_sin_adelanto` en `guardar_vehiculo`).
   - `app.semanas_cobrables` no cambió: nivelación, semana 52, avisos, deudas, pendientes y retorno miran lo mismo que antes. El adelanto está en `app.semanas_vendibles` (validación del cobro y lista de la pantalla), que nunca pasa de 53 semanas.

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
15. `app.fecha_pase` avanza hasta el primer día que no sea feriado ni fin de semana (SIS-175: el banco atiende de lunes a viernes; activado por defecto y se puede desactivar). Revisar todo lo que supone que el pase es D+1 o D+2.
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

## Cómo quedó (22-dic)

Migración `20270108200000_reglas_hojas.sql`, prueba `127_reglas_hojas`.

**Criterios donde el plan no alcanzaba** (se eligió rechazar antes que cobrar mal):

- **Último día de la gestión G:** el día anterior al inicio de la gestión operativa G+1; mientras G no terminó, rige la fecha del cobro. La fecha la pone la base (`operacion_linea.fecha_precio`), nunca llega desde fuera.
- **Lo ya cobrado con la regla anterior** (nivelaciones y semanas) queda como está y sigue contando. Una gestión nivelada a 48 a la que le faltaban más de 12 aparece ahora debiendo la diferencia. Producción no tiene datos. La migración se probó sobre una base con la demo anterior (volqueta con nivelaciones y una semana cobrada): aplica, `FRVOL` queda sin uso e inactivo y esos recibos se siguen anulando.
- **Cambio de modalidad entre gestiones:** si la gestión tiene pagos solo de otra modalidad, se juzga con el mínimo de aquella aunque con la de hoy no falte nada (radiomóvil con 48 de 52 que pasa a hoja de ruta: «Por revisar», nunca «al día»). Si quedó completa, está al día; si no, «Por revisar»: no se cobra nada de ella, bloquea como «sin datos», y hay dos caminos. Si el socio debe pagar lo que falta, Contabilidad vuelve a la modalidad anterior, nivela y la cambia de nuevo. Si se le perdona, la marca exenta con el motivo; solo hay que anular antes si hay una nivelación o pago anual de esa gestión, o pagos de gestiones posteriores. Los recibos semanales válidos no se anulan. Una gestión con solo hojas previas (sin modalidad registrada) se juzga con la de hoy. Una volqueta que completó una gestión pagando por semana (regla anterior) sigue al día. Volqueta con la anual pagada que pasa a pagar por semana: el cobro de esa gestión se rechaza diciendo qué recibo anular.
- **Conceptos en una base que ya los tenga:** `frecuencia_volqueta` pierde el uso y queda inactivo (recibos y anulaciones siguen funcionando por el kardex). El concepto anual de antes no se reactiva solo: la contadora le asigna el uso `frecuencia_anual` y la tarifa. `frecuencia_camioneta` nace sin concepto ni precio.
- **Volqueta y previas:** solo 52 (pagada) o 0; un valor intermedio cargado antes del cambio de modalidad deja la gestión por revisar.
- **Anual:** se paga de la más antigua a la más nueva y se anula en orden inverso. La gestión siguiente pagada en la semana 52 usa el precio del día.
- **Reparto por fondo, una sola fuente según el precio.** El asiento usa siempre las cuentas de la regla del día de la operación; del reparto solo cambian los importes por fondo.
  - **Precio vigente (sin sucesor):** manda la regla contable y la tarifa no guarda reparto. Si ese precio cobra una gestión pasada, vale la regla que regía en la fecha del precio cuando reparte, suma lo cobrado y sus fondos siguen vigentes el día del asiento; si no, la de hoy si suma; si no, el asiento queda pendiente con el motivo. Se corrige en la cuenta del concepto. Cargado con fecha pasada, crea la versión de la regla con fecha de hoy. **Corregir la regla no cambia el reparto de las gestiones pasadas** que se cobren con ese mismo precio: siguen con la regla que regía en la fecha del precio. Para corregirlo se carga el mismo precio con fecha de hoy; el anterior pasa a tener sucesor y ya admite su propio reparto. Lo asentado no cambia.
  - **Precio con sucesor:** manda `tarifa.reparto` si lo tiene; si no, lo de arriba. Se guarda y se corrige desde el formulario del precio, con el mismo importe y la misma fecha aunque haya cobros. Fondos vigentes hoy y sin fecha de cierre. Un fondo que no existía el día del cobro deja el asiento pendiente y dice qué precio corregir.
- **Cierre de un fondo:** se rechaza si lo usa el reparto guardado de un concepto que hoy tiene precio.
- **Caso sin salida directa:** contingencia anterior a la versión de hoy de un precio vigente cargado con fecha pasada. Sigue la regla de su día; si no suma, se crea la versión de la regla con la fecha del precio. Si entre esa fecha y la versión siguiente ya hay asientos del concepto, la base no la deja crear y el asiento sigue pendiente hasta que el precio tenga sucesor.
- **El precio que gana sucesor** guarda el reparto de la regla que se reemplaza, si la regla de su fecha no suma su importe. **No ocurre cuando el sucesor se carga con fecha futura:** al llegar esa fecha, el anterior queda sin reparto y sus gestiones pasadas pueden quedar pendientes o, con el mismo importe, tomar los fondos del nuevo. **Al cargar el tarifario de 2026** hay que evitarlo: en cada concepto que reparte, la regla contable se crea con fecha 1-ene-2026 y el reparto que suma el precio, antes de cargar el precio. Si ya pasó, se corrige el reparto en el precio anterior.
- **Fondo con cierre programado:** no se admite en el reparto guardado de un precio con sucesor, aunque siga abierto hoy. Un cobro viejo pendiente que lo necesite queda sin asiento. Aceptado: el sistema arranca sin cobros anteriores.
- **Semana 52:** la gestión en curso no se nivela mientras su semana 52 se pueda vender y no esté pagada: primero se vende (o cobra) esa semana y después se nivela lo que falte. Consecuencia: con 39 semanas en la semana 52, vender esa hoja primero hace que luego falten 12 y se nivele a 48 (Bs 810 en vez de 1.170, a Bs 90); depende de la consulta sobre la regla de 12.
- **Huecos:** una gestión sin datos entre la primera con datos y la actual bloquea hasta que la contadora la cargue; no se salta a la siguiente.
- **Antes del sistema (CTO, 25-dic-2026):** «estamos empezando de 0». Una gestión que empezó antes de crear la organización no pide datos ni se debe, salvo la que Contabilidad cargue a propósito (`20270206680000`). El bloqueo por falta de datos queda solo para un vehículo registrado tarde, cuya placa o titular ya valían en una gestión que el sistema sí cubrió.
- **Anular hacia atrás:** no se anulan cobros de una gestión que quedaría incompleta si ya se pagaron semanas o la frecuencia anual de una posterior.
- **Ajuste de arqueo:** `registrar_ajuste` (ADM o CON) prepara y aprueba en un paso. Los preparados antes se registran con un botón.
- **Fin de semana (SIS-175, contadora, 22-dic):** el banco atiende de lunes a viernes. El pase de un cierre de viernes, sábado o domingo se fecha el lunes, o el siguiente día que no sea feriado. Hasta que llega esa fecha no se ofrece otro día para cerrar (se puede cobrar), y todo entra en el cierre de la fecha del pase. El cierre de mes no pide cerrar el sábado 31: ese efectivo pasa con el cierre del lunes, ya en el mes siguiente. La columna `pase_salta_domingo` conserva el nombre y significa «fin de semana»; viene activada y se puede desactivar.
- **Pases ya hechos:** guardar o quitar un feriado no recalcula un pase a banco ya registrado; si le cambiaría la fecha, se avisa al guardar y se mueve en «Cierre del día» (CAJ-02).
- **Feriados:** la pantalla propone los nacionales (DS 2750, traslado de domingo a lunes según DS 5483 de 2025) y el 14 de septiembre; la contadora los revisa y guarda. La migración no carga ninguno. El de un año concreto puede cambiar por decreto.
- **Tarifario modelo:** la multa de radiomóvil quedó con el código propuesto 10051.

**Consultas a la contadora (no se cambió nada):**

- El margen de 12 cuenta todas las semanas pagadas, también las atrasadas que se compran al final de la gestión. ¿Es así?
- **Contestada** (PR #140 de Anett, aprobado por el CTO el 27-dic): desde la gestión 2027, el vehículo de hoja de ruta que entra después del 1 de julio cumple con 27 hojas (medio Canastón). El que vuelve (reactivado, o dado de alta otra vez con su placa) no es nuevo.

**Por confirmar con la contadora o el CEO:** las gestiones niveladas a 48 con la regla vieja; las gestiones con solo previas de un vehículo que cambió de modalidad; el código 10051; si una gestión «Por revisar» se cobra o se perdona.
