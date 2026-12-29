import { Suspense } from "react";
import { notFound } from "next/navigation";
import Link from "next/link";
import { AvisoPagina } from "@/components/aviso-pagina";
import { escribe } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { rutaRecibo } from "@/lib/libros";
import { UUID } from "@/lib/socios-entrada";
import { estadoDelVehiculo, filtrarSocios, vehiculoDelAhorro } from "@/lib/tesoreria-entrada";
import type { Saldo } from "../acciones";
import { Pestanas } from "../pestanas";
import { AccionesRecibo } from "./acciones-recibo";
import { ConsultaSocio } from "./consulta-socio";
import { CorregirVehiculo } from "./corregir-vehiculo";
import { leerCobertura, leerMovimientos, leerSaldos } from "./datos";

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
  const { rol, cobra } = await exigirRol("CON", "ADM", "SEC", "AUX");
  if (!escribe(rol)) {
    return (
      <section className="view soc" aria-labelledby="titulo">
        <h1 id="titulo" className="h1-soc">Consulta de ahorros</h1>
        <Pestanas activa="consulta" rol={rol} cobra={cobra} />
        <ConsultaSocio rol={rol} />
      </section>
    );
  }
  const { persona, vehiculo, corregir, q } = await searchParams;
  const supabase = await crearCliente();
  const [general, cobertura] = await Promise.all([leerSaldos(supabase), leerCobertura(supabase)]);

  // El reporte trae a todo socio con movimientos, también con saldo cero: quien no está ahí no existe, es de otra organización o nunca ahorró.
  const elegido = persona === undefined ? null : (general?.filter((f) => f.persona_id === persona) ?? []);
  if (general && elegido?.length === 0) notFound();
  const veh = typeof vehiculo === "string" && (vehiculo === "sin" || UUID.test(vehiculo)) ? vehiculo : undefined;
  const busca = typeof q === "string" ? q.trim().slice(0, 60) : "";
  const filas = filtrarSocios(general ?? [], busca);

  const totales = new Map<string, number>();
  for (const f of general ?? []) totales.set(f.moneda, (totales.get(f.moneda) ?? 0) + aCentavos(Number(f.saldo)));
  const sinBanco = (cobertura ?? []).filter((c) => !c.banco_configurado).map((c) => nombreMoneda(c.moneda));

  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Consulta de ahorros</h1>
      <Pestanas activa="consulta" rol={rol} cobra={cobra} />
      <AvisoPagina />

      {(!general || !cobertura) && (
        <p className="eg-aviso" role="alert">No se pudieron leer los ahorros. <Link href="/ahorros/consulta" className="enlace">Reintentar</Link></p>
      )}

      {elegido && elegido.length > 0 && <Movimientos filas={elegido} veh={veh} corregir={typeof corregir === "string" ? corregir : undefined}
        movs={await leerMovimientos(supabase, elegido[0].persona_id, veh ?? null)} />}

      {cobertura && cobertura.length > 0 && !elegido && (
        <>
          <h2>Cobertura</h2>
          <p className="hint">Dinero del ahorro, en caja y en su banco, contra lo que se debe a los socios.{sinBanco.length > 0 && ` No hay banco de ahorros en ${sinBanco.join(" ni en ")}: solo cuenta el efectivo.`}</p>
          <div className="recent" role="region" aria-label="Cobertura por moneda" tabIndex={0}>
            <table className="tbl apilada">
              <thead><tr><th scope="col">Moneda</th><th scope="col" className="num">Dinero del ahorro</th><th scope="col" className="num">Se debe a los socios</th><th scope="col" className="num">Cobertura</th></tr></thead>
              <tbody>
                {cobertura.map((c) => (
                  <tr key={c.moneda}>
                    <td>{c.moneda === "USD" ? "Dólares" : "Bolivianos"}</td>
                    <td className="num" data-rotulo="Dinero del ahorro">{dinero(c.dinero_ahorro, c.moneda)}</td>
                    <td className="num" data-rotulo="Se debe a los socios">{dinero(c.deuda_socios, c.moneda)}</td>
                    {/* llega truncada a cuatro decimales: 0.9999 es 99,99 % */}
                    <td className="num" data-rotulo="Cobertura">{c.cobertura === null ? "—" : `${formatearMonto(Math.round(Number(c.cobertura) * 10000))} %`}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}

      {general && !elegido && (
        <>
          <h2>Ahorro por socio y vehículo</h2>
          <form method="get" action="/ahorros/consulta" role="search" className="fecha-form" key={busca}>
            <label htmlFor="co-q">Buscar en la lista</label>
            <input id="co-q" name="q" type="search" className="input" defaultValue={busca} maxLength={60} placeholder="Nombre, código, placa o móvil" autoComplete="off" />
            <button type="submit" className="btn">Buscar</button>
            {busca && <Link href="/ahorros/consulta">Ver todos</Link>}
          </form>
          <p className="hint" role="status">{busca ? `${filas.length} en la lista. El total es de todos.` : "Elige un renglón para ver sus movimientos."}</p>
          <div className="recent" role="region" aria-label="Ahorro por socio y vehículo" tabIndex={0}>
            <table className="tbl cta-tabla cta-mov apilada">
              <thead><tr><th scope="col">Socio</th><th scope="col" className="c-opc">Código</th><th scope="col">Vehículo</th><th scope="col" className="num">Saldo</th></tr></thead>
              <tbody>
                {filas.map((f) => (
                  <tr key={`${f.persona_id}-${f.vehiculo_id}-${f.moneda}`}>
                    <td className="cut"><Link prefetch={false} href={rutaDe(f.persona_id, f.vehiculo_id ?? "sin")} title={f.persona}>{f.persona}</Link></td>
                    <td className="c-opc" data-rotulo="Código">{f.persona_codigo ?? "—"}</td>
                    <td className="cta-que" data-rotulo="Vehículo">{vehiculoDelAhorro(f)}{estadoDelVehiculo(f) && <span className="hint"> ({estadoDelVehiculo(f)})</span>}</td>
                    <td className="num" data-rotulo="Saldo">{dinero(f.saldo, f.moneda)}</td>
                  </tr>
                ))}
                {filas.length === 0 && <tr><td colSpan={4} className="vacio">{busca ? "Nada coincide con la búsqueda." : "Todavía no hay ahorros."}</td></tr>}
              </tbody>
              <tfoot>
                {[...totales].map(([m, t]) => <tr key={m} className="rep-total"><th scope="row" colSpan={2}>Total en {nombreMoneda(m)}</th><td className="c-opc" /><td className="num">{monto(t, m)}</td></tr>)}
              </tfoot>
            </table>
          </div>
        </>
      )}
    </section>
  );
}

const rutaDe = (persona: string, veh?: string, extra = "") => `/ahorros/consulta?persona=${persona}${veh ? `&vehiculo=${veh}` : ""}${extra}`;

function Movimientos({ filas, veh, movs, corregir }: { filas: Saldo[]; veh?: string; movs: Awaited<ReturnType<typeof leerMovimientos>>; corregir?: string }) {
  // Lo que se puede pasar a otro vehículo: un depósito vigente que no sea de la carga de apertura.
  const pasable = (m: { anulado: boolean; importe: number | string; serie: string }) => !m.anulado && Number(m.importe) > 0 && m.serie !== "AP";
  const elegido = movs?.find((m) => m.operacion_id === corregir && pasable(m));
  const { persona, persona_codigo, persona_id } = filas[0];
  const totales = new Map<string, number>();
  for (const f of filas) totales.set(f.moneda, (totales.get(f.moneda) ?? 0) + aCentavos(Number(f.saldo)));
  return (
    <>
      <h2>{persona}{persona_codigo && ` · ${persona_codigo}`}</h2>
      <p>Saldo: <b>{[...totales].map(([m, t]) => monto(t, m)).join(" · ")}</b></p>
      <div className="recent" role="region" aria-label={`Ahorro de ${persona} por vehículo`} tabIndex={0}>
        <table className="tbl apilada">
          <thead><tr><th scope="col">Vehículo</th><th scope="col" className="num">Saldo</th></tr></thead>
          <tbody>
            {filas.map((f) => (
              <tr key={`${f.vehiculo_id}-${f.moneda}`}>
                <td><Link prefetch={false} href={rutaDe(persona_id, f.vehiculo_id ?? "sin")} aria-current={(f.vehiculo_id ?? "sin") === veh ? "true" : undefined}>{vehiculoDelAhorro(f)}</Link>{estadoDelVehiculo(f) && <span className="hint"> ({estadoDelVehiculo(f)})</span>}</td>
                <td className="num" data-rotulo="Saldo">{dinero(f.saldo, f.moneda)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <h3 id="co-mov">Movimientos{veh ? ` de ${veh === "sin" ? "lo que no tiene vehículo" : "ese vehículo"}` : ""}</h3>
      {veh && <p><Link href={rutaDe(persona_id)}>Ver todos los movimientos del socio</Link></p>}
      {!movs ? (
        <p className="eg-aviso" role="alert">No se pudieron leer los movimientos. <Link href={rutaDe(persona_id, veh)} className="enlace">Reintentar</Link></p>
      ) : (
        <div className="recent" role="region" aria-labelledby="co-mov" tabIndex={0}>
          <table className="tbl apilada">
            <thead><tr><th scope="col">Fecha</th><th scope="col">Recibo</th><th scope="col">Placa</th><th scope="col" className="num">Importe</th><th scope="col">Estado</th><th scope="col"><span className="sr">Acciones</span></th></tr></thead>
            <tbody>
              {movs.length === 0 && <tr><td colSpan={6} className="vacio">No hay movimientos.</td></tr>}
              {movs.map((m) => (
                <tr key={m.operacion_id} className={m.anulado ? "void" : undefined}>
                  <td data-rotulo="Fecha">{formatearFecha(m.fecha)}</td>
                  <td data-rotulo="Recibo"><Link prefetch={false} href={rutaRecibo(m.operacion_id)} title="Ver su asiento">{m.serie} {String(m.numero).padStart(6, "0")}</Link>{Number(m.importe) < 0 && <span className="hint"> Devolución</span>}{m.fuera_plazo !== null && <span className="hint"> Fuera de plazo: {m.fuera_plazo}</span>}</td>
                  <td className="num" data-rotulo="Placa">{m.placa ? formatearPlaca(m.placa) : "—"}</td>
                  <td className="num" data-rotulo="Importe">{dinero(m.importe, m.moneda)}</td>
                  <td data-rotulo="Estado">{m.anulado ? "Anulado" : "Vigente"}</td>
                  <td>
                    <div className="frm-pie">
                      {pasable(m) && <Link href={rutaDe(persona_id, veh, `&corregir=${m.operacion_id}#corregir`)} aria-label={`Pasar a otro vehículo el ${m.serie} ${m.numero}`}>Pasar a otro vehículo</Link>}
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
          <h3 id="corregir-t">Pasar a otro vehículo el {elegido.serie} {String(elegido.numero).padStart(6, "0")}, de {dinero(elegido.importe, elegido.moneda)}</h3>
          <p className="hint">Se hace un recibo nuevo en el vehículo correcto, a nombre de quien era su titular el día del depósito, y se anula este; los dos con fecha de hoy y en la misma caja: el dinero no se mueve. Quedan enlazados en Correcciones.</p>
          <CorregirVehiculo key={elegido.operacion_id} operacion={elegido.operacion_id} fecha={elegido.fecha} />
        </section>
      )}
      {movs?.length === 200 && <p className="hint">Se muestran los últimos 200 movimientos.</p>}
      <p><Link href="/ahorros/consulta">Volver a la lista</Link></p>
    </>
  );
}
