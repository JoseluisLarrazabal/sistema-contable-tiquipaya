import { Suspense } from "react";
import { notFound } from "next/navigation";
import Link from "next/link";
import { AvisoPagina } from "@/components/aviso-pagina";
import { escribe } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { formatearFecha } from "@/lib/buscar";
import { rutaRecibo } from "@/lib/libros";
import { AccionesRecibo } from "./acciones-recibo";
import { ConsultaSocio } from "./consulta-socio";
import { CorregirSocio } from "./corregir-socio";
import { leerCobertura, leerGeneral, leerMovimientos, type FilaGeneral } from "./datos";

export const metadata = { title: "Consulta de ahorros" };

export default function Page({ searchParams }: PageProps<"/ahorros/consulta">) {
  return (
    <Suspense fallback={null}>
      <Consulta searchParams={searchParams} />
    </Suspense>
  );
}

const nombreMoneda = (m: string) => (m === "USD" ? "dólares" : "bolivianos");
const monto = (centavos: number, moneda: string) => `${moneda === "USD" ? "USD" : "Bs"} ${formatearMonto(centavos)}`;
const dinero = (v: number | string, moneda: string) => monto(aCentavos(Number(v)), moneda);

async function Consulta({ searchParams }: Pick<PageProps<"/ahorros/consulta">, "searchParams">) {
  const { rol } = await exigirRol("CON", "ADM", "SEC", "AUX");
  if (!escribe(rol)) {
    return (
      <section className="view soc" aria-labelledby="titulo">
        {rol === "SEC" && <p><Link href="/ahorros/devolucion">Devolución de ahorros</Link></p>}
        <h1 id="titulo" className="h1-soc">Consulta de ahorros</h1>
        <ConsultaSocio rol={rol} />
      </section>
    );
  }
  const { persona, corregir } = await searchParams;
  const supabase = await crearCliente();
  const [general, cobertura] = await Promise.all([leerGeneral(supabase), leerCobertura(supabase)]);

  // El reporte trae a todo socio con movimientos, también con saldo cero: quien no está ahí no existe, es de otra organización o nunca ahorró.
  const elegido = persona === undefined ? null : (general?.filter((f) => f.persona_id === persona) ?? []);
  if (general && elegido?.length === 0) notFound();

  const totales = new Map<string, number>();
  for (const f of general ?? []) totales.set(f.moneda, (totales.get(f.moneda) ?? 0) + aCentavos(Number(f.saldo)));
  const sinBanco = (cobertura ?? []).filter((c) => !c.banco_configurado).map((c) => nombreMoneda(c.moneda));

  return (
    <section className="view soc" aria-labelledby="titulo">
      <p><Link href="/ahorros/devolucion">Devolución de ahorros</Link></p>
      <h1 id="titulo" className="h1-soc">Consulta de ahorros</h1>
      <AvisoPagina />

      {(!general || !cobertura) && (
        <p className="eg-aviso" role="alert">No se pudieron leer los ahorros. <Link href="/ahorros/consulta" className="enlace">Reintentar</Link></p>
      )}

      {elegido && elegido.length > 0 && <Movimientos filas={elegido} movs={await leerMovimientos(supabase, elegido[0].persona_id)} corregir={typeof corregir === "string" ? corregir : undefined} />}

      {cobertura && cobertura.length > 0 && !elegido && (
        <>
          <h2>Cobertura</h2>
          <p className="hint">Dinero del ahorro, en caja y en su banco, contra lo que se debe a los socios.{sinBanco.length > 0 && ` No hay banco de ahorros en ${sinBanco.join(" ni en ")}: solo cuenta el efectivo.`}</p>
          <div className="recent" role="region" aria-label="Cobertura por moneda" tabIndex={0}>
            <table className="tbl">
              <thead><tr><th scope="col">Moneda</th><th scope="col" className="num">Dinero del ahorro</th><th scope="col" className="num">Se debe a los socios</th><th scope="col" className="num">Cobertura</th></tr></thead>
              <tbody>
                {cobertura.map((c) => (
                  <tr key={c.moneda}>
                    <td>{c.moneda === "USD" ? "Dólares" : "Bolivianos"}</td>
                    <td className="num">{dinero(c.dinero_ahorro, c.moneda)}</td>
                    <td className="num">{dinero(c.deuda_socios, c.moneda)}</td>
                    {/* llega truncada a cuatro decimales: 0.9999 es 99,99 % */}
                    <td className="num">{c.cobertura === null ? "—" : `${formatearMonto(Math.round(Number(c.cobertura) * 10000))} %`}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}

      {general && !elegido && (
        <>
          <h2>Ahorro por socio</h2>
          <p className="hint">Elige un socio para ver sus movimientos.</p>
          <div className="recent" role="region" aria-label="Ahorro por socio" tabIndex={0}>
            <table className="tbl">
              <thead><tr><th scope="col">Socio</th><th scope="col">Código</th><th scope="col" className="num">Saldo</th></tr></thead>
              <tbody>
                {general.map((f) => (
                  <tr key={`${f.persona_id}-${f.moneda}`}>
                    <td className="cut"><Link href={`/ahorros/consulta?persona=${f.persona_id}`} title={f.persona}>{f.persona}</Link></td>
                    <td>{f.persona_codigo ?? "—"}</td>
                    <td className="num">{dinero(f.saldo, f.moneda)}</td>
                  </tr>
                ))}
                {general.length === 0 && <tr><td colSpan={3} className="vacio">Todavía no hay ahorros.</td></tr>}
              </tbody>
              <tfoot>
                {[...totales].map(([m, t]) => <tr key={m} className="rep-total"><th scope="row" colSpan={2}>Total en {nombreMoneda(m)}</th><td className="num">{monto(t, m)}</td></tr>)}
              </tfoot>
            </table>
          </div>
        </>
      )}
    </section>
  );
}

function Movimientos({ filas, movs, corregir }: { filas: FilaGeneral[]; movs: Awaited<ReturnType<typeof leerMovimientos>>; corregir?: string }) {
  // Lo que se puede pasar a otro socio: un depósito vigente que no sea de la carga de apertura.
  const pasable = (m: { anulado: boolean; importe: number | string; serie: string }) => !m.anulado && Number(m.importe) > 0 && m.serie !== "AP";
  const elegido = movs?.find((m) => m.operacion_id === corregir && pasable(m));
  const { persona, persona_codigo, persona_id } = filas[0];
  return (
    <>
      <h2>{persona}{persona_codigo && ` · ${persona_codigo}`}</h2>
      <p>Saldo: <b>{filas.map((f) => dinero(f.saldo, f.moneda)).join(" · ")}</b></p>
      {!movs ? (
        <p className="eg-aviso" role="alert">No se pudieron leer los movimientos. <Link href={`/ahorros/consulta?persona=${persona_id}`} className="enlace">Reintentar</Link></p>
      ) : (
        <div className="recent" role="region" aria-label={`Movimientos de ${persona}`} tabIndex={0}>
          <table className="tbl">
            <thead><tr><th scope="col">Fecha</th><th scope="col">Recibo</th><th scope="col" className="num">Importe</th><th scope="col">Estado</th><th scope="col"><span className="sr">Acciones</span></th></tr></thead>
            <tbody>
              {movs.map((m) => (
                <tr key={m.operacion_id} className={m.anulado ? "void" : undefined}>
                  <td>{formatearFecha(m.fecha)}</td>
                  <td><Link prefetch={false} href={rutaRecibo(m.operacion_id)} title="Ver su asiento">{m.serie} {String(m.numero).padStart(6, "0")}</Link>{Number(m.importe) < 0 && <span className="hint"> Devolución</span>}{m.fuera_plazo !== null && <span className="hint"> Fuera de plazo: {m.fuera_plazo}</span>}</td>
                  <td className="num">{dinero(m.importe, m.moneda)}</td>
                  <td>{m.anulado ? "Anulado" : "Vigente"}</td>
                  <td>
                    <div className="frm-pie">
                      {pasable(m) && <Link href={`/ahorros/consulta?persona=${persona_id}&corregir=${m.operacion_id}#corregir`} aria-label={`Pasar a otro socio el ${m.serie} ${m.numero}`}>Pasar a otro socio</Link>}
                      {/* La carga de apertura no es un recibo: se anula en Contabilidad. */}
                      {m.serie !== "AP" && <AccionesRecibo operacion={m.operacion_id} recibo={`${m.serie} ${String(m.numero).padStart(6, "0")}`} anulado={m.anulado} puedeAnular />}
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {elegido && (
        <section id="corregir" aria-labelledby="corregir-t">
          <h3 id="corregir-t">Pasar a otro socio el {elegido.serie} {String(elegido.numero).padStart(6, "0")}, de {dinero(elegido.importe, elegido.moneda)}</h3>
          <p className="hint">Se hace un recibo nuevo a nombre del socio correcto y se anula este, los dos con fecha de hoy y en la misma caja: el dinero no se mueve. Quedan enlazados en Correcciones.</p>
          <CorregirSocio key={elegido.operacion_id} operacion={elegido.operacion_id} />
        </section>
      )}
      {movs?.length === 200 && <p className="hint">Se muestran los últimos 200 movimientos.</p>}
      <p><Link href="/ahorros/consulta">Volver a todos los socios</Link></p>
    </>
  );
}
