# Plan: continuidad desde el sistema anterior

**Aprobado por el CTO el 2-ene-2027.** Reemplaza el arranque en «0 km» y lo del 28-dic («nada más de 2026»). Repositorio público: aquí no van nombres, placas, carnets ni importes reales; los totales de control se guardan fuera, junto a la base vieja.

## Objetivo
Cargar la base del sistema anterior hasta el 31-dic-2026 (el último cobro es de esa mañana; por la tarde no cobraron), tal como está y con sus deudores. Lo vivo sigue operando aquí; lo demás queda como historial de consulta.

## Decisiones
1. **Nada se verifica con la contadora:** su base es la fuente.
2. **Hojas de 2026 por vehículo** en `app.hoja_previa`, en lugar de las exenciones de 2026. Cuentan las ventas de la gestión 2026, las «hojas de rutas pasadas» (estado `F`) cobradas en 2026 y el concepto 10010. Tope de 52.
   - Las `F` de 2026 dicen gestión 2025 porque ese año el parámetro no se actualizó; en 2024 y 2025 llevaban el año en curso.
3. **La regla no cambia:** quien no llegó a 48 nivela antes de su primera hoja de 2027. De 2025 hacia atrás no se exige.
4. **Semanas de 2027 ya cobradas allá:** tabla nueva `app.semana_previa`. Cuentan como pagadas, sin operación de caja ni número de recibo de aquí.
   - La volqueta paga el año de una vez: se anota con 52 en `app.hoja_previa` de 2027. Dos recibos anuales de 2027 del mismo vehículo cuentan como 2026 y 2027.
5. **Planes de pago vivos:** `crear_obligacion_sin_efectivo`, con sus cuotas pendientes. **Ahorro:** saldos de apertura (`registrar_apertura`); entra a la caja de ahorros con su pasivo, así que al cargar lo contado esa caja no se carga otra vez ([`plan-apertura.md`](plan-apertura.md)).
   - **Material: no sale de la base.** Las tres existencias que guarda no cuadran entre sí y hay artículos en negativo. Entra con un conteo, como la caja.
   - **Préstamo del sindicato (CTO, 2-ene):** se carga en dólares a nombre de quien cobra el interés mensual en la base, a la tasa oficial del 31-dic-2026. Se corrige después en Cuentas: la persona o la cuenta con «Pasar a otra cuenta o persona»; la tasa o el importe, anulando el origen y registrándola de nuevo, mientras no tenga pagos.
6. **Caja y bancos:** la base no guarda el saldo. Entran con lo contado y los extractos al 31-dic, cuando estén.
7. **Historial 2022-2026:** tablas aparte, solo lectura, fuera de los libros, cajas, numeración y estados financieros.
8. **Numeración:** empieza en 1, como cada año en el sistema anterior.

## Pasos
1. Semanas previas de 2027 (base y pantallas que las muestran).
2. Historial: tablas, consulta y Excel.
3. Programa de carga: lee los tres `.sql`, revisa sin escribir y luego aplica. Se puede repetir.
4. Ensayo en una copia local. Los totales por año y concepto deben ser iguales a los de la base vieja; se mide cuánto ocupa.
5. Respaldo de producción y limpieza de los movimientos de prueba del 31-dic: migración `20270312200000`, **autorizada por el CTO el 2-ene-2027** (20 operaciones, 23 asientos, 2 deudas, 1 arqueo, 1 hoja condonada, 2 ahorros habituales, 3 existencias y su rastro en la bitácora). Se detiene si hay una fila de más o de menos.
6. Publicar, cargar lo vivo, comprobar y cargar el historial.

## Trampas
- Muchas funciones unen `app.semana_pagada` con `app.operacion`: una semana previa no tiene operación.
- Cargar primero 2026 y después 2027: `guardar_hojas_previas` rechaza una gestión si la siguiente ya tiene pagos.
- La devolución de ahorro no se anotaba en la caja vieja.
- Un código de socio puede cambiar de persona entre bases. Si el nombre coincide es la misma ficha y sus semanas van con la placa de hoy (quien cambió de vehículo en 2026); si no, se cruza por placa.
- El ahorro de la segunda base quedó devuelto: el saldo sale solo de la tercera.
- Solo se carga lo que la base dice: un vehículo que no aparece en ella conserva su exención de 2026 y va a una lista. Los dados de baja no se tocan.
- A quién se le carga una deuda o un ahorro: titular con el mismo nombre, el único con ese nombre, o el titular escrito parecido (queda en `por-revisar.csv`). Compartir apellidos no alcanza; con dos personas del mismo nombre la carga se detiene.
- Una carga anulada no vuelve a entrar con la misma clave: el programa se detiene y lo dice.
- Quitar una semana de 2027 mal cargada, o volver a 0 el año de una volqueta, no tiene pantalla: lo hace soporte con `quitar_semana_previa` y `guardar_hojas_previas`. Solo admiten la gestión 2027 y cobros hasta el 31-dic-2026.
- Límite conocido: si un vehículo con semanas previas de 2027 cambia después de modalidad, esas semanas cuentan para la nueva.
- Las bases y todo archivo derivado viven fuera de git y se borran al terminar.

## Verificación
pgTAP y concurrencia en verde, `tsc`, pruebas y build; totales del ensayo iguales a los de origen; en pantalla, un deudor no compra 2027 hasta nivelar, una semana de 2027 ya pagada no se ofrece y una deuda viva se cobra por cuotas.

## Ensayo del 2-ene-2027 (copia local de producción)
- Historial: 246.511 líneas y 74.677 asientos en 15 segundos; los totales de los cinco años son iguales a los de origen. Ocupa 146 MB; la base completa queda en 188 MB.
- Lo vivo: carga en segundos, cuadra con el origen y repetirla no duplica nada.
- En ventanilla: quien debe 2026 no compra 2027, nivela y entonces compra; la semana ya pagada se rechaza con su recibo anterior; una deuda se cobra por partes.
- 64 de los 74.677 asientos ya venían descuadrados: se muestran como estaban, no entran a los libros.

## Resultado en producción (2-ene-2027)
- **Autorizado por el CTO ese día:** la carga («de acuerdo con todo») y el borrado de las pruebas del 31-dic con respaldo previo («si te autorizo»).
- **Borrado:** la migración encontró exactamente lo inventariado. Movimientos, asientos, deudas, existencias y numeración en cero; socios y vehículos, intactos; ninguna protección quedó apagada.
- **Lo vivo:** lo cargó el CTO con el usuario de Contabilidad. Semanas, deudas, ahorro y saldos por cuenta son iguales a los del ensayo.
- **Historial:** 246.511 líneas y 74.677 asientos en 1,5 minutos, con los mismos totales por año que el origen. La base queda en 216 MB.
- **Respaldo posterior:** `~/respaldos-smtt/respaldo-2027-01-02-0231-continuidad-cargada.tar.age`, descifrado y con las tablas nuevas dentro. Pesa diez veces más que antes: ver [`respaldo.md`](respaldo.md).
- **Límite conocido:** buscar un nombre en los cinco años a la vez tarda entre 2,5 y 5,3 segundos; el máximo por consulta es 8. Con un año elegido, menos de 1. Si llega a cortarse, hace falta un índice de texto.
- **No comprobado:** las pantallas de producción con un usuario real; se probaron en la copia local con los mismos datos.

## Cómo se carga
1. `python3 -I scripts/anterior/leer.py base.sql salida.db` (las tres) y `python3 -I scripts/anterior/preparar.py 1.db 2.db 3.db carpeta`, fuera del repositorio.
2. `node --env-file=… scripts/anterior/cargar.mjs`, y otra vez con `--aplicar`.
3. Después de lo vivo, que puede crear personas: `PGPASSWORD=… scripts/anterior/historial.sh carpeta URL-sin-clave ORGANIZACIÓN`, y otra vez con `--aplicar`.

## Cómo se revierte
Lo vivo entra por cargas que se anulan con motivo; el historial se vacía sin tocar nada más. Antes de cargar se hace un respaldo.
