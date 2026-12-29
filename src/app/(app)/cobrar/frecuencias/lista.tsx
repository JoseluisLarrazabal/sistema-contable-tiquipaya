"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { cuantasDebe, filtrarVehiculos, FILTROS, porFiltro, textoDebe, textoPago, totales, type Filtro, type ReporteFrecuencias, type Vista } from "@/lib/frecuencias";
import { reciboConAnio, rutaRecibo } from "@/lib/libros";

// Hojas de ruta o frecuencias: qué semanas debe cada vehículo y cuáles pagó. Solo informa: «Cobrar» lleva a /cobrar con el vehículo elegido.
export function Lista({ d, vista, filtro, c, puedeCobrar, verRecibos }: {
  d: ReporteFrecuencias; vista: Vista; filtro: Filtro; c: { org: string; usuario: string; emitido: string }; puedeCobrar: boolean; verRecibos: boolean;
}) {
  const [texto, setTexto] = useState("");
  const ir = useRouter();

  // Con cacheComponents la página sigue montada al volver con «Atrás»: se relee cada vez que se vuelve a mostrar (un cobro cambia la lista).
  const yaVista = useRef(false);
  useEffect(() => {
    if (yaVista.current) ir.refresh();
    yaVista.current = true;
  }, [ir]);

  // Toda la fila lleva a cobrar, salvo un clic que ya es de un enlace (lo navega él) o con modificador (nueva pestaña, selección): ahí no se hace nada más.
  function alClicFila(e: React.MouseEvent, href: string) {
    if (e.button !== 0 || e.ctrlKey || e.metaKey || e.shiftKey || e.altKey || (e.target as HTMLElement).closest("a, button")) return;
    ir.push(href);
  }

  const hojas = vista === "hojas";
  const titulo = FILTROS[filtro].titulo[vista];
  const delFiltro = porFiltro(d.vehiculos, filtro);
  const vistas = filtrarVehiculos(delFiltro, texto);
  const t = totales(vistas);
  const ve = { debe: filtro !== "pagaron", pago: filtro !== "deben" };
  const cobrar = puedeCobrar && ve.debe;
  const resumen = [
    `${t.vehiculos} ${t.vehiculos === 1 ? "vehículo" : "vehículos"}`,
    ...(ve.debe ? [`${t.semanas} ${t.semanas === 1 ? "semana" : "semanas"} sin pagar`, ...(t.anios ? [`${t.anios} ${t.anios === 1 ? "año" : "años"} de volqueta sin pagar`] : [])] : []),
    ...(ve.pago ? [`${t.pagadas} ${t.pagadas === 1 ? "semana pagada" : "semanas pagadas"}`, ...(t.aniosPagados ? [`${t.aniosPagados} ${t.aniosPagados === 1 ? "año pagado" : "años pagados"} de volqueta`] : [])] : []),
  ].join(" · ");
  const vacio = delFiltro.length ? "Ningún vehículo coincide con la búsqueda."
    : filtro === "pagaron" ? "Nadie pagó semanas de esas fechas." : filtro === "deben" ? "Nadie debe semanas de esas fechas." : `No hay vehículos que paguen ${hojas ? "hoja de ruta" : "frecuencias"}.`;
  const columnas = 3 + (ve.debe ? 2 : 0) + (ve.pago ? 1 : 0) + (cobrar ? 1 : 0);

  return (
    <>
      <div className="field fr-buscar rep-ui">
        <label htmlFor="fr-q">Buscar por placa, código, móvil o titular</label>
        <input id="fr-q" name="q" className="input" type="search" autoComplete="off" spellCheck={false} value={texto} onChange={(e) => setTexto(e.target.value)} />
      </div>
      <p aria-live="polite" role="status" className="sr-only">{resumen}</p>
      <article className="rep-hoja rep-v" role="region" tabIndex={0} aria-label={titulo}>
        <header className="rep-cab">
          <div>
            <p className="rep-org">{c.org}</p>
            <h2 className="rep-titulo">{titulo}</h2>
            <p className="rep-periodo">Semanas por su lunes, del {formatearFecha(d.desde)} al {formatearFecha(d.hasta)}{texto.trim() ? ` · Búsqueda: «${texto.trim()}»` : ""}</p>
          </div>
        </header>
        <p className="kdx-resumen">{resumen}</p>
        <table className="rep-tbl">
          <thead><tr>
            <th scope="col">Placa</th>{hojas ? <th scope="col" className="c-opc">Línea</th> : <th scope="col" className="c-opc">Código</th>}<th scope="col">Titular</th>
            {ve.debe && <><th scope="col" className="num">Debe</th><th scope="col">Semanas que debe</th></>}
            {ve.pago && <th scope="col">Pagadas: semanas · recibo · cobrado el</th>}
            {cobrar && <th scope="col" className="rep-ui"><span className="sr-only">Cobrar</span></th>}
          </tr></thead>
          <tbody>
            {!vistas.length && <tr><td colSpan={columnas} className="vacio">{vacio}</td></tr>}
            {vistas.map((v) => {
              const placa = v.placa ? formatearPlaca(v.placa) : "Sin placa";
              // La búsqueda no conoce el código del vehículo: sin placa se busca por el nombre del titular.
              const href = `/cobrar?${new URLSearchParams({ v: v.vehiculo_id, q: v.placa ?? v.titular ?? "" })}`;
              const sePuede = cobrar && cuantasDebe(v) > 0;
              return (
                <tr key={v.vehiculo_id} className={sePuede ? "fr-fila" : undefined} onClick={sePuede ? (e) => alClicFila(e, href) : undefined}>
                  <th scope="row" className="mono">{placa}{v.movil && <span className="kdx-linea">Móvil {v.movil}</span>}</th>
                  <td className="c-opc">{hojas ? (v.linea ?? "—") : v.codigo}</td>
                  <td>{v.titular ?? "—"}</td>
                  {ve.debe && <><td className="num">{cuantasDebe(v) || ""}</td><td>{textoDebe(v.debe, d.gestion, v.revisar, v.nivelar)}</td></>}
                  {ve.pago && (
                    <td>{v.pagadas.map((p) => (
                      <span key={`${p.recibo}-${p.gestion}`} className="kdx-linea">
                        {textoPago(p, d.gestion)} · {verRecibos ? <Link prefetch={false} href={rutaRecibo(reciboConAnio(p.recibo, p.fecha))} className="mono">{p.recibo}</Link> : <span className="mono">{p.recibo}</span>} · {formatearFecha(p.fecha)}
                      </span>
                    ))}</td>
                  )}
                  {cobrar && <td className="rep-ui">{sePuede && <Link className="enlace" href={href} aria-label={`Cobrar a ${placa}`}>Cobrar</Link>}</td>}
                </tr>
              );
            })}
          </tbody>
        </table>
        <p className="kdx-resumen fr-total"><b>Total:</b> {resumen}</p>
        <footer className="rep-pie">{ve.debe && <p>{hojas
          ? "«Debe» cuenta las semanas ya empezadas sin hoja, desde que el vehículo está en servicio; de gestiones pasadas, las hojas que faltan para el mínimo."
          : "«Debe» cuenta las semanas ya empezadas sin pagar; la volqueta paga por año."}</p>}Emitido el {c.emitido} · {c.usuario}</footer>
      </article>
    </>
  );
}
