# Plan: «Plan de cuentas» como módulo propio

| | |
|---|---|
| Fecha | 26-dic-2026 |
| Origen | CEO, 26-dic, pasado por el CTO: [`fuentes/aclaraciones-ceo-2026-12-26.md`](fuentes/aclaraciones-ceo-2026-12-26.md) |
| Estado | **Aprobado por el CTO el 26-dic-2026**: las 4 partes, y aplicarlas en producción por adelantado. Cada una, con sus pruebas y revisión en verde y respaldo previo |

## Cómo quedó la parte 1 (26-dic)

En la rama `feat/plan-modulo-arbol`, sin PR ni publicar. Migración `20270207100000`, prueba 202. Con las 8 correcciones de la revisión.

- `/plan` («Plan actual») y `/plan/nuevo` («Agregar un plan», CON y ADM). `/configuracion/plan` redirige.
- Funciones: `plan_arbol`, `plan_personas` (50 por página) y `codigos_persona`. Las cuentas donde salen todos los socios están en `app.cuentas_de_socios`: las de ahorro salen de las reglas; `1120101` está escrita ahí, porque la configuración la marca igual que las de terceros y préstamos.
- El saldo se junta por código entre versiones del plan y cada rama suma por el prefijo, en el sentido de su naturaleza.
- Dónde se usa cada cuenta está en `app.cuentas_usos` (todas de una vez); `app.cuenta_usos` la lee para una sola. **Un uso nuevo se agrega ahí**: `feat/finiquito` y `feat/planillas` todavía parchan `app.cuenta_usos` y su migración va a fallar al unirse hasta que apunte a `app.cuentas_usos`, con la columna del código.
- Para «salen todos los socios» solo cuenta la regla de ahorro vigente hoy, no las superadas ni las futuras.
- Se avisa en pantalla, papel y Excel, solo cuando pasa: saldo en códigos que el plan vigente no tiene, e ingresos y gastos que suman una gestión sin cerrar. El cálculo no cambió.
- El buscador del árbol acepta códigos de persona; por nombre se busca dentro de cada cuenta. El papel y el Excel llevan las cuentas, no las personas.
- La base sigue mandando `/configuracion/plan` en `estado_configuracion`; la pantalla lo cambia por `/plan`, así la web y la base se pueden publicar en cualquier orden. **La migración va antes que la web:** sin ella fallan `/plan` y la ficha del socio.
- Medido en local con 397 cuentas, 800 personas (770 socios), 40.000 operaciones y 80.000 líneas: árbol 0,09 s (antes 1,5 s); apagar consulta los usos en 25 ms como mucho (antes 40 ms). Sin estadísticas en las tablas: árbol 0,19 s (antes, más de 90 s: se cortó) y usos de una cuenta 0,06 s (antes 4,2 s). Con 37.000 operaciones sin asiento y sin estadísticas: árbol 0,4 s. Personas: 15 ms (medido con 6.400 líneas).

## Cómo quedó la parte 2 (26-dic)

En la rama `feat/plan-contrasena`, sin PR ni publicar. Migración `20270208350000`, prueba 206.

- **«Cambiar el plan»** (en «Plan actual» y «Agregar un plan», CON y ADM): pide la contraseña de quien usa el sistema y abre los cambios hasta que salga del sistema o pulse «Cerrar ahora». **Sin límite de tiempo desde el 28-dic (CTO, `20270210000000`)**; antes eran 10 minutos con cuenta regresiva. Si el permiso se cierra desde otra pestaña a mitad de un formulario, lo escrito se conserva. La comprobación y el tope de intentos son los de «Cambiar clave» (compartidos, también el tope: 30 intentos por hora entre los dos, y los correctos también cuentan).
- **La base lo exige** en `app.bloquear_plan` y en `crear_plan`. Con eso quedan: `crear_plan`, `copiar_plan`, `importar_plan_cuentas` (también «Revisar»), `importar_plan_cuentas_si`, `guardar_cuenta`, `agregar_cuenta`, `renombrar_cuenta`, `cambiar_estado_cuenta`, `quitar_cuenta`, `activar_plan`, `desactivar_plan`, `guardar_equivalencias_plan` y `traspasar_saldos_plan`. No lo piden las pantallas que dicen qué se hace con una cuenta (cajas, bancos, deudas, reglas, cuentas de cada módulo): no cambian el plan.
- **Los borradores también lo piden** cuando ya hay un plan activo (o programado). Sin ninguno, no se pide: la carga inicial sigue igual.
- El permiso es de la persona en esa sesión (`session_id` del token): en otro equipo, o al volver a entrar, se pide de nuevo. «Cerrar ahora» cierra todos los suyos. Riesgo aceptado: si deja la sesión abierta, quien use ese equipo puede cambiar el plan a su nombre, también después de cerrar y abrir el navegador. La base comprueba que la sesión siga viva: «Salir» lo corta en el acto, cambiar la contraseña corta el de las demás sesiones, y cambiar el rol o dar de baja a la persona lo cierra. «Salir» no anota el cierre en la bitácora. Sin sesión, el del programa de carga, sigue venciendo a los 10 minutos. Solo lo otorga el servidor (`otorgar_permiso_plan`, solo `service_role`). Otorgar, cerrar y vencer quedan en la bitácora (`app.permiso_plan`); el vencimiento se anota al volver a otorgar o al cerrar.
- **«Agregar un plan»:** borrador como copia del plan actual (`copiar_plan`) o vacío, y se llena a mano con el mismo árbol: clases, grupos y cuentas, renombrar, apagar y «Quitar del borrador» (`quitar_cuenta`, solo sin cuentas dentro). El CSV queda plegado, como opción.
- `cargar-configuracion.mjs`: si tiene que cambiar cuentas con un plan activo, pide además `SUPABASE_SERVICE_ROLE_KEY`, abre el permiso con `CON_CLAVE` ya comprobada y lo cierra al terminar, también si un paso falla.
- **Activar un plan incompleto** pide «Entiendo» por cualquier cuenta que el sistema use y el plan no tenga encendida y de detalle (`sin_resolver` suma «otras», de `app.cuentas_usos`: depreciación, arqueo, cierre, inventario…), no solo por reglas, cajas y deudas.
- **Al publicar:** la migración va antes que la web (la web anterior deja de poder cambiar el plan en cuanto se aplica, hasta que se publique la nueva). El servidor necesita `SUPABASE_SERVICE_ROLE_KEY`; sin ella, el plan activo no se puede cambiar.

## Cómo quedó la parte 3 (27-dic)

Migración `20270209500000`, prueba 220.

- Al agregar una cuenta de siete cifras en «Plan actual», «¿Para qué se usa?» no trae nada elegido y siempre admite «Solo contabilidad». En un borrador el alta es la de antes.
- `agregar_cuenta_con_uso` crea la cuenta y su uso en una transacción: caja (con quién la usa), banco, deuda, ingreso, gasto, o un bien que se deprecia (su cuenta, su depreciación acumulada, su gasto y su categoría). Terrenos, obras en curso, materiales y `124` solo enlazan a su ficha.
- Si ya había una sola caja de ese tipo y moneda, quienes cobraban en ella sin asignación la conservan asignada; el delegado, solo con su cobro encendido (hojas, solo en bolivianos; o ahorro).
- Al crear una caja se avisa que falta elegir a qué banco pasa su dinero (Configuración, Traspasos).
- La función toma el candado del cierre del día antes que el del plan: al revés se interbloqueaba con un precierre (caso h de `concurrencia_cierre.sh`).
- Con otro plan programado se avisa en todos los usos; ingreso y gasto los rechaza la base si ese plan no tiene la cuenta.
- El precio lo pone solo Contabilidad: desde Administración el ingreso con precio se crea sin él y no se ofrece.
- Un gasto puede quedar «Sin fondo fijo»: en Egresos el fondo no se elige (contadora, 24-dic).
- En dólares solo hay caja, banco o «Solo contabilidad».
- Comprobado en local: base desde cero, 9.085 pruebas pgTAP, `concurrencia_cierre.sh` (y `concurrencia_cajas.sh` antes de la revisión), 551 de Node, build, y en navegador (1280 y 390 px) cada uso; se cobró en una caja nueva en Bs y otra en dólares y se pagó un gasto.

## Cómo quedó la parte 4 (26-dic)

Migración `20270207700000`, prueba 208. Con las correcciones de la primera revisión (es dinero).

- **Varias cajas por persona** del mismo tipo y moneda, con una habitual (`app.caja_usuario.habitual`). Las asignaciones que ya existían quedan como habituales. En Configuración, Cajas: agregar, «Hacer habitual» y «Quitar» de a una (`cambiar_caja_asignada`, CON y ADM). Al quitar la habitual, el aviso dice cuál quedó.
- **En el cobro:** con una sola caja es el texto «Entra a: …»; con varias, un selector que arranca en la habitual. La lista sale de `cajas_cobro` y llega junto con los datos de cada pantalla, sin llamadas aparte; no muestra cajas cuya cuenta no está activa en el plan vigente. Si una relectura falla se conserva la última lista y la elección; con un envío sin respuesta se ve la caja que se envió.
- **La base comprueba en un solo punto** (`app.caja_de`, con candado) que la caja elegida sea del tipo y la moneda del cobro, esté asignada a quien cobra (con talonario, a quien cobró el papel) y activa. Sin caja elegida usa la habitual. A un papel del talonario no se le exige que la caja siga activa (puede ser de antes de un cambio de plan); si su asiento no sale, queda en pendientes de contabilizar con el motivo.
- **Funciones que cobran o devuelven con caja elegible:** `cobrar_hojas` (y la caja del ahorro), `nivelar_hojas`, `cobrar_frecuencias`, `cobrar_frecuencia_anual`, `registrar_ingreso`, `registrar_ahorro`, `registrar_devolucion_ahorro`, `vender`, `comprar_articulos`, `registrar_contingencia`. La apertura de inventario usa la habitual.
- **Reintento:** con otra caja se rechaza como clave usada con otros datos. Sin caja devuelve el recibo original, **salvo en `vender` y `comprar_articulos`**: comparan los datos completos y el reintento tiene que llevar la misma caja. Anular o corregir vuelve a la caja del cobro.
- **Arqueo, cierre y «falta contar»** miran todas las cajas de la persona.
- **Para confirmar:** las deudas (`cobrar_pagar_obligacion`, `crear_obligacion_efectivo`), los egresos, los traspasos y el banco siguen como antes: eligen la caja entre todas las que permite la pantalla, no solo entre las asignadas.
- **Publicar:** la migración va antes que la web. La web anterior sigue cobrando en la habitual; su «Asignar caja» sigue reemplazando las de ese tipo y moneda.
- Comprobado en local tras las correcciones de la primera revisión (27-dic): 8.543 pruebas pgTAP, 518 de Node, `concurrencia_cajas.sh` (casos t, u y v; los demás guiones se corrieron antes de las correcciones), la migración sobre 8 asignaciones previas, y en navegador a 1280 y 390 px con una y dos cajas: hojas, nivelación, otros ingresos, venta, compra, ahorro, devolución y talonario en la caja no habitual; vuelta a la habitual después de cobrar; lectura de cajas fallida y cobro sin respuesta. Llamadas al servidor antes y después: Cobrar 4 y 2 por vehículo; Ingresos, Ahorros y Vender 3 y 1; Comprar y Devolución 1 y 0.

## Lo que pide y lo que hay

| Pide el CEO | Hoy | Falta |
|---|---|---|
| Botón «Plan de cuentas», como Kardex | Está dentro de Configuración, solo para CON y ADM | Entrada propia en el menú |
| El plan actual y, aparte, agregar un plan | Todo en una pantalla | Dos vistas |
| Ver cuentas y subcuentas por familia y grupo | Se pliega por grupo de dos cifras; dentro es una lista corrida, sin nombre de nivel ni saldo | Árbol de cinco niveles, con nombre, y las personas dentro |
| Contraseña para cambiar | Solo el rol, y motivo al apagar | Pedirla y exigirla en la base |
| Crear el plan a mano | Un plan nuevo solo se llena con un archivo; a mano, solo en el plan vigente | Alta a mano en el borrador |
| Una caja nueva en Bs o dólares sale en cobro | Tres pasos en dos pantallas: cuenta, caja y asignación. Quien cobra no ve en qué caja entra ni puede elegir | Un solo paso, y la caja visible en el cobro |
| Lo mismo para todo lo automático | La cuenta y su uso (concepto, banco, deuda) se crean por separado | Preguntar el uso al crear la subcuenta |
| El socio sale en el plan con su código | El código existe (`2140101-0007`) y sale en Diario y Mayor, solo con movimiento | Mostrarlo en el plan desde que se crea |

## Partes

Cada una es un PR con su migración y se puede usar sola.

### 1. Módulo y árbol (solo lectura)

- Menú «Plan de cuentas» (`/plan`) para ADM, CON, VEN y FIS. Cambiar sigue siendo de CON y ADM. La ruta vieja redirige.
- Dos vistas: «Plan actual» y «Agregar un plan».
- Niveles: Clase (1 cifra), Grupo (2), Subgrupo (3), Cuenta (5), Subcuenta (7) y Persona. Contraer y expandir como en Sumas y Saldos (`arbol.tsx`), buscar por código, nombre o persona, ver apagadas, papel y Excel. Códigos con puntos, como los escribe el CEO; se guardan sin puntos.
- Cada subcuenta dice dónde se usa (`app.cuenta_usos`) y su saldo.
- **Personas:** se abren al pedirlas, por páginas. En ahorro (`2140101`) y cuentas por cobrar de socios (`1120101`) salen todos los socios, aunque tengan cero. En las demás cuentas con persona, quien tenga movimiento. La ficha del socio muestra sus códigos.
- No se crea una cuenta de siete cifras por socio: cada cuenta admite 99 y hay 770 socios. La persona es un nivel más, `cuenta-número`, con el número fijo que ya tiene.

### 2. Contraseña y plan a mano

- «Cambiar el plan» pide la contraseña **de quien está usando el sistema** y abre los cambios (10 minutos; sin límite desde el 28-dic). Se comprueba como en «Cambiar clave», con el mismo tope de intentos.
- La base exige ese permiso en agregar, renombrar, encender, apagar, importar, activar y volver a borrador. Solo el servidor puede darlo, después de comprobar la contraseña. Queda en la bitácora. Sin plan activo no se exige: la carga inicial sigue igual.
- «Agregar un plan»: empezar vacío o como copia del actual, y llenarlo a mano con el mismo árbol. El archivo CSV queda como opción secundaria.
- Un plan nuevo no toca el actual hasta activarlo, el primer día de un mes. Si hay saldos, usa el pase que ya existe ([`plan-cambio-plan.md`](plan-cambio-plan.md)).

### 3. Crear la subcuenta con su uso

Un solo formulario y una sola transacción: o se crea todo o nada. Según dónde se agrega:

| Dentro de | Pregunta | Dónde aparece |
|---|---|---|
| `11101` Caja | General o ahorro, y quién la usa | Cobro, arqueo, cierre, traspasos, reportes |
| `11103` Bancos | Banco, número, general o ahorros | Traspasos, pase automático, conciliación, egresos |
| `4` Ingresos | Precio o importe libre, fondo o reparto, quién cobra | Otros ingresos |
| `5` y `6` Costos y gastos | Fondo o «al registrar» | Egresos |
| Por cobrar y por pagar | Si se maneja como deuda | Cuentas |
| Materiales y activos fijos | Nada: enlace a su ficha, que pide precio, costo o vida útil | Materiales, Activos |

- Se puede contestar «Solo contabilidad»: la cuenta existe y no sale en ninguna pantalla.
- El sistema no supone el fondo, el precio ni quién cobra: sin ese dato no la ofrece para cobrar.
- Reutiliza `guardar_caja`, `asignar_caja`, `guardar_cuenta_bancaria`, `guardar_concepto`, `guardar_regla_simple` y `marcar_cuenta_deuda`.

### 4. La caja en el cobro

- Cada cobro muestra «Entra a: Caja general Auxiliar M/N».
- Una persona puede tener varias cajas del mismo tipo y moneda, una de ellas habitual. Con más de una, elige en el cobro.
- La caja elegida viaja con el cobro y la base comprueba que esté asignada a esa persona. Un reintento no cambia de caja.
- Las hojas de ruta, frecuencias y ahorro se cobran en Bs. Una caja en dólares sale en Otros ingresos y en deudas en dólares.

## Trampas

- Con el primer asiento, el código y la moneda de una cuenta quedan fijos. Se cambia el nombre, se apaga o se activa otro plan; nunca se borra.
- La parte 4 toca todos los cobros (`app.caja_de`) y va la última: pruebas de dos personas a la vez, reintento, arqueo, cierre y anulación.
- El programa `cargar-configuracion.mjs` cambia el plan: con plan activo tendrá que pasar también por la contraseña.
- El árbol con personas muestra nombres: no lo ven AUX ni SEC.
- El número de la persona no se cambia ni se reutiliza.

## Cómo se comprueba

1. Una caja nueva en Bs y otra en dólares, creadas desde el plan, reciben un cobro, se arquean y cuadran con el Mayor.
2. Una cuenta de ingreso y una de gasto nuevas se cobran y se pagan sin pasar por otra pantalla.
3. Un socio nuevo sale en el plan con su código antes de su primer movimiento, y es el mismo del Mayor.
4. Sin contraseña, o en otra sesión, la base rechaza cada cambio aunque se llame sin la pantalla.
5. Si falla un paso al crear la subcuenta, no queda nada a medias.
6. Un plan hecho a mano se activa y los libros del anterior no cambian.

## Por confirmar con el CEO

Se construye con lo propuesto si no dice otra cosa.

1. La contraseña es la de cada usuario. Una única para todos no dice quién hizo el cambio.
2. La auxiliar ve en qué caja cobra y solo elige entre las que se le asignaron.
