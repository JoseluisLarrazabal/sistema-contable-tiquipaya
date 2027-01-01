# Revisión de UI/UX, 1-ene-2027

Pedida por el CTO el 1-ene-2027: espaciados, disposición, colores intuitivos y animaciones. Es un ajuste de lo que hay, no un rediseño: la identidad (tinta, naranja, lavanda, Outfit y Plex Mono) no cambia. Sin migración.

## Qué significa cada color

| Color | Uso |
|---|---|
| Naranja | La acción que registra o cobra, y lo que está elegido. «Ver» de un filtro es un botón blanco |
| Rojo | Anular, dar de baja, lo que se debe y el dinero que sale |
| Verde | Lo pagado, lo que está bien y el dinero que entra |
| Ámbar claro | Advertencia que no impide seguir |
| Gris | Lo que todavía no empieza o no se puede tocar |

El color nunca va solo: siempre hay rótulo, columna o icono.

## Qué cambió

- **Cobrar:** semana pagada en verde con su marca, atrasada en rojo, elegida en naranja; «Semanas que debe» sale en rojo si no es cero.
- **Anular y dar de baja:** botón rojo. «Dar de baja al socio» pasó al final de la ficha.
- **Cabeceras:** Contabilidad y Materiales ordenan sus botones; «Falta pagar» junta filtros, búsqueda, impresión y Excel en dos filas.
- **Volver:** todas las pantallas internas usan «← Pantalla anterior» arriba; se agregó donde faltaba.
- **Tablas:** fechas, horas, recibos y placas a la izquierda, bajo su título; los importes, a la derecha. La fila se resalta al pasar el ratón.
- **Menú:** la opción actual queda siempre a la vista con pantallas bajas; «Fondos» y «Vender material» tienen icono propio.
- **Movimiento:** de 0,12 a 0,25 s en botones, plegables, diálogos y avisos. Con «reducir movimiento» del equipo no hay ninguno.
- **Errores:** si una pantalla falla, el menú sigue ahí.
- **Corregido de paso:** «Ajuste por tipo de cambio» se caía al elegir un mes anterior al primer plan de cuentas; ahora lo explica. En producción pasaba solo con meses de 2025 (el plan rige desde el 1-ene-2026).

## Comprobación

81 pantallas en 1366 y 390 px con datos ficticios, antes y después: ningún desborde de página, ningún contraste bajo 4,5:1, ningún campo sin rótulo. Papel: 13 pantallas con el medio de impresión, mismo HTML con el estilo publicado y con el nuevo, imagen por imagen; los recibos, arqueos y boletas no usan estilos que hayan cambiado.

No verificado: la ficha de un asiento, la de una conciliación guardada y la de una planilla (la demo no tiene ejemplos); Firefox, y Chrome en Windows.

## Queda a gusto del CTO

El violeta de los rótulos y el marco recto de los reportes (imitan el papel) no se tocaron.
