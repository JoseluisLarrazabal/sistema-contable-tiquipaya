# Plan — Pantalla de socios y vehículos (ID-01, ID-02)

| Campo | Valor |
|---|---|
| Fecha | 15-dic-2026 |
| Estado | En curso (rama `feat/id-socios-pantalla`) |
| Historias | ID-01 (personas y socios), ID-02 (vehículos, placas y titularidad); la base de datos ya está en main (PR #13) |
| Por qué ahora | El recorte propuesto para la demo del 18-dic incluye «socio y vehículo»: hoy solo existe la búsqueda dentro de `/cobrar` |

## Objetivo

La contadora (CON) y el administrador (ADM) dan de alta personas y socios, registran vehículos con placa, línea y titular, y hacen los cambios de vida del vehículo (cambio de placa, transferencia de titular, baja, reactivación, correcciones) sin tocar SQL. AUX no entra (solo cobra).

## Decisiones

1. **Solo UI sobre las RPC existentes** de `20261211160000_personas_vehiculos.sql` (`guardar_persona`, `afiliar`, `dar_baja_afiliacion`, `registrar_vehiculo`, `cambiar_placa`, `transferir_vehiculo`, `dar_baja_vehiculo`, `guardar_vehiculo`, `reactivar_vehiculo`, `corregir_placa`, `corregir_titular`, `buscar_socios`). Si falta una lectura (ficha del vehículo con historial de placas y titulares, ficha de persona con sus vehículos y afiliaciones, lista de líneas), se agrega como RPC de solo lectura en una migración nueva con las convenciones de `docs/arquitectura.md` §5. No se cambia la lógica de escritura existente.
2. **Búsqueda como entrada**: la misma búsqueda por placa, nombre, CI o código de `/cobrar` (componente reutilizado, no copiado). Resultado: ficha del vehículo o de la persona.
3. **Cambio vs corrección**: «cambiar placa» y «transferir» crean historia con fecha (hechos reales); «corregir» arregla un error de carga. La UI los separa con textos claros y pide motivo donde la RPC lo pide.
4. **Fechas**: por defecto hoy; la UI no ofrece fechas futuras. Las fechas pasadas quedan permitidas como hoy en la BD (pendiente registrado en el handoff: pueden quedar antes de un cobro ya hecho).
5. **Datos personales**: el documento se muestra enmascarado en listas y encabezados (como en `/cobrar`) y completo solo en el formulario de edición, que va plegado («Editar datos personales»).
6. Estilo de la propuesta A (tokens de `globals.css`), formularios con validación en el servidor (Server Actions que validan forma y delegan reglas a la BD).

## Pasos

1. ~~Lecturas que falten en una migración nueva~~. **Decidido al implementar: sin migración.** Las vistas `v_personas`, `v_vehiculos`, `v_afiliaciones`, `v_historial_vehiculo` y `v_lineas` ya son `security_invoker` con RLS por org y rol (CON/ADM): las fichas las leen directo y no exponen nada nuevo (confirmado en la revisión Opus del 18-dic).
2. Rutas `/socios` (búsqueda y alta), ficha de vehículo y ficha de persona; acciones con mensajes de la BD (P0001) mostrados tal cual, 42501 como «sin permiso».
3. Menú: «Socios y vehículos» con ruta (sin «Pronto»).

## Verificación

- `pnpm typecheck`, `pnpm lint`, `pnpm test`, `pnpm build`; `supabase test db`, `db lint`, `issues` en stack propio.
- Chrome sin cabeza a 1366 y 1024: alta de persona + vehículo, cambio de placa, transferencia, y que el vehículo nuevo se pueda cobrar en `/cobrar`.
- Gates: `/code-review`, ponytail, seguridad (datos personales) y gate de UI.
