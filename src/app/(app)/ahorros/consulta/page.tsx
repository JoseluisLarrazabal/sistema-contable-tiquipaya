import { Suspense } from "react";
import { redirect } from "next/navigation";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { leerGeneral, leerCobertura, leerSaldoPersona, leerMovsPersona, type FilaGeneral, type FilaCobertura, type Movimiento } from "./datos";

export const metadata = { title: "Consulta de ahorros" };

export default function Page({ searchParams }: PageProps<"/ahorros/consulta">) {
  return (
    <Suspense fallback={null}>
      <Consulta searchParams={searchParams} />
    </Suspense>
  );
}

async function Consulta({ searchParams }: { searchParams: PageProps<"/ahorros/consulta">["searchParams"] }) {
  await exigirRol("CON", "ADM");
  const sp = await searchParams;
  const uno = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v);
  const persona = uno(sp.persona);
  const supabase = await crearCliente();

  const [general, cobertura] = await Promise.all([leerGeneral(supabase), leerCobertura(supabase)]);
  if (general.ok === false) {
    if (general.codigo === "42501") redirect("/sin-acceso");
    if (general.codigo?.startsWith("PGRST30")) redirect("/entrar");
  }
  if (cobertura.ok === false) {
    if (cobertura.codigo === "42501") redirect("/sin-acceso");
    if (cobertura.codigo?.startsWith("PGRST30")) redirect("/entrar");
  }

  let saldos: { moneda: string; saldo: number | string }[] = [];
  let movs: Movimiento[] = [];
  if (persona) {
    const [s, m] = await Promise.all([leerSaldoPersona(supabase, persona), leerMovsPersona(supabase, persona)]);
    if (s.ok) saldos = s.saldos;
    if (m.ok) movs = m.movs;
  }

  const generalFilas: FilaGeneral[] = general.ok ? general.filas : [];
  const coberturaFilas: FilaCobertura[] = cobertura.ok ? cobertura.filas : [];

  // totales por moneda del reporte general
  const totales = new Map<string, number>();
  for (const f of generalFilas) {
    totales.set(f.moneda, (totales.get(f.moneda) ?? 0) + Number(f.saldo));
  }

  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-caja">Consulta de ahorros</h1>
      <p className="hint">Solo consulta. Bs y USD no se suman.</p>

      {coberturaFilas.length > 0 && (
        <div className="rep-ui">
          <h2 className="h2-caja">Cobertura por moneda</h2>
          <table className="tabla">
            <thead><tr><th>Moneda</th><th>Dinero del ahorro</th><th>Lo que se debe a los socios</th><th>Cobertura</th></tr></thead>
            <tbody>
              {coberturaFilas.map((c) => (
                <tr key={c.moneda}>
                  <td>{c.moneda}</td>
                  <td>{c.dinero_ahorro}</td>
                  <td>{c.deuda_socios}</td>
                  <td>{c.cobertura == null ? "—" : Number(c.cobertura).toFixed(4)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <div className="rep-ui">
        <h2 className="h2-caja">Reporte general</h2>
        <table className="tabla">
          <thead><tr><th>Socio</th><th>Código</th><th>Moneda</th><th>Saldo</th></tr></thead>
          <tbody>
            {generalFilas.map((f, i) => (
              <tr key={`${f.persona_id}-${f.moneda}-${i}`}>
                <td><a href={`?persona=${f.persona_id}`}>{f.persona ?? "—"}</a></td>
                <td>{f.persona_codigo ?? "—"}</td>
                <td>{f.moneda}</td>
                <td>{f.saldo}</td>
              </tr>
            ))}
            {generalFilas.length === 0 && <tr><td colSpan={4}>Sin ahorros.</td></tr>}
          </tbody>
          <tfoot>
            {Array.from(totales.entries()).map(([mon, tot]) => (
              <tr key={mon}><td colSpan={3}>Total {mon}</td><td>{tot}</td></tr>
            ))}
          </tfoot>
        </table>
      </div>

      {persona && (
        <div className="rep-ui">
          <h2 className="h2-caja">Movimientos del socio</h2>
          {saldos.length > 0 && (
            <p>Saldo: {saldos.map((s) => `${s.moneda} ${s.saldo}`).join(" · ")}</p>
          )}
          <table className="tabla">
            <thead><tr><th>Fecha</th><th>Recibo</th><th>Moneda</th><th>Importe</th><th>Anulado</th></tr></thead>
            <tbody>
              {movs.map((m) => (
                <tr key={m.operacion_id}>
                  <td>{m.fecha}</td>
                  <td>{m.serie}-{m.numero}</td>
                  <td>{m.moneda}</td>
                  <td>{m.importe}</td>
                  <td>{m.anulado ? "Sí" : "No"}</td>
                </tr>
              ))}
              {movs.length === 0 && <tr><td colSpan={5}>Sin movimientos.</td></tr>}
            </tbody>
          </table>
          <p><a href="/ahorros/consulta">Volver al reporte general</a></p>
        </div>
      )}

      {!persona && <p className="hint">Haz clic en un socio del reporte general para ver sus movimientos.</p>}
    </section>
  );
}