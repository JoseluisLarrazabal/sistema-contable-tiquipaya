import { Suspense } from "react";
import { redirect } from "next/navigation";
import { Icono } from "@/components/icono";
import { mensajeDeError } from "@/lib/errores";
import { rutaAsiento } from "@/lib/libros";
import { LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";

export const metadata = { title: "Recibos" };

export default function Page({ searchParams }: PageProps<"/recibos">) {
  return <Suspense fallback={null}><Buscar params={searchParams} /></Suspense>;
}

// Con un recibo encontrado se va directo a su asiento, que muestra la operación, quién la registró y si se anuló.
async function Buscar({ params }: { params: PageProps<"/recibos">["searchParams"] }) {
  await exigirRol(...LECTURA);
  const { n } = await params;
  const pedido = (Array.isArray(n) ? n[0] : n)?.trim().replace(/^(\S+) (\d+) \((\d{4})\)$/, "$1-$3-$2") ?? ""; // «HR 000123 (2026)», como sale en las listas
  let falla = "";
  if (pedido) {
    const { data, error } = await (await crearCliente()).rpc("asiento_de_recibo", { p_recibo: pedido });
    if (!error) redirect(rutaAsiento(data as string));
    const m = mensajeDeError(error);
    if (!m.esperado) console.error(`asiento_de_recibo: ${error.code ?? ""} ${error.message}`);
    falla = m.esperado ? m.mensaje : "No se pudo buscar el recibo. Intenta de nuevo; si sigue igual, avisa a soporte.";
  }
  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Buscar un recibo</h1>
      <form method="get" className="caja talonario rec-form">
        <div className="field">
          <label htmlFor="rec-n">N.º del recibo</label>
          <input id="rec-n" name="n" className="input" defaultValue={pedido.length <= 20 ? pedido : ""} maxLength={20} required autoComplete="off" spellCheck={false}
            aria-invalid={!!falla || undefined} aria-describedby={falla ? "rec-e rec-a" : "rec-a"} />
          <span id="rec-a" className="hint">Como sale impreso: HR-2027-000123. Sirve para cualquier recibo del sistema, también los anulados. Sin el año se busca el más reciente.</span>
          {falla && <p id="rec-e" className="err" role="alert"><Icono nombre="circle-alert" />{falla}</p>}
        </div>
        <button type="submit" className="btn btn-primary">Ver su asiento</button>
      </form>
    </section>
  );
}
