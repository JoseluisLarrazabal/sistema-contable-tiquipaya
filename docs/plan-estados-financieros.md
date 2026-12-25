# Plan: Balance General y Estado de Resultados preliminares (EF-01, EF-02, EF-10)

| | |
|---|---|
| Fecha | 23-dic-2026 |
| Historias | EF-01 (SIS-94), EF-02 (SIS-95) y la parte de EF-10 (SIS-133) que avisa de cuentas sin rubro |
| Rama | `feat/estados-financieros`, migración `20270111200000_estados_financieros.sql`, prueba `138_estados_financieros` |
| Decide | Dirección técnica, con potestad delegada por el CTO. Las reglas de acceso son del CEO y del lineamiento V1.1 ([`plan-cierre-gestion.md`](plan-cierre-gestion.md)) |
| Fuera | Emisión y exportación (EF-32), revisión y aprobación (EF-33), cierre anual (CTB-05). La columna comparativa se construyó después (EF-34, abajo) |

## Objetivo

Ver en pantalla, a cualquier fecha, cuánto tiene y cuánto debe el sindicato y si la gestión va con excedente o déficit, con las cifras del libro.

## Decisiones

1. **Una sola función en la base**, de solo lectura: recibe la fecha de corte y devuelve los dos estados. El Estado de Resultados va del 1 de enero del año del corte a la fecha de corte.
2. **Quién ve qué, decidido en la base:**
   - Contadora: **solo totales** (activo, pasivo, corriente y no corriente; patrimonio; ingresos, costos, gastos; excedente o déficit; comprobación de igualdad y avisos). La respuesta no trae rubros ni cuentas.
   - Superadministrador (QUIVO): además, el detalle por rubro y por cuenta.
   - Delegado, fiscalizadores, auxiliar y secretaria: nada. Los estados que verán son los emitidos (EF-32).
3. **Nadie exporta ni imprime una versión limpia.** Sin Excel, sin PDF y sin botón de imprimir. La marca «PRELIMINAR, CONSULTA INTERNA» está en la pantalla y también sale si alguien imprime desde el navegador.
4. **Agrupación desde el plan de cuentas**, sin tabla nueva: clase, después el grupo de nivel 2 («Activo corriente», «Costos») y después `rubro_eeff`.
5. **Signos:** cada importe va con el signo de su clase. Una cuenta que resta (previsión, depreciación acumulada, contraingreso) sale en negativo dentro de su rubro. Costos son los de código `5`; gastos, los de código `6`.
6. **Resultado sin cerrar.** Mientras no exista el cierre anual, el saldo de las cuentas de ingreso y gasto se muestra en el patrimonio en dos renglones calculados: «Resultado de AAAA todavía sin cerrar» y, si lo hay, «Resultados de gestiones anteriores todavía sin cerrar». Con eso el balance cuadra siempre que el libro cuadre.
7. **Preparado para el cierre:** el Estado de Resultados no cuenta los asientos de tipo `cierre` (si no, el 31-dic daría cero); el balance sí los cuenta. Los de `traspaso_plan` tampoco son resultado del año.
8. **Avisos, no bloqueos:** cuentas con saldo sin rubro (salen en «Sin rubro», y el total las incluye), un mismo rubro usado en dos grupos de la misma clase, saldos acumulados contrarios a su naturaleza (sin contar patrimonio; solo cuántos, para la contadora), operaciones sin asiento, y los de «Correcciones tras la revisión». El corte posterior a hoy se rechaza.
9. **Condición para CTB-05:** el asiento de cierre **se fecha dentro de la gestión que cierra**. Su reversión, aunque se fecha después, cuenta en la gestión del original (por `revierte_a`).

## Verificación

- Activo igual a pasivo más patrimonio en cada caso, y cada total igual a Sumas y Saldos al mismo corte.
- Con un asiento de cierre: el Estado de Resultados no cambia y el balance sigue cuadrando.
- Cambio de plan de cuentas a mitad de año: nada se duplica ni se pierde.
- Matriz de roles: la contadora no recibe detalle por ningún camino, tampoco llamando a la función directamente.

## Cómo quedó (23-dic)

Migración `20270111200000_estados_financieros.sql` (`public.estados_financieros(p_corte)`), pantalla `/contabilidad/estados` (enlace en Contabilidad para ADM y CON) y prueba `138_estados_financieros`.

Precisiones al construirlo:

- **Grupo:** la cuenta de nivel 2 **no imputable** que está sobre la cuenta, en su mismo plan. Una cuenta imputable de nivel 1 o 2 no tiene grupo y sale en «Sin grupo»: así su nombre nunca llega a la contadora como si fuera un grupo. El plan de demostración es así; el plan modelo no.
- **Contadora:** recibe grupos solo en activo y pasivo (corriente y no corriente). En patrimonio recibe el total, el patrimonio registrado y los dos renglones de resultado; en ingresos, costos y gastos, los totales.
- **Dos versiones del plan:** los grupos se juntan por su nombre (sin distinguir mayúsculas) y los rubros por su texto exacto.
- **Costos y gastos:** costos son las cuentas de gasto de código `5`; cualquier otra cuenta de gasto va en gastos. El plan de demostración usa el `5` para gastos y en la demo salen como costos.
- **Rubro en dos grupos:** solo si se repite dentro de la misma clase. «Diferencias de cambio» en `42` (ingreso) y `63` (gasto) no avisa.
- **Operaciones sin asiento:** la respuesta trae solo cuántas; los motivos pueden nombrar cuentas.
- **Impresión:** no hay botón. Con Ctrl+P sale la pantalla tal cual (con el menú, y puede cortarse en la primera hoja), con la marca cruzada en cada hoja.

Medido en local con 100.000 líneas en el libro (50.000 asientos en dos años, plan modelo), antes de las correcciones: 63 a 73 ms por llamada. Con ellas: 105 a 145 ms, ADM y CON; Sumas y Saldos de un año sobre los mismos datos, 115 a 145 ms.

## Correcciones tras la revisión (23-dic)

Salen de `/code-review high` y de la crítica contable.

| Caso | Qué hace |
|---|---|
| El libro empieza después del 1 de enero de la gestión del corte | Aviso con la fecha del primer asiento que no es de apertura (o del primero, si solo hay apertura) |
| Cierre hecho a mano | Aviso con la cantidad de asientos vigentes del año, que no sean `cierre` ni `traspaso_plan`, con líneas de resultado y de patrimonio a la vez. No cuentan los anulados ni sus anulaciones |
| Cambio de plan que mueve resultados al balance | Aviso si las líneas de `traspaso_plan` del año sobre cuentas de resultado no suman cero |
| Anulaciones de asientos de años anteriores | Aviso con la cantidad (fuera de `cierre` y `traspaso_plan`) |
| Reversión de un cierre en otro año | Cuenta en la gestión del cierre original |
| Gestión cerrada y sin resultado | En vez del renglón en cero: «Resultado de AAAA: ya está en el patrimonio» |
| Contadora | El aviso de saldo al revés no enlaza: «Revísalo en Sumas y Saldos». El de operaciones sin asiento sigue enlazando a Contabilidad |
| Más de dos avisos | Van en una sola lista |
| Textos fijos | Junto a «Cuadra.»: «Esto no garantiza que los asientos estén completos ni bien clasificados.» Al pie del balance: «Solo incluye la depreciación y la diferencia de cambio que ya tengan asiento.» |

**Asientos automáticos que mezclen resultado y patrimonio:** ninguna regla de la demostración ni de la carga de configuración lo hace, y la apertura no admite ingresos ni gastos. La base no lo impide: una regla que Contabilidad configure así, o una rendición con líneas de las dos clases, contaría en el aviso.

Límites conocidos de los avisos:

- En la primera gestión, si el primer asiento es posterior al 1 de enero (p. ej. el 2 de enero), el aviso de inicio del libro sale aunque no falte nada.
- La cantidad de anulaciones de años anteriores incluye las que solo tocan cuentas del balance, aunque el texto diga que afectan el resultado.
- Anular después de un traspaso de plan un asiento del plan viejo deja saldo en la cuenta vieja: sale como saldo al revés, igual que en Sumas y Saldos.

## Flujo de efectivo, cambios en el patrimonio y notas (24-dic, EF-03, EF-04, EF-05)

El CEO pide los cinco estados. Migración `20270201600000_estados_complementarios`, prueba 165. Están en la misma pantalla, con la misma marca y las mismas reglas de acceso: la contadora ve totales; QUIVO, además, cuentas.

**Flujo de efectivo** (`public.flujo_efectivo`), por el método directo:

- Efectivo son las cuentas de las cajas y los bancos. De cada asiento cuenta su efecto neto en ellas, así un traspaso entre cajas o a banco no aparece.
- Lo que no movió dinero no entra: lo devengado, lo retenido de una garantía y el costo de lo vendido. Un pago con descuentos se reparte a prorrata entre las cuentas que explican el pago.
- Los saldos de apertura son saldo inicial, no una entrada del año. Anular un cobro del mismo año resta de lo cobrado; anular uno de un año anterior es una salida de este.
- La diferencia al cambiar bolivianos por dólares va en un renglón aparte. La de un cobro o un pago va con ese cobro o pago. No es la revaluación de los dólares guardados (FX-03).
- Comprueba que inicio más movimientos sea igual al libro.

**Clasificación por actividad: decisión técnica que debe confirmar quien firme por QUIVO.** Sale del código del plan modelo:

| Actividad | Contrapartida |
|---|---|
| Inversión | Activo no corriente (`12`), menos los derechos por cobrar (`122`) |
| Financiamiento | Patrimonio, capital de los préstamos recibidos (`21201`, `221`) y el ahorro de los socios |
| Operación | Todo lo demás |

El plan de la demostración no sigue esos códigos: ahí solo el ahorro y el patrimonio salen de operación.

Lo que tiene que aceptar o cambiar quien firme:

- **Préstamos otorgados** (`11206`, `1220103`): en operación, porque prestar a los afiliados es parte de la actividad del sindicato. Lo habitual es ponerlos en inversión.
- **Ahorro de los socios:** en financiamiento.
- **Intereses de préstamos, garantías e indemnizaciones:** en operación, a corto y a largo plazo.
- **Bien comprado a crédito:** no aparece en inversión. Su pago sale en operación, porque el método mira la contrapartida del pago, que es la deuda. La pantalla lo dice.

**Cambios en el patrimonio** (`public.cambios_patrimonio`): inicio, excedente o déficit, cierre, otros movimientos y final, que se compara con el patrimonio del Balance General. QUIVO lo ve también por cuenta.

**Notas:** texto con título, por gestión, dirigido a un estado o a todos. Las escriben la contadora y QUIVO; se numeran solas y cada cambio queda en la bitácora. Se congelan con la emisión (EF-32), que falta.

Medido en local con 50.000 asientos en el año: flujo 0,8 s; cambios en el patrimonio 0,07 s.

Límite: si en 2027 se anula un saldo de apertura de 2026, corrige el saldo inicial de 2027: ya no es igual al final de 2026, y la pantalla no lo avisa.

Límite: si dos personas cambian la misma nota a la vez, queda la última; el texto anterior está en la bitácora.

Límite: si el plan cambia el código de la cuenta de una caja a mitad de año, el flujo no reconoce la cuenta vieja como efectivo y la pantalla dice «No cuadra».

## Cifras del año anterior en los definitivos (EF-34, SIS-222, 25-dic)

El CEO lo pidió el 23-dic: «Los estados financieros definitivos deberán incorporar información comparativa cuando corresponda». Migración `20270206960000_eeff_comparativo.sql`, prueba 198.

- **Dónde:** Balance, Resultados, Flujo y Patrimonio de lo emitido, en pantalla, papel y Excel, con una columna por año. Las notas y los preliminares no cambian.
- **De dónde salen:** de la versión **emitida** y vigente del año anterior. El pie de la hoja dice cuál es y, si el libro de ese año empieza después del 1 de enero, desde qué fecha.
- **Para aprobar un año hay que emitir antes el anterior.** Si su última versión está sin emitir, se rechaza con ese motivo, y la pantalla lo avisa antes de firmar. No se recalcula del libro: después del asiento de cierre el resultado de ese año ya es 0. Con el año siguiente en revisión, aprobado o cerrado, el anterior no se puede reabrir.
- **Sin asientos el año anterior:** una sola columna, como antes. Es el caso de 2026, la primera gestión.
- **Copia fija:** se guarda al aprobar, junto con las cifras del año. Corregir después el año anterior no la mueve. Lo emitido antes de esta migración se ve igual que siempre.
- **Rubros:** se juntan por nombre de grupo y de rubro; el que solo existe en un año sale con «—» en el otro.
- **Títulos de lo emitido**, los del CEO: «Balance General (Estado de Situación Financiera)», «Estado de Resultados», «Estado de Flujos de Efectivo», «Estado de Cambios en el Patrimonio» y «Notas a los Estados Financieros».
