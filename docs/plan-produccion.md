# Plan: producción y respaldo (DEV-03, SEG-03)

| | |
|---|---|
| Fecha | 19-dic-2026 |
| Historias | DEV-03 (2 puntos), SEG-03 (3 puntos) |
| Decisión del CTO (19-dic) | Un solo proyecto de Supabase y uno de Vercel, ambos de producción y en plan gratuito. El staging es el stack local |
| Estado | Cuentas creadas y enlazadas (19 y 20-dic). Base vacía, sin despliegue. Falta lo de «Qué hace el CTO» |

## Qué hay creado

| Qué | Detalle |
|---|---|
| Supabase | Proyecto `kdumwbowlnxkranahdtq`, organización quivo, São Paulo (`sa-east-1`), plan gratuito. Lo creó el CTO el 19-dic |
| Acceso de Claude a Supabase | Servidor MCP `supabase-smtt`, configurado solo para este repositorio y en modo de solo lectura. El MCP `supabase` global apunta a la base real de otro proyecto: aquí no se usa |
| Vercel | Proyecto `sistema-contable-tiquipaya`, unido a este repositorio. Rama de producción `main`, región `gru1`, vistas previas desactivadas. Lo creó la dirección técnica con permiso del CTO |
| Variables de Vercel | Cargadas el 19-dic por la integración de Supabase, solo en producción. La clave de servicio es «sensitive» y no se puede leer |

La integración cargó también la contraseña y las cadenas de conexión de Postgres, que la app no usa. Conviene quitarlas cuando el sistema esté estable: quien controle el servidor de la app tendría acceso directo a la base.

### Comprobado el 20-dic en el proyecto de Supabase

- No hay tablas ni migraciones.
- **El registro público está abierto** (`disable_signup: false`). Hay que cerrarlo antes de aplicar las migraciones.
- Supabase creó `public.rls_auto_enable()`, que `anon` y `authenticated` pueden ejecutar (avisos 0028 y 0029). El stack local no la tiene. Es la función del event trigger `ensure_rls`, que activa RLS en las tablas nuevas de `public`; nuestras tablas van en `app`, así que no las toca. La migración `20261226200000_revocar_rls_auto_enable.sql` le quita el permiso de ejecución a `public`, `anon` y `authenticated`, si existe. El event trigger sigue corriendo igual.
- 20-dic: `.env.produccion` creado por el CTO (session pooler, sa-east-1). `db push --dry-run` conecta y aplicaría las 24 migraciones de main, sin seeds.

### Despliegue de la base, 20-dic

- El CTO cerró el registro público (`disable_signup: true`, comprobado en `/auth/v1/settings`) y activó «Require current password».
- `supabase db push` aplicó las 26 migraciones de main hasta `20261227100000_anulacion_arqueo.sql`, sin seeds ni datos de demo.
- Comprobado por SQL de solo lectura: 34 tablas en `app`, ninguna en `public`; `anon` no ejecuta ninguna función ni lee ninguna vista de `public`; `rls_auto_enable` solo la ejecuta `postgres`; 0 organizaciones.
- `get_advisors` de seguridad: sin el aviso 0028 (`anon`). Quedan 58 avisos 0029 por diseño (las RPC de `public` son SECURITY DEFINER para `authenticated` y cada una exige rol con `app.exigir_rol`) y 2 informativos 0008 (`app.gestion_hojas` y `app.impresion` tienen RLS sin políticas: solo se llega a ellas por funciones).
- Falta: el primer administrador con `scripts/crear-adm-inicial.mjs` (lo corre el CTO en su terminal, con la clave de servicio y la contraseña fuera del chat) y la lista posterior al despliegue con usuarios reales.
- Volver atrás: la base no retrocede; se corrige con otra migración.

## Qué hace el CTO

| Qué | Detalle |
|---|---|
| Cerrar el registro | Supabase, Authentication, Sign In / Providers: apagar «Allow new users to sign up». En el proveedor Email, activar «Require current password» |
| Dar la conexión para migrar | Archivo `.env.produccion` en la raíz del repositorio (ignorado por git), con `SUPABASE_DB_URL` igual a la cadena «Session pooler» del botón Connect. Nunca por el chat |
| Guardar la clave privada de los respaldos | Fuera de GitHub y de Supabase, en dos lugares. Sin ella los respaldos no se abren |

## Despliegue

1. `supabase db push` desde main con la cadena de `.env.produccion`, primero con `--dry-run` y con la base vacía. `supabase link` no sirve: la cuenta del CLI no pertenece a la organización quivo. Nunca se corre `demo.sql` ni `seed.sql` en producción.
2. Auth: registro público cerrado, «Require current password» activo, largo mínimo igual al de `config.jsonc` y URL del sitio de Vercel.
3. API: solo el esquema `public`. `app` no se expone.
4. Vercel: región `gru1`. Variables solo en el entorno de producción. `SUPABASE_SERVICE_ROLE_KEY` como «sensitive» y nunca con prefijo `NEXT_PUBLIC_`.
5. **Vistas previas.** No hay base de staging, así que los despliegues de ramas quedan desactivados: una vista previa con las variables de producción escribiría datos reales.
6. `scripts/crear-adm-inicial.mjs` crea la organización y el primer administrador.

### Ensayo local antes de cada despliegue

Base vacía, todas las migraciones, pgTAP, concurrencia, build de producción y recorrido de cobro, egreso y arqueo. Antes de migrar una base con datos, se restaura el último respaldo en local y se migra primero esa copia.

### Lista después de cada despliegue

Lo que el stack local no puede probar:

- entrar con cada rol y cambiar la contraseña;
- `anon` no lee ninguna vista ni ejecuta ninguna RPC;
- la clave de servicio no está en los archivos que descarga el navegador;
- `get_advisors` de seguridad sin avisos nuevos;
- un fallo provocado aparece en Configuración, «Errores del sistema» (DEV-03);
- tiempo de respuesta desde Cochabamba.

### Volver atrás

La app vuelve al despliegue anterior en Vercel. La base no retrocede: las migraciones solo avanzan y se corrige con otra migración. Por eso toda migración debe funcionar también con la versión anterior de la app.

## Respaldo

El plan gratuito de Supabase no hace copias. Esta es la única.

1. **Dónde.** Un repositorio privado aparte, `sistema-contable-respaldos`. El repositorio del código va a ser público y no puede guardar copias, ni cifradas.
2. **Cómo.** Un trabajo diario de GitHub Actions a las 02:00 de La Paz:
   - `pg_dump` por el pooler de sesión, porque la conexión directa del plan gratuito es solo IPv6;
   - incluye `app`, `public`, `auth` y el historial de migraciones;
   - valida el volcado, la cifra con `age` y la clave pública, y la sube. Restaurar y comparar antes de cada subida **no se hace** (exigiría la llave privada en GitHub): ver [`respaldo.md`](respaldo.md).
3. **Retención.** Los 90 respaldos más recientes y la primera copia de cada mes por 5 años o más (DEC-11).
4. **Aviso.** Si falla, GitHub manda un correo al dueño del repositorio. Además, la pantalla de Configuración puede mostrar la fecha de la última copia buena. Eso también entra al 28 (CTO, 21-dic).
5. **A mano.** Un comando para copiar antes de cada migración.
6. **Secretos.** La cadena de conexión vive solo en los secretos de ese repositorio. La clave privada de `age` no está en ningún servidor.

### Qué cubre y qué no

Se puede perder como máximo un día de datos. Contra eso, la ventanilla conserva los recibos impresos y la contingencia en papel (CNT-01). Los archivos de Storage no se copian porque el sistema no guarda ninguno.

## Criterios de cierre

- Un respaldo real de producción se descifra y se restaura en local, y la app funciona sobre él.
- El trabajo diario corrió dos noches seguidas.
- Un fallo provocado llega por correo.
- El procedimiento de restauración está escrito y lo siguió una persona que no lo escribió.

## Riesgos

| Riesgo | Qué se hace |
|---|---|
| Vercel Hobby es para uso personal y no comercial | Advertido al CTO (DEC-15). Si lo exigen, se pasa a Pro o a otro alojamiento sin cambiar código |
| Supabase pausa tras una semana con poca actividad | La copia diaria genera actividad. No está verificado que baste |
| Un error de migración en producción | Ensayo sobre una copia restaurada y respaldo a mano justo antes |
