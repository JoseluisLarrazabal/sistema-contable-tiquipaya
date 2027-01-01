# Plan: correcciones del 31-dic-2026 (17 puntos con captura)

| | |
|---|---|
| Pedido | CTO, 31-dic, con mensajes del CEO (Ángel) y 17 fotos. «Implementar las correcciones una vez contrastadas contra lo que está en producción» |
| Estado | Terminado el 1-ene-2027: 17 en #227, pantallas en #228 y base en el PR de `feat/correcciones-31-dic-base` (8 migraciones, `20270310000000` a `20270310700000`). Falta una hoja de ruta impresa en papel. Contrastado con producción (173 migraciones, `f553e46`) el 31-dic a las 21:20 |
| Ramas | `fix/hoja-ruta-posiciones` (17) · `feat/correcciones-31-dic-base` (4, 5, 6, 7, 12 DH, 15, 16) · `feat/correcciones-31-dic-pantallas` (1, 2, 3, 8, 9, 11, 12 «Pendiente», 13, 14, 16 Excel) |

Las fotos tienen datos personales: no se versionan.

## Punto por punto

| # | Pedido | Qué hay en producción | Qué se hace |
|---|---|---|---|
| 1 | Buscador en la cuenta contable de una CxC nueva | Lista sin búsqueda | `Combobox`, que ya existe |
| 2 | Volver a elegir varias cajas | Se quitó en #222: una o todas | Casillas otra vez, con los bancos. También en «Arqueo»: una hoja por caja, sin mezclar saldos |
| 3 | Kardex de ahorros por socio, para imprimir | Solo fechas y estado | Filtro por socio en pantalla y papel |
| 4 | Sin precierre no hay arqueo | Se deja contar «como control», y se cierra | La base lo rechaza y la pantalla ofrece ir al precierre |
| 5 | Volver a imprimir el recibo desde el asiento | El asiento no tiene el botón | «Imprimir recibo» en el asiento que sale de un recibo |
| 6 | La compra de material usa el número de los recibos | `MV-2026-000004` y `000006` son compras, en la serie de las ventas | La compra al contado toma número de egreso (`EG`). Lo ya registrado no se renumera |
| 7 | Falta imprimir el egreso de la compra | No hay botón | Comprobante de egreso al registrar la compra |
| 8 | «Costo total de compra», con costo unitario | Se escribe el total | Se escribe el unitario; el total se calcula |
| 9 | Buscador en «Existencia inicial» | Listas sin búsqueda | `Combobox` en artículo y cuenta; también en «Comprar material» |
| 10 | Los montos de las CxC del sistema anterior están mal; vale la glosa | No hay deudas traídas de ese sistema | Sin código: al registrar una deuda anterior se usa el saldo de la glosa |
| 11 | Quitar «En el sindicato desde…» | Sale en el papel del Kardex: es la fecha de carga | Se quita |
| 12 | «DH» en la hoja; las otras placas al buscar por placa; «Pendiente» en vez de «Por venir» | Las otras placas ya salen desde #222 (11:19; el mensaje es de las 9:45). Faltan DH y «Pendiente» | DH junto al nombre en la hoja; «Pendiente» en pantalla y papel |
| 13 | Con cuánto paga y el vuelto en «Otros ingresos» | Solo el importe | Como en Cobrar; no se guarda |
| 14 | Foto de la ficha de la persona, sin texto | La sección Ahorro no dice desde cuándo | Se toma junto con el 15 |
| 15 | Desde qué semana ahorra: en Cobrar, en el recibo y en la ficha de la placa | No se muestra | Primera semana con ahorro de ese vehículo y titular. La foto muestra además el nombre y el código encimados en el buscador: se corrige |
| 16 | «Falta pagar»: Excel; los pagos del día; frecuencias por adelantado; deuda del año pasado en Cobrar | Filtraba por el lunes de la semana: pedir solo hoy no traía nada. **Ningún vehículo debe 2026: los 1.016 activos están exentos** porque la lista de deudores no llegó | Excel; «Pagaron» filtra por la fecha del cobro; comprobar el adelanto de todo el año; decir la deuda del año pasado en Cobrar |
| 17 | La hoja de ruta sale muy arriba | Confirmado en la foto | Posiciones corregidas; falta una hoja de prueba |

Pendiente aparte: «duda de Ángel, tema de subcuenta» (él la consulta después).

## Decisiones y límites

- **Precierre.** La auxiliar lo hace en sus cajas. En la del delegado le toca a Contabilidad, y el aviso lo dice. Los conteos viejos sin precierre se conservan y se pueden cerrar.
- **Compras.** Solo las nuevas llevan número de egreso. Las antiguas conservan `MV` y ahora se pueden imprimir.
- **Gestión anterior en Cobrar.** Un vehículo exento dice «sin deuda cargada», no «no debe»: la lista de deudores de 2026 no llegó.
- **Frecuencia por adelantado.** Se vende toda la gestión en curso al precio del día; reemplaza el límite del 22 y 23-dic. Todo entra como ingreso del día del cobro, hasta Bs 3.640 por camioneta. Lo cobrado en los últimos días de diciembre para el año siguiente depende de DEC-24.
- **Baja con semanas pagadas (CTO, 1-ene-2027).** Al dar de baja un vehículo o a un socio, la ficha avisa cuántas semanas pagó por adelantado, hasta cuál y el recibo de la última, antes de confirmar. No lo impide ni devuelve el dinero. La anualidad de las volquetas no se avisa.
- **«Falta pagar», «Deben», con un solo día.** Las semanas cuentan por su lunes: un viernes solo da cero. El aviso de la pantalla lo explica; «Pagaron» va por la fecha del cobro.
- **Ahorro de atrasadas.** `semanas_con_ahorro` buscaba un tipo de cobro que no existe (`atrasadas`); ahora usa `nivelacion`, así Cobrar no vuelve a proponer ahorro de semanas que ya lo tienen.

## Comprobación

Pruebas, typecheck, lint, build y pgTAP en verde; recorrido local con datos ficticios; respaldo antes de migrar; consulta a producción después.

Resultado el 1-ene: pgTAP 152 archivos y 11.194 pruebas desde una base vacía; 701 pruebas de la web; typecheck, lint y build sin errores; concurrencia 24 de 24 (`activos` se corrigió y pasó aparte). Revisión de código alta y una crítica independiente de las migraciones; sus hallazgos se corrigieron o están arriba. Dos pruebas fallaban desde el 1 de enero también con `main` (`156_correccion_vinculada` y `concurrencia_activos.sh`): solo cambió la prueba.
