# Plan: cuentas por cobrar y por pagar (CXC-01/02, CXP-01/02)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Historias | CXC-01 (SIS-50), CXC-02 (SIS-51), CXP-01 (SIS-52), CXP-02 (SIS-53): 12 puntos |
| Entregas | **PR 1:** base de datos (`feat/cxc-cxp-obligaciones`). **PR 2:** pantallas |
| Estado | **Implementado.** PR 1 (base de datos): #47. PR 2 (pantallas): `feat/pantallas-obligaciones`, ver «Diseño de las pantallas» |
| Límite real | `asiento_linea.obligacion_id` y la regla que la exige tienen que estar antes de la primera operación en producción: el libro es inmutable y no se rellena después |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic). La contadora confirma el tratamiento de la diferencia de cambio (DEC-08) |

## Objetivo

La contadora sabe quién debe, a quién se le debe, cuánto queda y cuándo vence, y ese saldo **es** el del mayor. Cobrar una deuda no es un ingreso nuevo y pagarla no es un gasto nuevo.

## Cómo nace una deuda

| Caso | Efectivo | Asiento |
|---|---|---|
| Préstamo o anticipo entregado; dinero con cargo a rendir | Sale de caja | Debe CxC · Haber caja |
| Préstamo recibido | Entra a caja | Debe caja · Haber CxP |
| Deuda reconocida (cuota, multa, alquiler) | No se mueve | Debe CxC · Haber la cuenta que elige la contadora |
| Compra o servicio a crédito | No se mueve | Debe gasto o activo · Haber CxP |
| Deuda anterior al sistema | No se mueve | Contra la cuenta patrimonial que elige la contadora. CTB-03 usa la misma tabla y calcula la diferencia **por deuda** |

**Fuera de alcance:** nivelaciones y frecuencias. Ya tienen su cobro en `/cobrar`, que acredita el ingreso y actualiza el kardex; reconocerlas aquí duplicaría el ingreso.

## Esquema

1. **`app.obligacion`** (inmutable): `tipo` (`cobrar`, `pagar`), código `CXC-001` o `CXP-001` (serie que se crea sola, como `AS`, y que ningún concepto puede usar), `persona_id` obligatoria, `vehiculo_id` opcional, `cuenta_codigo`, `moneda`, `importe`, `tasa_pactada` (nula si no hay), `fecha`, `descripcion`, `respaldo`. No guarda operación ni asiento: con dos tablas inmutables sería una referencia circular.
2. **`app.obligacion_movimiento`** (inmutable): deuda, `clase` (`origen`, `aplicacion`), `operacion_id` **o** `asiento_id` (exactamente uno), `importe` en la moneda de la deuda, `clave`, `huella`, autor y fecha. Únicos: `(org_id, operacion_id)`, `(org_id, asiento_id, obligacion_id)`, `(org_id, clave)` y un solo origen por deuda. Un asiento puede tener varias deudas (apertura); una operación, una.
3. **`app.cuenta_deuda`** (`org_id`, `cuenta_codigo`, `tipo`): qué cuentas llevan el saldo por deuda. En ellas toda línea **exige** `obligacion_id`, con la misma persona, cuenta y moneda; en las demás se prohíbe. No sirve `requiere_auxiliar`, que también marca ahorros, garantías y sueldos. Una cuenta con saldo sin deuda no se puede marcar. Toma la decisión que dejó abierta el punto 8 de [`plan-motor-contable.md`](plan-motor-contable.md).
4. **`app.obligacion_cuota`** (auditada, no inmutable: reprogramar es normal y no toca el libro): número, vencimiento, importe. Suma el importe de la deuda. Sin plan de cuotas hay una sola, con vencimiento opcional.
5. **`asiento_linea.obligacion_id`**, con FK compuesta e índice parcial `(org_id, obligacion_id)`. La reversión también la lleva.

## Saldo

6. **Sale del mayor**: suma de las líneas con `obligacion_id`, en dólares y en Bs. Es el principio 4 de [`arquitectura.md`](arquitectura.md): no hay un segundo libro que desincronizar. `obligacion_movimiento` solo vincula.
7. **Un trigger diferido en `asiento_linea`** revisa cada deuda tocada: saldo nunca negativo, y con cero dólares, cero bolivianos. Cubre VAL-04, anular un origen con pagos vigentes y cualquier vía futura.
8. **Este módulo exige plan de cuentas vigente y asiento inmediato.** Si la operación no se puede contabilizar, la RPC falla con el motivo y no guarda nada. Hay que activar el plan antes del 28.
9. Estado (`pendiente`, `parcial`, `pagada`, `anulada`, `vencida`) y reparto entre cuotas (la más antigua primero): calculados, nunca guardados.

## Dólares

10. **La deuda baja a su valor en libros**: `Bs pendientes × USD aplicados ÷ USD pendientes`; el último pago toma todo lo que queda en Bs. La diferencia contra la caja va a resultado. Así no queda residuo aunque cambie la tasa. Ejemplo: USD 100 a 7,50, reconocidos a 6,96: Debe caja 750; Haber CxC 696; Haber ganancia 54.
11. **Dos cuentas para la diferencia**: ganancia `4210201`, pérdida `6310201`, en la regla. La diferencia es lo que falta para balancear, no otra fórmula.
12. La tasa contable del día va en `operacion.tc` y la usada en el cobro en `operacion.tc_real`. La línea de la deuda lleva la tasa que resulta de su valor en libros.
13. **«Saldar»**: si lo pagado cubre el saldo dentro del redondeo de la tasa, se aplica todo el saldo.
14. Combinaciones admitidas: deuda en Bs con caja en Bs; deuda en USD con caja en USD; **cobrar** deuda en USD con caja en Bs. Las demás se rechazan con un mensaje claro.

## Motor

15. **`regla_linea.importe = 'obligacion'`**, con cuenta y `caja_ref` nulas, igual que `retencion`: la cuenta sale de la deuda. `caja_ref` no cambia.
16. Se redefinen seis funciones, cada una desde su **última** versión: `asiento_verificar` (el espejo compara `obligacion_id`), `revertir_asiento`, `insertar_asiento`, `crear_asiento`, `asiento_linea_validar` y `generar_asiento` (`diferencia_cambio` sin caja destino). No cambian `registrar_operacion`, `anular_operacion` ni `contabilizar_operacion`.
17. **Con efectivo**, orden de creación: deuda (si nace) → operación con `p_contabilizar = false` → movimiento → `contabilizar_operacion`. **Sin efectivo:** deuda → `crear_asiento` de tipo `ajuste` → movimiento.
18. **Dos usos de concepto nuevos**, `deuda_entrada` y `deuda_salida`. `registrar_egreso` rechaza un concepto con uso, como ya hace `registrar_ingreso`. `imprimir_recibos` los admite.
19. **Reportes:** un cobro de deuda y un préstamo recibido no se suman a los ingresos del Resumen: van en su propio renglón, «Cobros de deudas y préstamos». El dinero que entra a caja sigue en REP-04.
20. **Orden de bloqueos:** clave → plan → periodo → operaciones originales por id → cajas por id → **deudas por id** → conceptos → personas → fondos → serie del recibo → serie `CXC`/`CXP` → `AS`. La deuda va después de la caja porque `anular_recibos` ya toma operaciones y cajas. En la anulación, el candado de la deuda lo toma un trigger en `operacion`.
21. **Idempotencia:** la RPC mira la clave antes de hacer nada. Sin efectivo, `clave` y `huella` están en el movimiento.

## Reglas

22. **Contrapartida sin efectivo:** ni caja, ni cuenta de deuda, ni cuenta con auxiliar, ni inventario. Lleva fondo cuando es ingreso o gasto: sin él, ese importe falta en el informe por fondo.
23. **Rendición:** varias líneas de gasto con cuenta, fondo, importe y comprobante. Tope, el saldo; lo gastado de más es un egreso aparte. Lo que sobra se cobra. La misma RPC sirve para condonar.
24. **Anular:** los movimientos con efectivo, por la vía actual (`anular_recibos`). Los asientos sin efectivo, con una RPC propia y la misma regla de roles: CON el mismo día, ADM cualquier fecha, reversión con fecha de hoy y motivo. El origen no se anula con pagos vigentes. Una deuda de la apertura no se anula: se corrige con un movimiento.
25. Un pago no es anterior a su deuda. `operacion.persona_id` es siempre el deudor o acreedor; quien paga en su nombre va en el detalle.
26. Una deuda ya empezada se carga con lo pendiente a esa fecha y las cuotas que faltan.
27. **Permisos:** CON registra; ADM consulta y anula como hoy; AUX no entra.
28. **Intereses:** ingreso o egreso aparte. No bajan el capital.

## Pantallas (PR 2)

- `/cuentas`: Por cobrar y Por pagar; filtro por persona y estado; total por moneda, nunca sumadas.
- Nueva deuda: primero el caso, después los campos que ese caso usa.
- Ficha: datos, cuotas, movimientos con su recibo y asiento; Cobrar, Pagar, Rendir y Anular.
- La cuenta de una deuda nueva se elige solo entre las de `cuenta_deuda`.

**Fuera de estos dos PR**, sin perder nada irreversible (el CTO lo pasó de enero al 28-dic, ver [`plan-28-dic.md`](plan-28-dic.md)): pagar en una moneda deudas de otra (salvo el punto 14), reprogramar cuotas desde la pantalla, compensar, castigar con previsión, y formato propio de recibo.

## Verificación

- 270 − 90 = 180 (T08), con una cuota. Compra a crédito de 3.000, pagos de 1.000 y 500: queda 1.500 (T09). El resultado no cambia con los pagos.
- Dólares: 33,33 + 33,33 + 33,34 a la misma tasa; 50 a tasa 10 y 50 a tasa 11; el ejemplo del punto 10; anular el primer pago después del segundo. Siempre cero dólares con cero Bs.
- **Mutación:** sin `obligacion_id` en `revertir_asiento`, la prueba falla.
- Un egreso común a una cuenta de deuda (`1120602`) no deja una línea sin deuda.
- Repetir la clave con datos iguales y distintos, con y sin efectivo.
- Fondo de 1.000: 800 en comprobantes y 200 devueltos dejan 0, y el gasto sale con su fondo.
- Anular pago; origen con y sin pagos; origen y pago en un mismo lote; asiento sin efectivo por CON hoy, por CON otro día (se rechaza) y por ADM.
- Asiento de apertura con dos deudas: anular una se rechaza.
- Concurrencia real: dos cobros con la misma caja y con cajas distintas; cobro contra anulación de otro pago (el interbloqueo del punto 20); cobro contra anulación del origen; dos rendiciones; cobro contra cierre de periodo.
- El cobro de una deuda no suma en los ingresos; caja = mayor en todos los casos.
- Otra organización con sus propias deudas, y AUX: sin acceso.
- Respaldo y restauración con las tablas nuevas.

## Decisiones de la implementación (PR 1)

Migraciones `20261231200000_obligaciones.sql` (tablas, libro y motor) y `20261231200100_obligaciones_rpc.sql` (RPC y vistas). Pruebas: `113_obligaciones.test.sql` y `concurrencia_obligaciones.sh`.

**Cambios respecto del plan v2**

- **Punto 17, orden con efectivo:** operación (sin contabilizar) → deuda → cuotas → movimiento → `contabilizar_operacion`. La deuda ya no nace antes de la operación: así la serie del recibo se toma antes que la `CXC`/`CXP`, como pide el punto 20. Con la deuda primero, el orden real era el contrario.
- **Punto 3, marcar una cuenta:** se rechaza si la cuenta tiene **cualquier** línea en el libro (no solo «con saldo») o si es de una caja: una línea vieja sin deuda no se podría revertir. Desmarcar, solo sin líneas. Las dos toman la clave exclusiva del plan (como `guardar_caja`); un trigger impide que una cuenta de deudas sea de una caja y al revés.
- **Punto 27, quién registra:** solo CON crea deudas, cobra, paga y rinde. ADM consulta, anula y marca cuentas. AUX no entra.
- **Punto 7, invariante:** además de «saldo nunca negativo» y «cero USD ⇒ cero Bs», se exige «quedan USD ⇒ quedan Bs».
- **Redefiniciones fuera de las seis del punto 16** (cada una desde su última versión): `anular_recibos` (bloquea las deudas por id entre las cajas y las series: sin eso, un cobro y una anulación de otro pago de la misma deuda se bloquean entre sí; la prueba de concurrencia lo reproduce al quitarlo), `registrar_egreso` (rechaza un concepto con uso), `imprimir_recibos` (admite `deuda_entrada`), `filas_ingresos` e `ingresos_json` (punto 19), `concepto_uso_validar` y `fijar_uso_concepto` (usos nuevos y series `AS`, `CXC`, `CXP` reservadas). No se tocan `guardar_concepto`, `guardar_regla` ni `recibos_de_grupo`.
- **Punto 16, `generar_asiento`:** la línea `obligacion` la arma `app.armar_linea_obligacion`; la `diferencia_cambio` de una operación de deuda no usa la fórmula con la caja destino: se emite **al final**, en el lado que falte para balancear (`falta > 0` ⇒ la línea al Haber, la ganancia). **La regla de un concepto de deuda debe traer las dos líneas de diferencia** (ganancia al Haber y pérdida al Debe), también en Bs: con un cobro en Bs de una deuda en USD hace falta.

**Contrato de las RPC** (`security definer`, `search_path = ''`; todas devuelven `jsonb` salvo las de marcar)

- `crear_obligacion_efectivo(p_clave, p_datos)`: `{tipo, persona_id, vehiculo_id?, cuenta, caja, importe, tc?, tasa_pactada?, descripcion, respaldo?, vencimiento? | cuotas?}`. `cobrar` = sale de la caja (concepto con uso `deuda_salida`); `pagar` = entra (`deuda_entrada`). La moneda de la deuda es la de la caja; en USD exige `tc`. **La fecha es siempre hoy** (con fecha atrasada reescribiría la caja de un día cerrado y arqueado); solo la deuda sin efectivo admite `fecha`.
- `crear_obligacion_sin_efectivo(p_clave, p_datos)`: `{tipo, persona_id, vehiculo_id?, cuenta, contrapartida: {cuenta, fondo?}, moneda, importe, fecha?, tc?, tasa_pactada?, descripcion, respaldo?, vencimiento? | cuotas?}`. Asiento de tipo `ajuste` el día de la deuda.
- `cobrar_pagar_obligacion(p_clave, p_datos)`: `{obligacion_id, caja, importe, tc?, tc_real?, a_nombre_de?, glosa?}`. `importe` es lo que mueve la caja. Cobrar una deuda en USD con caja en Bs exige `tc_real`; los dólares son `importe ÷ tc_real` y, si cubren el saldo dentro de `0,005 × tc_real + 0,01` Bs, se aplica todo el saldo («saldar»).
- `rendir_condonar_obligacion(p_clave, p_datos)`: `{obligacion_id, clase: rendicion|condonacion, glosa?, lineas: [{cuenta, fondo?, importe, comprobante}]}`. Importes en la moneda de la deuda, hasta el saldo; `rendicion` solo en deudas por cobrar (las por pagar solo se condonan); los Bs de cada línea salen del valor en libros por mayor resto.
- `anular_asiento_obligacion(p_asiento_id, p_motivo)`: `{asiento_id, revierte_a, obligacion_id}`. Solo asientos `ajuste` de **una** deuda; los de apertura o de varias deudas se corrigen con un movimiento. Los recibos se anulan con `anular_recibos`.
- `lista_obligaciones(p_filtros)`: `{tipo?, persona_id?, vehiculo_id?, estado?}` → `{filas: [...], totales: [{tipo, moneda, cantidad, importe, saldo, saldo_bs}]}`; los totales no mezclan monedas ni cuentan las anuladas.
- `ficha_obligacion(p_id)`: datos, `estado`, `saldo`, `saldo_bs`, `aplicado`, `cuotas` (con `aplicado`, `pendiente`, `vencida`) y `movimientos` (con recibo o asiento y `anulado`).
- `marcar_cuenta_deuda(p_cuenta, p_tipo)`, `desmarcar_cuenta_deuda(p_cuenta)`, vista `v_cuentas_deuda`.
- **Idempotencia:** la clave se mira antes de hacer nada, con el mismo candado de `registrar_operacion`; vive en el movimiento (`clave` y `huella` de nombre de RPC + datos). Repetida con los mismos datos devuelve la misma respuesta (que no lleva saldos, solo lo registrado); con otros datos, error.
- **Tasa:** se lee solo en `app.obl_tasa(org, fecha, dado)`, que hoy devuelve el `tc` de la orden; cuando exista `app.tc_del_dia` se cambia ese cuerpo.

**Límites conocidos**

- La cuenta de una deuda conserva su código al cambiar de plan de cuentas ([`plan-cambio-plan.md`](plan-cambio-plan.md)).
- La tolerancia de conversión en USD solo falla con una reexpresión de más de unos USD 89.600 en una línea (la tasa lleva seis decimales).
- **Centavos que la caja no puede cobrar:** si queda un saldo menor que lo que un recibo admite (0,10) o un resto en USD, se cierra con una condonación.
- **Deuda anterior al sistema:** su fecha original no se guarda; la fecha de la deuda es la de su asiento. Va en la descripción si hace falta.
- **Rendición o condonación** solo se distingue por la glosa del asiento: el movimiento es `aplicacion` en los dos casos.
- «Inventario» no es una marca de la cuenta: se reconoce por la regla que la acredita por costo (`shortcut` en `app.obl_contrapartida`).
- El préstamo entregado sale con la serie `EG`: aparece en `v_egresos` y en el reporte de caja. `ingresos_de_hoy` lista también los cobros de deudas.
- Los vencimientos de varias cuotas no pueden retroceder: lo exige la RPC, no la tabla (reprogramar va en un PR posterior). Se admiten vencimientos pasados.
- Crear deudas del mismo tipo se serializa en la fila de la serie `CXC`/`CXP`.

### Correcciones de la revisión (clean-context)

- Un recibo y un renglón de reporte son «de deudas» porque la operación tiene movimiento, no por el `uso` que el concepto tenga hoy. `registrar_egreso` rechaza además un concepto cuya regla pide la línea de deuda, aunque le hayan quitado el uso. La ficha del concepto ofrece los dos usos y `/egresos` no lista conceptos con uso.
- Una cuenta de deudas no se marca si la usa una regla viva o una retención; reglas y retenciones no escriben en una cuenta marcada.
- `activar_plan` y `sin_resolver_plan` devuelven `deudas: [{cuenta, tipo}]`: cuentas de deuda que el plan nuevo no tiene, no sirven o cambian la moneda de sus deudas.
- `estado_configuracion` agrega la fila `deudas` solo si hay algo de deudas configurado; avisa (no bloquea) si quedó a medias.
- En una deuda en Bs, un asiento que no balancea es un error: no se fabrica una diferencia de cambio.
- Orden de candados también en `insertar_asiento`: cajas antes que deudas.
- Las respuestas idempotentes llevan `anulado`. «Los de hoy» muestra a la persona como pagador.

## Diseño de las pantallas (PR 2, 21-dic-2026)

Rama `feat/pantallas-obligaciones`. Sin mundo visual nuevo: mismas piezas que `/ahorros`, `/egresos` y `/kardex`.

**Rutas**

- `/cuentas`: pestañas «Por cobrar» y «Por pagar» en la URL (`?tipo=`), filtro por persona y estado también en la URL. Totales por moneda, nunca sumados. Entrada de menú «Cuentas» para CON y ADM.
- `/cuentas/nueva`: primero el caso (los cinco de «Cómo nace una deuda»), después solo los campos de ese caso. Solo CON.
- `/cuentas/[id]`: datos, cuotas, movimientos con recibo o asiento. Cobrar o Pagar, y Rendir o Condonar: solo CON y con saldo. Anular: CON el mismo día, ADM cualquier fecha; el efectivo con `AnularRecibos`, el asiento con `anular_asiento_obligacion`.
- `/configuracion/deudas`: marcar y desmarcar cuentas; un formulario crea los dos conceptos (`deuda_entrada`, `deuda_salida`) con su regla de cuatro líneas a partir de las cuentas de ganancia y pérdida por diferencia de cambio.

**Decisiones**

- **Migración chica** `20270103100000_obligacion_por_clave.sql`: `obligacion_por_clave(p_clase, p_clave)`, espejo de `traspaso_por_clave`. Las otras pantallas de dinero preguntan por la clave tras un corte; sin esta función no se podría ofrecer «Descartar» con seguridad.
- El enlace de la fila `deudas` de Configuración se cambia en la pantalla, no en la base: `estado_configuracion` es larga y redefinirla solo por una ruta no se justifica.
- Cobros y pagos: la moneda de la caja decide los campos. Solo se ofrecen las cajas que la base admite (punto 14 y sin la caja de ahorro).
- Todo importe viaja como texto decimal validado en centavos; la vista previa es informativa y el resultado lo da la base.

## Cambios del 28-dic (contadora, CEO y CTO)

Migración `20270211000000_cuentas_sin_condonacion.sql`. Manda sobre lo escrito arriba.

- **No se condonan deudas**, ni por cobrar ni por pagar: la base rechaza la clase `condonacion`. La rendición de fondos sigue igual; lo ya registrado se sigue leyendo. Las semanas de hojas (KAR-09) no cambian.
- **Planes de hasta 100 cuotas.**
- **Deuda en dólares:** la tasa se escribe al registrarla (propone la del BCB) y el asiento de origen usa esa. Al cobrar o pagar viene escrita y se puede cambiar; solo lo que difiera va a diferencia de cambio. También las por pagar se pagan desde una caja en Bs. Estas deudas quedan fuera del ajuste por tipo de cambio. `obligacion.tasa_en_libros = false` marca las anteriores (asiento a la tasa del día).
- **Con efectivo en dólares** la caja se mueve a la tasa del día y la deuda a la suya; la diferencia va a las cuentas de diferencia de cambio.
- **Sin la tasa del día vale la última registrada antes**, en todo el sistema.
- `/cuentas`: «Nueva por cobrar» y «Nueva por pagar»; en una por pagar se registra al tercero sin salir de la pantalla.

### Revisión posterior (mismo día, misma migración)

- **Tasa heredada:** las pantallas dicen «Última tasa: 11,60, del 25/12»; la glosa del ajuste por tipo de cambio también dice de qué fecha es.
- **Corregir una tasa:** cuenta como usada si algo vivo la usó desde su fecha hasta el día anterior a la siguiente registrada. Límite: si después se registra tarde un día intermedio, lo posterior a ese día deja de contar para la anterior.
- **Tasa al cobrar o pagar en Bs:** de la mitad al doble de la de la deuda. Al crear la deuda, fuera de esa franja respecto de la del BCB, se pide confirmar.
- **Rendición:** solo de lo que salió de caja o viene de la apertura, también reclasificado. Multas, cuotas reconocidas y semanas de hojas se cobran.
- **En Bs no queda un resto menor que 0,10:** se paga todo o se deja al menos Bs 0,10.
- **Arqueo de dólares:** sin cambio. Desde `20270210700000` los dólares se cuentan solo en la caja en dólares, en su moneda, sin equivalente en Bs.

### Céntimos en deudas en dólares (documentado, sin cambio)

Cobrando o pagando en Bs, los dólares que bajan son `importe / tasa` redondeado a 2 decimales, y el valor en libros que baja es proporcional a esos dólares. Aun a la misma tasa de la deuda puede salir una diferencia de cambio de centavos: deuda de USD 100 a 11,68, se cobran Bs 500 → bajan USD 42,81 y Bs 500,02 en libros → Bs 0,02 de pérdida. Lo mismo al saldar, cuando el importe queda dentro de la tolerancia (0,005 × tasa + 0,01 Bs).

## Cambios del 28-dic, segunda tanda: qué se rinde y cuentas encendidas

Migración `20270211500000_rendicion_y_cuentas.sql`, prueba 229. No toca asientos ni deudas.

- **Un préstamo no se rinde.** Cada cuenta de deudas dice si sus deudas se rinden (por omisión, no; solo las por cobrar pueden). Se rinde lo que además salió de caja o viene de la apertura. En una reclasificada tienen que rendirse **las dos** cuentas, la de la primera deuda y la de ahora: pasar un préstamo a fondos a rendir no lo vuelve rendible, y un fondo pasado a préstamos solo se cobra. Entre cuentas de fondos a rendir se sigue rindiendo. La migración lo enciende en las cuentas ya marcadas cuyo código empieza por `11203`.
- **Se elige al marcar la cuenta** (Configuración → Cuentas por cobrar y por pagar). En una ya marcada se cambia desmarcando y volviendo a marcar, lo que solo se puede sin líneas en el libro. Las cuentas que crea el Plan de cuentas con uso «por cobrar» nacen sin rendirse.
- **La casilla «se rinde» la configura Contabilidad, a propósito:** no se limita por código. La regla fija es que un préstamo va en una cuenta sin marcar.
- **Carga de configuración:** en `catalogos.csv`, `valor` = `rendir` es una cuenta por cobrar que se rinde.
- **Todas las cuentas de movimiento del plan vigente quedan encendidas** (pedido de la contadora para el asiento manual), con sus madres. Saldos, estados financieros, sumas y saldos y deudas no cambian. Se vuelven a apagar en Plan de cuentas.
- **`1120601`, `1120603` y `2110104`**, que no se habían marcado como cuentas de deudas por estar apagadas, se marcan en la misma migración (sin rendirse), si nada las usa ya. Quedan encendidas también en `plan_cuentas_modelo.csv` y «listo» en `catalogos.csv`.

**Listas que ahora ofrecen cuentas que no les corresponden** (no se cambiaron):

- Egresos («Otro…»), costo de ventas y planillas: deterioros, previsión de incobrables, ajustes por inflación y mantenimiento de valor (`6410103` a `6410108`, `6310203`), que no son salidas de dinero.
- Ingresos («Otro…») e ingreso por venta: reversiones (`4310104`, `4320101`) y ajustes ganados (`4310106`).
- Cuenta de inventario y cuentas de activos: previsiones y deterioros (`1120901`, `1130902`, `1220901`).

