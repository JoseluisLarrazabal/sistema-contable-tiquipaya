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
| T11 | Diferencia entre banco y libros justificada por partidas | 184 |
| T12 | Cambiar placa o titular conserva la historia | 80 |
| T13 | Si falla el servicio del BCB, avisa y se carga a mano | Si la página no responde o no trae la fecha, no se registra nada, se avisa y se escribe a mano con evidencia (`src/lib/bcb.test.ts`, `src/lib/tasa.test.ts`) |
| T14 | El respaldo se restaura completo | `restauracion.sh` |

Queda un caso sin prueba porque su función no existe todavía: T13.

## Gestión simulada completa (QA-04)

La prueba 192 recorre la gestión del capítulo 9 solo con operaciones del sistema: apertura, 45 semanas de hojas con ahorro, cobro de una deuda, compra y venta de materiales, pagos, un equipo pagado desde el banco, planilla, depósito, devolución del ahorro, nivelación de 3 semanas, depreciación, revisión y cierre. Usa la gestión 2027 y datos inventados.

| Cifra | Capítulo | Sistema |
|---|---|---|
| Sumas del Debe y del Haber | 52.970 | 52.970 en las 17 cuentas del capítulo |
| Saldos | 39.270 | 39.270 |
| Caja y banco | 10.320 y 13.000 | iguales |
| Excedente | 2.070 | 2.070 |
| Activo, pasivo y patrimonio | 33.520, 1.650 y 31.870 | iguales |
| Efectivo: operación, inversión, financiamiento | 3.520, −4.000, −1.200 | iguales |
| Gestión siguiente | mismos saldos, ingresos y gastos en cero | igual |

Tres diferencias de forma, sin efecto en los saldos:

- El total impreso de las sumas es mayor, 87.170, porque el sistema usa dos cuentas de paso que el capítulo no tiene y que terminan en cero: los saldos iniciales (33.300) y los sueldos por pagar (900).
- La caja del capítulo son dos cuentas: la de ingresos y la de ahorro.
- El aporte patronal (150) no sale de la planilla: se registra con un asiento de la contadora. La planilla básica no lo incluye.
