# Plan: correcciones de la contadora y del CEO del 28-dic

| | |
|---|---|
| Origen | Reunión de Anett con la contadora (25 puntos) y respuestas del CTO con la contadora al lado, 28-dic-2026 |
| Regla de hojas | [`fuentes/regla-nivelacion-hojas-ceo-2026-12-28.md`](fuentes/regla-nivelacion-hojas-ceo-2026-12-28.md). «Se toma como ley» (CTO) |
| Autorización | El CTO autorizó construir todo el 28-dic. Desde esa noche, lo que esté listo se publica sin pedir permiso cada vez y se le informa. Borrar datos ya cargados se sigue preguntando |
| Reemplaza | El devengado de hojas y frecuencias del CEO, la condonación de deudas, el tope de 10 cuotas, el ahorro sin hoja de la auxiliar y la nivelación de frecuencias |

## Seguimiento

| Parte | Puntos | Qué | Migración | Estado |
|---|---|---|---|---|
| 1. Cargador de socios | 7 | Camionetas mal leídas, filas dudosas y números de móvil | — | Aplicado en producción el 28-dic: 67 vehículos nuevos, 67 de baja, 19 a camioneta. Las 38 filas dudosas ya tienen decisión y van en la próxima carga, salvo una sin línea |
| 2. Cuentas | 0, 1, 4 | Sin condonación, 100 cuotas, cambio a mano, alta de deudas por pagar | `20270211000000`; sigue `20270211500000` | En producción (#180, 28-dic; #182, 29-dic: solo se rinden fondos y anticipos, y las 83 cuentas apagadas están encendidas) |
| 3. Hojas y frecuencias | 13, 16, 20 | Tres cuentas de ingreso, sin cuenta por cobrar | `20270212000000` | En producción (#184, 29-dic) |
| 4. Derecho al trabajo | 17, 18 | Bs 60, correlativo propio, check en el vehículo | `20270219000000` | En producción (#188, 29-dic) |
| 5. Kardex y frecuencias | 0, 6, 8, 9, 11, 19, 20 | Condonar una semana, una hoja, filtro y móvil | `20270214000000` | En producción (#186) |
| 6. Pendientes de 2026 | — | Cargar quién debe qué semanas de hojas y frecuencias | `20270216000000` | En espera: el CTO pasa las listas; no frena nada (28-dic) |
| 7. Ahorro | 2, 3 | Solo junto con la hoja, con recibo aparte | `20270217000000` | En producción (#187, 29-dic) |
| 8. Contabilidad | 10, 12, 21, 22, 24 | Buscador de cuentas y de subcuentas, Diario vertical, fondos impresos | — | En producción (#179, 28-dic). Las cuentas apagadas se encendieron con #182 |
| 9. Planillas | 23 | Pagar desde la planilla; boleta en media carta | — | En producción (#185, 29-dic). El formato definitivo de la boleta lo pasa el CTO |
| 10. Fecha a fecha | 15 | En Frecuencias y en todo lo que se imprime | `20270211700000`, `20270217100000` | Cajas, Banco y Resumen en producción (#183, 29-dic). CxC y CxP (#187) y Frecuencias (#186), 29-dic |
| 11. Socios bloqueados | — | Los (0) con motivo quedan activos y bloqueados; los demás se borran | `20270220000000` | En producción (#189, 29-dic). Falta cargar los de la lista (#178) y decidir los inactivos ya cargados |

El 5 y el 14 ya estaban: los cobros salen en rollo y los bancos se registran en Configuración, Cajas.

## Decisiones

**Cuentas.** Se quita «Condonar» en por cobrar y por pagar, en la pantalla y en la base; rendir un fondo sigue. El tope sube a 100 cuotas. En una deuda en dólares la contadora escribe el tipo de cambio y **toda la deuda se lleva a ese cambio**: nace, se paga y se cierra con él, sin diferencia de cambio y fuera del ajuste al cierre. Al pagar, el cambio viene escrito y se puede modificar; si cambia, la diferencia va a resultado. Poder modificarlo es lo que pidió la contadora en el punto 1 («un campo a llenar, de amortizaciones de deuda»); se acepta de la mitad al doble de la tasa de la deuda. Las deudas por pagar ya se podían registrar en «Nueva deuda», pero solo si el tercero existía como persona, y no hay ninguno: se agregan los botones «Nueva por cobrar» y «Nueva por pagar» y el alta del tercero en la misma pantalla.

**Límites conocidos de «se rinde» (#182).** Queda fijo desde el primer movimiento de la cuenta, y una cuenta creada desde Plan de cuentas con uso «por cobrar» nace sin rendirse. Una cuenta que ya tiene asientos manuales no se puede marcar como cuenta de deudas. En una instalación nueva, las cuentas inactivas del CSV modelo siguen apagadas. El sistema de práctica hay que reiniciarlo para que tome la migración.

**Tipo de cambio.** En Configuración desaparece el formulario; queda el historial. Los asientos usan la tasa del BCB y, si un día no se puede leer, la última registrada.

**Hojas.** Semana en curso `4110101`; anterior de la misma gestión `4110102`; de otra gestión `4110104` (nueva), todas según el calendario operativo. Una sola cuenta para todos los años pasados. Nada pendiente genera asiento ni cuenta por cobrar. Se retira «Deudas de hojas»; `1120103` y `1120104` quedan sin uso automático. El reparto entre fondos no cambia. Las semanas futuras siguen su regla.

**Frecuencias.** Sin nivelación: se pagan en orden, desde la semana más antigua que se debe, y todo va a la cuenta de su frecuencia, sea del año que sea. La lista dice qué semanas debe cada uno.

**Derecho al trabajo.** Es del vehículo, no de la persona: alguien puede tener uno a 90 y otro a 60. Reemplaza a la hoja de ruta, va entero a la Bolsa Común (`4110103`), lleva serie propia y no cuenta para Canastón, nivelación ni ahorro. Quien debe no trabaja: se paga en orden.

**Kardex.** **Es la única condonación del sistema, y solo para hojas de ruta** (CTO, 28-dic: «no lo olvides, es la única excepción»): ni frecuencias, ni derecho al trabajo, ni deudas. En una semana de hoja de ruta sin pagar la contadora elige «Condonada» o «Sin pagar», con motivo y en la bitácora. «Pagada» sale solo de un recibo: marcarla a mano permitiría cobrar sin que entre a caja (aprobado por el CTO, 28-dic). Desde el 30-dic se condonan también las semanas «Por venir» (`docs/plan-lista-contadora-30-dic.md`).

**Cuentas y subcuentas en Contabilidad** (CTO, 28-dic). La cuenta se elige con un buscador que ofrece todas las de movimiento. La subcuenta va en su propio buscador y ofrece solo las de esa cuenta, una por socio y placa: «Socio X · placa Y». Las cuentas de movimiento apagadas se encienden al publicar.

**Orden de las hojas de ruta** (CTO, 28-dic, inciso a). Quien debe semanas de la gestión en curso puede comprar la actual y nivelar las otras después. Las gestiones pasadas sí bloquean.

**Fecha a fecha** (CTO, 28-dic). Frecuencias pendientes se filtra por rango, y todo lo que se imprime lleva «del … al …». Un saldo a una fecha (balance, existencias) lleva su fecha de corte.

Revisado el 28-dic: Reportes, Contabilidad y bases de reportes ya filtran «desde / hasta». Faltan Frecuencias pendientes, el día del sindicato (Resumen), Cajas (un solo día), Banco (un solo día) y la lista de CxC y CxP. El kardex, los activos y las existencias son saldos a una fecha: llevan su corte.

**Ahorro.** Solo al vender una hoja de ruta, en dos recibos. «Ahorros» abre en la devolución. Radiomóviles, camionetas y volquetas no ahorran.

**Datos de arranque.** Entran socios, vehículos, frecuencias, quién debe hojas y frecuencias de 2026 (control del kardex, sin asiento) y los saldos de los bancos como asiento de apertura (pantalla de saldos de apertura, CTB-03). Nada más de 2026.

**Misma persona, varios vehículos.** Es doble herramienta: una sola persona, y cada vehículo con su línea o su modalidad. Con nombres parecidos pero apellidos distintos, son dos personas.

**Radiomóviles.** Los activos son los de la lista de frecuencias 2027 (CTO, 28-dic): 104 placas. Lo que no está en ella se da de baja: 67 ya cargados en producción y otros 7 que no llegan a cargarse. Solo se da de baja el vehículo; quien tiene otro activo sigue. Dos placas que parecían de baja vuelven con el número 26 y el 103. Una placa de la lista 2027 no figura en la de socios y otra no trae nombre. Las bajas se aplican con el cargador (`SOCIOS_BAJAS`). Las 19 filas «M-…» y las 13 con número «S» no están en la lista 2027.

**Filas dudosas (CTO, 28-dic).** Un vehículo de radiomóvil que no está en la lista de frecuencias no se carga. Una placa de camioneta repetida en dos personas tampoco se carga, porque ninguna figura en esa lista. Una placa de la Línea 120 repetida queda con quien la conserva, porque la otra persona vendió su línea. Un socio de la Línea 127 conserva su vehículo titular y se da de baja su doble herramienta. Las listas de frecuencias 2026 y 2027 no traen ninguna camioneta ni volqueta: las 33 camionetas y 15 volquetas cargadas no se tocan.

**Préstamo en dólares en efectivo.** La caja queda a la tasa del BCB y la deuda a la escrita; la diferencia va a resultado, con aviso en pantalla (aprobado por el CTO, 28-dic).

**Movimientos de prueba.** Desde el 28-dic, todo cobro, deuda o asiento registrado en producción es de prueba hasta que el CTO avise (CTO, 28-dic). Antes de empezar de verdad hay que limpiarlos y volver la numeración a cero, con respaldo y su permiso. Los socios, los vehículos y la configuración se conservan.

**Código (0) en la lista de socios (CTO, 28-dic; reemplaza a la regla del 26-dic).** Con un motivo al lado (deuda, plan de pagos, cambio de herramienta, servicio) el socio está activo y bloqueado: no compra hojas hasta que Contabilidad lo desbloquee, y se ve el motivo. Sin motivo, o si vendió, se retiró o dio de baja, está inactivo: se borra y no se carga. En la lista hay 273 filas con (0): 169 bloqueadas y 104 inactivas. El sistema no tenía estado «bloqueado». Si la placa ya es de otro socio, el bloqueado queda sin vehículo hasta que registre el suyo. El bloqueado sigue acumulando sus semanas como deuda y puede pagar lo que debe (CTO, 28-dic: «de acuerdo», con la separación en 169 y 104). Esas semanas son internas, no contables: no son exigibles, así que no generan asiento ni cuenta por cobrar, y entran a ingreso solo cuando se pagan (CTO, 28-dic). Borrar lo ya cargado pide permiso aparte, con la lista exacta.

**Socios bloqueados, cómo quedó (29-dic).** `app.bloqueo` (motivo, desde, quién; al levantarlo cuándo, quién y por qué; nunca se borra). Bloquea y desbloquea solo Contabilidad (`bloquear_socio`, `desbloquear_socio`); la carga masiva usa esa misma función. `app.bloqueo_de(org, vehículo)` devuelve los motivos vigentes o nada, y es la única consulta que debe usar quien venda algo que un bloqueado no puede comprar (el Derecho al trabajo ya la usa, por el mismo disparador de las hojas: no compra desde la semana actual y paga lo atrasado). La base rechaza la semana actual y las siguientes de hoja y de frecuencia, y la frecuencia anual de la gestión en curso, también desde el talonario de contingencia (una venta en papel con fecha anterior al bloqueo sí se registra, porque el dinero ya entró; con la fecha del bloqueo o posterior, no). En la semana 52 un bloqueado no puede nivelar: sin vender la 52 no se nivela, y el mensaje lo dice. Lo atrasado, la nivelación y las deudas se cobran.
- Bloqueo de un vehículo: sigue con él aunque cambie de titular y sigue a la placa: alcanza al registro nuevo con la misma placa, sea a nombre de quien sea, hasta que Contabilidad lo levante. Ese registro (alta o reactivación) se queda con su propia copia, así un cambio de placa posterior no lo suelta; levantar el original levanta las copias, y levantar la copia libera solo ese registro.
- Bloqueo de una persona sin vehículo: alcanza a los que registre o reciba después (también por corrección del titular); no a los que ya tenía.
- Socios no tiene listado ni filtros: la marca «Bloqueado» sale en el buscador y en las fichas. En la ficha de la persona, solo por lo que hoy la alcanza, con la placa si tiene varios vehículos.
- Lo pagado sigue a la placa solo en una baja con alta posterior del mismo vehículo. Un cambio de placa, o ponerle a un vehículo la placa de otro, no perdona ni traslada deudas; y un pago anual sin hacer no se mezcla con semanas.
- Límite conocido: corregir una modalidad mal tecleada cuenta como cambio de modalidad e impide condonar hojas de ese vehículo en esa gestión.
- Límite conocido: corregir por error un titular hacia una persona bloqueada deja el bloqueo copiado al vehículo hasta que Contabilidad lo levante.

**Dos huecos de Kardex, cerrados con lo mismo.** No se condona una semana de hoja si desde el inicio de esa gestión se le cambió la modalidad al vehículo (según la bitácora, aunque haya vuelto a hoja). Un vehículo registrado de nuevo con la placa de uno de baja no vuelve a deber una gestión posterior a 2026 que la placa ya pagó (regla 10 de [`plan-fondos-nivelacion-frecuencias.md`](plan-fondos-nivelacion-frecuencias.md)).

## Trampas

- Producción ya se usa: ninguna migración borra ni corrige asientos.
- Una función parcheada se parte de su última versión y exige exactamente una coincidencia.
- La gestión 2026 está exenta para los 853 vehículos cargados: hay que reemplazar esa exención donde haya semanas pendientes.
- «Hojas previas» en la ficha del vehículo (`guardar_hojas_previas`) admite exención o semanas ya pagadas en cualquier gestión y modalidad, así que sirve para condonar frecuencias y años en curso. En la parte 5 queda solo para 2026 y antes (datos de arranque); lo de 2027 en adelante se condona únicamente en el Kardex, por semana y solo en hojas de ruta.
- El número de móvil hoy no admite `00` ni `S1`.
- La migración `20270215000000` está usada en una rama de Anett sin unir.

## Verificación

Los catorce casos de la sección 9 de la regla del CEO, más: deuda de USD 1.000 a 7,50 con BCB a 11,68 sin diferencia de cambio; deuda por pagar a un tercero nuevo; plan de 100 cuotas; derecho al trabajo de Bs 60 fuera del Canastón; semana condonada que no pasa por caja; suite completa, concurrencia y recorrido en el navegador.

**Ahorro, cómo quedó (29-dic).** La base rechaza el ahorro suelto para todos los roles (`registrar_ahorro`, también desde el talonario de contingencia; las otras vías ya rechazaban su concepto). «Ahorros» abre en la devolución; la auxiliar, que no devuelve, entra por el ahorro habitual. Los dos recibos al cobrar ya salían. Lo anterior a la regla se reimprime y se anula en «Consulta de ahorros» (antes solo en la pantalla retirada); secretaría y auxiliar consultan a un socio y reimprimen ahí, sin anular ni pasar. Anular va de la mano: la base no deja un cobro sin ninguna hoja (ni sus atrasadas) y con su ahorro vivo, también si el ahorro se pasó a otro socio; anular solo el ahorro sigue valiendo. Sin cambios, por decisión de quien implementó: la hoja cobrada solo con semanas atrasadas sigue admitiendo ahorro. La nivelación, los radiomóviles, las camionetas y las volquetas no ahorran.

