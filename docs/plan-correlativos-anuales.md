# Plan: correlativos que se reinician cada año (NUM-01, RF-02.03)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | CEO, 21-dic ([`fuentes/aclaraciones-ceo-2026-12-21.md`](fuentes/aclaraciones-ceo-2026-12-21.md)): «la correlatividad y todos los comprobantes inician en cero cada año». Amplía la respuesta de la contadora del 17-dic, que solo lo pedía para los asientos |
| Rama | `feat/correlativos-anuales` |
| Límite real | Antes de la primera operación de 2027: los números emitidos son inmutables |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## Regla

1. Cada serie de comprobantes (HR, AH, MV, EG, IN, TR, RC, AS y las que se creen) empieza en 1 cada 1 de enero. El año es el de la **fecha del documento**, no el de su gestión de hojas ni el del reloj: una hoja de la semana 1 de 2027 vendida el 29-dic-2026 lleva número de 2026.
2. La identidad de un comprobante es serie + año + número.
3. Los códigos de deuda (`CXC-001`, `CXP-001`) **no** se reinician: identifican una deuda que vive varios años, no un comprobante.
4. Sin huecos ni duplicados, también cuando una operación de enero se cruza con un asiento fechado en diciembre.
5. El número inicial que fija ADM vale para el año en que se fija.

## Diseño

- `app.serie` conserva el contador del **último año usado**: gana `anio` y `anual` (falso solo en CXC y CXP).
- `app.serie_anio (org_id, codigo, anio, ultimo)` guarda los años ya pasados. Al avanzar de año se archiva ahí el contador; un documento con fecha de un año anterior toma su número de ahí.
- `app.siguiente_numero(p_codigo, p_fecha)` reemplaza a la versión de un argumento. Bloquea siempre primero la fila de `app.serie`: el orden de bloqueos no cambia.
- Los únicos de `operacion` y `asiento` pasan a incluir el año de la fecha.
- Pantalla de Series: muestra el año y el próximo número real; el aviso deja de decir «para siempre».
- Donde un número se ve sin fecha al lado y puede confundirse entre años, se muestra el año.

## Verificación

- pgTAP: fin e inicio de año; asiento de diciembre hecho en enero; año sin uso previo; anulación en enero de un recibo de diciembre (número de 2027); CXC sin reinicio; número inicial configurado en 2026 y no usado; unicidad por año.
- Concurrencia: varias sesiones cruzando el año a la vez, sin huecos ni duplicados.
- Mutación: quitar el año del índice o del contador hace fallar una prueba.
