"use client";

import { useRouter } from "next/navigation";
import { Icono } from "@/components/icono";
import { CONTEO_VACIO, validarConteo } from "@/lib/inventario-entrada";
import type { DocInventario } from "@/lib/inventario-rpc";
import { PieEnvio, useEnvio } from "../../cuentas/use-envio";
import { consultarConteo, registrarConteo } from "../acciones";
import type { Formulario } from "../formularios";
import { Hecho } from "../hecho";

export function Contar({ usuario, datos }: { usuario: string; datos: Formulario | null }) {
  const ir = useRouter();
  const contrapartidas = (dif: number) => datos?.contrapartidas.filter((c) => c.clase === (dif < 0 ? "gasto" : "ingreso")) ?? [];
  const envio = useEnvio<typeof CONTEO_VACIO, DocInventario>({
    llave: "conteo-pendiente", usuario, vacia: CONTEO_VACIO, que: "el ajuste",
    // Si la existencia cambió, la cuenta elegida pudo quedar fuera de la lista: no se envía lo que ya no se ve.
    validar: (e) => validarConteo({ ...e, cuenta: !datos || contrapartidas(Number(e.contadas) - Number(e.quedan)).some((c) => c.codigo === e.cuenta) ? e.cuenta : "" }),
    registrar: registrarConteo,
    consultar: consultarConteo,
    alRechazar: () => ir.refresh(),
    trasDescartar: "articulo",
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;
  if (fase === "hecho" && doc) {
    return <Hecho doc={doc} que="Diferencia" detalle="" otra={() => { envio.nuevo(); ir.refresh(); }} otraTexto="Contar otro artículo" />;
  }

  const articulo = datos?.materiales.find((m) => m.codigo === f.articulo);
  // Con el envío por confirmar manda lo que viajó; mientras se edita, lo último leído.
  const quedan = editable ? articulo?.cantidad : Number(f.quedan);
  const contadas = /^\s*\d+\s*$/.test(f.contadas) ? Number(f.contadas) : null;
  const dif = contadas === null || quedan === undefined ? 0 : contadas - quedan;
  const cuentas = contrapartidas(dif);
  const campo = (k: "motivo" | "respaldo", etiqueta: string, ayuda: string) => (
    <div className="field">
      <label htmlFor={id(k)}>{etiqueta}</label>
      <input id={id(k)} className="input" autoComplete="off" maxLength={200} value={f[k]} readOnly={!editable} aria-invalid={invalido(k)} aria-describedby={desc(k, id(`${k}-h`))} onChange={(e) => poner({ [k]: e.target.value })} />
      <span id={id(`${k}-h`)} className="hint">{ayuda}</span>
    </div>
  );

  return (
    <form className="frm cta-form" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(editable ? { quedan: String(quedan ?? "") } : undefined); }}>
      {!datos && <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudieron leer los artículos y las cuentas. <button type="button" className="enlace" onClick={() => ir.refresh()}>Volver a leer</button></span></p>}
      <div className="frm-campos">
        <div className="field">
          <label htmlFor={id("articulo")}>Artículo</label>
          <select id={id("articulo")} className="input" value={f.articulo} disabled={!editable} aria-invalid={invalido("articulo")} aria-describedby={desc("articulo", id("articulo-h"))} onChange={(e) => poner({ articulo: e.target.value, valor: "", cuenta: "" })}>
            <option value="">Elige el artículo</option>
            {datos?.materiales.map((m) => <option key={m.codigo} value={m.codigo}>{m.nombre}</option>)}
          </select>
          <span id={id("articulo-h")} className="hint" role="status">{articulo && quedan !== undefined && <>Según el sistema quedan <b className="num">{quedan}</b>.</>}</span>
        </div>
        <div className="field">
          <label htmlFor={id("contadas")}>Unidades que contaste</label>
          <input id={id("contadas")} className="input num" inputMode="numeric" autoComplete="off" maxLength={6} value={f.contadas} readOnly={!editable} aria-invalid={invalido("contadas")} aria-describedby={desc("contadas", id("contadas-h"))} onChange={(e) => poner({ contadas: e.target.value, valor: "", cuenta: "" })} />
          <span id={id("contadas-h")} className="hint" role="status">{contadas === null || quedan === undefined ? "" : dif === 0 ? "Coincide: no hay nada que ajustar." : <>{dif < 0 ? "Faltan" : "Sobran"} <b className="num">{Math.abs(dif)}</b>, al costo promedio.</>}</span>
        </div>
        {dif > 0 && (f.valor !== "" || Number(articulo?.valor ?? 0) === 0) && (
          <div className="field">
            <label htmlFor={id("valor")}>Cuánto valen en total (Bs)</label>
            <input id={id("valor")} className="input num" inputMode="decimal" autoComplete="off" value={f.valor} readOnly={!editable} aria-invalid={invalido("valor")} aria-describedby={desc("valor", id("valor-h"))} onChange={(e) => poner({ valor: e.target.value })} />
            <span id={id("valor-h")} className="hint">Lo que costaron. No quedaba ninguna con valor para calcularlo.</span>
          </div>
        )}
        {campo("motivo", "Motivo", "Rotura, pérdida, error de conteo… Sin nombres: sale en el Libro Diario.")}
        {campo("respaldo", "Respaldo", "Acta, nota o informe.")}
        {dif !== 0 && (
          <>
            <div className="field">
              <label htmlFor={id("cuenta")}>{dif < 0 ? "Cuenta del gasto" : "Cuenta del ingreso"}</label>
              <select id={id("cuenta")} className="input" value={f.cuenta} disabled={!editable} aria-invalid={invalido("cuenta")} aria-describedby={desc("cuenta")} onChange={(e) => poner({ cuenta: e.target.value })}>
                <option value="">Elige la cuenta</option>
                {cuentas.map((c) => <option key={c.codigo} value={c.codigo}>{c.codigo} · {c.nombre}</option>)}
              </select>
            </div>
            <div className="field">
              <label htmlFor={id("fondo")}>Fondo</label>
              <select id={id("fondo")} className="input" value={f.fondo} disabled={!editable} aria-invalid={invalido("fondo")} aria-describedby={desc("fondo")} onChange={(e) => poner({ fondo: e.target.value })}>
                <option value="">Elige el fondo</option>
                {datos?.fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.nombre}</option>)}
              </select>
            </div>
          </>
        )}
      </div>
      <PieEnvio envio={envio} boton={dif < 0 ? "Registrar el faltante" : dif > 0 ? "Registrar el sobrante" : "Registrar el ajuste"} />
    </form>
  );
}
