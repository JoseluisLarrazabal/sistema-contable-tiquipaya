# Plan: correcciones del QA del 28-dic

| | |
|---|---|
| Origen | QA del 28-dic: Anett con la contadora (4:08 y 4:24 p. m.) y el CEO (4:21 p. m.). Lo pasó el CTO el 29-dic con la orden de implementarlo completo |
| Regla si chocan | Vale lo más reciente. Ambos vienen confirmados por la contadora |
| Publicación | Permiso permanente del CTO del 28-dic: lo que esté listo se publica y se le informa. Borrar datos se sigue preguntando |

## Seguimiento

| Parte | Qué | Migración | Pruebas | Estado |
|---|---|---|---|---|
| A. Socios y vehículos | Baja sin perder la placa, dar de baja a un socio, modelo y año, «Categoría», cambio de categoría y de herramienta | `20270221000000` | 237 | En producción (#191, 29-dic) |
| B. Ventanilla, cajas y egresos | «Caja o banco», reposición en Otros ingresos, conceptos sin monto, cada quien ve sus cajas, los dos bancos, conceptos de egreso que faltan | `20270222000000` | 238 | En producción (#194, 29-dic) |
| C. Cobros y Kardex | Hojas pendientes junto a frecuencias, los tres datos sobre las semanas, «Falta pagar», buscador de línea | `20270225000000` | 242 | En producción (#193, 29-dic) |
| D. Ahorro por vehículo | Saldo, habitual, consulta, registro por separado y devolución por vehículo | `20270224000000` | 240 y 241 | En producción (#195, 29-dic) |
| E. Materiales y reportes | Fechas e impresión del stock, reporte de varias cajas | `20270223000000` | 239 | En producción (#192, 29-dic) |
| F. Impresión en Windows | Los recibos salen diminutos en el equipo de la contadora | — | unitarias | En producción (#190, 29-dic); falta imprimir en el equipo de la contadora |

Todo publicado el 29-dic, por orden de migración: A, B, E, D, C. F no lleva migración. Lista original: [`fuentes/qa-2026-12-28.md`](fuentes/qa-2026-12-28.md).

Resultado en producción: 145 migraciones, hasta `20270225000000_falta_pagar`; respaldo anterior `~/respaldos-smtt/respaldo-2026-12-29-1132.tar.age`, sin movimientos entre ese respaldo y las migraciones. Creados los 22 conceptos de egreso y el banco `BCO-Ahorros` (1110302); la caja en dólares quedó asignada a Contabilidad.

## Cómo se interpretó

- **Reposición de material.** Anett pidió su recibo térmico en «Vender material»; 13 minutos después el CEO pidió quitarla de ahí. Se quita de Vender y se cobra en «Otros ingresos», también la auxiliar, con recibo en rollo.
- **«No hay registro de ahorro por separado» (CEO).** Está en una lista de cosas por corregir, y es posterior a la regla del 28-dic que lo había quitado: se repone el registro de ahorro sin hoja, ahora por vehículo. 
- **Ahorro por vehículo.** Cada vehículo tiene su saldo. Si cambió de titular, lo que ahorró el anterior sigue a su nombre con ese vehículo: así cuadra con el auxiliar contable por persona y con la devolución por venta de la línea.
- **«Quitar todas las cuentas que no son» (CEO, Caja).** No se borra ninguna: una caja con movimientos no se puede borrar. Se dejan de mostrar las que nadie usa. Contabilidad ve la suya general, la de ahorro y la de dólares, y los bancos; la auxiliar, las dos suyas.
- **Los dos bancos.** El general ya existía. Se crea el de ahorros en `1110302` («Banco cuenta Otros Ingresos M/N», nombre del CEO del 26-dic) con el banco y el número por completar en Configuración.
- **«Cambio de línea de 120 a Z12» y «cambio de herramienta es cambio de placa».** Dos acciones con fecha en la ficha: «Cambiar de categoría» y «Cambiar de herramienta (placa)».

## A. Socios y vehículos

1. Al dar de baja un vehículo se cierra su placa y `v_vehiculos.placa_actual` queda vacía. La vista devuelve la última placa y el último titular de un vehículo de baja, en columnas propias o en las mismas si ningún consumidor usa el vacío para decidir. Se revisa cada pantalla que muestra placa (ficha del socio, buscador, kardex, listas, reactivar, que propone la última placa y el último titular).
2. «Dar de baja al socio» en su ficha: una función nueva y atómica, con fecha y motivo, que cierra sus afiliaciones abiertas y da de baja sus vehículos vigentes. Antes de confirmar muestra qué vehículos se dan de baja y avisa si tienen deuda o ahorro por devolver; no lo impide. CON y ADM.
3. `modelo` (texto, hasta 60) en `app.vehiculo`, en la vista, en el alta y en la edición. El año ya existe: se agrega al alta. Los dos se ven en la ficha.
4. «Línea» pasa a «Categoría» en Socios y en la ficha y el alta del vehículo. En el Kardex, los recibos y los reportes sigue «Línea»: el pedido nombra solo Socios y Vehículo.
5. «Cambiar de categoría» con fecha y motivo, y su historial visible en la ficha. «Cambiar la placa» pasa a «Cambiar de herramienta (placa)».

### Cómo quedó

- **De baja.** `placa_actual` y `titular_id` siguen vacíos (el cargador de socios los usa como señal); `v_vehiculos` suma `placa_ultima` y `ultimo_titular_id`. El buscador muestra la última placa. El vehículo queda en la ficha de su último titular y «Reactivar» propone los dos.
- **Dar de baja al socio.** `public.dar_baja_socio` llama a las bajas que ya había, en una transacción. Avisa, sin impedir: cuentas por cobrar, semanas, nivelaciones y anualidades sin pagar de sus vehículos, y ahorro por devolver.
- **Categoría.** `public.cambiar_categoria` anota en `app.vehiculo_categoria`. El selector salió de «Editar los datos del vehículo» para que no haya cambios sin fecha ni motivo; un error de carga se arregla con otro cambio, y una fecha mal puesta eligiendo otra vez la categoría actual («corregir la fecha»).
- **Recibos.** Tomaban la categoría actual del vehículo. `imprimir_recibos` toma ahora la que había al cobrar (en talonario, a la fecha del papel), según la bitácora (`app.linea_al`): un «rige desde» retroactivo no altera recibos.
- **Límites.** El móvil del recibo y la «Línea» del Kardex y los reportes siguen siendo los actuales. La fecha de un cambio de categoría solo se compara con el cambio anterior, no con el alta del vehículo.

## B. Ventanilla, cajas y egresos

1. «Otros ingresos» y «Vender material»: el campo «Moneda» se reemplaza por «Caja o banco»; la moneda sale de lo elegido. Con banco se pide el número de boleta o de operación, igual que los demás movimientos de banco, y el asiento va a la cuenta del banco. El banco de ahorros no se ofrece: el ahorro no se mezcla con ingresos.
2. Los conceptos de «Otros ingresos» se listan sin el monto. El precio sigue apareciendo al elegir.
3. La reposición sale de Vender y entra en Otros ingresos (la base ya se lo permite a la auxiliar).
4. Cajas y arqueo muestran solo las cajas de quien mira; Contabilidad ve además los bancos. ADM y quien fiscaliza ven las que alguien usa o que tienen movimientos, y los bancos. `caja_diaria` la usa también el resumen del día: no se filtra ahí.
5. La migración asigna la caja en dólares a quien tiene la caja principal en bolivianos, si esa caja no tiene a nadie, y crea el banco de ahorros.
6. Conceptos de egreso para las cuentas de gasto que se pagan y no tenían: `6110103`, `6110104`, `6110105`, `6110106`, `6110111`, `6110304`, `6110503`, `6110602`, `6110801`, `6110802`, `6110903`, `6111005`, `6120101`, `6120102`, `6120104`, `6120105`, `6120106`, `6120203`, `6120204`, `6130104`, `6310103` y `5120101`. No entran depreciaciones, ajustes, diferencias de cambio ni costo de materiales vendidos: no se pagan por caja.

### Cómo quedó

- **Caja o banco:** `public.bancos_cobro` (ADM, CON, AUX; bancos de uso general) solo lo piden Otros ingresos y Vender; con el talonario de contingencia no hay bancos. La pantalla arranca en la caja habitual en Bs: un banco o los dólares se eligen a mano. Una venta cobrada en banco queda con detalle en la conciliación y por eso no entra en «Ingresos de hoy» ni en el informe de movimientos.
- **Boleta:** lleva al menos un número. Si ya está en un movimiento vivo de esa cuenta, se avisa con el comprobante anterior y se puede confirmar (un depósito puede pagar dos cosas).
- **Reposición:** Vender ya no la ofrece; la base la sigue aceptando en `vender` por las pestañas abiertas antes de publicar. En Otros ingresos la glosa de la reposición es obligatoria: «qué se repuso».
- **Cajas:** para contar y mostrar, la auxiliar y la secretaria solo ven las que tienen asignadas. «La única de ese tipo y moneda» vale como propia solo si no la tiene asignada nadie (para contar, solo Contabilidad y ADM). En una instalación con una sola caja sin asignar, la auxiliar cobra ahí pero no la cuenta.
- **Dólares:** la migración asigna la caja en dólares sin responsable a los usuarios activos con rol CON. Desde entonces la auxiliar no cobra en dólares en caja.
- **Banco de ahorros:** `BCO-Ahorros` se crea sin destino de cierre; banco y número quedan «Por completar» y se completan en Configuración, «Cajas y bancos».
- **Conceptos de egreso:** se crean solo para cuentas activas e imputables. En el plan modelo varias de la lista están inactivas: se activan en el plan de cuentas y el concepto se crea con «Otro…» o volviendo a correr `app.configurar_ventanilla_qa()`.

## C. Cobros y Kardex

1. «Falta pagar» reúne las hojas de ruta y las frecuencias. En Cobros se entra por «Falta pagar: hojas y frecuencias». En el Kardex desaparece el enlace suelto «Frecuencias pendientes»: la pestaña «Falta pagar» elige en «Qué no pagaron» entre Hojas de ruta (por omisión), Frecuencias, Cuota sindical y Pro-Canastón.
2. Encima de las semanas, en Cobros: pagadas, las que debe y, solo en hojas de ruta, cuántas faltan para el mínimo de nivelación (48). Las frecuencias no tienen mínimo: deben tener las 52.
3. El filtro «Línea» del Kardex es un buscador (`Combobox`).

### Cómo quedó

- Migración `20270225000000_falta_pagar.sql` (solo lectura), prueba `242_falta_pagar`.
- **Semana de hoja que se debe:** empezada, con el vehículo en servicio (desde su alta), sin hoja, sin condonar y sin derecho al trabajo; las niveladas o anteriores sin número cubren las primeras. Es la misma cuenta que muestra la ventanilla. La rejilla sigue ofreciendo las semanas anteriores al alta, pero no se cuentan y se dice desde qué semana.
- **Bloqueado:** no se le cuenta de la semana en curso en adelante en hojas ni en derecho al trabajo (no se le venden). En frecuencias la semana en curso se sigue contando, como antes.
- **Gestiones pasadas de hoja:** salen como «N por nivelar de G», las mismas que pide la ventanilla.
- **Mínimo que se muestra:** mientras la base pide 52, se mira lo que debe hoy: hasta el margen de la gestión (11 en 2027) se muestra 48; si debe más, 52 y cuántas pagar para que baje. Es solo pantalla: lo que se cobra no cambia, y el aviso del Canastón sigue con el mínimo de la base.
- Sin importes ni Excel: la lista de frecuencias no los tenía.
- **Límite:** con 950 vehículos ficticios sin pagar nada, la lista de hojas tarda 2 s al final de 2027, 5 s al final de 2028 y 8,6 s al final de 2029 (dos gestiones pasadas sin pagar por todos), sobre el límite de 8 s. Antes de 2029 conviene calcular las gestiones pasadas por conjuntos.

## D. Ahorro por vehículo

Hoy todo se calcula por persona. En producción no hay ningún ahorro registrado, así que no hay saldos que repartir.

1. El saldo es por vehículo, persona y moneda. Lo que no tenga vehículo (saldos de apertura) se sigue viendo como «Sin vehículo».
2. El tope de la devolución y la anulación se comprueban con ese saldo.
3. El ahorro habitual es del vehículo.
4. Consulta: se busca por placa, móvil o socio, y muestra un saldo por vehículo.
5. «Ahorros» muestra en su menú registrar, devolver, consultar y habitual. Registrar por separado exige vehículo.
6. Corregir un ahorro mal puesto lo pasa a otro vehículo.

### Cómo quedó

Migración `20270224000000_ahorro_por_vehiculo.sql`; pruebas pgTAP 240 y 241.

- El saldo es (vehículo, persona, moneda). Si el vehículo cambió de titular, lo del anterior queda como fila aparte a su nombre y se le devuelve a esa persona. «Titular anterior» solo si hoy el vehículo es de otra persona; un vehículo de baja sin otro titular dice «dado de baja». El total por persona sigue igual que la cuenta 2140101: los asientos no cambian.
- Registrar por separado exige un vehículo de hoja de ruta en servicio y va a nombre de su titular. Con derecho al trabajo activo no se ahorra: ni por separado ni como habitual.
- Talonario: vale la fecha del papel. Un vehículo vendido o dado de baja después se registra a nombre de quien era su titular ese día.
- «Pasar a otro vehículo»: queda a nombre de quien era titular del vehículo correcto el día del depósito (si no tenía, el actual); la pantalla lo muestra antes de confirmar. `app.admite_ahorro_suelto()` sigue en `false` y ahora significa «admite ahorro **sin** vehículo» (solo las pruebas la encienden).
- La migración se detiene si hay alguna devolución de ahorro sin vehículo (en producción hay cero ahorros).
- `ahorro_general`, `ahorro_de_persona` y `registrar_persona_con_ahorro` quedan sin uso en la web: retirarlas en una migración posterior.
- Web anterior (los minutos entre la migración y la publicación): devolver y poner el habitual funcionan si la persona tiene un solo lugar; si no, piden recargar. Nunca adivinan.
- El habitual que había por persona se copió a cada uno de sus vehículos que ahorran. En el alta de una persona ya no se pide: se pone al registrar el vehículo o en su ficha.
- El número de móvil es solo de radio móvil, que no ahorra: en ahorros se busca en la práctica por placa o nombre.

## E. Materiales y reportes

1. Materiales: desde y hasta. Muestra el stock al empezar, lo que entró, lo que salió y el stock al terminar.
2. «Imprimir stock», en hoja carta.
3. «Ingresos y egresos» admite varias cajas a la vez, en pantalla, impreso y en Excel.

### Cómo quedó

- Stock: sin fechas, el de hoy; con una sola, ese día. Inicial + entró − salió = final. Lo registrado y anulado dentro del rango no cuenta; anular en el rango algo anterior entra como entrada o salida (no hay columna aparte). Un ajuste de valor mueve solo el valor.
- Las cajas se marcan con casillas (ninguna: todas); vale también para REP-01 a REP-03, que comparten el formulario. Entre cajas elegidas lo entregado se compensa; con una sola caja de cada moneda se sigue mostrando lo que entregó y recibió.
- Límite: la lista de movimientos de un artículo sigue mostrando como máximo 200, ahora dentro del rango. El resumen no tiene ese tope.

## F. Impresión en Windows

El recibo no declara el tamaño del papel y usa el que tenga elegido Chrome. En Windows, si ahí dice Carta, la página se arma en carta y el controlador la reduce al rollo: sale a un tercio. En Linux la cola solo tiene papel de rollo y por eso salió bien.

- Las medidas del recibo son partes del ancho de la hoja: con carta o A4 elegida llena el ancho y, ya reducido al rollo, mide lo de siempre. En rollo no cambia. Comprobado generando el papel en carta, A4 y rollo.
- Los pasos de configuración del equipo están en [`formatos-impresion.md`](formatos-impresion.md). Falta imprimir uno en el equipo de la contadora.

## Verificación

- Cada parte: `tsc`, unitarias, pgTAP de lo tocado, `build` y la pantalla en un navegador con datos ficticios.
- Antes de publicar: CI verde, gates de la regla 2, respaldo y `--dry-run`.
- Después: la base y la web en producción, solo lectura.

### Hecho

- Cada flujo se recorrió con Playwright en una copia local con datos ficticios, como Contabilidad y como auxiliar, en escritorio y a 390 px, con las cinco partes juntas: bajas, categoría y corrección de su fecha, herramienta, modelo y año, cobros y ventas en caja y en banco, boleta repetida, arqueo, stock por fechas, reporte de varias cajas, pendientes, ahorro (registrar, devolver, consultar, habitual, dólares) y completar los datos del banco.
- pgTAP, concurrencia y unitarias en verde sobre el mismo contenido que se unió.

### Sin verificar

- Un recibo impreso en papel desde el equipo Windows de la contadora.
- El tiempo de «Falta pagar» con los 949 vehículos reales (en local, con 950 ficticios, 2 s al final de 2027).

### Pendiente

- Completar banco y número de la cuenta de ahorros en Configuración, «Cajas y bancos».
- Retirar `ahorro_general`, `ahorro_de_persona` y `registrar_persona_con_ahorro`, sin uso en la web.
