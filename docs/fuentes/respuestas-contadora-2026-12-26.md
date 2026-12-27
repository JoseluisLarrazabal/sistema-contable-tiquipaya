# Respuestas de la contadora, 26-dic-2026

Las pasó el CTO por el chat. Sobre la lista de socios del sistema anterior; aquí no van nombres, documentos ni placas.

| Pregunta | Respuesta |
|---|---|
| ¿Qué significa el «(0)» delante de la placa? | «El 0 significa que está bloqueado y por registro histórico debe cargarse» |
| Dos filas parecidas con el mismo auto | «Si se parecen (tienen el mismo auto), es porque el de código 0 le vendió la herramienta al nuevo» |
| ¿Y las filas cuyo código es solo «0», sin placa? | «Todos los 0 están bloqueados con o sin placa» |

## Cómo quedó

- Entra la persona y, si hay placa, su vehículo dado de baja. No puede comprar hojas ni figura como socio. Detalle: [`configuracion/README.md`](../entrega/configuracion/README.md#socios-y-vehículos-cto).
- El vendedor y el comprador son dos fichas de vehículo con la misma placa. La búsqueda por placa muestra las dos.
- La lista no trae la fecha del bloqueo: se pone el 1-dic-2025 y la nota dice que no se sabe.
- De las 283 filas con duda quedan 134. Entran 124 personas (120 bloqueadas y 4 socios activos), 135 vehículos bloqueados y 6 vehículos activos que estaban en duda por parecerse a una fila «0».
- El 25-dic entraron 93 filas con solo «0» como socios activos. Se cierran 79 afiliaciones; 11 de esas personas siguen siendo socias por otra línea y 68 dejan de serlo. Las otras filas son de alguien con esa misma línea activa por otro vehículo.
- Simulado en memoria con la lista real: sin choques, y repetirlo no cambia nada.

## Sigue sin respuesta

- 89 filas en que no se sabe si es una sola persona: nombres parecidos (49), mismo documento en dos personas (21) o mismo nombre con dos documentos (19).
- 12 con la misma placa sin que ninguna lleve «0», y 8 de la misma persona con la misma placa repetida.
- 16 con la línea vacía o que no se reconoce, 3 que dicen que vendió o está de baja, y 6 sueltas.
- Bancos y precios menores.
