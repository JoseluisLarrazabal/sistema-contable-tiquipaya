import { Suspense } from "react";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { exigirRol } from "@/lib/sesion";
import { CLAVE_MIN } from "@/lib/usuarios-entrada";
import { cambiarMiClave } from "./acciones";

export const metadata = { title: "Cambiar mi contraseña" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Cuerpo />
    </Suspense>
  );
}

async function Cuerpo() {
  await exigirRol("AUX", "SEC", "VEN", "FIS", "CON", "ADM");
  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Cambiar mi contraseña</h1>
      <p className="hint">Si te entregaron una contraseña temporal, cámbiala aquí. Al guardar se cierran las demás sesiones abiertas con tu cuenta (otros equipos); esta sigue abierta.</p>
      <div className="caja">
        <FormAccion accion={cambiarMiClave} boton="Cambiar contraseña">
          <Campo id="clave-actual" name="actual" type="password" etiqueta="Contraseña actual" required autoComplete="current-password" maxLength={200} />
          <Campo id="clave-nueva" name="nueva" type="password" etiqueta="Contraseña nueva" required minLength={CLAVE_MIN} maxLength={72} autoComplete="new-password"
            ayuda={`Al menos ${CLAVE_MIN} caracteres.`} />
          <Campo id="clave-repetida" name="repetida" type="password" etiqueta="Repite la contraseña nueva" required minLength={CLAVE_MIN} maxLength={72} autoComplete="new-password" />
        </FormAccion>
      </div>
    </section>
  );
}
