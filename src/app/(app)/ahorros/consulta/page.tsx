import { Suspense } from "react";
import { redirect } from "next/navigation";
import Link from "next/link";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { formatearFecha } from "@/lib/buscar";
import { leerGeneral, leerCobertura, leerSaldoPersona, leerMovsPersona, type FilaGeneral, type FilaCobertura, type Movimiento } from "./datos";

export const metadata = { title: "Consulta de ahorros" };

export default function Page({ searchParams }: PageProps<"/ahorros/consulta">) {
  return (
    <Suspense fallback={null}>
      <Consulta searchParams={searchParams} />
    </Suspense>
  );
}

const dinero = (v: number | string, moneda: string) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(aCentavos(Number(v)))}`;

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
    console.error(`ahorros/consulta general: ${general.codigo ?? ""} ${general.mensaje}`);
  }
  if (cobertura.ok === false) {
    if (cobertura.codigo === "42501") redirect("/sin-acceso");
    if (cobertura.codigo?.startsWith("PGRST30")) redirect("/entrar");
    console.error(`ahorros/consulta cobertura: ${cobertura.codigo ?? ""} ${cobertura.mensaje}`);
  }

  let saldos: { moneda: string; saldo: number | string }[] = [];
  let movs: Movimiento[] = [];
  let errorSaldo = false;
  let errorMovs = false;
  if (persona) {
    const [s, m] = await Promise.all([leerSaldoPersona(supabase, persona), leerMovsPersona(supabase, persona)]);
    if (s.ok) saldos = s.saldos; else { errorSaldo = true; console.error(`ahorros/consulta saldo: ${s.codigo ?? ""} ${s.mensaje}`); }
    if (m.ok) movs = m.movs; else { errorMovs = true; console.error(`ahorros/consulta movs: ${m.codigo ?? ""} ${m.mensaje}`); }
  }

  const generalFilas: FilaGeneral[] = general.ok ? general.filas : [];
  const coberturaFilas: FilaCobertura[] = cobertura.ok ? cobertura.filas : [];

  const hayErrorLectura = general.ok === false || cobertura.ok === false || errorSaldo || errorMovs;

  // totales por moneda del reporte general (en centavos)
  const totales = new Map<string, number>();
  for (const f of generalFilas) {
    totales.set(f.moneda, (totales.get(f.moneda) ?? 0) + aCentavos(Number(f.saldo)));
  }

  const sinBanco = coberturaFilas.filter((c) => !c.banco_configurado).map((c) => (c.moneda === "USD" ? "dólares" : "bolivianos"));

  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-caja">Consulta de ahorros</h1>
      <p className="hint">Solo consulta. Bs y USD no se suman.</p>

      {hayErrorLectura && (
        <p className="eg-aviso" role="alert">
          No se pudieron leer los ahorros. <Link href="/ahorros/consulta" className="enlace">Reintentar</Link>
        </p>
      )}

      {cobertura.ok && coberturaFilas.length > 0 && (
        <div className="caja">
          <h2>Cobertura por moneda</h2>
          {sinBanco.length > 0 && <p className="hint">Sin banco de ahorros en {sinBanco.join(" ni en ")}: solo cuenta el efectivo.</p>}
          <div className="recent" role="region" aria-label="Cobertura por moneda" tabIndex={0}>
          <table className="tbl">
            <thead><tr><th scope="col">Moneda</th><th scope="col" className="num">Dinero del ahorro</th><th scope="col" className="num">Lo que se debe a los socios</th><th scope="col" className="num">Cobertura</th></tr></thead>
            <tbody>
              {coberturaFilas.map((c) => (
                <tr key={c.moneda}>
                  <td>{c.moneda}</td>
                  <td className="num">{dinero(c.dinero_ahorro, c.moneda)}</td>
                  <td className="num">{dinero(c.deuda_socios, c.moneda)}</td>
                  <td className="num">{c.cobertura == null ? "—" : `${Math.floor(Math.round(Number(c.cobertura) * 10000) / 100)} %`}</td>
                </tr>
              ))}
            </tbody>
          </table>
          </div>
        </div>
      )}

      <div className="caja">
        <h2>Reporte general</h2>
        <div className="recent" role="region" aria-label="Ahorro por socio" tabIndex={0}>
        <table className="tbl">
          <thead><tr><th scope="col">Socio</th><th scope="col">Código</th><th scope="col">Moneda</th><th scope="col" className="num">Saldo</th></tr></thead>
          <tbody>
            {generalFilas.map((f, i) => (
              <tr key={`${f.persona_id}-${f.moneda}-${i}`}>
                <td><Link href={`?persona=${f.persona_id}`}>{f.persona ?? "—"}</Link></td>
                <td>{f.persona_codigo ?? "—"}</td>
                <td>{f.moneda}</td>
                <td className="num">{dinero(f.saldo, f.moneda)}</td>
              </tr>
            ))}
            {generalFilas.length === 0 && <tr><td colSpan={4} className="vacio">{general.ok === false ? "No se pudo leer." : "Sin ahorros."}</td></tr>}
          </tbody>
          <tfoot>
            {Array.from(totales.entries()).map(([mon, tot]) => (
              <tr key={mon}><td colSpan={3}>Total {mon}</td><td className="num">{dinero(tot / 100, mon)}</td></tr>
            ))}
          </tfoot>
        </table>
        </div>
      </div>

      {persona && (
        <div className="caja">
          <h2>Movimientos del socio</h2>
          {errorSaldo ? (
            <p className="eg-aviso" role="alert">No se pudo leer el saldo. <Link href={`/ahorros/consulta?persona=${persona}`} className="enlace">Reintentar</Link></p>
          ) : (
            saldos.length > 0 && <p>Saldo: {saldos.map((s) => `${s.moneda} ${formatearMonto(aCentavos(Number(s.saldo)))}`).join(" · ")}</p>
          )}
          {errorMovs ? (
            <p className="eg-aviso" role="alert">No se pudieron leer los movimientos. <Link href={`/ahorros/consulta?persona=${persona}`} className="enlace">Reintentar</Link></p>
          ) : (
            <>
              <div className="recent" role="region" aria-label="Movimientos del socio" tabIndex={0}>
              <table className="tbl">
                <thead><tr><th scope="col">Fecha</th><th scope="col">Recibo</th><th scope="col">Moneda</th><th scope="col" className="num">Importe</th><th scope="col">Anulado</th></tr></thead>
                <tbody>
                  {movs.map((m) => (
                    <tr key={m.operacion_id} className={m.anulado ? "void" : undefined}>
                      <td>{formatearFecha(m.fecha)}</td>
                      <td>{m.serie}-{m.numero}</td>
                      <td>{m.moneda}</td>
                      <td className="num">{dinero(m.importe, m.moneda)}</td>
                      <td>{m.anulado ? "Sí" : "No"}</td>
                    </tr>
                  ))}
                  {movs.length === 0 && <tr><td colSpan={5} className="vacio">Sin movimientos.</td></tr>}
                </tbody>
              </table>
              </div>
              {movs.length === 200 && <p className="hint">Se muestran los últimos 200 movimientos.</p>}
            </>
          )}
          <p><Link href="/ahorros/consulta">Volver al reporte general</Link></p>
        </div>
      )}

      {!persona && <p className="hint">Elige un socio del reporte general para ver sus movimientos.</p>}
    </section>
  );
}
