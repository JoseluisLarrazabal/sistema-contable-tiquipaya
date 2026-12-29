import { Suspense } from "react";
import { BotonImprimir } from "@/components/boton-imprimir";
import { HojaImpresa } from "@/components/hoja-impresa";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { hoyIso } from "@/lib/fechas";
import { escribe, LECTURA } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { Saldos, ListaTraspasos, type Saldo, type TraspasoFondo } from "./traspasos";

export const metadata = { title: "Fondos" };
const TOPE = 100;

export default function Page() {
  return <Suspense fallback={null}><Pantalla /></Suspense>;
}

async function Pantalla() {
  const ctx = await exigirRol(...LECTURA);
  const actua = escribe(ctx.rol);
  const supabase = await crearCliente();
  const [saldos, lista] = await Promise.all([
    supabase.rpc("fondos_saldo"),
    supabase.from("v_traspasos_fondo").select("*").order("numero", { ascending: false }).limit(TOPE),
  ]);
  const falla = saldos.error ?? lista.error;
  if (falla) throw new Error(`fondos: ${falla.message}`);
  const { fondos, sin_fondo } = saldos.data as { fondos: Saldo[]; sin_fondo: number };
  const filas = lista.data as TraspasoFondo[];
  const hoy = hoyIso();
  const total = fondos.reduce((t, f) => t + aCentavos(Number(f.saldo)), aCentavos(Number(sin_fondo)));
  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Fondos</h1>
      <p className="hint">El saldo de cada fondo es lo cobrado menos lo gastado, más o menos los traspasos. Un traspaso no mueve dinero de su caja ni de su banco: solo cambia a qué fondo pertenece.</p>
      <div className="rep-acciones"><BotonImprimir /></div>
      <Saldos fondos={fondos} sinFondo={Number(sin_fondo)} actua={actua} hoy={hoy} />
      <h2 className="sec">Traspasos</h2>
      <ListaTraspasos filas={filas} org={ctx.orgNombre} actua={actua} />
      {filas.length === TOPE && <p className="hint">Se ven los {TOPE} más recientes.</p>}
      <HojaImpresa org={ctx.orgNombre} titulo="Saldos de fondos" detalle={`Al ${formatearFecha(hoy)}, en bolivianos`} usuario={ctx.nombre}>
        <table className="rep-tbl">
          <thead><tr><th scope="col">Código</th><th scope="col">Fondo</th><th scope="col" className="num">Saldo (Bs)</th></tr></thead>
          <tbody>
            {fondos.map((f) => <tr key={f.codigo}><td className="mono">{f.codigo}</td><td>{f.nombre}{!f.activo && " (cerrado)"}</td><td className="num">{formatearMonto(aCentavos(Number(f.saldo)))}</td></tr>)}
            {Number(sin_fondo) !== 0 && <tr><td /><td>Sin fondo</td><td className="num">{formatearMonto(aCentavos(Number(sin_fondo)))}</td></tr>}
            <tr className="rep-total"><th scope="row" colSpan={2}>Total</th><td className="num">{formatearMonto(total)}</td></tr>
          </tbody>
        </table>
      </HojaImpresa>
    </section>
  );
}
