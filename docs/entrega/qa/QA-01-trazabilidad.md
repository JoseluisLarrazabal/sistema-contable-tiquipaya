# QA-01 · Qué prueba cubre cada regla

Al 24-dic-2026. Las pruebas de base están en `supabase/tests/database/` (se citan por su número) y las de uso simultáneo, en `supabase/tests/`. Corren en cada cambio, menos `restauracion.sh`, que se corre a mano.

## Validaciones transversales

| Regla | Qué exige | Prueba |
|---|---|---|
| VAL-01 | Ninguna caja queda en negativo | 95, 100, `concurrencia_egresos.sh` |
| VAL-02 | No se devuelve más ahorro del que tiene el socio | 154 |
| VAL-03 | Sin existencia no se vende | 125, `concurrencia_inventario.sh` |
| VAL-04 | No se cobra ni se paga más que el saldo de la deuda | 113, 166, `concurrencia_obligaciones.sh` |
| VAL-05 | En cada asiento, Debe igual a Haber | 90, 123 |
| VAL-06 | Un envío repetido no duplica; serie y número únicos | 95, 97, 107, `concurrencia_correlativos.sh` |
| VAL-07 | Una semana no se cobra dos veces al mismo vehículo | 97, `concurrencia_cobro.sh` |
| VAL-08 | Con la gestión anterior incompleta, primero se nivela | 104 |
| VAL-09 | Las semanas sin comprar no crean una deuda solas | 142 |
| VAL-10 | Cada función admite solo a los roles previstos | 124 |
| VAL-11 | En un periodo cerrado no se registra ni se anula | 40, 95 |
| VAL-12 | Código de cuenta único y con jerarquía válida | 60 |

## Casos de aceptación

| Caso | Qué comprueba | Prueba |
|---|---|---|
| T01 | La auxiliar no crea artículos ni compra | 125 |
| T02 | Anular deja el original y crea la reversión, con motivo y autor | 108 |
| T03 | Rechazo en periodo cerrado | 40, 95 |
| T04 | Doble clic: un solo recibo | 95, 97, 107 |
| T05 | Dos ventas de la última unidad: una se rechaza | `concurrencia_inventario.sh` |
| T06 | Dos egresos a la vez no superan el saldo | `concurrencia_egresos.sh` |
| T07 | La lista de faltantes no escribe: verla dos veces no duplica | 142 |
| T08 | Deuda de 270 menos 90 cobrados: quedan 180 | 113 |
| T09 | Compra de 3.000, pagos de 1.000 y 500: quedan 1.500 | 113 |
| T10 | Faltante de Bs 20 en el arqueo, visible y sin ajuste solo | 108 |
| T11 | Diferencia entre banco y libros justificada por partidas | **Sin construir** (BAN-04) |
| T12 | Cambiar placa o titular conserva la historia | 80 |
| T13 | Si falla el servicio del BCB, avisa y se carga a mano | **Sin construir** (EXT-04). La carga a mano ya existe |
| T14 | El respaldo se restaura completo | `restauracion.sh` |

Quedan dos casos sin prueba porque su función no existe todavía: T11 y T13.
