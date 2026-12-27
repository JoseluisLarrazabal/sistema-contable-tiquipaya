"use server";

import { crearAccion } from "@/lib/accion";
import { crearCliente } from "@/lib/supabase/server";
import { clasificar } from "@/lib/supabase/comun";
import { claveDeQuienEsta } from "@/lib/supabase/verificar-clave";
import { cambiarClavePropia, type Propia } from "@/lib/usuarios-nucleo";
import { claveNueva } from "@/lib/usuarios-entrada";

const accion = crearAccion("clave", "/cambiar-clave", "AUX", "SEC", "VEN", "FIS", "CON", "ADM");

// Cambia la contraseña de quien está conectado, con su propia sesión (nunca la clave de servicio). La actual se comprueba aquí en el servidor.
export const cambiarMiClave = accion(async (f, rpc) => {
  const e = claveNueva(f, "actual", "nueva", "repetida");
  const p: Propia = {
    verificar: (await claveDeQuienEsta()).verificar,
    async actualizar(nueva, actual) {
      const { error } = await (await crearCliente()).auth.updateUser({ password: nueva, current_password: actual });
      return clasificar(error);
    },
    async cerrarOtras() {
      await (await crearCliente()).auth.signOut({ scope: "others" });
    },
  };
  return { ok: await cambiarClavePropia(p, rpc, e) };
});
