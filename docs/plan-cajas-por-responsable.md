# Plan: una caja por responsable, y el ahorro al banco a mano

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Origen | CEO, 22-dic, puntos 2 y 7, y el lineamiento de caja en dólares ([`fuentes/aclaraciones-ceo-2026-12-22.md`](fuentes/aclaraciones-ceo-2026-12-22.md)) |
| Historias | ARQ-07 (SIS-161), CTB-08 (SIS-162) |
| Rama | `feat/cajas`, construido el 23-dic (CAJ-01); ver «Lo construido» |

> **Desde el 25-dic (AHO-07) el ahorro contado también pasa solo al cerrar el día**, a su banco de ahorros: lo pidió la contadora el 23-dic y es lo más reciente. Reemplaza los puntos 6 y 7 en lo que toca al ahorro; el traspaso a mano sigue. Cómo quedó: [`plan-28-dic.md`](plan-28-dic.md#pase-a-banco-con-glosa-y-ahorro-al-banco-aho-07-cómo-quedó).

## Qué cambia

Hoy hay una caja de efectivo por tipo y moneda, compartida (`caja_tipo_moneda_efectivo`). El sindicato trabaja con seis: principal y de ahorro de la contadora, principal y de ahorro de la auxiliar, la del delegado y la de la secretaria de ahorro (CEO y contadora, 22-dic). La cantidad se configura.

1. **Varias cajas por tipo y moneda.** Cada una con su cuenta contable. El plan modelo necesita cuatro cuentas más: caja M/N y caja de ahorros de la auxiliar, caja M/N del delegado y caja de ahorros de la secretaria.
2. **Cada usuario tiene su caja** por tipo y moneda, asignada en Configuración. Una caja puede tener varios usuarios. Quien no tiene caja asignada no puede cobrar, y el mensaje lo dice.
3. **Los cobros usan la caja de quien cobra**, sin elegirla. La función que la busca es una sola y la comparten todos los cobros.
4. **Arqueo, precierre y cierre, por caja.** El día se cierra cuando todas las cajas principales con movimiento están arqueadas. La caja del delegado la cuenta la contadora o la auxiliar y él firma como quien entrega (criterio técnico; falta confirmar quién firma como supervisor).
5. **Entrega de efectivo** de la auxiliar a la contadora: un traspaso entre cajas, con constancia para firmar.
6. **Pase automático solo de las cajas principales**, al banco general. En una caja de ahorro no se puede configurar.
7. **Ahorro al banco, a mano:** traspaso entre una caja de ahorro y la cuenta bancaria de ahorros, en los dos sentidos. Con otra cuenta o caja, rechazado. La vuelta hace falta para las devoluciones (AHO-03).
8. **Dólares en custodia:** otra caja en dólares, con el nombre y la cuenta que elija la contadora. Moverlos es un traspaso entre cajas propias, sin ingreso ni gasto, y nunca pasan solos al banco. El ajuste de cambio de fin de año es de FX-02.
9. La cuenta de una caja sigue siendo única, para que su saldo sea el del mayor.

## Trampas

- Unas 40 consultas buscan «la caja de ingresos en Bs» por tipo y moneda. Hay que revisarlas todas, no solo las de cobro: arqueo, reportes, configuración, egresos, deudas, inventario y apertura.
- Los reportes por tipo suman las cajas de un mismo tipo y moneda, y permiten ver una sola.
- En producción no hay cajas cargadas: no hay datos que migrar.

## Lo construido (23-dic, CAJ-01)

Migración `20270111300000_cajas.sql`, pgTAP 136 y `concurrencia_cajas.sh` (en CI). Las funciones existentes se parchan por texto, sin redefinirlas enteras.

- **Caja de cada quien:** `app.caja_de` (la asignada; si no hay y es la única de su tipo y moneda, esa; si hay varias, error que dice dónde pedirla). Asignaciones en `app.caja_usuario`, escritas solo con `asignar_caja` (CON y ADM), auditadas.
- **Banco:** `uso` general o ahorro. El ahorro y los ingresos no se cruzan; la base lo rechaza en traspasos y en el motor contable.
- **Pase del cierre:** solo cajas de ingresos, solo a banco general. La migración quita el destino a las cajas de ahorro.
- **Arqueo:** ADM y CON cuentan cualquiera; AUX la suya y la del delegado; SEC la suya de ahorro; VEN no cuenta. En la caja del delegado, él firma «Entregué conforme».
- **Pantallas:** Configuración → Cajas (uso del banco y asignaciones), arqueo para AUX y SEC, constancia de entrega impresa, totales por tipo y moneda en Cajas, filtro por caja en los reportes.

### Decisiones y diferencias con lo anterior

- **El ahorro ya no frena el cierre del día.** Antes una caja de ahorro con saldo había que arquearla para cerrar, porque pasaba al banco.
- **Candados nuevos.** La caja única ordenaba dos cobros del mismo vehículo y el aviso de duplicado. Con varias cajas lo hacen el candado del vehículo (`for no key update`) y uno por concepto en ingresos y egresos.
- `reporte_ingresos` y `resumen_ingresos` reciben `p_caja` y pasan a `volatile`; `guardar_cuenta_bancaria` recibe `p_uso`.
- **Egresos y deudas** siguen con la caja que elige quien registra; la suya sale marcada primero.
- **Dólares en custodia:** es otra caja de ingresos en dólares sin banco de destino. La base no impide ponerle destino a mano.
- **Sin asignación y con una sola caja** de un tipo y moneda (hoy, las de dólares), cuenta como caja de la auxiliar y de la secretaria (ahorro) para el arqueo.
- **Traspasos** siguen siendo de CON y ADM: la secretaria no registra su depósito.

### Correcciones tras la revisión (23-dic)

Con la caja compartida, el candado de la caja ordenaba cobros, ventas y anulaciones. Con una por persona aparecieron cruces; cada uno tiene su caso en `concurrencia_cajas.sh`, que falla sin el arreglo:

- **(i) Series.** El cobro bloquea de una vez todas sus series, por código, como `anular_recibos`.
- **(j, m) Asignación.** `cerrar_arqueo` y `registrar_apertura` toman el candado de la asignación antes que las cajas.
- **(k) Venta contra cobro.** `app.inventario_abrir` bloquea la caja antes de que la venta tome el vehículo.
- **(n, o) Anular contra cobrar.** `anular_recibos` bloquea los vehículos de los recibos. La regla ya prohibía anular una nivelación después de vender la gestión siguiente; a la vez, las dos pasaban y quedaba ese estado.

Además: la compra al crédito ya no pide caja; `usuarios_de_caja` da a VEN y FIS solo el correo de quien lleva una caja; y el cierre del día avisa «Sin contar: Bs X. No frena el cierre» cuando una caja de ahorro tiene dinero sin contar.

### Para preguntar a la contadora

1. ¿La secretaria de ahorro registra ella el depósito al banco, o lo registra Contabilidad?
2. ¿El ahorro tiene que estar arqueado para cerrar el día?
3. Respondida (CEO, 22-dic): firman el responsable de la caja y el delegado como supervisor.

### Con la apertura (ya en `main`)

El ahorro de apertura entra a la caja de ahorro de quien lo carga (`app.caja_de`); si hay varias y no tiene una, la revisión lo rechaza. pgTAP 136 carga ahorro y lo deposita el mismo día, antes del arqueo.

### Pendiente fuera de esta rama (carga de configuración, SIS-184)

- `scripts/carga-configuracion-datos.mjs` todavía rechaza dos cajas del mismo tipo y moneda (`shortcut:`), no asigna usuarios ni marca el banco de ahorros (queda `general`; se cambia en Configuración, Cajas, antes de usarlo).
- `docs/entrega/configuracion/catalogos.csv`: las cajas de la auxiliar, el delegado y la secretaria siguen «por validar» y sin cuenta (ya existen `1110109` a `1110112`).
