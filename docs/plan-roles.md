# Plan: roles del sindicato y ahorro sin hoja (ROL-04, SIS-153)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | CEO, 21-dic: quién modifica y quién solo ve. Contadora, 17-dic, consulta 8 |
| Rama | `feat/roles` (ROL-04 y ROL-05 construidos; ver «Cómo quedó») |
| Límite | Antes del 28-dic: se crean los usuarios reales al arrancar |

## Quién puede qué

| Persona | Rol | Puede |
|---|---|---|
| Superadministrador (QUIVO) | ADM | Todo, y usuarios y claves |
| Contadora | CON | Todo lo de la operación y la contabilidad, incluido lo que hoy es solo de ADM. Es la única que cambia precios |
| Auxiliar | AUX | Lo de hoy, más ahorro sin hoja: registrarlo, emitir su recibo y ver saldo y movimientos |
| Secretaria extraordinaria de ahorro | SEC (nuevo) | Solo ahorro: registrar, consultar y la devolución ordinaria (AHO-03) |
| Delegado | VEN (nuevo) | **Solo mira** (CEO, 23-dic). Vender hojas y registrar ahorro están apagados; se habilitan por separado (ROL-06) |
| Fiscalizadores | FIS (nuevo) | Ver todo. No modifican nada |

Cada persona con su propio usuario.

**Nombres para firmar** (25-dic): el de cada usuario lo escribe solo ADM («Usuarios»); el del delegado que supervisa los arqueos, CON o ADM. Los demás roles solo los ven impresos en los comprobantes y arqueos que ya podían imprimir.

## Diseño

1. Migración aparte para los valores nuevos de `app.rol`: Postgres no deja usarlos en la misma transacción que los agrega.
2. **Lo que pasa de ADM a CON también:** anular recibos y asientos de otros días y reabrir un mes. `configurar_serie` y `cambiar_estado_periodo` se revisan una por una. Siguen siendo solo de ADM: usuarios, roles y claves.
3. **Ver:** FIS y VEN entran en las RPC de consulta y en las políticas de lectura. La lista sale del catálogo: cada función pública se clasifica como consulta o cambio, y una prueba falla si aparece una sin clasificar. Una función que escribe nunca admite FIS.
4. **VEN:** `cobrar_hojas`, `cobro_vehiculo`, `imprimir_recibos` y la búsqueda. No cobra frecuencias, otros ingresos ni ahorro, salvo que el CEO diga otra cosa.
5. **Ahorro:** `registrar_ahorro`, `ahorro_por_clave` y `ahorro_de_persona` admiten AUX y SEC. Ninguno de los dos anula.
6. Pantalla: `menuPara` y `exigirRol` por rol. Con FIS, las pantallas se ven sin botones de acción; la base rechaza igual.
7. Alta de usuarios: el selector muestra los seis roles con una línea que explica cada uno.

8. **Estados financieros:** CON ve los preliminares en pantalla; emitirlos y exportarlos es solo de ADM ([`plan-cierre-gestion.md`](plan-cierre-gestion.md)). Se construye con ellos, no en esta rama.

## Por confirmar

- Datos personales de VEN y FIS: hoy los ven (documento, teléfono, fichas y su bitácora). Si no deben, se cambia `app.ve_datos_personales`.
- Ajuste de arqueo: el CEO aprobó dos personas distintas, pero en el sindicato solo la contadora puede autorizar. Hoy autoriza ADM (QUIVO).
- Si el delegado vende también frecuencias.
- Si los fiscalizadores ven también usuarios (hoy no: ni usuarios, ni roles, ni claves).

## Cómo quedó (22-dic)

Migraciones `20270108100000_roles_valores.sql` y `20270108100100_roles.sql`. La segunda no copia funciones: reescribe el texto exacto que cambia sobre `pg_get_functiondef`, y falla si no aparece las veces esperadas. Así conserva dueño, permisos y lo que agreguen otras ramas.

| Función sensible | ADM | CON | AUX | SEC | VEN | FIS |
|---|---|---|---|---|---|---|
| Usuarios, roles, claves ajenas | sí | — | — | — | — | — |
| Series (número inicial), reabrir un mes, anular de otro día (recibos, asientos de deudas, asientos manuales y el pase a banco del cierre), corregir placa o titular de otro día | sí | **sí (nuevo)** | — | — | — | — |
| Precierre, reapertura, preparar el ajuste de arqueo, cerrar el día y su configuración | sí | sí | — | — | — | — |
| Precierre, contar, cerrar el arqueo, cerrar y reabrir (sin cerrar) **solo sus cajas** ([`plan-cierre-por-caja.md`](plan-cierre-por-caja.md), 29-dic) | sí (todas) | sí (todas) | **sí (nuevo): solo las suyas** | contar solo las suyas | — | — |
| Autorizar o anular un ajuste de arqueo | sí | — | — | — | — | — |
| Precios (`guardar_tarifa`), deudas y sus cobros, semanas previas | — (igual que antes) | sí | — | — | — | — |
| Anular recibos | sí | sí | — | — | — | — |
| `cobrar_hojas` | sí | sí | sí | — | solo si se le habilita | — |
| Frecuencias, otros ingresos, nivelación suelta | sí | sí | sí | — | — | — |
| Asientos manuales: registrar, anular | sí | sí | — | — | — | — |
| Asientos manuales y cierre de mes (lectura) | sí | sí | — | — | sí | sí |
| `imprimir_recibos` | sí | sí | sí, solo entradas | solo AH | solo lo que tenga habilitado | — |
| `registrar_ahorro`, `ahorro_por_clave` | sí | sí | sí | sí | solo si se le habilita | — |
| Ahorro habitual: poner, cambiar, quitar (`guardar_ahorro_habitual`) | sí | sí | sí | sí | solo si se le habilita | — (lee) |
| Registrar persona con ahorro habitual (`registrar_persona_con_ahorro`) | sí | sí | — | — | — | — |
| Habilitar cobros al delegado (`guardar_delegado_cobro`) | sí | — | — | — | — | — |
| Devolución ordinaria del ahorro, en campaña | sí | sí | — | sí, completa | — | — |
| Devolución anticipada, con carta | — | sí | — | — | — | — |
| Fechas de la campaña (`guardar_campana_ahorro`) | sí | sí | — | — | — | — |
| Lista de la campaña (`devolucion_ahorros`) | sí | sí | — | sí | sí | sí |
| Saldo y movimientos de ahorro | sí | sí | sí | sí | sí | sí |
| «Cajas y arqueo»: saldos y movimientos (`caja_diaria`, `movimientos_caja`) | sí | sí | solo las que tiene asignadas, sin bancos (29-dic) | — | sí | sí |
| Contar y cerrar el arqueo | sí | sí | las suyas y la del delegado | la suya de ahorro | — | — |
| Reportes, libros, cierre del día, kardex, bitácora, configuración (lectura) | sí | sí | — | — | sí | sí |
| Bitácora: cambios de usuarios y roles (AUD-03, 29-dic) | sí, completos | — | — | — | — | sí, sin datos personales |
| Bitácora: impresiones de recibos (29-dic) | sí | sí | — | — | — | sí |

- `concepto.roles_habilitados` sigue admitiendo solo ADM, CON y AUX. VEN cuenta como AUX al vender hojas (`app.rol_habilitado`); AUX y SEC no necesitan que el concepto de ahorro los habilite.
- `tests/database/124_roles_matriz.test.sql` clasifica toda función pública ejecutable por `authenticated` como consulta, cambio o propia, con sus roles. Una función nueva sin clasificar hace fallar la prueba: se agrega en la tabla `catalogo` del principio del archivo.
- Pantalla: cada rol ve su menú; quien no puede entrar a una ruta va a la primera de su menú. VEN y FIS ven sin formularios ni botones de escritura (VEN cobra hojas).
- `/ahorros` (AUX, SEC, CON, ADM; VEN y FIS en lectura): registrar, recibo AH, saldo y movimientos por socio.
- Qué recibo imprimen SEC y VEN sale de lo registrado (kardex para hojas y nivelación; serie AH y caja de ahorro para el ahorro), no del uso que hoy tenga el concepto: moverlo no quita reimpresiones.
- Frecuencias pendientes: FIS la abre desde el kardex; VEN también, o desde Cobrar si tiene habilitada la venta de hojas. Ninguno de los dos cobra desde ahí.
- Quien solo mira no restaura ni consulta un envío que quedó guardado de cuando podía escribir.

## El delegado solo mira (ROL-06, CEO 23-dic)

- Reemplaza la decisión del 22-dic de que vende hojas. Dos interruptores de la organización, `delegado_hojas` y `delegado_ahorro`, **apagados de fábrica**. Los cambia solo Administración, en Configuración, Cajas.
- El control está en `app.caja_de`, por donde pasa todo cobro, después del candado de las cajas: un cobro en curso termina antes de que se apague.
- Encendido, cada cobro entra en la caja que tiene asignada; si hay varias y no tiene una, no cobra y Configuración avisa.
- Apagarlo, quitarle o cambiarle la caja, darlo de baja y cambiarle el rol se rechazan mientras quede dinero en su caja (`app.exigir_delegado_sin_dinero`, con disparadores en `caja_usuario` y `usuario_rol`). Una caja compartida con quien maneja dinero no lo frena.
- Un papel del talonario a su nombre sigue la misma regla: solo hojas y ahorro, y solo si están habilitados. Los que tenga se registran antes de apagarlo.
- **Omitido:** anular su entrega después de apagarlo devuelve el dinero a su caja; se ve en Cajas y arqueo, sin aviso propio.
- **Omitido:** la devolución de ahorros, los otros ingresos, las frecuencias y la nivelación suelta siguen sin admitir al delegado, aunque se habilite.
- Migración `20270201200000_delegado_mira`, prueba 161.

## Límites

- AUX ve en «Ahorros de hoy» solo lo que registró; los movimientos de un socio muestran los últimos 200.
- El interruptor de datos personales cubre las tablas y la búsqueda (documento y personas que no son socias); los reportes, el kardex y los libros muestran nombres a quien puede abrirlos.
- VEN y FIS ven la bitácora, con el correo **y el rol** de quien hizo cada cambio. **FIS ve además los cambios de usuarios y roles (AUD-03, autorizado por el CTO el 29-dic)**: correo, rol, activo y fechas, sin nombres, carnet ni celular, y que se restableció o se intentó cambiar una contraseña (sin clave ni huella); VEN y CON no los ven, y nadie salvo ADM lee la tabla de usuarios ni la cambia. CON también ve los cambios de `persona`. Desde AUD-02 (`/bitacora`) cada fila dice el nombre o el correo (en impresiones y cambios de datos, el nombre solo lo ve ADM); el rol actual en el filtro «Persona» lo ven ADM, CON y FIS, y CON lo recibe también de cuentas cuyo rol «Cajas» no le muestra (la bitácora ya mostraba el rol de quien actuó). Una apertura o un traspaso anulados se ven en su fila pero no suman en «Anulado». En producción la API solo expone `public` y `graphql_public`, sin pg_graphql ni tablas en Realtime (comprobado el 29-dic): las filas crudas de `app.audit_log` no son alcanzables. Las impresiones de recibos las ven ADM, CON y FIS (FIS, aprobado por el CTO el 29-dic); VEN no.
- FIS no tiene Cobrar: es la pantalla de venta. Otros ingresos sí lo ve, sin formulario.
- FIS no imprime recibos: imprimir deja registro.
- VEN puede volver a imprimir hojas y nivelaciones de otros, no un grupo que incluya un recibo AH.

## Verificación

- pgTAP 124: matriz de los seis roles y sin membresía contra todas las RPC públicas, lectura por RLS y vistas, otra organización, ahorro de AUX y SEC, VEN sin ahorro.
- Mutaciones probadas: FIS con una función que escribe, AUX-por-VEN en el ahorro del cobro, una función sin clasificar, VEN en los roles de un concepto, VEN habilitado sin AUX, SEC o el interruptor viendo a quien no es socio, VEN y FIS sin las deudas, los ingresos de hoy o el cierre, la fila de usuarios visible, VEN con algo que no sea hojas o sin el motivo de la nivelación, un ahorro anulado sin marca, CON limitado otra vez a anular lo de hoy, VEN y FIS sin asientos manuales o sin el cierre de mes (función o política) y SEC o VEN imprimiendo según el uso actual del concepto hacen fallar la prueba.
- La segunda migración se corta con un mensaje si el cierre del día (`20270106100000`) o el asiento manual (`20270107100000`) no están aplicados.
- Navegador: menú de los seis roles a 1366 y 390 px.
- Gate sensible completo el 22-dic: crítica de un Opus con contexto limpio (apto en permisos), `/code-review high` y, sobre la última vuelta, `medium` sin hallazgos.
