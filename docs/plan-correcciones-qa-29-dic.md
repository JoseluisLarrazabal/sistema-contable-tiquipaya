# Plan: correcciones del QA del 29-dic

El CTO pidió «corrige todo» el 29-dic sobre el [informe](informe-qa-2026-12-29.md): los 25 puntos y los flujos repetitivos. Tres entregas, cada una con su PR.

| Entrega | Puntos del informe | Base de datos | Estado |
|---|---|---|---|
| A. Socios y vehículos | 1, 2, 5, 6, 7, 11, 20, lista de socios, alta con afiliación | `20270226000000`, prueba 243 | #202 |
| B. Caja, reportes y avisos | 3, 4, 10, 12 a 18, 21, 23 a 25, aviso del arqueo antes del precierre | `20270227000000` (solo el 14), prueba 244 | #203 |
| C. Configuración | 8, 9, 19, 22, «Editar» en cajas, bancos, líneas y fondos | Ninguna | Construida y revisada |

## Decisiones

- **Bajas (1 y 2):** motivo obligatorio y pregunta antes de guardar. La baja con fecha de hoy se puede deshacer el mismo día, con motivo: reabre la misma placa, el mismo titular y la misma afiliación, y queda en la bitácora. Para una baja anterior sigue «Reactivar», que abre una vigencia nueva: deshacerla cobraría el tiempo de baja, y eso no lo ha definido el sindicato.
- **Placa, nombre repetido y nombre con números o símbolos (5, 7 y 11):** se pregunta, no se prohíbe. Hay homónimos reales y cinco nombres con símbolos ya cargados; las 1.177 placas cargadas tienen tres o cuatro números y tres letras, en cualquier orden.
- **Hoja de ruta sin categoría (6):** se rechaza en el alta desde la pantalla.
- **Mensajes de la base (12):** se les da formato en un solo lugar (`src/lib/errores.ts`), no uno por uno.
- **Importes (13):** se acepta «1.234,56». «1.234» se sigue rechazando: puede ser un decimal mal escrito.
- **Arqueo antes del precierre:** la regla no cambia, porque el conteo del cierre es el que se hace después del precierre. Lo que cambia es que la pantalla lo avisa antes de contar.
- **Cuenta que resta (19):** en Plan de cuentas (pantalla, papel y Excel) lleva signo menos la que tiene la naturaleza contraria a la de su clase; «Saldo contrario» se dice aparte. Los estados financieros no cambian.
- **«Editar» (cajas, bancos, líneas y fondos):** rellena el mismo formulario con `?editar=<código>`; el código no se cambia, ni el tipo y la moneda de una caja.

## Verificación

Pruebas automáticas, recorrido en el navegador de cada punto a 1366, 1280 y 390 px, las revisiones de la regla 2 y, tras publicar, comprobación de la base y de la web.
