# Plan: roles del sindicato y ahorro sin hoja (ROL-04, SIS-153)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | CEO, 21-dic: quién modifica y quién solo ve. Contadora, 17-dic, consulta 8 |
| Rama | `feat/roles`, cuando se libere una de las tres activas |
| Límite | Antes del 28-dic: se crean los usuarios reales al arrancar |

## Quién puede qué

| Persona | Rol | Puede |
|---|---|---|
| Superadministrador (QUIVO) | ADM | Todo, y usuarios y claves |
| Contadora | CON | Todo lo de la operación y la contabilidad, incluido lo que hoy es solo de ADM. Es la única que cambia precios |
| Auxiliar | AUX | Lo de hoy, más ahorro sin hoja: registrarlo, emitir su recibo y ver saldo y movimientos |
| Secretaria extraordinaria de ahorro | SEC (nuevo) | Solo ahorro: registrar, consultar y la devolución ordinaria cuando exista (AHO-03) |
| Delegado | VEN (nuevo) | Vender hojas y ver todo. No anula ni corrige |
| Fiscalizadores | FIS (nuevo) | Ver todo. No modifican nada |

Cada persona con su propio usuario.

## Diseño

1. Migración aparte para los valores nuevos de `app.rol`: Postgres no deja usarlos en la misma transacción que los agrega.
2. **Lo que pasa de ADM a CON también:** anular recibos y asientos de otros días y reabrir un mes. `configurar_serie` y `cambiar_estado_periodo` se revisan una por una. Siguen siendo solo de ADM: usuarios, roles y claves.
3. **Ver:** `app.puede_ver()` incluye a FIS y VEN en las RPC de consulta y en las políticas de lectura. La lista sale del catálogo: cada función pública se clasifica como consulta o cambio, y una prueba falla si aparece una sin clasificar. Una función que escribe nunca admite FIS.
4. **VEN:** `cobrar_hojas`, `cobro_vehiculo`, `imprimir_recibos` y la búsqueda. No cobra frecuencias, otros ingresos ni ahorro, salvo que el CEO diga otra cosa.
5. **Ahorro:** `registrar_ahorro`, `ahorro_por_clave` y `ahorro_de_persona` admiten AUX y SEC. Ninguno de los dos anula.
6. Pantalla: `menuPara` y `exigirRol` por rol. Con FIS, las pantallas se ven sin botones de acción; la base rechaza igual.
7. Alta de usuarios: el selector muestra los seis roles con una línea que explica cada uno.

8. **Estados financieros:** CON ve los preliminares en pantalla; emitirlos y exportarlos es solo de ADM ([`plan-cierre-gestion.md`](plan-cierre-gestion.md)). Se construye con ellos, no en esta rama.

## Por confirmar

- Ajuste de arqueo: el CEO aprobó dos personas distintas, pero en el sindicato solo la contadora puede autorizar. Hoy autoriza ADM (QUIVO).
- Si el delegado vende también frecuencias.
- Si los fiscalizadores ven también datos personales y usuarios.

## Verificación

- pgTAP: una matriz de los seis roles contra todas las RPC públicas, permitido y rechazado; lectura por RLS; otra organización.
- Mutación: dar a FIS una función que escribe hace fallar una prueba.
- Navegador: recorrer el menú con cada rol nuevo.
- Gate sensible completo, con crítica de un Opus con contexto limpio.
