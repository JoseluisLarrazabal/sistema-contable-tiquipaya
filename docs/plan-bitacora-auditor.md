# Plan: bitácora para quien audita (AUD-02)

| | |
|---|---|
| Pedido | CTO, 29-dic-2026: «implementar la pantalla de la bitácora para el auditor, externo o nosotros que necesitemos del sistema». Retoma [SIS-233], pedida el 28-dic y en espera hasta esta autorización |
| Rama | `feat/bitacora-auditor` |
| Estado | **En producción** (#209, 30-dic, 00:10) |

> **Cambio del 30-dic (CTO, lo pide la contadora): Fiscalización ya no ve la Bitácora.** Fuera del menú, de `/bitacora`, de su Excel, de Configuración y de la base (`actividad*`, `bitacora*`, la política de `audit_log`, `v_bitacora` y `app.actividad_ve_impresiones`), migración `20270304100000_fis_sin_bitacora`. Entran ADM, CON y VEN. Todo lo que abajo se dice de FIS queda sin efecto. `app.bitacora_ocultas('FIS')` no se tocó: ya nadie la consulta para ese rol. Para revertir: volver a poner `'FIS'` en esas funciones y en la política. Las otras pantallas de Fiscalización que leen `audit_log` (historial de un activo, línea de un recibo al reimprimir) lo hacen por funciones `security definer` y no cambian.

## Objetivo

Una sola pantalla que responda «quién hizo qué, cuándo y con qué importe», sin armarlo a mano. Hoy la bitácora está dentro de Configuración, solo muestra cambios de datos y manda a otras pantallas para el dinero.

## Qué se construye

- **Ruta `/bitacora`**, con su entrada «Bitácora» en el menú, antes de Configuración. Entran ADM, CON, VEN y FIS, solo a mirar. `/configuracion/bitacora` redirige.
- **Una lista por hora**, de lo más nuevo a lo más viejo, que junta cinco fuentes: operaciones (cobros, egresos, traspasos), anulaciones, asientos sin operación, impresiones de recibos y cambios de datos (`audit_log`, que incluye arqueos, cierres y descargas).
- **Cada fila:** fecha y hora, persona, qué hizo, sobre qué, importe si lo tiene y enlace al asiento o a la ficha. El antes y después, el motivo y quién autorizó van en un desplegable. Una anulación nombra y enlaza lo que anuló.
- **Impresiones:** las ven ADM, CON y FIS (lista, resumen, personas del filtro, «Qué» y Excel). **FIS lo aprobó el CTO el 29-dic** («fiscalizacion tambien debe ver la bitacora»), porque `app.impresion` no la puede leer nadie por RLS. VEN no las ve por ninguna otra consulta: queda fuera y la pantalla lo dice. La condición está en `app.actividad_ve_impresiones`; para revertir, quitar `'FIS'`. Trabajadores, planillas y finiquitos siguen ocultos a FIS.
- **Usuarios y roles (AUD-03, SIS-234):** **FIS ve en la bitácora los cambios de usuarios y roles; lo autorizó el CTO el 29-dic.** `app.bitacora_ocultas('FIS')` ya no incluye `usuario_rol`, así que cambian con ella la política de `audit_log`, `v_bitacora` y `public.bitacora`, y el filtro «Persona» le muestra el rol. De cada cuenta ve de quién es (correo), rol, activo y fechas; nombres, carnet y celular siguen siendo solo de ADM (`app.bitacora_campos_personales`). FIS ve también que se restableció o se intentó restablecer una contraseña, y que se cambió o se intentó cambiar la propia (sin la clave ni su huella). La tabla `app.usuario_rol` y las consultas y cambios de usuarios no se abren. CON y VEN no cambian. Para revertir, volver a poner `usuario_rol` en la lista de FIS.
- **Filtros:** desde y hasta (hoy, si no se elige), persona, qué (dinero, anulaciones, asientos, impresiones, eliminados o los cambios de un módulo) y búsqueda por placa, nombre, documento o número de recibo. Atajos: hoy, ayer, este mes, todo.
- **Resumen del período:** entró, salió y anulado por moneda, y cuántas acciones de cada tipo.
- **Excel** de lo filtrado, anotado como toda descarga.

## Reglas

1. El día es el de Bolivia y es **cuándo se hizo** (`created_at`). Si la fecha contable es otra (talonario, pase al lunes), la fila lo dice.
2. Los totales salen de la misma fuente que «Cajas y arqueo»; coinciden cuando todo lo del día lleva la fecha del día. Si no, la pantalla avisa cuántos movimientos llevan otra fecha contable o se anularon después del período con fecha de él (cada uno una vez).
3. Nadie ve más de lo que ya ve, salvo las dos aperturas a FIS aprobadas por el CTO (impresiones y usuarios): `app.bitacora_ocultas` sigue mandando, también en la búsqueda, el resumen y el Excel. Si a un rol se le oculta algo, la pantalla lo dice.
4. La búsqueda no compara contra campos ocultos (fecha de nacimiento, claves, huellas): con ella se podrían deducir.
5. No se tocan los disparadores ni las filas de `audit_log`: solo lectura. Se agregan índices por fecha en `operacion` y `audit_log`.

## Fuera

- Registro de ingresos al sistema (quién inició sesión): Supabase no lo guarda en este proyecto (0 filas en `auth.audit_log_entries`).
- Impresión en papel: el Excel la cubre.

## Verificación

- pgTAP: cada fuente, cada filtro, los seis roles, otra organización, el día de Bolivia, paginación sin repetir ni perder filas con igual hora, lo oculto no sale ni por búsqueda ni por resumen, y totales iguales a los de «Cajas y arqueo».
- Volumen: 100.000 cambios y 30.000 operaciones, por debajo de 1 s.
- Navegador a 1366 y 390 px, con ADM, CON, VEN, FIS y un rol sin acceso.
- Revisión sensible (regla 2) antes de unir.

## Cómo quedó

Migración `20270302000000_actividad`: `public.actividad` (lista, por clave, sin OFFSET), `public.actividad_resumen` y `public.actividad_opciones`. Las condiciones de filtro viven una sola vez, en `app.actividad_claves`. La lista de campos ocultos pasó a `app.bitacora_campos_ocultos` (los personales, a `app.bitacora_campos_personales`, que usa también `v_bitacora`) y `app.bitacora_fila` la lee de ahí, para que la traducción y la búsqueda no se separen.

`public.bitacora` y `bitacora_opciones` **se quedan**: la web publicada las usa hasta el despliegue. Borrarlas (con la prueba 118) es un paso posterior.

### Decisiones y desvíos

- El recibo se muestra como sale impreso (`HR-2026-000001`), no como `recibo_texto` más año: se puede pegar en la búsqueda.
- El filtro «Persona» toma a quien registró **o** a quien cobró (contingencia).
- La búsqueda mira los valores guardados, no su traducción: «Hoja de ruta» no encuentra un cambio que guarda `hoja_ruta`. Los nombres se comparan sin tildes; los asientos sin recibo se encuentran por la persona o el vehículo de sus líneas, no por la glosa.
- En el resumen, «entró» y «salió» no incluyen lo anulado antes de terminar el período (por el momento en que se anuló, como la lista, no por la fecha contable). «Anulado» suma cada operación anulada que asoma en lo filtrado, por ella o por su anulación, una sola vez.
- Un traspaso o un saldo de apertura anulados se ven en su fila («Anulado después» y «Anulación») pero **no** suman en «Anulado»: no son dinero que entró ni salió del sindicato.
- Los saldos de apertura tienen su propio total; no son «Entró» ni «Salió», igual que en el reporte de ingresos.
- Un asiento de recibo hecho en otro momento que el recibo (`contabilizar_pendientes`) sale como «Contabilizó el recibo…», con su autor.
- El rol de cada persona en el filtro lo reciben ADM, CON y FIS (AUD-03); VEN ve el correo. CON lo recibe también de cuentas cuyo rol «Cajas» no le muestra: la bitácora ya le mostraba el rol de quien actuó.
- En impresiones y cambios de datos (también «Autorizó»), solo ADM ve el nombre de la cuenta; los demás, el correo, como en `public.bitacora`. En movimientos de dinero, anulaciones y asientos se ve el nombre, como en «Cajas».
- En producción la API solo expone `public` y `graphql_public`, sin pg_graphql ni tablas en Realtime (comprobado el 29-dic): las filas crudas de `app.audit_log`, que la RLS deja leer a FIS con carnet y celular de las cuentas, no son alcanzables. Exponer `app` o publicar esa tabla en Realtime lo cambiaría.
- El Excel no lleva datos personales completos: carnet enmascarado (también si es lo buscado); teléfono, celular, dirección y fecha de nacimiento, «no se incluye». La pantalla los muestra como antes.
- La ruta vieja redirige desde `next.config.ts`, como las otras pantallas que se movieron.
- Excel: hasta 5.000 filas, leídas de 1.000 en 1.000 con un cliente por consulta (cada cliente tiene un plazo de 8 s).

### Medido (local, 100.000 cambios, 30.000 operaciones, 32.000 asientos, 3.000 impresiones)

| Caso | Lista | Resumen |
|---|---|---|
| Sin texto: hoy / mes / todo | 107 / 96 / 100 ms | 8 / 49 / 350 ms |
| Texto: hoy / mes | 36 a 180 ms | 24 a 163 ms |
| Texto raro en «todo» (placa, recibo, sin resultados) | **1.040 a 1.385 ms** | **1.090 a 1.550 ms** |
| Nombre muy frecuente en «todo» (33.615 filas) | 118 ms | **1.342 ms** |

Medido el 29-dic con la máquina cargada (promedio 4 a 6): entre corridas varían hasta un 40 %. Buscar texto en «todo» **supera el objetivo de 1 s**.

La web pide lista y resumen a la vez. En «todo» con texto manda el recorrido de `audit_log` (convertir cada `antes`/`despues` a texto); con `auto_explain`, que duplica los tiempos, ese `Seq Scan` es la parte mayor, y en el resumen se suma unir 30.000 operaciones con `app.caja_movimiento`. Un índice trigram lo bajaría a cambio de disco (500 MB de tope) y escrituras: no se puso.

Índices: `operacion_actividad` y `audit_log_actividad` mejoran la lista sin filtro (107 a 75 ms y 102 a 75 ms sin ellos y con ellos). (Medición anterior a los arreglos de la revisión.) Los de `asiento` e `impresion` no cambiaban nada medible y se quitaron.

### Verificado

`next typegen` + `tsc`, `eslint src`, 650 pruebas de `node --test`, `next build` y pgTAP completo en base limpia (135 archivos, 10.612 pruebas). Navegador, tras los arreglos: CON y FIS a 1366 y 390 px (lista, resumen, opciones, Excel abierto sin fórmulas ni datos personales completos, sin desborde ni errores de consola) y el Excel de ADM. Antes de los arreglos: también ADM, VEN y AUX, y el aviso de tope con 6.000 filas.

No verificado: otros navegadores, lector de pantalla, un teléfono real y tiempos en el proyecto publicado.
