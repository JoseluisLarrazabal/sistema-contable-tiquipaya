# Plan: cierre del día, arqueo y pase automático a banco (BAN-01, ARQ)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | Contadora, por Anett, 21-dic: «después de hacer el arqueo del día se crea un asiento contable de manera automática para pasar a la cuenta de banco e inician el saldo con 0,00». El CEO dijo lo mismo ese día: todo el efectivo va al banco a la mañana siguiente y la caja empieza en cero |
| Orden | CEO, 21-dic, 20:13: «tiene que ser posible cerrar día», después se hace el arqueo, y «luego de validar el arqueo, el asiento automático de caja como primer asiento del día siguiente» |
| Flujo | CEO, 21-dic, 20:17: precierre diario, arqueo, regularización de diferencias y cierre definitivo, con un ejemplo de faltante de Bs 20 |
| Aprobado | CEO, 21-dic, por medio del CTO, las cuatro reglas: ajuste preparado por Contabilidad y autorizado por Administración, dos personas distintas (10); importe tomado del arqueo (8); se puede cerrar con el faltante en investigación (11); el día no se reabre después del cierre definitivo (12) |
| Reemplaza | «No se implementa un traslado incondicional» (17-dic) y la decisión 6 de [`plan-ahorro-cambio-bancos.md`](plan-ahorro-cambio-bancos.md) en lo que toca al ahorro |
| Rama | `feat/cierre-a-banco`, sobre `feat/correlativos-anuales`. Migración `20270106100000` |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## Para qué

Control contra el retiro de dinero (CEO, 21-dic, 20:14): «si no cierra y hace arqueo, podría aún anular y sacar plata». Hoy Contabilidad puede anular un recibo del mismo día aunque el arqueo ya esté cerrado: ese es el hueco que se tapa.

## Diseño

El día es de todo el sindicato, no de una caja, y pasa por tres estados: **abierto**, **en precierre** y **cerrado**.

> **29-dic:** además del cierre general, la auxiliar puede precerrar y cerrar solo sus cajas, sin frenar al general ([`plan-cierre-por-caja.md`](plan-cierre-por-caja.md)). Ahí se cambian «el día es de todo el sindicato» y quién puede reabrir.

### 1. Precierre

1. CON o ADM hace el precierre desde Cajas y arqueo. Congela el saldo según sistema de cada caja.
2. Desde ahí no entra ninguna operación ordinaria con esa fecha: cobros, ingresos, egresos, ahorros, traspasos, deudas con efectivo ni **anulaciones**. El mensaje dice quién hizo el precierre y a qué hora.
3. Se controla en la base, en un solo punto (al insertar la operación), no en cada pantalla. Precierre y cobro se serializan: el cobro entra antes o se rechaza.
4. **Solo ADM reabre**, con motivo y registro en la bitácora, y solo antes del cierre definitivo. Si CON pudiera reabrir, podría anular y volver a cerrar. Los conteos hechos antes de reabrir se conservan, pero ya no sirven para cerrar: hay que contar de nuevo.

### 2. Arqueo

5. Se cuenta cada caja de efectivo y se compara con el saldo congelado. Contar antes del precierre sigue permitido como control, pero no sirve para cerrar.
6. **Corregir un conteo es hacer otro.** Ya funciona así: los conteos no se modifican y guardan fecha y usuario. Falta pedir el **motivo** desde el segundo conteo.
7. **El arqueo muestra las anulaciones** del periodo que abarca, en pantalla e impreso: recibo, importe, motivo, quién y a qué hora. El precierre no impide anular un recibo **antes** y quedarse con el efectivo, y en ese caso el arqueo cuadra. Solo se detecta viendo la lista.

### 3. Regularización de diferencias

8. Los cobros y egresos originales no se tocan. La diferencia se regulariza con un **ajuste de arqueo**, la única operación permitida durante el precierre. Está ligado al conteo y su importe es el de la diferencia: no se escribe a mano.
9. Faltante: Debe `6410101` (Faltantes de caja reconocidos), Haber la caja. Sobrante: Debe la caja, Haber `4310103` (Sobrantes de arqueo reconocidos). Las dos cuentas ya están en el plan modelo, **inactivas**: hay que activarlas.
10. CON lo prepara, con motivo y respaldo; **ADM lo autoriza** y recién ahí se registra. La base exige que sean dos usuarios distintos.
11. Es opcional («cuando corresponda»). Si el faltante todavía se investiga, el día se puede cerrar con la diferencia justificada y sin ajuste; queda a la vista como saldo de caja y se regulariza otro día, con la fecha de ese día.

### 4. Cierre definitivo y pase a banco

12. Exige el arqueo cerrado de cada caja de efectivo con movimiento o con saldo. No se reabre: un error posterior se corrige con una anulación en otro día, que ya es solo de ADM.
13. **Destino por caja, configurable.** Cada caja de efectivo puede tener una cuenta de banco de destino, de su misma moneda. Sin destino no hay pase. Así lo que falta confirmar (ahorro y dólares) se configura, no se programa.
14. El cierre registra los pases de todas las cajas **en la misma transacción**: o queda todo o nada.
15. **Fecha: el día siguiente al cerrado.** Como el día anterior ya no admite nada, son los primeros asientos del siguiente. Son las únicas operaciones que pueden llevar fecha de mañana: hoy la base rechaza toda fecha futura (`operacion`, `asiento`), y la excepción se limita a este origen.
16. El saldo final del día sigue mostrando el efectivo que se contó, y el siguiente empieza con el pase y queda en 0,00. El efectivo del 31 de diciembre figura en caja en el balance y pasa al banco el 1 de enero. El periodo del día siguiente tiene que existir y estar abierto; si no, el cierre lo dice y no se hace.
17. **Importe:** lo contado, sin pasar del saldo según libros. Con la diferencia regularizada son iguales y la caja queda en 0,00. Con importe 0 no se crea.
18. **Se avisa antes de cerrar:** «Pasan Bs X a <banco> con fecha <mañana> y la caja queda en Bs Y».
19. **Ahorro:** se levanta la prohibición solo hacia el banco configurado como destino de esa caja. Los traspasos a mano con la caja de ahorro siguen rechazados. Cuenta prevista: `1110303`, que hay que activar.
20. **Anular el pase** devuelve el dinero a la caja, con los permisos de siempre y desde su fecha. El arqueo no se modifica.

### Reglas comunes

21. Un ajuste contable sin caja ni banco (CTB-04) sí puede llevar la fecha de un día cerrado si el mes sigue abierto. Sin eso, la contadora no podría registrar en enero la depreciación del 31 de diciembre.
22. Si un día quedó sin cerrar y ya hay operaciones del siguiente, la ventanilla no se bloquea: se avisa, y el arqueo siguiente abarca los dos días.
23. Orden de bloqueos: plan, periodo, cajas por id. `cerrar_arqueo` hoy toma solo la caja: se corrige.

### Precisiones para la base (21-dic, noche)

24. **La barrera es «hasta tal fecha», no «tal día».** Con un precierre o cierre vigente del día D se rechaza toda operación con fecha menor o igual a D. Si no, quedaría abierta la puerta de cargar algo con fecha anterior.
25. **Qué día se puede precerrar:** hoy, o el último día con operaciones si después de él no hay ninguna (caso «ayer nadie cerró y aún no se vendió nada»). Si ya hay operaciones posteriores, se cierra hoy y abarca los días pendientes (22). Solo hay un precierre vigente a la vez.
26. **Medianoche.** Entre el precierre y el cierre puede cambiar el día y pueden entrar ventas de D+1. El saldo congelado, el tope del pase (17) y el ajuste se calculan con lo que hay hasta D, nunca con el saldo del momento. El pase saca de la caja lo de D y deja intacto lo vendido en D+1.
27. **Serialización.** Toda operación toma un candado compartido del cierre de su organización antes de comprobar la barrera; el precierre, la reapertura y el cierre lo toman exclusivo. El precierre no bloquea cajas: con el exclusivo tomado ya no hay operaciones en curso y su lectura es firme. Hay que demostrar que no hay interbloqueo con el orden plan, periodo, cajas.
28. **Reintentos.** Repetir con la misma clave un cobro ya registrado antes del precierre devuelve su recibo: la barrera solo frena operaciones nuevas. El precierre, el ajuste y el cierre también son idempotentes.
29. **El pase y el ajuste son operaciones reales** (recibo, asiento, bitácora), no asientos sueltos: caja y mayor tienen que seguir iguales.
30. **Primer uso.** Sin ningún cierre previo no hay barrera y todo funciona como hoy.

### Ejemplo (CEO)

Saldo al precierre 10.000, contado 9.980, faltante 20. Con el ajuste autorizado: Debe `6410101` 20, Haber caja 20, con la fecha del día. Al día siguiente, primer asiento: Debe banco 9.980, Haber caja 9.980. La caja empieza en 0,00. Es el caso de prueba principal.

## Por confirmar con la contadora (22-dic)

- El ahorro, ¿a una cuenta de banco propia o a la misma? ¿Los dólares también? Sin respuesta, esas cajas quedan sin destino.
- El faltante, ¿es siempre gasto del sindicato (`6410101`) o se le cobra a quien manejaba la caja (cuenta por cobrar)? Sin respuesta: gasto, autorizado por ADM.
- ¿Se registra el número de la boleta cuando se hace el depósito?
- Después del sábado, ¿el asiento lleva fecha del domingo o del lunes? Sin respuesta: el día calendario siguiente.

## Verificación

- El ejemplo del CEO completo, y el mismo caso con sobrante.
- Cada tipo de operación contra un día en precierre y contra uno cerrado; anular con CON y con ADM.
- CON no puede reabrir ni autorizar su propio ajuste; ajuste repetido; ajuste sobre un conteo que ya no es el último.
- Reabrir y volver a hacer el precierre; cerrar sin contar, con un conteo viejo o con una caja sin contar; cierre repetido (un solo pase por caja).
- Cerrar sin regularizar; regularizar otro día.
- Cero, sin destino, plan sin las cuentas o sin regla, anulación del pase.
- Los pases son los primeros asientos del día siguiente; 31 de diciembre con numeración anual; fin de mes con el periodo siguiente cerrado o inexistente.
- Una operación común con fecha futura se sigue rechazando.
- Caja = mayor en todos los casos; solo el ajuste cambia el resultado del mes.
- Concurrencia: cobro durante el precierre; dos cierres; cierre contra traspaso a mano.

## Cómo quedó (21-dic)

Donde esta sección difiera del diseño de arriba, manda esta. Cambios del 21-dic tras la revisión adversarial y la decisión del CEO sobre permisos (en el sindicato no hay nadie de Administración: la única con ese papel es la contadora, CON; ADM es el superadministrador de QUIVO).

- Barrera: un trigger `operacion_cierre` sobre `app.operacion`, por donde pasan todos los caminos. Candado `cierre:<org>`: compartido en las operaciones (dentro de `bloquear_plan_compartido`), exclusivo en precierre, reapertura, cierre y cambio de destino. Orden: cierre, plan, periodo, cajas por id, serie.
- **Permisos:** CON y ADM hacen precierre, cuentan, cierran, reabren (con motivo), fijan el banco de cada caja, las cuentas del ajuste y la fecha del pase. AUX no ve nada del cierre; solo lee el rechazo, que dice que lo reabre Contabilidad. Reemplaza al punto 4 («solo ADM reabre»).
- **Ajuste:** lo prepara CON o ADM y lo autoriza ADM, persona distinta. Está consultado al CEO. Quién autoriza, y por tanto quién anula un ajuste, vive en `app.puede_autorizar_ajuste()`; en la pantalla hay textos que nombran a Administración. Consecuencia mientras no cambie: la contadora prepara, pero solo QUIVO puede autorizar.
- **Ajuste anulado:** su diferencia vuelve a «sin regularizar» hasta contar otra vez; con el conteo nuevo se rehace. Con el día en precierre, si el ajuste de ese día se anuló después (hoy, sobre el de ayer), contar ayer otra vez no lo ve: se muestra el último conteo, cuadre o no, y se pide cerrar o reabrir primero.
- **Diferencia ya corregida:** un conteo no se ajusta, y la pantalla dice por qué, si (a) después de contar se anuló algo que ya estaba registrado al contar, de cualquier fecha (el conteo guarda en `corte` la última operación de la caja), o (b) con fecha posterior al día contado se anuló algo de ese día. Lo anulado antes de contar no estorba.
- **Movido por cada usuario:** lo que el conteo ve (hasta su día) y el arqueo cerrado anterior no vio, así saldo inicial + movido = esperado. Lo cobrado con fecha posterior al día que se cierra sale en el arqueo siguiente (el conteo guarda en `desde_fecha` hasta qué día vio el anterior).
- El motivo del conteo se pide desde el segundo conteo del mismo momento (mismo precierre, o mismo día sin precierre).
- Un ajuste preparado por conteo; para rehacerlo se cuenta de nuevo. Sus conceptos (`ARQ-FALTANTE`, `ARQ-SOBRANTE`, serie `AJ`) quedan inactivos: no se usan a mano. `6410101` y `4310103` van activas en el plan modelo.
- El precierre pide confirmación y propone el día pendiente más antiguo. Al contar y al ajustar en precierre se muestra cuánto de la caja es de operaciones posteriores.
- Si el cierre no puede pasar el efectivo porque después salió dinero de la caja, lo dice con las salidas: anular esa salida, o reabrir y cerrar el día de hoy.
- El cierre confirma por caja el importe, el banco y la fecha del pase; si algo cambió, no cierra.
- **Feriado o depósito que no se hizo:** CON anula el pase el día de su fecha (ADM, después también) y el dinero vuelve completo a la caja, también el del ahorro. No se borra ni se modifica.
- Hay una sola cuenta de banco: las cajas en bolivianos pasan a la misma. Se pueden crear otras en Cajas y cambiar el destino; lo ya cerrado conserva su banco.
- El pase en dólares usa la tasa de D+1 si ya está cargada; si no, la de D. Los pases no cuentan para la tasa del día.
- El periodo del día del pase tiene que estar abierto aunque no haya nada que pasar.
- La fecha del pase es D+1. Se puede configurar que el pase de un cierre de sábado lleve fecha del lunes; en ese caso el domingo no se cierra aparte.
- Sin hacer: registrar el número de boleta del depósito y cobrar el faltante a quien manejaba la caja (hoy la cuenta se puede cambiar, pero no admite auxiliar).
- Pruebas: `supabase/tests/database/122_cierre_dia.test.sql` y `supabase/tests/concurrencia_cierre.sh`.

### Límites conocidos

- Nada confirma que el depósito se hizo: el pase se registra al cerrar, sin boleta. Es la pregunta de la boleta (SIS-145).
- Si la caja de ahorro pasa a banco, no hay cómo traer dinero del banco para las devoluciones: la caja de ahorro no se traspasa. Se resuelve en AHO-03.
- Autorizar el ajuste primero y anular después el recibo que causaba la diferencia también la corrige dos veces; el siguiente conteo lo muestra como sobrante (o faltante).
- La comprobación de «diferencia ya corregida» mira anulaciones. Una diferencia corregida registrando después lo que faltaba (un recibo nuevo) no la detecta: antes de autorizar hay que mirar lo registrado desde el conteo.
- «Anulaciones que afectan esta caja», en el arqueo, tiene su propia ventana: si el día anterior quedó sin cerrar, puede omitir una anulación que sí suma en «Movido por cada usuario» (visto por lectura, sin reproducir).
- Repetir un conteo sin recargar, tras una respuesta perdida y una reapertura, muestra el conteo viejo; al cerrar el arqueo la base lo rechaza.
