# Respaldo externo y restauración (SEG-03)

## Qué se respalda
Todos los días, a las 03:17 (hora de La Paz), un workflow del repo `sistema-contable-tiquipaya-respaldos` copia la base de producción. Guarda:
- Los datos del esquema `app` (todo el negocio).
- `auth.users` y `auth.identities`, y el resto de datos de `auth`. Los accesos sobreviven.
- La lista de versiones de migraciones aplicadas y, aparte, el historial completo `migraciones.sql` (`supabase_migrations.schema_migrations`, con su DDL y sus filas; la columna `statements` trae el SQL de cada migración).
- El esquema (`app` y `public`) y los roles, solo como referencia. El esquema real se reconstruye con las migraciones.

**TLS.** El workflow define `PGSSLMODE=require`, pero eso solo cubre a `psql`: la CLI 3.5.0 genera un script de `pg_dump` que exporta solo `PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD` y `PGDATABASE` (comprobado con `db dump --dry-run` en local), así que ni esa variable ni `?sslmode=require` llegan al volcado. Lo que obliga TLS en el volcado es activar «Enforce SSL» en Supabase (Database → Settings → SSL Configuration). Es un requisito de configuración. El respaldo falla, y GitHub avisa, si el volcado sale casi vacío o si las migraciones cambiaron mientras se volcaba.

No se respalda Storage ni las variables de Vercel. Hoy el sistema no usa Storage.

## Quién puede tocar la base por fuera del sistema
El libro y la bitácora no se cambian desde el sistema con ningún rol. Quien entra a la base como dueño (`postgres`) sí puede quitar esa protección. Revisado el 24-dic-2026 en producción:

| Puerta | Quién la tiene | Qué permite |
|---|---|---|
| Panel de Supabase del proyecto | Los miembros de la organización en Supabase. **La lista la ve el CTO, no está revisada aquí** | Todo |
| Contraseña de la base | `.env.produccion`, en la computadora del CTO. La usa quien trabaje en esa cuenta, incluido Claude cuando aplica migraciones con permiso del CTO | Todo |
| Repositorio de respaldos en GitHub | La misma contraseña, como secreto. La alcanza quien pueda cambiar sus workflows | Todo |
| Llave de servicio | Variable del servidor en Vercel (la ve quien administre el proyecto) y `.env.produccion` | Crear usuarios y cambiar claves, y con eso entrar como otra persona. No toca las tablas del sistema: `service_role` no tiene permisos sobre `app` |
| Consultas de Claude | Servidor `supabase-smtt` | Solo leer |

No hay otros usuarios de base creados por el equipo: los demás son los de Supabase.

**Cómo se detecta un cambio hecho por fuera:** cada respaldo diario lleva la bitácora y el libro completos, cifrados y en dos lugares. Se restaura el de la fecha en duda y se compara. Límites: lo que se crea y se altera entre dos respaldos no queda en ninguna copia, y pasados unos 90 días solo queda la primera copia de cada mes. No se agregó una cadena de sellos dentro de la base: quien puede quitar la protección también puede volver a calcular los sellos.

**Regla:** dar acceso al panel de Supabase, a Vercel, al repositorio de respaldos o a la computadora del CTO equivale a dar la llave del libro. Solo lo da el CTO, con constancia en `docs/handoff.md`.

## Adónde va
Todo se cifra con `age` en la máquina temporal de GitHub Actions, antes de subirse. Lo que se guarda nunca queda en claro.
**Cloudflare R2**, que es privado: una copia en `diario/respaldo-AAAA-MM-DD-HHMM.tar.age` y, si en `mensual/` todavía no hay ninguna de ese mes, otra en `mensual/`.

## Retención

**Tamaño desde el 2-ene-2027:** con el historial del sistema anterior, cada copia pasó de 13 a 145 MB, porque no va comprimida (comprimida serían unos 15). El respaldo completo del 2-ene tardó 10 minutos desde una conexión doméstica; el workflow se corta a los 20. Con 90 copias diarias son unos 13 GB en R2. Pendiente de decisión del CTO: comprimir antes de cifrar, que cambia `respaldar.sh`, su copia en el repo de respaldos y `restaurar-respaldo.sh`, que debe seguir abriendo las copias viejas.
- Mínimo 5 años (DEC-11).
- GitHub: desde el 28-dic-2026 no guarda copias, porque el repo es público. Quedan cinco releases del 20 al 23-dic.
- R2: una regla de ciclo de vida del bucket borra `diario/` a los **90 días**. `mensual/` no se borra y se recomienda un bucket lock en `mensual/`. El workflow nunca borra en R2.

## Gestiones anteriores
Cerrar una gestión no la saca del sistema: sus asientos, recibos, kardex y estados emitidos se siguen consultando por fecha o por año, y la base rechaza borrarlos. No hay ninguna función que archive o retire años (SEG-04). Si algún día hiciera falta retirar uno, primero se restaura su respaldo en otra base y se comprueba; sin esa copia verificada no se retira nada.

## La llave
- La llave pública (`AGE_RECIPIENT`) está en el repo de respaldos. Solo cifra.
- La llave privada la tiene el CTO. No está en GitHub, ni en R2, ni en este repo.
- **Si se pierde la llave privada, todos los respaldos quedan irrecuperables.** No hay forma de abrirlos.
- Guárdela en al menos dos lugares distintos y seguros (por ejemplo, un gestor de claves y una copia impresa en custodia). Anote quién más puede acceder.
- Si se sospecha que la llave se filtró: genere un par nuevo, cambie `AGE_RECIPIENT` y vuelva a cifrar lo que importe.

## Restaurar tras un desastre
Necesita: la llave privada, el respaldo `.tar.age` elegido, y este repo. Los datos de conexión y los ajustes de un proyecto nuevo están en [`plan-produccion.md`](plan-produccion.md) (secciones de conexión y de respaldo); aquí no se repiten.

1. **Elegir el respaldo.** Normalmente el más reciente. Si el problema es corrupción de datos, el último **anterior al incidente**, no el más reciente. Bájelo de R2 (`aws s3 cp s3://BUCKET/diario/respaldo-AAAA-MM-DD-HHMM.tar.age . --endpoint-url ENDPOINT`).
2. **Crear un proyecto Supabase nuevo** (misma región; Postgres 17) y anotar la cadena del pooler de sesión (puerto 5432). Ciérrele el registro público, active «Require current password» y exponga solo `public`, como indica `plan-produccion.md`. Active también «Enforce SSL» (Database → Settings → SSL Configuration): es lo que obliga TLS en los respaldos.
3. **Aplicar las migraciones.** Nada de `supabase link`: `supabase db push --db-url "$DB_URL"` con la cadena de conexión y la clave en `PGPASSWORD`, no en el comando (ver «Migrar producción» en `handoff.md`). No cargue `seed.sql` ni `demo.sql`. El destino debe quedar con exactamente las migraciones del respaldo: si `main` tiene migraciones posteriores al respaldo, haga checkout del commit cuyas migraciones coincidan con las del respaldo, restaure, y después aplique las demás.
4. **Restaurar los datos:**
   ```bash
   scripts/restaurar-respaldo.sh respaldo-AAAA-MM-DD-HHMM.tar.age ~/ruta/llave-age.txt "$DB_URL"
   ```
   El script descifra a un directorio temporal y lo borra al salir. Exige que el destino tenga exactamente las mismas migraciones que el respaldo. Se niega si `app.org` o `app.operacion` ya tienen filas. `--forzar` vacía `app` y todas las tablas de `auth` salvo `schema_migrations`, muestra `usuario@host` y las filas que borrará y pide escribir `usuario@host` (`CONFIRMAR=<usuario@host>` sin terminal). El host solo no basta: el pooler de sesión de Supabase tiene el mismo host para todos los proyectos de la región y el proyecto lo distingue el usuario (`postgres.<ref>`). El usuario puede ir codificado en la URL; si la URL no trae usuario, aborta. Nunca imprime la clave. Todo entra en una sola transacción. Al final imprime las filas por tabla: revíselas.
5. **Revisar.** Entre con un usuario real. Mire la caja del día y un asiento. **Revise los accesos:** la restauración revive a los usuarios que se dieron de baja después del respaldo; vuelva a darlos de baja. **Cierre las sesiones y restablezca contraseñas:** también revive contraseñas viejas y sesiones ya cerradas. Con `psql "$DB_URL"`:
   ```sql
   delete from auth.sessions;       -- en cascada borra sus refresh_tokens y mfa_amr_claims
   delete from auth.refresh_tokens; -- los que no tengan sesión
   ```
   Luego restablezca las contraseñas que se cambiaron después del respaldo (el simulacro prueba que `postgres` puede hacer este borrado).
6. **Vercel.** En el proyecto, cambie las variables de entorno al proyecto nuevo (URL de Supabase, llave anon y llave de servicio, y las demás que haya) y vuelva a desplegar. Revise también la URL de redirección de Auth en Supabase.
7. **Respaldos.** En el repo de respaldos, cambie el secreto `SUPABASE_DB_URL` a la base nueva.
8. **Dejar constancia** en `docs/handoff.md`: fecha, qué respaldo se usó, cuántos datos se perdieron (desde el respaldo hasta la caída).

Se pierde, como máximo, lo hecho desde el último respaldo (hasta 24 horas).

**Si se perdió el repo de código.** El respaldo trae `migraciones.sql`: crea `supabase_migrations.schema_migrations` y trae sus filas, con el SQL de cada migración en la columna `statements`. Se carga tal cual en una base vacía de pruebas (el simulacro lo prueba). Extraiga de ahí las migraciones a archivos, en orden de `version`, y aplíquelas a la base nueva antes de restaurar. El restaurador no aplica este archivo: solo compara versiones.
```bash
age -d -i ~/ruta/llave-age.txt respaldo-AAAA-MM-DD-HHMM.tar.age | tar -xOf - migraciones.sql >migraciones.sql
createdb mig_vacia    # o la base vacía de pruebas que tenga; BASE_VACIA es su cadena de conexión
psql "$BASE_VACIA" -v ON_ERROR_STOP=1 -q -f migraciones.sql
mkdir -p supabase/migrations
psql "$BASE_VACIA" -Atq -F' ' -c "select version, name from supabase_migrations.schema_migrations order by 1" | while read -r v n; do
  psql "$BASE_VACIA" -Atq -c "select string_agg(s || ';', E'\n' order by i) from supabase_migrations.schema_migrations, unnest(statements) with ordinality u(s, i) where version = '$v'" >"supabase/migrations/${v}_${n}.sql"
done
```

## Simulacro de restauración
Es la prueba de que los respaldos sirven. Se corre **a mano, cada mes y antes de salir a producción**. No está en CI.

```bash
bash supabase/tests/restauracion.sh
```
Necesita docker, `age`, `psql` y `pnpm install`. Levanta dos pilas locales (`sc-respaldo-a` y `sc-respaldo-b`, puertos 600xx y 601xx) de a una, con una llave age desechable:
1. A: migraciones y datos de demostración. Se respalda con el mismo `respaldar.sh` del workflow.
2. B: solo migraciones. Se restaura con `restaurar-respaldo.sh`.
3. Hay un inicio de sesión en A antes del respaldo y otro en B antes del segundo `--forzar`, para probar que `--forzar` vacía también `auth` (registro de auditoría de auth incluido).
4. Carga `migraciones.sql` del respaldo en una base vacía de B (`create database`, luego borrada) y comprueba que las versiones coinciden y que `statements` no está vacío.
5. `--forzar` se niega con solo el host o con el mismo host y otro usuario, y aborta si la URL no trae usuario; después se prueba con el usuario codificado. Se prueba también que `postgres` borre `auth.sessions` y `auth.refresh_tokens`.
6. Compara A y B: filas y huella del contenido de cada tabla de `app` y de `auth.users`/`identities`, debe = haber por asiento, saldos de caja y movimientos de caja, un segundo `--forzar`, y el inicio de sesión de un usuario en B.

Sale con código distinto de 0 si algo no coincide. Al terminar apaga las pilas y borra las llaves y los archivos descifrados. Si usted cambia `scripts/respaldar.sh`, copie el cambio al repo de respaldos (son copias idénticas).

Además, **ahora y en cada simulacro mensual**, pruebe la llave real: descargue un respaldo real, descífrelo con la llave verdadera y, de preferencia, restáurelo en un proyecto Supabase de prueba. El simulacro local solo prueba con datos ficticios y una llave desechable.

## Decisión registrada: no se restaura antes de subir
`plan-produccion.md` pedía restaurar y comparar el volcado antes de cada subida. No se hace: exigiría poner la llave privada en GitHub. Lo reemplazan las validaciones del volcado (tamaño, filas clave, función pública conocida, `migraciones.sql` con filas, migraciones sin cambios durante el volcado) y el simulacro mensual.

## Costos
- GitHub Actions: sin costo, porque el repo de respaldos es público desde el 28-dic-2026.
- R2: el plan gratuito incluye 10 GB al mes. Para este tamaño no debería costar nada.

## Riesgos y lo que no cubre
- **GitHub pausa los horarios de un repo público tras 60 días sin actividad.** Avisa por correo; se reactiva con `gh workflow enable respaldo.yml`. Una vez al mes, revise que haya una copia reciente en R2.
- R2 es la única copia automática. En el equipo del CTO quedan las que se hacen a mano antes de cada cambio en producción (`~/respaldos-smtt`).
- Un respaldo diario puede perder hasta 24 horas de datos.
- Un respaldo que nunca se restauró no es un respaldo: haga el simulacro.

## Registro de pruebas
| Fecha | Qué | Resultado |
|---|---|---|
| 20-dic-2026 | Respaldo real `respaldo-2026-12-20-2300`, bajado de GitHub, descifrado con la llave verdadera y restaurado en una pila local con las 27 migraciones | Correcto. 1 usuario, 1 sindicato, 27 migraciones, 111 triggers de auditoría activos |
| 20-dic-2026 | «Enforce SSL» en producción (lo activó el CTO) | Una conexión sin TLS se rechaza (`ESSLREQUIRED`); con TLS entra |

El CTO confirmó el 20-dic que guardó la llave privada en varios lugares. La copia de su máquina se conserva a propósito.
