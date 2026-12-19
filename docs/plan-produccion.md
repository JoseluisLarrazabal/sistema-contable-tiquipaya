# Plan: producción y respaldo (DEV-03, SEG-03)

| | |
|---|---|
| Fecha | 19-dic-2026 |
| Historias | DEV-03 (2 puntos), SEG-03 (3 puntos) |
| Decisión del CTO (19-dic) | Un solo proyecto de Supabase y uno de Vercel, ambos de producción y en plan gratuito. El staging es el stack local |
| Estado | Esperando las cuentas |

## Qué hace el CTO

| Qué | Detalle |
|---|---|
| Crear el proyecto de Supabase | Región São Paulo (`sa-east-1`). El plan gratuito admite 2 proyectos activos por cuenta, y la cuenta del CLI ya los tiene |
| Crear o elegir la cuenta de Vercel | Con el GitHub `JoseluisLarrazabal`, dueño del repositorio. La conexión actual de Claude usa otra cuenta, unida a otro GitHub |
| Cargar los secretos | Por su cuenta, en los paneles o con `gh secret set`. Nunca por el chat |
| Guardar la clave privada de los respaldos | Fuera de GitHub y de Supabase, en dos lugares. Sin ella los respaldos no se abren |

## Despliegue

1. `supabase link` y `supabase db push` desde main, con la base vacía. Nunca se corre `demo.sql` ni `seed.sql` en producción.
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
- tiempo de respuesta desde Cochabamba.

### Volver atrás

La app vuelve al despliegue anterior en Vercel. La base no retrocede: las migraciones solo avanzan y se corrige con otra migración. Por eso toda migración debe funcionar también con la versión anterior de la app.

## Respaldo

El plan gratuito de Supabase no hace copias. Esta es la única.

1. **Dónde.** Un repositorio privado aparte, `sistema-contable-respaldos`. El repositorio del código va a ser público y no puede guardar copias, ni cifradas.
2. **Cómo.** Un trabajo diario de GitHub Actions a las 02:00 de La Paz:
   - `pg_dump` por el pooler de sesión, porque la conexión directa del plan gratuito es solo IPv6;
   - incluye `app`, `public`, `auth` y el historial de migraciones;
   - restaura la copia en un Postgres 17 vacío y compara conteos, Debe = Haber y saldos por caja;
   - solo si cuadra, la cifra con `age` y la clave pública, y la sube.
3. **Retención.** Copias diarias por 90 días y la primera de cada mes por 5 años o más (DEC-11).
4. **Aviso.** Si falla, GitHub manda un correo al dueño del repositorio. Además, la pantalla de Configuración puede mostrar la fecha de la última copia buena. Eso queda para después del 28.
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
