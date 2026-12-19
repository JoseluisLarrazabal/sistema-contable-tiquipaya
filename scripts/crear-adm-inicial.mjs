// Arranque de una base vacía: crea la organización (si no hay ninguna) y el primer administrador. Se niega si ya hay un ADM.
// Todo entra por variables de entorno, nunca por argumentos (quedarían en el historial y en `ps`), y no se imprime ninguna:
//   SUPABASE_SERVICE_ROLE_KEY, NEXT_PUBLIC_SUPABASE_URL  la clave y la URL del proyecto
//   ADM_CORREO, ADM_CLAVE                                el primer administrador (clave de al menos 10 caracteres; cámbiala después con «Restablecer»)
//   ORG_NOMBRE                                           solo si todavía no existe la organización
// Uso:  node --env-file=.env.local scripts/crear-adm-inicial.mjs     (o con las variables exportadas en el shell)
import { createClient } from "@supabase/supabase-js";

const salir = (m) => { console.error(m); process.exit(1); };
const { SUPABASE_SERVICE_ROLE_KEY: clave, NEXT_PUBLIC_SUPABASE_URL: url, ADM_CORREO: correo, ADM_CLAVE: pass, ORG_NOMBRE: org } = process.env;

if (!clave || !url) salir("Faltan SUPABASE_SERVICE_ROLE_KEY o NEXT_PUBLIC_SUPABASE_URL en el entorno.");
if (!/^https?:\/\//.test(url)) salir("NEXT_PUBLIC_SUPABASE_URL debe empezar con http:// o https://.");
if (!correo || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(correo) || correo.length > 254) salir("ADM_CORREO falta o no tiene la forma nombre@dominio.com.");
if (!pass || pass.length < 10 || new TextEncoder().encode(pass).length > 72) salir("ADM_CLAVE falta o no tiene entre 10 y 72 caracteres.");

const sb = createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false } });

// Sin catch genérico que imprima el error completo: el cliente podría incluir la URL o cabeceras. Solo el código y el mensaje.
const { data, error } = await sb.auth.admin.createUser({ email: correo.toLowerCase(), password: pass, email_confirm: true });
if (error || !data.user) salir(error?.code === "email_exists" ? "Ya existe una cuenta con ese correo. No se cambió nada." : `No se pudo crear la cuenta (${error?.code ?? error?.status ?? "sin código"}).`);

const { error: e2 } = await sb.rpc("crear_adm_inicial", { p_nombre: org ?? null, p_user_id: data.user.id });
if (e2 && !e2.code) {
  // Sin código de Postgres no hubo respuesta de la base (red, plazo): puede que el ADM sí se haya creado. Borrar la cuenta lo dejaría roto.
  salir(`No se pudo confirmar el resultado (${e2.message}). La cuenta ${correo} NO se borró. Prueba primero entrar en /entrar con ese correo: si entras, ya es el administrador; si no, vuelve a correr el script (te dirá que el correo ya existe) y pide ayuda a soporte.`);
}
if (e2) {
  // La base se negó (ya hay un ADM, falta el nombre de la organización…): la cuenta recién creada no sirve de nada y se borra.
  const { error: e3 } = await sb.auth.admin.deleteUser(data.user.id);
  salir(`${e2.message}.${e3 ? ` Además no se pudo borrar la cuenta ${correo} recién creada: bórrala a mano.` : " La cuenta creada se borró."}`);
}
console.log(`Listo: ${correo.toLowerCase()} es el primer administrador. Entra en /entrar y crea a los demás en Configuración → Usuarios.`);
