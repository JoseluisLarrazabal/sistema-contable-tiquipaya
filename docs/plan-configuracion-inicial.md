# Plan: configuración inicial del sistema vacío (CFG-01)

| | |
|---|---|
| Fecha | 18-dic-2026 |
| Historia | CFG-01 (+ SEG-01 usuarios). Dependencia mínima de RF-02.01 (entrega 02 de la contadora): sin maestros, usuarios y tarifas el sindicato no puede cobrar el 28-dic |
| Rama | `feat/cfg-01-configuracion` (worktree `.claude/worktrees/cfg`) |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## Objetivo

Una base recién creada llega a su primer recibo **solo desde la interfaz**: ADM y CON cargan lo que el sistema necesita, guiados por una lista de lo que falta. Los datos reales los carga el sindicato al recibir el sistema. Nosotros probamos con datos ficticios (0 km).

## Partes y PR

Tres PR chicos, en este orden:

- **CFG-01a: lista guiada y catálogos operativos** (este plan, primero)
  - `/configuracion`: lista de lo que falta. Cada ítem muestra su estado (hecho / falta / con advertencia) y lleva a su pantalla:
    - gestión contable abierta;
    - plan de cuentas activo;
    - series HR, AH, MV y EG con su número inicial confirmado;
    - cajas;
    - fondos;
    - líneas;
    - conceptos con regla y tarifa;
    - concepto con uso «hoja» y concepto con uso «ahorro»;
    - usuarios con rol.
  - El estado sale de una RPC de lectura nueva, `public.estado_configuracion()` (CON/ADM), que devuelve un ítem por requisito con `ok` y un detalle. Ninguna regla se calcula en TypeScript.
  - Pantallas, solo sobre RPC que ya existen:
    - gestión (`abrir_gestion`);
    - series (`configurar_serie`): el número inicial se escribe dos veces y se confirma; no se puede cambiar una serie ya usada, como ya exige la base;
    - cajas (`guardar_caja`);
    - fondos (`guardar_centro_costo`, `cerrar_centro_costo`);
    - líneas (`guardar_linea`).
  - Si falta una lectura, va como vista `security_invoker` o RPC de solo lectura en una migración nueva.
- **CFG-01b: conceptos, reglas y tarifas**
  - Formulario de concepto (`guardar_concepto`: naturaleza, serie, roles, importe libre, fondo por defecto).
  - Regla contable armada con filas (lado, cuenta o caja, importe, persona) que se convierten al JSON de `guardar_regla`. La UI no inventa la validación: la base la rechaza con su mensaje.
  - Tarifas por vigencia (`guardar_tarifa`) y uso hoja/ahorro (`fijar_uso_concepto`).
- **CFG-01c: usuarios (SEG-01) y plan de cuentas**
  - **Usuarios**, solo ADM:
    - Crear usuario con correo y contraseña temporal, y asignar rol (`asignar_rol`). Desactivar (`desactivar_usuario`) sin perder historial.
    - Crear el usuario en Auth exige la clave `service_role`. Va solo en un módulo `server-only`, usado por una única Server Action que primero llama a `exigirRol("ADM")`. La clave nunca llega al navegador ni a los logs.
    - En producción el CTO debe cargar `SUPABASE_SERVICE_ROLE_KEY` en el entorno del servidor: es una acción del CTO.
  - **Plan de cuentas:** importación desde CSV (Excel → «Guardar como CSV UTF-8») con `importar_plan_cuentas` en dos pasos (prevalidar y aplicar), y activación (`activar_plan`).
    - Se acepta CSV y no .xlsx para no sumar una dependencia de parseo de Excel antes del 28-dic. `shortcut:` .xlsx directo cuando la contadora lo pida.
    - Plantilla CSV de ejemplo con filas ficticias.
    - El **plan modelo de QUIVO** (DEC-01) se entrega como uno de estos CSV.

### Decisiones de CFG-01c (19-dic)

- Cada persona cambia su contraseña en `/cambiar-clave`, con su propia sesión y la contraseña actual. No se fuerza en el primer ingreso; el alta lo indica.
- Restablecer la contraseña de otra persona es solo de ADM y queda en la bitácora, sin la contraseña.
- Si Auth no responde, la pantalla dice que el resultado es incierto. No afirma que nada cambió.
- Antes de activar un plan se muestra lo que quedaría sin cuenta, y pide una segunda confirmación. «Volver a borrador» usa `desactivar_plan`.
- Una cuenta creada en Auth sin rol se resuelve con el procedimiento del README: no hay una salida segura desde la pantalla.

## Reglas comunes

- Todas las pantallas son CON/ADM, salvo usuarios, que es solo ADM. AUX va a `/cobrar`, igual que en `/socios`.
- Server Actions con `exigirRol`, validación de forma en `src/lib/*-entrada.ts` con test, errores con `src/lib/errores.ts` (`mensajeDeError`) y `FormAccion` de `/socios`. Si se reutiliza fuera de `/socios`, se mueve a `src/components`.
- Estilo de la propuesta A (tokens de `globals.css`). La entrada «Configuración» del menú lleva ruta.
- Ningún dato real: las plantillas y la demo son ficticias.

## Verificación

- Test de punta a punta en Chrome sin cabeza sobre una base **vacía** (`supabase db reset` sin demo), con un ADM inicial creado por el script de arranque:
  1. completar toda la lista desde la interfaz;
  2. entrar como AUX;
  3. cobrar una hoja e imprimir el recibo.
- Es el criterio de aceptación de CFG-01 y se arma al cerrar CFG-01c. CFG-01a prueba su parte.
- `pnpm typecheck`, `lint`, `test` y `build`; `supabase test db`, `db lint` e `issues`.
- Gates: los de un cambio sensible (configuración contable, usuarios y service role): `/code-review`, ponytail, seguridad, Opus y gate de UI.

## Trampas

- El usuario inicial (primer ADM) no se puede crear desde la interfaz. Lo crea un script de arranque documentado en el README.
- `configurar_serie` con un último número mal escrito deja la numeración corrida para siempre. Por eso se confirma dos veces y se muestra «el primer recibo será el N.º X».
- El plan activo no se puede cambiar con libro abierto sin CTB-07: la UI muestra el mensaje de la base.
