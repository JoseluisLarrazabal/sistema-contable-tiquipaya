# Aclaraciones del CEO, 26-dic-2026

Las pasó el CTO por el chat. Lo último que dice el CEO ya viene confirmado con la contadora.

## Nombres y códigos de cajas y bancos

«Dice que no existe tal cosa como caja de ingresos en contaduría.» Es correcto: el ejemplo oficial de Impuestos para trasponer cuentas al PUCT parte de «Caja general» y la abre en «Caja moneda nacional», «Caja moneda extranjera» y «Caja chica» ([aplicación del PUCT](https://www.impuestos.gob.bo/wp-content/uploads/2025/10/aplicacionPUCT.pdf)); «caja de ingresos» no aparece. En el plan la cuenta ya se llamaba «Caja moneda nacional (M/N)»; «Caja de ingresos» era el nombre de la caja en las pantallas. El nombre analítico lo pone cada entidad.

| Código | Cuenta (CEO) | Antes |
|---|---|---|
| `1110101` | Caja general Contadora M/N | Igual código |
| `1110102` | Caja general Auxiliar M/N | `1110109` |
| `1110103` | Caja de ahorros de socios Contadora | `1110105` |
| `1110104` | Caja de ahorros de socios Auxiliar | `1110111` |
| `1110105` | Caja especial de ahorros Secretaria | `1110112` |
| `1110106` | Caja moneda extranjera M/E | `1110104` |
| `1110107` | Efectivo de terceros en custodia | `1110106`, apagada |
| `1110301` | Banco cuenta principal M/N: operaciones generales del sindicato | Igual código |
| `1110302` | Banco cuenta Otros Ingresos M/N: uso exclusivo para ahorros de socios | `1110303` |

Lo que el CEO no nombró se conserva en los códigos que quedaron libres (decisión técnica): `1110108` Efectivo de terceros en custodia M/E (no cambia), `1110109` Caja chica Administración, `1110110` Caja general Delegado M/N (no cambia de código), `1110111` Caja chica Tribunal de Honor, `1110112` Caja de ahorros de socios M/E y `1110303` Bancos y cooperativas M/E. Solo la del delegado está encendida.

Se puede hacer porque el libro no tiene ningún asiento. Con el primer asiento los códigos quedan fijos.

Los documentos anteriores al 26-dic citan los códigos viejos; vale esta tabla.

## «Plan de cuentas» como módulo

Pasado por el CTO: un botón «Plan de cuentas», como Kardex, con el plan actual y otra opción para agregar un plan. En el actual se ven cuentas y subcuentas separadas por familia y grupo. Para cambiarlo pide contraseña. El plan se crea a mano. Si el sindicato crece y hace falta una caja nueva en Bs o dólares, debe salir en cobro; lo mismo para todo lo automático al crear una subcuenta. Crear un socio crea indirectamente una subcuenta: el socio debe verse en el plan con su código. Análisis y propuesta: [`plan-modulo-plan-cuentas.md`](../plan-modulo-plan-cuentas.md).

## Por confirmar

- **Nombre de `1110302`.** «Otros Ingresos» en una cuenta exclusiva de ahorros se puede leer como ingreso del sindicato, y el ahorro es una deuda con los socios (`2140101`). Propuesta: «Banco cuenta Ahorros de socios M/N». Se carga el nombre del CEO; cambiarlo después es solo cambiar el nombre.
- Banco y número de cada una de las dos cuentas.
