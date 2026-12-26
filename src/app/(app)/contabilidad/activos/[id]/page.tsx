import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { AvisoPagina } from "@/components/aviso-pagina";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { CAMPOS, tasaAnual, type Ficha as Vida } from "@/lib/activos";
import { ESTADOS } from "@/lib/activos-entrada";
import { hoyIso } from "@/lib/fechas";
import { rutaAsiento } from "@/lib/libros";
import { escribe } from "@/lib/menu";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { Pagina, Tabla } from "../../../configuracion/pagina";
import { asientoDe, exigirLectura, leerConfiguracion, type Activo, type Categoria } from "../datos";
import { FormActivo, FormAnularBaja, FormBaja } from "../form-activo";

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
          {escribe(rol) && activo.estado !== "baja" && <FormActivo activo={activo} categorias={categorias} />}
          <Historia h={h.data as Vida} />
          {escribe(rol) && activo.estado !== "baja" && (
            <>
              <h2 className="sec">Venta o baja</h2>
              <FormBaja activo={activo} recibos={(await leerConfiguracion(supabase)).recibos} hoy={hoyIso()} />
            </>
          )}
          {escribe(rol) && activo.estado === "baja" && <FormAnularBaja id={activo.id} />}
        </>
      }
    />
  );
}

function Datos({ a }: { a: Activo }) {
  const costo = aCentavos(Number(a.costo)), dep = aCentavos(Number(a.acumulada));
  return (
    <dl className="cta-datos">
      <dt>Estado</dt><dd>{ESTADOS[a.estado]}{a.baja_motivo && `: ${a.baja_motivo}`}</dd>
      <dt>Categoría</dt><dd>{a.categoria_nombre}{!a.deprecia && " · no se deprecia"}</dd>
      <dt>Compra</dt><dd>{formatearFecha(a.fecha_compra)}</dd>
      <dt>Disponible desde</dt><dd>{formatearFecha(a.en_uso_desde)}{a.en_uso_desde > hoyIso() && ": todavía no se deprecia"}</dd>
      <dt>Costo</dt><dd>Bs {formatearMonto(costo)}</dd>
      {a.deprecia && (
        <>
          <dt>Método</dt><dd>Línea recta</dd>
          <dt>Vida útil</dt><dd>{a.vida_util_anios ? `${a.vida_util_anios} años, ${a.vida_propia ? "propia de este activo" : "la de su categoría"}` : "Falta completar"}</dd>
          {a.vida_util_anios && <><dt>Tasa anual</dt><dd>{tasaAnual(a.vida_util_anios)}</dd></>}
          <dt>Valor residual</dt><dd>Bs {formatearMonto(aCentavos(Number(a.valor_residual)))}</dd>
        </>
      )}
      {a.deprecia && <><dt>Depreciado</dt><dd>Bs {formatearMonto(dep)}{a.depreciado_hasta && `, hasta el ${formatearFecha(a.depreciado_hasta)}`}</dd></>}
      {a.estado !== "baja" && <><dt>Valor neto</dt><dd><b>Bs {formatearMonto(costo - dep)}</b></dd></>}
      <dt>Ubicación</dt><dd>{a.ubicacion ?? "—"}</dd>
      <dt>Responsable</dt><dd>{a.responsable ?? "—"}</dd>
      <dt>Asiento de la compra</dt><dd>{a.asiento_id ? <Link href={rutaAsiento(a.asiento_id)}>{asientoDe(a)}</Link> : "—"}</dd>
      {a.baja_fecha && <><dt>{a.baja_recibo ? "Venta" : "Baja"}</dt><dd>
        {formatearFecha(a.baja_fecha)}{a.baja_recibo && `, recibo ${a.baja_recibo} por Bs ${formatearMonto(aCentavos(Number(a.baja_importe)))}`}.{" "}
        {a.baja_asiento_id ? <Link href={rutaAsiento(a.baja_asiento_id)}>Asiento {a.baja_asiento_numero}/{a.baja_fecha.slice(0, 4)}</Link> : "Sin asiento: nunca estuvo en los libros."}
      </dd></>}
    </dl>
  );
}

// Cada depreciación y cada cambio (lugar, responsable, estado), del más reciente al más viejo.
function Historia({ h }: { h: Vida }) {
  const valor = (campo: string, v: string | null) =>
    v === null ? "vacío" : campo === "estado" ? ESTADOS[v as keyof typeof ESTADOS] : campo === "costo" || campo === "dep_inicial" || campo === "valor_residual" ? `Bs ${formatearMonto(aCentavos(Number(v)))}` : /^(fecha_compra|baja_fecha|dep_inicial_hasta|en_uso_desde)$/.test(campo) ? formatearFecha(v) : v;
  return (
    <>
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
