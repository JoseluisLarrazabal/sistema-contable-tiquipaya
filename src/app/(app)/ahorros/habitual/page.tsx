import { Suspense } from "react";
import Link from "next/link";
import { AvisoPagina } from "@/components/aviso-pagina";
import { textoAhorro } from "@/lib/ahorro-habitual";
import { formatearPlaca } from "@/lib/buscar";
import { aCentavos, formatearBs } from "@/lib/dinero";
import { LECTURA, ROLES, type Rol } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { Pestanas } from "../pestanas";
import { PonerHabitual, QuitarHabitual } from "./poner";

export const metadata = { title: "Ahorro habitual" };

export default function Page({ searchParams }: PageProps<"/ahorros/habitual">) {
  return (
    <Suspense fallback={null}>
      <Habitual searchParams={searchParams} />
    </Suspense>
  );
}

const POR_PAGINA = 50; // el mismo tamaño que ahorro_habitual_lista
type Fila = { persona_id: string; vehiculo_id: string; codigo: string; nombre: string; placas: string | null; importe: number | string; total: number };
type Responsable = { email: string; rol: Rol | null; propio: boolean; caja_ingresos: string | null; caja_ahorro: string | null };

function ruta(q: string, p: number, vehiculo?: string) {
  const s = new URLSearchParams();
  if (q) s.set("q", q);
  if (p > 1) s.set("p", String(p));
  if (vehiculo) s.set("vehiculo", vehiculo);
  return `/ahorros/habitual${s.size ? `?${s}` : ""}`;
}

async function Habitual({ searchParams }: Pick<PageProps<"/ahorros/habitual">, "searchParams">) {
  const ctx = await exigirRol("AUX", "SEC", ...LECTURA);
  const edita = ctx.cobra.ahorro; // fiscalización, y el delegado sin el ahorro habilitado, solo miran
  const sp = await searchParams;
  const q = typeof sp.q === "string" ? sp.q.trim().slice(0, 60) : "";
  const p = typeof sp.p === "string" && /^[1-9]\d{0,4}$/.test(sp.p) ? Number(sp.p) : 1;
  const vehiculo = typeof sp.vehiculo === "string" && UUID.test(sp.vehiculo) ? sp.vehiculo : null;
  const supabase = await crearCliente();
  const [lista, resp, elegido] = await Promise.all([
    supabase.rpc("ahorro_habitual_lista", { p_texto: q, p_pagina: p }),
    supabase.rpc("ahorro_responsables"),
    vehiculo && edita ? supabase.rpc("ahorro_habitual_lista", { p_vehiculo: vehiculo }) : null,
  ]);
  const falla = lista.error ?? resp.error ?? elegido?.error;
  if (falla) console.error(`ahorro habitual: ${falla.code} ${falla.message}`);
  const filas = lista.error ? null : (lista.data as Fila[]);
  const uno = (elegido?.data as Fila[] | null | undefined)?.[0];
  const total = filas?.[0]?.total ?? 0;
  const paginas = Math.ceil(total / POR_PAGINA);

  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Ahorro habitual</h1>
      <Pestanas activa="habitual" rol={ctx.rol} cobra={ctx.cobra} />
      <p className="hint">Lo que se suele ahorrar por semana en cada vehículo. Cobrar lo propone al elegirlo; aquí no se cobra nada.</p>
      <AvisoPagina />
      {falla && <p className="eg-aviso" role="alert">No se pudo leer todo. <Link href={ruta(q, p)} className="enlace">Reintentar</Link></p>}

      {!resp.error && (
        <>
          <h2 className="sec">Responsables y sus cajas</h2>
          <div className="recent" role="region" aria-label="Responsables y sus cajas" tabIndex={0}>
            <table className="tbl apilada">
              <thead><tr><th scope="col">Nombre</th><th scope="col">Rol</th><th scope="col">Caja principal</th><th scope="col">Caja de ahorro</th></tr></thead>
              <tbody>
                {(resp.data as Responsable[]).map((r) => (
                  <tr key={r.email}>
                    <td>{r.email}{r.propio && " (tú)"}</td>
                    <td data-rotulo="Rol">{r.rol ? ROLES[r.rol] : "—"}</td>
                    <td data-rotulo="Caja principal">{r.caja_ingresos ?? "Sin asignar"}</td>
                    <td data-rotulo="Caja de ahorro">{r.caja_ahorro ?? "Sin asignar"}</td>
                  </tr>
                ))}
                {(resp.data as Responsable[]).length === 0 && <tr><td colSpan={4} className="vacio">Nadie tiene caja asignada.</td></tr>}
              </tbody>
            </table>
          </div>
          <p className="hint">Las cajas en bolivianos. Se asignan en <Link href="/configuracion/cajas">Configuración, Cajas</Link>{ctx.rol === "CON" || ctx.rol === "ADM" ? "." : " (lo hace Contabilidad)."}</p>
        </>
      )}

      {edita && (
        <section id="poner" aria-labelledby="poner-t" className="caja">
          <h2 id="poner-t" className="sec">{uno ? `Cambiar el ahorro habitual de ${uno.nombre} · ${formatearPlaca(uno.placas ?? "")}` : "Poner o cambiar"}</h2>
          <PonerHabitual elegido={uno ? { persona_id: uno.persona_id, vehiculo_id: uno.vehiculo_id, nombre: uno.nombre, importe: textoAhorro(aCentavos(Number(uno.importe))) } : null} />
          {vehiculo && <p><Link href={ruta(q, p)}>Ponérselo a otro vehículo</Link></p>}
        </section>
      )}

      <h2 className="sec">Vehículos con ahorro habitual</h2>
      <form method="get" action="/ahorros/habitual" role="search" className="fecha-form" key={q}>
        <label htmlFor="ha-q">Buscar en la lista</label>
        <input id="ha-q" name="q" type="search" className="input" defaultValue={q} maxLength={60} placeholder="Nombre, código o placa" autoComplete="off" />
        <button type="submit" className="btn">Buscar</button>
        {q && <Link href="/ahorros/habitual">Ver todos</Link>}
      </form>
      {filas && (
        <>
          <p className="hint" role="status">{total ? `${total} ${total === 1 ? "vehículo" : "vehículos"}` : ""}</p>
          <div className="recent" role="region" aria-label="Vehículos con ahorro habitual" tabIndex={0}>
            <table className="tbl apilada">
              <thead><tr><th scope="col">Socio</th><th scope="col">Código</th><th scope="col">Placa</th><th scope="col" className="num">Por semana</th>{edita && <th scope="col"><span className="sr-only">Acciones</span></th>}</tr></thead>
              <tbody>
                {filas.map((f) => (
                  <tr key={f.vehiculo_id}>
                    <td className="cut" title={f.nombre}>{f.nombre}</td>
                    <td data-rotulo="Código">{f.codigo}</td>
                    <td className="num" data-rotulo="Placa">{f.placas ? formatearPlaca(f.placas) : "—"}</td>
                    <td className="num" data-rotulo="Por semana">{formatearBs(aCentavos(Number(f.importe)))}</td>
                    {edita && (
                      <td>
                        <div className="frm-pie">
                          <Link href={`${ruta(q, p, f.vehiculo_id)}#poner`} aria-label={`Cambiar el ahorro habitual de ${f.nombre}, ${f.placas}`}>Cambiar</Link>
                          <QuitarHabitual persona={f.persona_id} vehiculo={f.vehiculo_id} nombre={`${f.nombre}, ${f.placas}`} />
                        </div>
                      </td>
                    )}
                  </tr>
                ))}
                {filas.length === 0 && (
                  <tr><td colSpan={edita ? 5 : 4} className="vacio">
                    {p > 1 ? <>No hay nada en esta página. <Link href={ruta(q, 1)}>Volver a la primera</Link></>
                      : q ? "Nadie con ahorro habitual coincide con la búsqueda."
                      : "Todavía nadie tiene ahorro habitual."}
                  </td></tr>
                )}
              </tbody>
            </table>
          </div>
          {paginas > 1 && (
            <nav className="frm-pie" aria-label="Páginas de la lista">
              {p > 1 && <Link href={ruta(q, p - 1)}>Anterior</Link>}
              <span>Página {p} de {paginas}</span>
              {p < paginas && <Link href={ruta(q, p + 1)}>Siguiente</Link>}
            </nav>
          )}
        </>
      )}
    </section>
  );
}
