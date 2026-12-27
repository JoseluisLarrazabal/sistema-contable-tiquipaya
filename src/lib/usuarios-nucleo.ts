import { Invalida } from "./usuarios-entrada.ts";

// Lógica de alta, restablecimiento y cambio de contraseña sin tocar red: Auth y la RPC llegan como parámetros (los pone la Server Action).
// Así las compensaciones se prueban con dobles. El módulo que guarda la clave de servicio es src/lib/supabase/admin.ts.
export type Rpc = (nombre: string, args: Record<string, unknown>) => Promise<unknown>;
// "rechazo" = Auth contestó con un 4xx (no se hizo); "incierto" = sin respuesta o 5xx (puede haberse hecho): no se debe afirmar ninguna de las dos cosas.
export type Resp = "ok" | "rechazo" | "incierto";
export type AuthAdmin = {
  crear(correo: string, clave: string): Promise<{ id: string } | { error: "existe" | "rechazo" | "incierto" }>;
  borrar(id: string): Promise<Resp>;
  cambiarClave(id: string, clave: string): Promise<Resp>;
};
export type Usuario = { user_id: string; correo: string; rol: string; activo: boolean; alta: string; desactivado_at: string | null; nombre: string | null; primer_apellido: string | null; segundo_apellido: string | null; celular: string | null; ci: string | null; firma: string | null };

export const SIN_CLAVE = "Crear usuarios y restablecer contraseñas no está habilitado: falta la clave de servicio (SUPABASE_SERVICE_ROLE_KEY) en el servidor. Avisa a soporte. Cambiar roles y desactivar usuarios sí funciona.";

// Si Auth crea la cuenta y asignar_rol falla, la cuenta queda sin rol y sin historial en la base: se borra. Si ni eso se logra, se avisa con el correo.
export async function crearUsuario(admin: AuthAdmin | null, rpc: Rpc, e: { correo: string; clave: string; rol: string }, registrar: (m: string) => void = console.error): Promise<string> {
  if (!admin) throw new Invalida(SIN_CLAVE);
  const r = await admin.crear(e.correo, e.clave);
  if ("error" in r) {
    if (r.error === "existe") throw new Invalida("Ya existe una cuenta con ese correo. Si es de alguien de aquí, búscalo en la lista; si no, usa otro correo. No se cambió nada. Si acabas de intentarlo y se cortó la conexión, avisa a soporte: puede haber quedado una cuenta sin rol.");
    if (r.error === "rechazo") throw new Invalida("El servicio de cuentas rechazó el correo o la contraseña. Revisa que el correo sea válido y la contraseña no sea muy simple.");
    throw new Invalida("No se pudo confirmar si se creó la cuenta (se cortó la conexión). Recarga la página: si el usuario aparece en la lista, ya está creado; si no, avisa a soporte antes de repetirlo, porque puede haber quedado una cuenta sin rol.");
  }
  try {
    await rpc("asignar_rol", { p_user_id: r.id, p_rol: e.rol });
  } catch (err) {
    if ((await admin.borrar(r.id)) === "ok") throw err;
    registrar(`[usuarios] cuenta ${r.id} creada sin rol y no se pudo borrar`);
    throw new Invalida(`No se pudo confirmar el alta de ${e.correo}. Recarga la página: si aparece en la lista, ya está creado; si no aparece, avisa a soporte, porque la cuenta quedó sin rol.`);
  }
  return `Usuario ${e.correo} creado como ${e.rol}. Entrégale la contraseña temporal en persona y pídele que la cambie al entrar (en «Cambiar mi contraseña»).`;
}

// La pertenencia a la organización se comprueba con listar_usuarios (ADM, solo su org) antes de tocar Auth. La constancia en la bitácora va primero:
// si Auth rechaza se registra el intento fallido, y una contraseña cambiada nunca queda sin registro. Con la respuesta perdida no se afirma nada.
export async function restablecerClave(admin: AuthAdmin | null, rpc: Rpc, e: { userId: string; clave: string }): Promise<string> {
  if (!admin) throw new Invalida(SIN_CLAVE);
  const lista = (await rpc("listar_usuarios", {})) as Usuario[];
  const u = lista.find((x) => x.user_id === e.userId && x.activo);
  if (!u) throw new Invalida("Ese usuario no está activo en esta organización.");
  await rpc("registrar_clave_usuario", { p_user_id: e.userId, p_exito: true });
  const r = await admin.cambiarClave(e.userId, e.clave);
  if (r === "rechazo") {
    await rpc("registrar_clave_usuario", { p_user_id: e.userId, p_exito: false }).catch(() => {});
    throw new Invalida("El servicio de cuentas rechazó la contraseña (¿muy simple?). No se cambió nada; prueba con otra.");
  }
  if (r === "incierto") throw new Invalida("No se pudo confirmar si la contraseña cambió (se cortó la conexión). Vuelve a restablecerla para estar seguro.");
  return `Contraseña de ${u.correo} restablecida. Entrégasela en persona y pídele que la cambie al entrar.`;
}

// Cambio de la propia contraseña, con la sesión del usuario (nunca la clave de servicio). La actual se verifica en el servidor con un cliente aparte,
// y recién entonces se actualiza. Las otras sesiones se cierran al final. Constancia en la bitácora antes de cambiar, sin la contraseña.
export type Propia = {
  verificar(actual: string): Promise<Resp>; // ok = la contraseña actual es correcta; rechazo = incorrecta
  actualizar(nueva: string, actual: string): Promise<Resp>;
  cerrarOtras(): Promise<void>;
};
// Primero se reserva el intento (queda en la bitácora y cuenta para el tope por hora, de forma atómica en la base). Si eso falla, no se comprueba
// nada: ni se revela si la contraseña era correcta ni se deja adivinar sin rastro. Mismo tope para cambiar la clave y para abrir el plan.
async function comprobarClave(verificar: Propia["verificar"], rpc: Rpc, clave: string, cual = "la contraseña"): Promise<void> {
  await rpc("reservar_intento_clave", {});
  const v = await verificar(clave);
  if (v === "rechazo") throw new Invalida(`${cual[0].toUpperCase()}${cual.slice(1)} no es correcta.`, "clave");
  if (v === "incierto") throw new Invalida(`No se pudo comprobar ${cual} (se cortó la conexión). Intenta de nuevo.`);
}
// «Cambiar el plan»: el permiso se otorga SOLO después de comprobar la contraseña. `otorgar` usa la clave de servicio.
export async function abrirPlanConClave(verificar: Propia["verificar"], rpc: Rpc, otorgar: () => Promise<boolean>, clave: string): Promise<void> {
  await comprobarClave(verificar, rpc, clave);
  if (!(await otorgar())) throw new Invalida("No se pudieron abrir los cambios. Intenta de nuevo.");
}
export async function cambiarClavePropia(p: Propia, rpc: Rpc, e: { actual: string; nueva: string }): Promise<string> {
  await comprobarClave(p.verificar, rpc, e.actual, "la contraseña actual");
  await rpc("registrar_cambio_clave", { p_exito: true });
  const r = await p.actualizar(e.nueva, e.actual);
  if (r === "rechazo") {
    await rpc("registrar_cambio_clave", { p_exito: false }).catch(() => {});
    throw new Invalida("El servicio de cuentas rechazó la contraseña nueva (¿muy simple, o igual a la actual?). No se cambió nada.");
  }
  if (r === "incierto") throw new Invalida("No se pudo confirmar si la contraseña cambió (se cortó la conexión). Prueba a entrar con la nueva; si no funciona, usa la actual y repite el cambio.");
  await p.cerrarOtras().catch(() => {}); // la contraseña ya cambió: que falle el cierre de otras sesiones no debe mostrarse como fallo
  return "Contraseña cambiada. Las demás sesiones abiertas con esta cuenta se cerraron.";
}
