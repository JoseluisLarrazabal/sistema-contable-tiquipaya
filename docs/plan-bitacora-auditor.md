# Plan: bitácora para quien audita (AUD-02)

| | |
|---|---|
| Pedido | CTO, 29-dic-2026: «implementar la pantalla de la bitácora para el auditor, externo o nosotros que necesitemos del sistema». Retoma [SIS-233], pedida el 28-dic y en espera hasta esta autorización |
| Rama | `feat/bitacora-auditor` |
| Estado | Construido y verificado en local (29-dic); falta revisión sensible y publicar |

## Objetivo

Una sola pantalla que responda «quién hizo qué, cuándo y con qué importe», sin armarlo a mano. Hoy la bitácora está dentro de Configuración, solo muestra cambios de datos y manda a otras pantallas para el dinero.

## Qué se construye

- **Ruta `/bitacora`**, con su entrada «Bitácora» en el menú, antes de Configuración. Entran ADM, CON, VEN y FIS, solo a mirar. `/configuracion/bitacora` redirige.
- **Una lista por hora**, de lo más nuevo a lo más viejo, que junta cinco fuentes: operaciones (cobros, egresos, traspasos), anulaciones, asientos sin operación, impresiones de recibos y cambios de datos (`audit_log`, que incluye arqueos, cierres y descargas).
- **Cada fila:** fecha y hora, persona, qué hizo, sobre qué, importe si lo tiene y enlace al asiento o a la ficha. El antes y después, el motivo y quién autorizó van en un desplegable. Una anulación nombra y enlaza lo que anuló.
- **Filtros:** desde y hasta (hoy, si no se elige), persona, qué (dinero, anulaciones, asientos, impresiones, eliminados o los cambios de un módulo) y búsqueda por placa, nombre, documento o número de recibo. Atajos: hoy, ayer, este mes, todo.
- **Resumen del período:** entró, salió y anulado por moneda, y cuántas acciones de cada tipo.
- **Excel** de lo filtrado, anotado como toda descarga.

## Reglas

1. El día es el de Bolivia y es **cuándo se hizo** (`created_at`). Si la fecha contable es otra (talonario, pase al lunes), la fila lo dice.
2. Los totales salen de la misma fuente que «Cajas y arqueo»; coinciden cuando todo lo del día lleva la fecha del día, y si no, la pantalla avisa cuántos movimientos llevan otra fecha.
3. Nadie ve más de lo que ya ve: `app.bitacora_ocultas` sigue mandando, también en la búsqueda, el resumen y el Excel. Si a un rol se le oculta algo, la pantalla lo dice.
4. La búsqueda no compara contra campos ocultos (fecha de nacimiento, claves, huellas): con ella se podrían deducir.
5. No se tocan los disparadores ni las filas de `audit_log`: solo lectura. Se agregan índices por fecha en `operacion` y `audit_log`.

## Fuera

- Que Fiscalización vea los cambios de usuarios y roles (AUD-03, SIS-234): amplía permisos y espera al CTO.
- Registro de ingresos al sistema (quién inició sesión): Supabase no lo guarda en este proyecto (0 filas en `auth.audit_log_entries`).
- Impresión en papel: el Excel la cubre.

## Verificación

- pgTAP: cada fuente, cada filtro, los seis roles, otra organización, el día de Bolivia, paginación sin repetir ni perder filas con igual hora, lo oculto no sale ni por búsqueda ni por resumen, y totales iguales a los de «Cajas y arqueo».
- Volumen: 100.000 cambios y 30.000 operaciones, por debajo de 1 s.
- Navegador a 1366 y 390 px, con ADM, CON, VEN, FIS y un rol sin acceso.
- Revisión sensible (regla 2) antes de unir.

## Cómo quedó

Migración `20270302000000_actividad`: `public.actividad` (lista, por clave, sin OFFSET), `public.actividad_resumen` y `public.actividad_opciones`. Las condiciones de filtro viven una sola vez, en `app.actividad_claves`. La lista de campos ocultos pasó a `app.bitacora_campos_ocultos` y `app.bitacora_fila` la lee de ahí, para que la traducción y la búsqueda no se separen.

`public.bitacora` y `bitacora_opciones` **se quedan**: la web publicada las usa hasta el despliegue. Borrarlas (con la prueba 118) es un paso posterior.

### Decisiones y desvíos

- El recibo se muestra como sale impreso (`HR-2026-000001`), no como `recibo_texto` más año: se puede pegar en la búsqueda.
- El filtro «Persona» toma a quien registró **o** a quien cobró (contingencia).
- La búsqueda mira los valores guardados, no su traducción: «Hoja de ruta» no encuentra un cambio que guarda `hoja_ruta`. Los nombres se comparan sin tildes; los asientos sin recibo se encuentran por la persona o el vehículo de sus líneas, no por la glosa.
- En el resumen, «entró» y «salió» no incluyen lo anulado dentro del período (va en «anulado»); los traspasos entre cajas van aparte.
- La ruta vieja redirige desde `next.config.ts`, como las otras pantallas que se movieron.
- Excel: hasta 5.000 filas, leídas de 1.000 en 1.000 con un cliente por consulta (cada cliente tiene un plazo de 8 s).

### Medido (local, 100.000 cambios, 30.000 operaciones, 32.000 asientos, 3.000 impresiones)

| Caso | Lista | Resumen |
|---|---|---|
| Sin texto: hoy / mes / todo | 76 / 79 / 73 ms | 3 / 28 / 297 ms |
| Texto: hoy / mes | 25 a 132 ms | 20 a 115 ms |
| Texto raro en «todo» (placa, recibo, sin resultados) | 860 a 1.000 ms | 930 a 1.000 ms |
| Nombre muy frecuente en «todo» (33.615 filas) | 88 ms | **1.228 ms** (supera el objetivo de 1 s) |

La web pide lista y resumen a la vez. En «todo» con texto manda el recorrido de `audit_log` (convertir cada `antes`/`despues` a texto); con `auto_explain`, que duplica los tiempos, ese `Seq Scan` es la parte mayor, y en el resumen se suma unir 30.000 operaciones con `app.caja_movimiento`. Un índice trigram lo bajaría a cambio de disco (500 MB de tope) y escrituras: no se puso.

Índices: `operacion_actividad` y `audit_log_actividad` mejoran la lista sin filtro (107 a 75 ms y 102 a 75 ms sin ellos y con ellos). Los de `asiento` e `impresion` no cambiaban nada medible y se quitaron.

### Verificado

`next typegen` + `tsc`, `eslint src`, 648 pruebas de `node --test`, `next build`, pgTAP completo en base limpia (135 archivos, 10.568 pruebas) y navegador a 1366 y 390 px con ADM, CON, VEN, FIS y AUX (sin desborde horizontal, sin errores de consola; Excel abierto, 0 fórmulas, aviso de tope con 6.000 filas).

No verificado: otros navegadores, lector de pantalla, un teléfono real y tiempos en el proyecto publicado.
