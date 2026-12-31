import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { AvisoPagina } from "@/components/aviso-pagina";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { CAMPOS, detalleMovimiento, MOVIMIENTOS, tasaAnual, valores, type Ficha as Vida } from "@/lib/activos";
import { ESTADOS } from "@/lib/activos-entrada";
import { hoyIso } from "@/lib/fechas";
import { rutaAsiento } from "@/lib/libros";
import { escribe } from "@/lib/menu";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { Pagina, Tabla } from "../../../configuracion/pagina";
import { ComprobanteCompra } from "../comprobante-compra";
import { asientoDe, exigirLectura, leerConfiguracion, type Activo, type Categoria } from "../datos";
import { FormActivo, FormAnularBaja, FormAnularMovimiento, FormBaja, FormDeterioro, FormMejora, FormReclasificar } from "../form-activo";

export const metadata = { title: "Activo" };

export default function Page({ params }: PageProps<"/contabilidad/activos/[id]">) {
  return (
    <Suspense fallback={null}>
      <Ficha params={params} />
    </Suspense>
  );
}

async function Ficha({ params }: { params: PageProps<"/contabilidad/activos/[id]">["params"] }) {
  const id = (await params).id;
  if (!UUID.test(id)) notFound();
  const supabase = await crearCliente();
  const [r, c, h] = await Promise.all([supabase.rpc("activos_fijos").eq("id", id), supabase.rpc("activo_categorias"), supabase.rpc("activo_historial", { p_id: id })]);
  exigirLectura(r.error ?? c.error);
  const activo = ((r.data ?? []) as Activo[])[0];
  if (!activo) notFound();
  exigirLectura(h.error);
  const categorias = (c.data ?? []) as Categoria[];
  return (
    <Pagina
      titulo={`${activo.codigo} · ${activo.nombre}`}
      volver={{ href: "/contabilidad/activos", texto: "Activos fijos" }}
      hijo={async (rol) =>
        <>
          <AvisoPagina />
          <Datos a={activo} />
          {escribe(rol) && activo.compra_operacion_id && <ComprobanteCompra operacion={activo.compra_operacion_id} comprobante={activo.compra_comprobante!} anulable={!activo.compra_anulada} />}
          {escribe(rol) && activo.estado !== "baja" && <FormActivo activo={activo} categorias={categorias} />}
          <Historia h={h.data as Vida} anula={escribe(rol) && activo.estado !== "baja"} />
          {escribe(rol) && activo.estado !== "baja" && (
            <>
              <h2 className="sec">Mejora, reclasificación y deterioro</h2>
              <FormMejora activo={activo} />
              <FormReclasificar activo={activo} categorias={categorias} hoy={hoyIso()} />
              <FormDeterioro activo={activo} hoy={hoyIso()} />
              <h2 className="sec">Venta o baja</h2>
              <FormBaja activo={activo} recibos={(await leerConfiguracion(supabase)).recibos} hoy={hoyIso()} />
            </>
          )}
          {escribe(rol) && activo.estado === "baja" && !activo.compra_anulada && <FormAnularBaja id={activo.id} />}
        </>
      }
    />
  );
}

function Datos({ a }: { a: Activo }) {
  const costo = aCentavos(Number(a.costo)), dep = aCentavos(Number(a.acumulada)), mejoras = aCentavos(Number(a.mejoras)), deterioro = aCentavos(Number(a.deterioro));
  return (
    <dl className="cta-datos">
      <dt>Estado</dt><dd>{ESTADOS[a.estado]}{a.baja_motivo && `: ${a.baja_motivo}`}</dd>
      <dt>Categoría</dt><dd>{a.categoria_nombre}{!a.deprecia && " · no se deprecia"}</dd>
      <dt>Compra</dt><dd>{formatearFecha(a.fecha_compra)}</dd>
      <dt>Disponible desde</dt><dd>{formatearFecha(a.en_uso_desde)}{a.en_uso_desde > hoyIso() && ": todavía no se deprecia"}</dd>
      <dt>{mejoras > 0 ? "Costo de compra" : "Costo"}</dt><dd>Bs {formatearMonto(costo)}</dd>
      {mejoras > 0 && <><dt>Mejoras</dt><dd>Bs {formatearMonto(mejoras)}</dd><dt>Costo total</dt><dd>Bs {formatearMonto(valores(a).costo)}</dd></>}
      {a.deprecia && (
        <>
          <dt>Método</dt><dd>Línea recta</dd>
          <dt>Vida útil</dt><dd>{a.vida_util_anios ? `${a.vida_util_anios} años, ${a.vida_propia ? "propia de este activo" : "la de su categoría"}` : "Falta completar"}</dd>
          {a.vida_util_anios && <><dt>Tasa anual</dt><dd>{tasaAnual(a.vida_util_anios)}</dd></>}
          <dt>Valor residual</dt><dd>Bs {formatearMonto(aCentavos(Number(a.valor_residual)))}</dd>
        </>
      )}
      {a.deprecia && <><dt>Depreciado</dt><dd>Bs {formatearMonto(dep)}{a.depreciado_hasta && `, hasta el ${formatearFecha(a.depreciado_hasta)}`}</dd></>}
      {deterioro > 0 && <><dt>Deterioro</dt><dd>Bs {formatearMonto(deterioro)}</dd></>}
      {a.estado !== "baja" && <><dt>Valor neto</dt><dd><b>Bs {formatearMonto(valores(a).neto)}</b></dd></>}
      <dt>Ubicación</dt><dd>{a.ubicacion ?? "—"}</dd>
      <dt>Responsable</dt><dd>{a.responsable ?? "—"}</dd>
      {a.compra_comprobante && <><dt>Comprobante de la compra</dt><dd>{a.compra_comprobante}{a.compra_anulada && " (anulado)"}</dd></>}
      <dt>Asiento de la compra</dt><dd>{a.asiento_id ? <Link href={rutaAsiento(a.asiento_id)}>{asientoDe(a)}</Link> : "—"}</dd>
      {a.compra_anulada && <><dt>Compra anulada</dt><dd>{formatearFecha(a.baja_fecha!)}. El dinero volvió a la caja y el activo ya no cuenta; si se compró, regístralo de nuevo.</dd></>}
      {a.baja_fecha && !a.compra_anulada && <><dt>{a.baja_recibo ? "Venta" : "Baja"}</dt><dd>
        {formatearFecha(a.baja_fecha)}{a.baja_recibo && `, recibo ${a.baja_recibo} por Bs ${formatearMonto(aCentavos(Number(a.baja_importe)))}`}.{" "}
        {a.baja_asiento_id ? <Link href={rutaAsiento(a.baja_asiento_id)}>Asiento {a.baja_asiento_numero}/{a.baja_fecha.slice(0, 4)}</Link> : "Sin asiento: nunca estuvo en los libros."}
      </dd></>}
    </dl>
  );
}

// Cada mejora, reclasificación, deterioro, depreciación y cambio (lugar, responsable, estado), del más reciente al más viejo.
// Solo se anula el último movimiento vigente: los demás esperan a que ese se anule.
function Historia({ h, anula }: { h: Vida; anula: boolean }) {
  const ultimo = h.movimientos.find((m) => !m.anulada);
  const valor = (campo: string, v: string | null) =>
    v === null ? "vacío" : campo === "estado" ? ESTADOS[v as keyof typeof ESTADOS] : campo === "costo" || campo === "dep_inicial" || campo === "valor_residual" ? `Bs ${formatearMonto(aCentavos(Number(v)))}` : /^(fecha_compra|baja_fecha|dep_inicial_hasta|en_uso_desde)$/.test(campo) ? formatearFecha(v) : v;
  return (
    <>
      {h.movimientos.length > 0 && (
        <>
          <h2 className="sec">Mejoras, reclasificaciones y deterioro</h2>
          <Tabla etiqueta="Mejoras, reclasificaciones y deterioro" ancha>
            <thead><tr><th scope="col">Fecha</th><th scope="col">Qué</th><th scope="col">Detalle</th><th scope="col" className="num">Importe Bs</th><th scope="col" className="num">Asiento</th><th scope="col">Quién</th></tr></thead>
            <tbody>
              {h.movimientos.map((m) => (
                <tr key={m.id}>
                  <td>{formatearFecha(m.fecha)}</td>
                  <td>{MOVIMIENTOS[m.tipo]}{m.anulada && <span className="tag-void">Anulado</span>}</td>
                  <td>{detalleMovimiento(m)}{m.vida && `. Vida útil: ${m.vida} años`}{m.anulada && `. Se anuló: ${m.anulada}`}</td>
                  <td className="num">{formatearMonto(aCentavos(m.importe))}</td>
                  <td className="num">{m.asiento_id ? <Link href={rutaAsiento(m.asiento_id)}>{m.asiento}/{m.fecha.slice(0, 4)}</Link> : "—"}</td>
                  <td>{m.quien ?? "—"}</td>
                </tr>
              ))}
            </tbody>
          </Tabla>
          {anula && ultimo && <FormAnularMovimiento key={ultimo.id} id={ultimo.id} tipo={ultimo.tipo} texto={`${ultimo.tipo === "deterioro" ? "el deterioro" : `la ${MOVIMIENTOS[ultimo.tipo].toLowerCase()}`} del ${formatearFecha(ultimo.fecha)}`} />}
        </>
      )}
      {h.depreciaciones.length > 0 && (
        <details className="acc">
          <summary>Depreciación registrada ({h.depreciaciones.length})</summary>
          <Tabla etiqueta="Depreciación registrada">
            <thead><tr><th scope="col">Hasta</th><th scope="col" className="num">Meses</th><th scope="col" className="num">Importe Bs</th><th scope="col" className="num">Asiento</th></tr></thead>
            <tbody>
              {h.depreciaciones.map((d) => (
                <tr key={d.hasta}>
                  <td>{formatearFecha(d.hasta)}</td><td className="num">{d.meses}</td><td className="num">{formatearMonto(aCentavos(d.importe))}</td>
                  <td className="num"><Link href={rutaAsiento(d.asiento_id)}>{d.asiento}/{d.hasta.slice(0, 4)}</Link></td>
                </tr>
              ))}
            </tbody>
          </Tabla>
        </details>
      )}
      {h.cambios.length > 0 && (
        <details className="acc">
          <summary>Cambios y traslados ({h.cambios.length})</summary>
          <Tabla etiqueta="Cambios y traslados">
            <thead><tr><th scope="col">Cuándo</th><th scope="col">Qué cambió</th><th scope="col">Quién</th></tr></thead>
            <tbody>
              {h.cambios.map((c) => (
                <tr key={c.cuando}>
                  <td>{new Date(c.cuando).toLocaleString("es-BO", { timeZone: "America/La_Paz", dateStyle: "short", timeStyle: "short" })}</td>
                  <td>{c.campos.map((x) => `${CAMPOS[x.campo] ?? x.campo}: de ${valor(x.campo, x.antes)} a ${valor(x.campo, x.despues)}`).join(". ")}{c.motivo && `. Motivo: ${c.motivo}`}</td>
                  <td>{c.quien ?? "—"}</td>
                </tr>
              ))}
            </tbody>
          </Tabla>
        </details>
      )}
    </>
  );
}
