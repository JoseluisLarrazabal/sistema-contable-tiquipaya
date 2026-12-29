import { Suspense } from "react";
import Link from "next/link";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { leerCajas } from "@/lib/cajas-cobro";
import { crearCliente } from "@/lib/supabase/server";
import { guardarCampana } from "./acciones";
import { Devoluciones, type Datos } from "./devoluciones";

export const metadata = { title: "Devolución de ahorros" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Pantalla />
    </Suspense>
  );
}

async function Pantalla() {
  const ctx = await exigirRol("SEC", ...LECTURA);
  const supabase = await crearCliente();
  const [{ data, error }, cajas] = await Promise.all([supabase.rpc("devolucion_ahorros"), leerCajas(supabase)]);
  if (error) console.error(`devolucion_ahorros: ${error.code} ${error.message}`);
  // La pantalla se monta aunque la lectura falle: así no se pierde la clave de una devolución sin respuesta.
  const datos = error ? null : (data as Datos);
  const c = datos?.campana;
  return (
    <section className="view soc" aria-labelledby="titulo">
      <div className="sec-head"><h1 id="titulo" className="h1-soc">Devolución de ahorros</h1>
        <span className="frm-pie">
          <Link href="/ahorros/habitual" className="enlace">Ahorro habitual</Link>
          {escribe(ctx.rol) && <Link href="/ahorros/consulta" className="enlace">Saldos por socio y cobertura</Link>}
        </span>
      </div>
      <p className="hint">El ahorro no se registra por separado: se cobra junto con la hoja de ruta, en Cobrar.</p>
      <Devoluciones usuario={ctx.userId} rol={ctx.rol} datos={datos} cajas={cajas} />
      {datos && escribe(ctx.rol) && (
        <details className="acc">
          <summary>Fechas de la campaña</summary>
          <p className="hint">Las que fija la dirigencia en su comunicado. Si cambian, guárdalas de nuevo: se mueve la campaña que está en curso o por empezar. Dura como mucho 60 días.</p>
          <FormAccion key={`${c?.desde}|${c?.hasta}|${c?.comunicado}`} accion={guardarCampana} boton="Guardar las fechas">
            <Campo id="ca-desde" name="desde" type="date" etiqueta="Primer día" required defaultValue={c?.desde} />
            <Campo id="ca-hasta" name="hasta" type="date" etiqueta="Último día" required defaultValue={c?.hasta} />
            <Campo id="ca-com" name="comunicado" etiqueta="Comunicado" required maxLength={200} defaultValue={c?.comunicado} ayuda="Número o fecha del comunicado. Sale en cada recibo." />
          </FormAccion>
        </details>
      )}
    </section>
  );
}
