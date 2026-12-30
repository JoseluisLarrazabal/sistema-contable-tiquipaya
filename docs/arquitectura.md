# Arquitectura de software — Sistema Contable SMTT

| | |
|---|---|
| Fecha | 9-dic-2026 |
| Estado | Stack aprobado por el CTO; v1.1 con la crítica adversarial (Opus, 9-dic) aplicada |
| Stack | Next.js (App Router, TypeScript) · Supabase (Postgres, Auth, Storage) · Vercel. Planes gratis de ambos (CTO, 10-dic, §8) |

## 1. Principios

1. **Una operación, un registro, varios efectos** (cap. 6). El usuario registra la operación; caja, kardex, inventario, auxiliares, comprobante y asiento se derivan en la **misma transacción**. O todo o nada.
2. **La contabilidad vive en la base de datos, no en la pantalla.** Las reglas contables, permisos y validaciones se ejecutan en Postgres (funciones y restricciones). El frontend solo captura y muestra. Así se cumple "aplicar permisos también en el servidor" (VAL-10) y ningún cliente puede saltarse una regla.
3. **Nada se borra.** Asientos, comprobantes y bitácora son inmutables; correcciones por anulación o reversión vinculadas al original.
4. **Los auxiliares concilian por construcción.** El saldo de ahorro de un afiliado, su deuda o la de un proveedor salen de las mismas líneas de asiento que el mayor (línea con `persona_id` y, si aplica, `obligacion_id`). El saldo de una obligación es la suma de sus líneas; `aplicacion_pago` solo vincula. No hay un segundo libro que pueda desincronizarse.
5. **Una operación = una caja + una moneda + una serie.** El cobro de hoja + ahorro en ventanilla son dos operaciones (HR en caja de ingresos, AH en caja de ahorro) creadas en una sola transacción. Así cada arqueo cuadra con su caja física.
6. **Reglas con vigencia.** Tarifas, reglas contables y parámetros salariales tienen `vigente_desde/hasta`. Un cambio nunca reescribe la historia.
7. **Lo más simple que cumpla.** Sin microservicios, sin colas, sin event sourcing. Un monolito Next.js + Postgres alcanza holgadamente para ~150 operaciones/día.

## 2. Vista general

```
Navegador (ventanilla / contadora / admin)
   │  HTTPS
Next.js en Vercel ── Server Components (lectura) ── Server Actions (escritura)
   │                                   │
   │                         supabase.rpc('registrar_operacion', …)
   ▼                                   ▼
Supabase Auth (JWT)        Postgres
                            ├─ esquema app: tablas + RLS por org y rol
                            ├─ funciones SECURITY DEFINER (motor contable)
                            ├─ triggers: Debe=Haber, inmutabilidad, bitácora
                            └─ vistas: libros, reportes, auxiliares
                           Storage: respaldos de documentos (extractos, facturas)
```

- **Lectura**: vistas SQL (`v_libro_diario`, `v_mayor`, `v_sumas_saldos`, `v_reporte_caja_diaria`, `v_kardex`, `v_saldo_ahorro`) creadas **`with (security_invoker = true)`**: sin eso Postgres las ejecuta con privilegios del dueño y se saltan la RLS. Prueba pgTAP entre organizaciones por cada vista.
- **Escritura**: solo por funciones RPC. Las tablas contables no tienen permisos `INSERT/UPDATE/DELETE` para los roles de la app.
- **Impresión**: recibos y comprobantes como páginas con CSS `@page` (media carta o térmica 80 mm, a confirmar con la contadora). Reportes: tabla imprimible + exportación Excel (`write-excel-file`: pequeña, mantenida, escribe .xlsx en el servidor sin dependencias pesadas; las cadenas son siempre texto, nunca fórmulas). PDF server-side solo si el navegador no alcanza.
- **Zona horaria**: las funciones calculan explícitamente `(now() at time zone 'America/La_Paz')::date`; no se depende de la zona configurada en la base. "Mismo día" = fecha real de creación, no la fecha contable.
- **Medios de pago** (DEC-18): al arranque **solo efectivo**. `medio_pago` es catálogo configurable; QR/transferencia se habilitan después, abonan a una cuenta bancaria institucional, quedan `pendiente/confirmado/fallido` con referencia única y nunca suman al efectivo del arqueo.

## 3. Modelo de datos (lógico)

Toda tabla de negocio lleva `org_id` (sindicato). Claves primarias `uuid`; **claves foráneas compuestas `(org_id, id)`** para que la base rechace referencias entre organizaciones; códigos visibles (`SOC-0001`, `VEH-001`, `CXC-001`) únicos por organización.

### 3.1 Identidad y catálogos

| Tabla | Contenido clave |
|---|---|
| `org` | Sindicato, NIT, moneda base, zona horaria |
| `usuario_rol` | usuario (Supabase Auth) × org × rol (`ADM`, `CON`, `AUX`, `SEC`, `VEN`, `FIS`); activo; nombre para firmar (opcional, lo conserva al cambiar de rol). El delegado supervisor va en `cierre_config` y cada `arqueo` guarda el que había al cerrarse |
| `persona` | Una sola identidad: nombre, CI/NIT, tipo (natural/jurídica), banderas `es_proveedor`, `es_trabajador`, `es_cliente` |
| `afiliacion` | persona × línea × `vigente_desde/hasta` × estado (alta, baja, reingreso); código de afiliación. El kardex **no** cuelga de aquí: la unidad de cumplimiento es el vehículo (DEC-05) |
| `vehiculo` | placa actual, línea, modalidad (camioneta, radio móvil, volqueta), estado |
| `vehiculo_placa_hist` | historial de placas |
| `titularidad` | persona × vehículo × `vigente_desde/hasta` |
| `centro_costo` | Fondo/proyecto como **dimensión analítica** (DEC-13 opción B): código, nombre, `vigente_desde/hasta` (sin bandera de activo: se cierra con fecha). Sin caja ni balance propio. Catálogo abierto (no solo los 5 del informe); cambiarlo no reclasifica historia |
| `concepto` | código (10000, 40000…), nombre, **naturaleza configurada por la contadora** (DEC-16: `ingreso_libre`, `ingreso_restringido`, `pasivo_tercero`, `garantia`, `aporte_patrimonial`, `cobro_cxc`, `material`, `ahorro`, `egreso`), unidad, centro de costo por defecto, roles habilitados, serie, requiere vehículo/semana, efectos (kardex, inventario, CxC). Un concepto sin regla aprobada no se puede usar |
| `tarifa` | concepto × precio × moneda × vigencia (ningún precio en código, DEC-03) |
| `parametro_gestion` | org × gestión: mínimo de hojas (48), fecha límite de regularización, reglas de alta a mitad de gestión (DEC-05, DEC-04, DEC-22). Cambiarlo no altera gestiones pasadas |
| `producto` | concepto tipo material: stock mínimo, método de costo |

### 3.2 Plan de cuentas y motor

| Tabla | Contenido clave |
|---|---|
| `plan_cuentas` | **un único plan oficial por fecha**, con versiones (DEC-01, DEC-12): nace borrador y, al activarlo, rige desde `vigente_desde` (día 1 de un mes). El plan de un asiento es el de mayor `vigente_desde <= fecha` (`app.plan_vigente`). `v0` = plan actual de Contabilidad Visual; `v1` = propuesta QUIVO aprobada por la contadora. `cuenta_equivalencia` mapea v0→v1. Importación Excel con prevalidación (duplicados, jerarquía) antes de aplicar. Pruebas = copia aislada, no otra contabilidad |
| `cuenta` | código jerárquico del sistema actual, de 1, 2, 3, 5 o 7 dígitos (`1`, `11`, `111`, `11103`, `1110301`); el padre es el prefijo, nombre, padre, nivel, naturaleza (deudora/acreedora), clase (activo…gasto), `imputable`, `requiere_auxiliar`, moneda, activa |
| `regla_contable` | evento/concepto × condiciones (moneda, medio de pago, caja) × versión × vigencia |
| `regla_linea` | cuenta, lado (D/H), fórmula del importe (`total`, `costo`, `parte_ahorro`…), centro de costo, auxiliar (`persona`) |
| `regla_linea_fondo` | reparto de una línea entre fondos: fondo e importe fijo por unidad (CC-01). Sale una línea de asiento por fondo; la suma tiene que ser igual al importe cobrado, o la operación queda pendiente con su motivo. Una regla usada no se edita: se revisa en su misma fecha, la vieja queda marcada con `reemplazada_en` y toda lectura de reglas ignora las reemplazadas |

### 3.3 Operaciones, comprobantes y asientos

| Tabla | Contenido clave |
|---|---|
| `correccion` | recibo anulado y su recibo correcto (ROL-03). Uno por anulado; se cambia o se quita, auditada |
| `operacion` | Inmutable. Sentido, fecha contable (= jornada abierta para cajas), persona, vehículo, **una** caja, **una** moneda, **una** serie y número, TC contable y real, total, `idempotency_key` único, `grupo_id` (operaciones creadas juntas en ventanilla), `revierte_a`, `corrige_a`, contingencia, autor y fecha. Anulada = otra operación la revierte. Excepción a «una caja»: el cambio o traspaso entre cajas. Detalle en [`plan-motor-contable.md`](plan-motor-contable.md) |
| `operacion_linea` | concepto, cantidad, precio, importe, semana/gestión (hojas), producto |
| `serie` + `contador` | HR, AH, MV, EG, IN, TR, CB…; último número por org (bloqueo de fila) |
| `comprobante` | serie, número, operación, reimpresiones, estado |
| `asiento` | Inmutable, sin columna de estado (anulado = otro asiento lo revierte): número, fecha, tipo (ingreso/egreso/traspaso/ajuste/apertura/cierre/traspaso de plan), glosa, operación, `revierte_a` |
| `asiento_linea` | Inmutable: cuenta (define la moneda), debe, haber (Bs), importe ME, TC, fondo/centro de costo, `persona_id`, `obligacion_id`, regla usada, glosa. Cuenta en USD exige importe ME y TC coherentes con los Bs |

### 3.4 Módulos

| Tabla | Contenido clave |
|---|---|
| `kardex_hoja` | vehículo (DEC-05), persona titular a la fecha, precio vigente, gestión, semana (nula en regularizaciones), tipo (`compra`, `regularizacion`), operación, estado. Una fila por semana aunque un recibo compre varias. Índice único parcial `(org, unidad, gestion, semana) where tipo='compra' and estado<>'anulada'` (VAL-07). Toda gestión tiene 52 semanas operativas (`app.gestion_hojas`) |
| `kardex_cobro` | nivelaciones, frecuencias y semanas atrasadas de hoja de ruta (tipo `nivelacion` con semana, sin hoja) cobradas: operación, vehículo, tipo, gestión, semana y cantidad. La escribe el mismo trigger que `kardex_hoja`. Índice único parcial: una frecuencia viva por vehículo y semana. El tipo `frecuencia_anual` solo existe en pagos cargados antes de la regla por semanas |
| `hoja_previa` | hojas compradas antes de usar el sistema, por vehículo y gestión, o exención con motivo. Solo CON, auditada |
| `canaston_entrega` | vehículo × gestión × fecha × responsable; único por (vehículo, gestión) no anulado |
| `ahorro_habitual` | vehículo × persona × importe por semana en Bs (vacío = quitado). Solo propone el monto en Cobrar |
| `obligacion` | CxC o CxP: código, persona, vehículo, concepto, origen, gestión, fecha, vencimiento, moneda, importe original, estado |
| `aplicacion_pago` | obligación × operación de pago × importe aplicado × TC |
| `movimiento_inventario` | producto, entrada/salida/ajuste, cantidad, costo unitario, operación |
| `caja` | `ingresos` / `ahorro` × moneda, cuenta contable, responsable |
| `cuenta_bancaria` | banco, número, moneda, cuenta contable |
| `arqueo` + `arqueo_conteo` | caja, moneda, apertura, corte, esperado (calculado), contado, diferencia, responsable, supervisor (opcional, DEC-10), estado, versión |
| `extracto_envio` + `extracto_mov` | lo que dice el banco: carga (origen, huella) y movimientos con signo, número de operación y saldo; se anulan con motivo, no se borran |
| `banco_grupo` + `banco_grupo_item`, `banco_partida`, `banco_cierre` | conciliación bancaria: relaciones entre extracto y libros con la misma suma en los dos lados (se deshacen con motivo), qué es lo que no tiene pareja, y la conciliación cerrada con su contenido y versión. No crean asientos |
| `activo_categoria`, `activo_fijo`, `activo_movimiento`, `depreciacion` + `depreciacion_linea` | categorías con vida útil, cuentas y fondo (una por cuenta de activo y por acumulada; sin vida útil queda «Falta completar» y no se calcula; terrenos `12301…` y obras en curso `1230303` no se deprecian, por la cuenta); cada activo con su costo, desde cuándo está disponible, valor residual, vida útil propia opcional (vacía = la de su categoría), lo depreciado antes del sistema y su baja; con depreciación registrada solo cambian vida y residual, con motivo; cada depreciación registrada con su asiento y el importe por activo. Un activo no se deprecia dos veces hasta el mismo mes. `activo_movimiento`: mejoras (enlazadas al asiento que las pagó), reclasificaciones y deterioro (con su asiento), con motivo y anulación |
| `trabajador`, `parametro_normativo`, `planilla`… | (fase 3) |
| `periodo` / `gestion` | estado `abierto`, `en_revision`, `cerrado` |
| `tipo_cambio` | fecha, serie BCB (la que fije DEC-08), valor, fuente (`BCB`, `manual`), evidencia, momento de consulta, usuario. La operación guarda **tasa contable** y, aparte, la **tasa real** de la transacción si difiere |
| `audit_log` | append-only: entidad, id, operación, actor, rol, acción, antes/después (jsonb), motivo, autorizado_por, timestamp |

## 4. Motor contable (funciones)

| Función | Qué hace | Quién |
|---|---|---|
| `registrar_operacion(payload, idempotency_key)` | Valida rol, periodo abierto, tarifa vigente, stock, saldo de caja/ahorro, duplicidad de semana; inserta operación + líneas; toma número de serie; genera asiento desde `regla_contable`; actualiza kardex, inventario, obligaciones. Si la clave ya existe devuelve la operación original (T04) | AUX (conceptos habilitados), CON, ADM |
| `corregir_operacion(id, payload, motivo)` | Solo mismo día y jornada de caja no cerrada: anula la versión anterior (ver abajo) y registra la nueva con **número de comprobante nuevo**; el original queda "ANULADO" y vinculado; conserva creador original | CON, ADM |
| `anular_operacion(id, motivo)` | Mismo día: emite **contra-asiento con la misma fecha** y revierte kardex/stock/obligación; comprobante "ANULADO". Así ninguna vista necesita filtrar por estado para no duplicar efectos | CON, ADM |
| `revertir_operacion(id, motivo, payload_correcto?)` | Días anteriores: asiento inverso + registro correcto; impide doble reversión; periodo cerrado exige reapertura | ADM |
| `abrir_arqueo / cerrar_arqueo / reabrir_arqueo` | Esperado = apertura + entradas − salidas (no editable); conteo por denominación; diferencia visible sin ajuste automático | CON (reabrir: ADM) |
| `cerrar_periodo / reabrir_periodo` | Bloquea registros del periodo | CON / ADM |
| `cerrar_gestion` | Cierra kardex y calcula **elegibilidad del Canastón** por vehículo (idempotente, sin crear deuda salvo que DEC-04 lo apruebe), asiento de cierre, apertura siguiente. No bloquea la compra de hojas de la nueva gestión | CON con autorización ADM |

**Garantías en la base**

- Trigger de restricción diferido: por asiento, `sum(debe) = sum(haber)` y > 0 (VAL-05).
- Solo cuentas `imputable` y activas reciben líneas; `requiere_auxiliar` exige `persona_id`.
- Inmutabilidad: en `asiento`, `asiento_linea` y `operacion` se rechazan `UPDATE`, `DELETE` y `TRUNCATE`, sin excepciones ni banderas de sesión para saltarlo.
- Correlativo: `UPDATE contador SET ultimo = ultimo + 1 … RETURNING` dentro de la transacción → sin saltos ni duplicados bajo concurrencia.
- Concurrencia: `SELECT … FOR UPDATE` sobre el producto (stock, T05), la caja (VAL-01) y el saldo de ahorro del afiliado (VAL-02).
- Moneda extranjera: conversión a nivel de operación; el residuo de redondeo va a la línea mayor. Auxiliares agrupados por cuenta + persona + moneda; el arqueo en USD usa `importe_me`. La reexpresión (FX-02) genera una línea por auxiliar.
- **Arqueo (contadora 23-dic, CTO 27-dic):** al contar se ven el esperado y lo que resta (ARQ-08; antes el conteo era a ciegas). En una caja de ingresos en bolivianos se pueden contar aparte los billetes en dólares: se guardan los cortes y su total en USD. Son informativos: no entran en el saldo, la diferencia ni el asiento. Desde el 27-dic (Anett) ni la pantalla ni el impreso muestran tipo de cambio ni equivalente en bolivianos; `registrar_conteo` sigue guardando la tasa del día, sin mostrarla.
- Impuestos: el motor admite líneas de retención/impuesto activables por regla (TAX-00); en un egreso con retención sale el neto. `registrar_egreso` no las acepta, porque el sindicato no hace retenciones (contadora, 17-dic).
- Dinero `numeric(18,2)`; TC `numeric(18,6)`; nunca `float`.

## 5. Seguridad

- Supabase Auth con cuentas personales (sin usuarios compartidos). Roles en `usuario_rol`, leídos por las funciones con `auth.uid()`.
- **Funciones `SECURITY DEFINER`**: se saltan la RLS, así que cada una (1) deriva la org de `usuario_rol` vía `auth.uid()` y nunca la acepta del payload; (2) verifica que todo ID recibido pertenezca a esa org (además de las FK compuestas); (3) fija `SET search_path = ''` y usa nombres calificados; (4) `REVOKE EXECUTE … FROM public, anon` y `GRANT` solo a `authenticated`. Advisor de seguridad de Supabase en CI.
- RLS en todas las tablas: `org_id` del usuario + rol. AUX solo lee lo mínimo para vender (búsqueda de socio, vehículo, concepto, tarifa) y sus propios recibos. VEN y FIS leen lo mismo que ADM y CON menos usuarios; SEC solo usa las funciones de ahorro y la búsqueda.
- `service_role` nunca llega al navegador. La usan las migraciones, los respaldos y, en el servidor (`src/lib/supabase/admin.ts`), el alta de usuarios, sus contraseñas y el permiso para cambiar el plan de cuentas.
- **Toda función pública nueva lleva su `grant execute … to authenticated`** (o `service_role`): la base real no lo da sola. `supabase/roles.sql` pone la local igual, y la prueba 124 falla si falta uno.
- **Cambiar un plan de cuentas activo** pide la contraseña de quien lo cambia: el servidor la comprueba y solo él puede otorgar el permiso (`otorgar_permiso_plan`), que exigen `app.bloquear_plan` y `crear_plan`. Una función nueva que escriba el plan tiene que pasar por una de las dos (prueba 206). El permiso vale en esa sesión hasta salir o «Cerrar ahora», sin límite de tiempo (CTO, 28-dic; `20270210000000`).
- **Convenciones de DEV-02** (protegidas por pruebas pgTAP «guarda» que fallan en CI):
  - Tablas solo en `app` (no expuesto). En `public` solo vistas `security_invoker` y funciones RPC; ninguna tabla ni vista materializada.
  - `anon` sin acceso a nada; `authenticated` sin INSERT/UPDATE/DELETE/TRUNCATE en tablas ni vistas: toda escritura va por RPC `SECURITY DEFINER` con dueño `postgres`, `search_path = ''` y control con `app.exigir_rol(...)`.
  - Un usuario autenticado sin membresía activa recibe error `42501` en cualquier vista o RPC (no un resultado vacío): es intencional.
  - Ninguna función de `public` recibe un parámetro de organización: la org sale de `app.org_actual()`.
  - Todo cambio de esquema va por migración. Nada se crea desde Studio, porque esos objetos quedan con dueño `supabase_admin` y sus privilegios por defecto dan acceso a `anon`.
  - Toda función `SECURITY DEFINER` de `public` referencia `app.exigir_rol(` o `app.org_actual(` (guarda en `20_roles`).
  - **Roles (ROL-01)**: el control grueso es `app.exigir_rol(...)` en cada RPC; no hay catálogo de permisos por acción. Qué conceptos cobra AUX vive en `concepto.roles_habilitados` (CAT-01, ver «Catálogo» abajo). Todo camino que degrade o desactive un ADM toma primero `FOR UPDATE` sobre los ADM activos de la org (guarda del último ADM). `asignar_rol` solo acepta usuarios sin historial o cuya última membresía fue de la misma org, con un único error `usuario no disponible`. El primer ADM se crea por SQL (comentario en la migración de roles).
  - **Seis roles (ROL-04, ROL-05)**: ADM y CON escriben (usuarios, roles y claves: solo ADM; precios, deudas y semanas previas: solo CON); AUX cobra y registra ahorro; SEC solo ahorro; VEN ve todo y solo mira, salvo que Administración le habilite vender hojas o registrar ahorro (ROL-06); FIS ve todo y no cambia nada. La matriz completa está en [`plan-roles.md`](plan-roles.md) y la exige `124_roles_matriz`: **toda función pública nueva se clasifica ahí** como consulta o cambio, con sus roles. Una que escribe nunca admite FIS. Los datos personales de VEN y FIS dependen solo de `app.ve_datos_personales` (por confirmar). Las pantallas usan `LECTURA`, `ESCRIBE`, `escribe()` y `soloMira()` de `src/lib/menu.ts`: nunca `rol !== "AUX"`, que daría permisos a un rol nuevo.
  - **Periodos (PER-01)**: periodos contables = meses calendario; la gestión empieza el día 1, dura 12 meses y es contigua a la anterior (exclusión `btree_gist` contra solapes). El calendario de hojas va aparte, en `gestion_hojas`. Toda RPC que registre llama `app.exigir_periodo_abierto(fecha)`, que bloquea el periodo con `FOR SHARE` (un cierre espera a los registros en curso). Pendiente al crear `asiento`/`operacion`: trigger que exija periodo abierto aunque una RPC lo olvide. La fecha de hoy es `app.hoy()` (zona de la org), nunca `current_date`. Reabrir un periodo cerrado: ADM o CON y con motivo.
  - **Correlativos (NUM-01)**: `app.siguiente_numero(serie, fecha)` dentro de la misma transacción que inserta el documento (rollback devuelve el número; sin saltos). Llamar en READ COMMITTED y sin impresión ni HTTP dentro de la transacción. Las series vuelven a 1 cada 1 de enero según la **fecha del documento** (CXC y CXP no se reinician y admiten `fecha` nula): `app.serie` guarda el contador del último año usado y `app.serie_anio` los anteriores. Una serie usada no cambia su `ultimo`; en una sin usar, el número inicial vale para el año en que se fija. La identidad de un comprobante es serie + año + número: `operacion` es única por `(org_id, serie, año de fecha, numero)` y `asiento` por `(org_id, año de fecha, numero)`, sin filtrar anulados; `obligacion` sigue única por `(org_id, serie, numero)`. Donde un documento cita a otro de distinto año se usa `app.recibo_ref`.
  - **Bitácora (AUD-01)**: toda tabla nueva de `app` llama `app.auditar_tabla('app.<tabla>')` en su migración (guarda pgTAP: toda tabla de `app` salvo `audit_log` auditada y con triggers `ENABLE ALWAYS`, para que `session_replication_role = replica` no los salte). Los RPC fijan motivo y autorizador con `app.fijar_contexto_auditoria(...)` (local a la transacción). Qué filas de `v_bitacora` se ocultan a cada rol sale de `app.bitacora_ocultas`: ADM ve todo; CON, VEN y FIS no ven `usuario_rol`; quien no ve datos personales tampoco `persona`. Toda tabla nueva con datos personales se agrega ahí. Tablas calientes (`asiento_linea`, cargas de migración) usarán triggers por sentencia. Excepción (CTB-02): las tablas inmutables que ya guardan autor y fecha no se auditan, ni el avance de `serie.ultimo`, para no gastar el límite de 500 MB.
  - **Bitácora (AUD-02)**: la pantalla `/bitacora` junta operaciones, anulaciones, asientos sin operación, impresiones y `audit_log` con `public.actividad`, `actividad_resumen` y `actividad_opciones` (solo lectura; ver [`plan-bitacora-auditor.md`](plan-bitacora-auditor.md)). Qué campos no se muestran sale de `app.bitacora_campos_ocultos` (los datos personales, de `app.bitacora_campos_personales`, que usa también `v_bitacora`); un campo sensible nuevo se agrega ahí y queda fuera de la lista, de la búsqueda y del Excel.
  - **Plan de cuentas (CTB-01)**: requisitos que hereda CTB-02, y CTB-07 donde aplique:
    - Contabilizar toma en modo compartido el advisory lock de `activar_plan`, en una sentencia **previa** a `app.plan_vigente(fecha)`. Sin eso, un asiento puede resolver v0 mientras se activa v1.
    - `activar_plan` rechaza la activación si ya hay asientos con fecha igual o posterior en otro plan; volver un plan a borrador se rechaza si algún asiento lo usa.
    - «Cuenta del plan vigente» y «cuenta activa» se exigen al registrar operaciones nuevas, **no** en reversiones ni en el asiento de traspaso v0→v1: una reversión usa las cuentas del asiento original.
    - Reimportar un borrador recrea las cuentas con ids nuevos: las reglas y equivalencias de v1 se cargan después de la última importación.
    - Cambiar el cierre de un fondo se rechaza si deja líneas fuera de vigencia.
  - **Catálogo (CAT-01)**: `concepto.roles_habilitados` (default `{ADM,CON}`) y `concepto.importe_libre` (default `true`). El constraint `concepto_aux_solo_venta` solo deja habilitar AUX en conceptos de venta (`ingreso_libre`, `ingreso_restringido`, `material`) con tarifa (`importe_libre = false`): ese es el T01. La única excepción es `10016`, reposición de material, de importe libre y solo desde «Vender material» (`20270209900000`). Un concepto con tarifa solo admite `entrada`, sin caja destino, en BOB, con cantidad entera y al precio de `app.tarifa` vigente en la fecha de la operación; lo exige el trigger `operacion_hija_validar` aunque una RPC lo olvide (las anulaciones quedan exentas). Editar un concepto sin pasar `p_importe_libre`/`p_roles` conserva lo que tenía. Una tarifa (nueva o reemplazo) con fecha de hoy o anterior se rechaza si hay ventas vivas (no anuladas) del concepto entre esa fecha y la tarifa siguiente: un cambio de precio a media jornada rige desde mañana. Pendientes registrados en la re-revisión Opus del 15-dic: (a) un concepto que pasa de tarifa a importe libre y vuelve recupera sus tarifas viejas sin aviso; (b) se acepta `importe_libre = false` en naturalezas que solo egresan (egreso, traspaso) y el concepto queda inusable; (c) `guardar_tarifa` y `guardar_concepto` dependen de READ COMMITTED (PostgREST siempre lo usa) pero no lo exigen como el libro.
  - **Cobro de hojas (AUX-01)**: `public.cobrar_hojas` registra en una transacción una operación HR por la semana actual y la siguiente (una hoja = una semana = un recibo), una sola del concepto de nivelación con todas las ya transcurridas (sin hoja; su tarifa) y a lo sumo una AH de ahorro, unidas por `grupo_id` = `p_clave` (idempotencia: repetir la clave con los mismos datos devuelve los mismos recibos, con `anulado` por recibo; con otros datos se rechaza). El servidor fija sentido, cajas (ingresos y ahorro en BOB), fondo, fecha `app.hoy()` y precio; el cliente solo elige vehículo, semanas y ahorro, y manda el total que vio (`p_total_esperado`) para detectar un cambio de tarifa y cuántas semanas atrasadas vio (`p_atrasadas`) para detectar un cambio de semana. Calendario operativo propio, no ISO: 52 semanas por gestión; la semana 1 es la que contiene el 1-ene, salvo que `app.gestion_hojas` fije otro lunes; puede haber días sin semana entre dos gestiones. Se cobran semanas de la gestión actual hasta la semana siguiente (máximo 53). `configurar_gestion_hojas` y `cobrar_hojas` comparten un candado consultivo: el calendario no cambia durante un cobro. `app.kardex_hoja` lo escribe solo el trigger de líneas (guarda con `pg_trigger_depth`) y no se audita: deriva de operaciones inmutables. Índice único parcial por vehículo, gestión y semana no anulada; anular libera la semana. AUX y SEC están exentos de la habilitación del concepto de ahorro; el ahorro sin hoja se registra con `registrar_ahorro`. VEN no ahorra. `semanas_vehiculo` muestra a AUX los números de recibo y fechas de cualquier vehículo de la org (necesario en ventanilla). Pendientes: `dar_baja_vehiculo` y `transferir_vehiculo` aceptan fechas pasadas y pueden quedar antes de un cobro ya hecho; semanas futuras pagadas antes de una baja no tienen regla de devolución.
  - **Nivelación y frecuencias (KAR-03, AUX-02)**: `app.cobrar` concentra los cuatro cobros de ventanilla; `cobrar_hojas`, `nivelar_hojas` y `cobrar_frecuencias` solo la llaman. Las tres modalidades (hoja de ruta y camioneta, radiomóvil, volqueta) pagan por semana con la misma regla; no hay pago anual. La primera hoja de una gestión exige que la anterior llegue al mínimo. En hoja de ruta, desde 2027: 48, o 52 si faltan 12 o más para 52 (`margen_hojas` 11; hasta 2026, 12); quien entró al sindicato después del 1 de julio cumple con 27 (`minimo_hojas_nuevo`) y recibe medio Canastón (`canaston_entrega.medio`). Radiomóvil y camioneta, 52. Todo en `parametro_gestion`. `app.faltante_hojas` es el único cálculo del faltante. Vender bloquea el vehículo compartido; nivelar y cargar hojas previas, exclusivo.
  - **Egresos (OPE-02)**: `app.operacion_detalle (org_id, operacion_id pk, beneficiario, glosa, respaldo)` guarda el texto que la operación no lleva; es genérica (OPE-01 la reutiliza), inmutable, auditada y solo se inserta en la transacción de su operación (`created_at = now()`); la leen ADM, CON, VEN y FIS. `public.registrar_egreso(p_clave, p_datos, p_aceptar_duplicado)` (CON/ADM) exige concepto de naturaleza `egreso` habilitado para el rol, beneficiario = `persona_id` XOR texto, glosa y respaldo no vacíos; fecha `app.hoy()`; el correo de «quién registró» sale de `auth.users`, nunca de `raw_user_meta_data`. El aviso de duplicado (mismo día, caja, concepto y beneficiario sin mayúsculas ni acentos, sin anulados) se evalúa con la caja ya bloqueada y devuelve `{duplicado: true, previo}` sin registrar. La clave se guarda como `egreso:<clave>`: repetirla con los mismos datos y el mismo usuario devuelve el mismo egreso. `imprimir_recibos` imprime EG (solo ADM/CON, una línea, con detalle, importe en letras de 0,10 a 999.999,99); la lista del día va por `public.v_egresos` (vista invoker; ADM, CON y, en lectura, VEN y FIS). Revisión Opus del 18-dic: el concepto debe ser de la serie EG; solo salen de cajas de tipo `ingresos` (la devolución de ahorros tendrá su propio registro, AHO-03); beneficiario, glosa y respaldo rechazan caracteres de control y de dirección de texto (bidi), la glosa admite saltos de línea; el beneficiario libre se guarda con los espacios internos colapsados; el reintento de un egreso anulado devuelve `anulado: true`. `fondo: null` se rechaza si el concepto tiene fondo. `public.egreso_por_clave(p_clave)` (CON/ADM, solo claves propias) toma el candado de la clave, espera un envío en curso y devuelve el egreso o null: la pantalla la usa para resolver un envío sin respuesta.
  - **Devolución de ahorros (AHO-03)**: `public.registrar_devolucion_ahorro(p_clave, p_datos)` registra una salida del concepto de ahorro con la serie AH, desde la caja de ahorro de quien devuelve. `app.campana_ahorro` guarda las fechas de la campaña. El disparador `operacion_ahorro_saldo` es el tope por socio y moneda (VAL-02): cubre cualquier salida y la anulación de un ahorro ya devuelto, con un candado `ahorro:<org>` que se toma después de la caja y la serie y antes del asiento. Reglas y decisiones en [`plan-devolucion-ahorros.md`](plan-devolucion-ahorros.md).
  - **Otros ingresos y recibo de ingreso (OPE-01, AUX-03)**: `public.registrar_ingreso(p_clave, p_datos, p_aceptar_duplicado)` (ADM, CON, AUX; cada concepto decide el rol por `roles_habilitados`) cobra en la única caja de ingresos en Bs. Admite naturalezas `ingreso_libre`, `ingreso_restringido`, `pasivo_tercero`, `garantia` y `aporte_patrimonial`, sin `uso` y fuera de las series HR, AH, EG y AS. `importe` es el total que vio la persona: en un concepto con tarifa se compara con cantidad × tarifa de hoy tras bloquear el concepto, y un cambio se rechaza con hint `recargar` (igual que un fondo, un concepto inactivo o que dejó de admitirse). Importe de 0,10 a 999.999,99. Pagador: vehículo (titular vigente resuelto tras el bloqueo del vehículo; sin titular o de baja se rechaza), persona registrada o nombre; el nombre se copia a `operacion_detalle.beneficiario` y la glosa vacía guarda el nombre del concepto. La clave se guarda como `ingreso:<clave>` y el reintento compara lo pedido, no lo resuelto. `ingreso_por_clave` resuelve un envío sin respuesta; `ingresos_de_hoy()` (definer) da a AUX solo lo que registró, sin darle lectura de `operacion_detalle`. `imprimir_recibos` imprime toda entrada de una línea que no sea de salida (incluidas NV y FR, sin detalle); AUX nunca imprime salidas; el monto en letras se exige a todo lo que no es HR. La máquina de estados y el envío pendiente de la pantalla se comparten con egresos (`envio-estado.ts`, `envio-pendiente.ts`, llave por pantalla).
  - **Informes por periodo (PR #140)**: `informe_movimientos` (otros ingresos, egresos) e `informe_ventas_materiales` (ADM, CON, VEN, FIS) suman en la base sobre todo el periodo, con las filas paginadas, hasta 366 días. La anulación cuenta en su fecha, como en `app.filas_ingresos` y en los libros: un recibo sale anulado solo si se anuló hasta el fin del periodo, y la anulación de un recibo anterior sale en negativo. En egresos el importe es lo que salió de la caja (sin lo retenido), como en `v_egresos`. Toda cifra nueva por periodo debe seguir la misma regla.
  - **Número de radiomóvil (ID-05)**: `vehiculo.nro_movil`, solo dígitos sin ceros delante, único entre vehículos activos de la organización. `buscar_socios` lo encuentra por «777» o «móvil 777».
  - Decisiones conscientes, a revisar si cambia el negocio: una sola membresía activa por usuario (un profesional externo con varias orgs exigiría elegir la org en el servidor, nunca desde el cliente); solo ADM lee `usuario_rol` (las pantallas de «quién registró» usarán una RPC: `movimientos_caja` muestra a CON/ADM el correo de quien registró, solo de la misma org, nunca el nombre de `raw_user_meta_data`, que edita el propio usuario); `usuario_rol.user_id` sin `on delete`: los usuarios se desactivan, no se borran.
- Datos personales (CI, nombres): acceso por rol. Cada descarga de Excel queda en la bitácora (SEG-02): quién, cuándo, qué archivo y, si es de una persona, de quién. La anota `entregarExcel` (`src/lib/descarga.ts`) antes de entregar el archivo; si no se puede anotar, no se entrega. Una ruta nueva que baje datos usa esa función. Los demás filtros (caja, línea, texto buscado) no se anotan. **No se registran** la impresión ni el «Guardar como PDF» del navegador, ni lo que alguien copie de la pantalla.
- Respaldos (DEC-11): sin Supabase Pro no hay backups gestionados; el único respaldo es nuestro `pg_dump` diario cifrado a almacenamiento externo con **retención ≥ 5 años**; después, entrega al Sindicato (≥ 10 años en total) con registro de entrega. **Prueba de restauración documentada** antes del go-live (SEG-03). Copias: ADM y CON; Excel: además VEN y FIS, que leen; restauración: ADM.
- Bitácora: nadie la cambia ni la borra desde el sistema, tampoco Administración. Quien tiene acceso de dueño a la base sí podría quitar la protección; quién lo tiene y cómo se detecta: [`respaldo.md`](respaldo.md#quién-puede-tocar-la-base-por-fuera-del-sistema).
- Contingencia: si cae internet o el servicio, la ventanilla usa un talonario preimpreso de serie propia; la contadora registra esos recibos después con su fecha original (CNT-01).
- Credenciales del sistema actual: no se versionan; se rotan tras la migración.

### Pendientes de UI-01 antes de producción

- **Límites de Auth por IP compartida.** Un 429 de Supabase Auth durante el refresco del token borra la sesión (`Set-Cookie` con `Max-Age=0`). Todos los inicios de sesión y refrescos salen de la IP del servidor Next, así que los límites por IP (`sign_in_sign_ups` 30/5 min, `token_refresh` 150/5 min) los comparten todos los cajeros. Decidir antes de producción: reenviar la IP del cliente o un límite propio. La atribución de IP en el alojamiento no está verificada.
- **Cierre de sesión y JWT.** Tras salir, el JWT de acceso sigue siendo válido hasta que expira (≤ 1 h). Es el comportamiento estándar de Supabase; la sesión de refresco sí se revoca.
- **Caída de Auth.** Con un token vencido y Auth sin responder, la petición espera hasta 8 s en el proxy y 8 s más en la página (≈ 16 s en total) antes de mostrar el error con «Salir y entrar de nuevo». Medido con un destino que no responde; antes eran ~50 s.
- **Registro cerrado en el proyecto alojado.** `enable_signup = false` está en `supabase/config.jsonc`, que solo configura el entorno local: el proyecto de Supabase alojado debe tener el registro público desactivado (no verificado, no existe aún).
- **Server Actions.** El proxy no redirige las peticiones de Server Actions (cabecera `next-action`) porque rompería su respuesta: toda Server Action nueva debe autorizarse sola (RPC con `app.exigir_rol` o `exigirRol`).
- **Tests pendientes.** `exigirRol` y el mapeo de errores del login (`src/app/entrar/actions.ts`) no tienen test unitario (review ponytail, 15-dic).

## 6. Migración desde Contabilidad Visual

> **Descartada** (CTO, 10-dic): el sistema es nuevo y no carga cuentas ni saldos del sistema actual. Ver `backlog.md`, «Sistema nuevo, sin migración». Se conserva abajo solo como registro.

Fuente: SQL Server 2005 (`kallpalla2025`) y Excel de la contadora. Estrategia en **dos cortes**:

- **28-dic, corte operativo**: personas, vehículos, ahorro por afiliado, kardex 2026, stock, correlativos y saldo inicial de las 4 cajas. Ahorro y stock se cargan contra una cuenta transitoria "apertura pendiente". La ventanilla contabiliza sobre el **plan v0** (plan actual de Contabilidad Visual, validado por la contadora solo para las cuentas que usa la ventanilla).
- **Corte contable** (apertura con fecha 1-ene-2027): se registra cuando la contadora entrega los saldos conciliados al 31-dic (primeros días de enero, DEC-02). Apertura provisional solo con su autorización. Mientras tanto la ventanilla sigue operando y el sistema actual recibe el asiento resumen diario (REP-05), que también alimenta la corrida en paralelo.
- **Plan v1** (propuesta QUIVO, DEC-01): si la contadora la aprueba antes del 20-dic, la apertura 2027 se hace en v1 y las reglas de ventanilla pasan a v1 desde el 1-ene. Si no, 2027 arranca en v0 y el cambio a v1 se hace a inicio de un mes con un asiento de traspaso de saldos por `cuenta_equivalencia` (por cuenta y auxiliar). Nunca se reescriben asientos ya registrados.
- **Historia 2022–2026** (pedido del 10-dic, fuera de la cotización): ver `backlog.md` §P5. Se importa como consulta de solo lectura con los códigos del legado y la tabla de equivalencias; no se recontabiliza.

Orden de carga:

1. Personas y vehículos (con placa, línea, titular).
2. Saldos de ahorro por afiliado al corte (deben sumar la cuenta de control).
3. Kardex 2026 por vehículo (hojas compradas por semana) para la regularización de cierre.
4. Obligaciones abiertas CxC/CxP; préstamos en $us con capital e intereses separados (DEC-17).
5. Último número de cada serie.
5b. Stock inicial por producto (cantidad y costo unitario; desde ahí, promedio ponderado móvil, DEC-07).
6. Saldos de apertura del balance aprobados por la contadora (CTB-03).

Herramienta: plantillas Excel con validación por fila (más simple y auditable que una conexión directa a SQL Server 2005). Cada carga produce un reporte de control: conteos y totales vs. origen.

## 7. Calidad y entrega

- Migraciones SQL versionadas en `supabase/migrations`; entorno local con `supabase start`.
- **Pruebas de base de datos (pgTAP)**: simulación del cap. 9 completa como prueba de aceptación; T01–T14; permisos negativos por rol.
- Pruebas de UI críticas con Playwright (ventanilla, arqueo).
- CI en GitHub Actions: typecheck, lint, pgTAP, build. Branch protection con esos checks antes de habilitar merge automático.
- Entornos: `local` (hace de staging) → `prod`. Un solo proyecto de Supabase y uno de Vercel, ambos de producción (CTO, 19-dic-2026, §8).

## 8. Alojamiento (DEC-15)

**Decidido (CTO, 10-dic-2026)**: **Vercel gratis (Hobby) y Supabase gratis** por el momento; se descartan los planes Pro de ambos. No hay servidor propio.

**Riesgo advertido al CTO**: Vercel limita Hobby a uso personal no comercial y QUIVO cobra por este sistema. Vercel podría exigir Pro o suspender la app; los datos no se perderían porque están en Supabase. Mitigación: no usar servicios exclusivos de Vercel (KV, Blob, Cron), para poder mover Next.js a otro alojamiento. Alternativa evaluada: Netlify gratis (su anuncio admite proyectos comerciales; 300 créditos al mes, consumo sin medir). Cloudflare Workers gratis se descartó: 10 ms de CPU por solicitud.

Límites de Supabase Free (documentación de Supabase, 10-dic-2026) y cómo se cubren:

| Límite | Mitigación |
|---|---|
| Sin backups | SEG-03 (`pg_dump` diario cifrado a almacenamiento externo y restauración probada) es requisito para salir a producción: es la única copia |
| Se pausa tras una semana con poca actividad | El uso diario de ventanilla lo evita; riesgo en feriados largos. El aviso llega por correo al dueño del proyecto |
| 500 MB de base, 1 GB de archivos, 5 GB de salida al mes | Vigilar el tamaño (la bitácora es lo que más crece). Revisar el plan antes de la migración histórica (P5) |
| 2 proyectos activos por cuenta | Este sistema usa uno solo, el de producción |

**Staging local (CTO, 19-dic-2026)**: no hay proyecto de staging en la nube, porque ambos servicios van en plan gratuito. Antes de cada despliegue se ensaya en el stack local: base vacía, todas las migraciones, pruebas y build de producción. Consecuencia: lo que solo existe en la nube (correo de Auth, variables de entorno, región, pausa por inactividad) se comprueba por primera vez en producción, con una lista de verificación después de cada despliegue.

Pasar a Pro o a self-hosted después no cambia código: mismas migraciones y mismo `pg_dump`.

## 9. Decisiones registradas

| Decisión | Alternativa descartada | Motivo |
|---|---|---|
| Lógica contable en funciones Postgres | Lógica en server actions TS | Atomicidad, un solo punto de verdad, permisos imposibles de saltar |
| Auxiliares derivados de `asiento_linea.persona_id` | Tablas de saldo por módulo | Conciliación por construcción; sin doble mantenimiento |
| `persona` única con banderas | Tablas separadas socio/tercero | Evita duplicar a quien es socio y proveedor a la vez |
| `org_id` + RLS desde el inicio | Instancia única | Posibles otros sindicatos; costo marginal hoy |
| Migración por plantillas Excel | ETL directo a SQL Server 2005 | Auditable por la contadora; el servidor legado es frágil |
| TC manual con evidencia en el MVP | BCB automático desde el día 1 | Servicio BCB no probado (EXT-01) |
| Una operación por caja/moneda/serie | Operación multicaja | Cada arqueo cuadra con su caja física; series HR y AH separadas |
| Anulación por contra-asiento | Filtrar por estado en cada vista | Un filtro olvidado duplicaría efectos |
| Dos cortes (operativo 28-dic, contable 1-ene) | Corte único el 28-dic | No se puede aprobar un balance de apertura antes de cerrar la gestión |
