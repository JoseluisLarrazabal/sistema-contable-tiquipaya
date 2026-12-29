"use client";

import { useRouter } from "next/navigation";
import { Icono } from "@/components/icono";
import { aCentavos, formatearBs, parsearMonto } from "@/lib/dinero";
import { CONTEO_VACIO, validarConteo } from "@/lib/inventario-entrada";
import type { DocInventario } from "@/lib/inventario-rpc";
import { PieEnvio, useEnvio } from "../../cuentas/use-envio";
import { consultarConteo, registrarConteo } from "../acciones";
import type { Formulario } from "../formularios";
import { Hecho } from "../hecho";

export function Contar({ usuario, datos, articulo: elegido, que }: { usuario: string; datos: Formulario | null; articulo: string; que: "valor" | "unidades" }) {
  const ir = useRouter();
  const contrapartidas = (dif: number) => datos?.contrapartidas.filter((c) => c.clase === (dif < 0 ? "gasto" : "ingreso")) ?? [];
  // Negativo: falta o vale menos (gasto). Positivo: sobra o vale más (ingreso).
  const signo = (e: typeof CONTEO_VACIO) => (e.que === "valor" ? (parsearMonto(e.valor) ?? aCentavos(Number(e.valen))) - aCentavos(Number(e.valen)) : Number(e.contadas) - Number(e.quedan));
  const envio = useEnvio<typeof CONTEO_VACIO, DocInventario>({
    llave: "conteo-pendiente", usuario, vacia: { ...CONTEO_VACIO, articulo: elegido, que }, que: "el ajuste",
    // Si la existencia cambió, la cuenta elegida pudo quedar fuera de la lista: no se envía lo que ya no se ve.
    validar: (e) => validarConteo({ ...e, cuenta: !datos || contrapartidas(signo(e)).some((c) => c.codigo === e.cuenta) ? e.cuenta : "" }),
    registrar: registrarConteo,
    consultar: consultarConteo,
    alRechazar: () => ir.refresh(),
    trasDescartar: "articulo",
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;
  if (fase === "hecho" && doc) {
    return <Hecho doc={doc} que={f.que !== "valor" ? "Diferencia" : signo(f) < 0 ? "Baja de valor" : "Subida de valor"} detalle="" otra={() => { envio.nuevo(); if (elegido) ir.push("/materiales/contar"); else ir.refresh(); }} otraTexto={f.que === "valor" ? "Corregir otro artículo" : "Contar otro artículo"} />;
  }

  const articulo = datos?.materiales.find((m) => m.codigo === f.articulo);
  // Con el envío por confirmar manda lo que viajó; mientras se edita, lo último leído.
  const quedan = editable ? articulo?.cantidad : Number(f.quedan);
  const contadas = /^\s*\d+\s*$/.test(f.contadas) ? Number(f.contadas) : null;
  const dif = contadas === null || quedan === undefined ? 0 : contadas - quedan;
  const porValor = f.que === "valor";
  const valen = editable ? articulo?.valor : Number(f.valen);
  const nuevo = parsearMonto(f.valor);
  const cambio = !porValor || valen === undefined || !nuevo || !quedan ? 0 : nuevo - aCentavos(Number(valen));
  const sentido = porValor ? cambio : dif;
  const cuentas = contrapartidas(sentido);
  const cadaUna = (centavos: number) => formatearBs(Math.round(centavos / (quedan ?? 1)));
  const campo = (k: "motivo" | "respaldo", etiqueta: string, ayuda: string) => (
    <div className="field">
      <label htmlFor={id(k)}>{etiqueta}</label>
      <input id={id(k)} className="input" autoComplete="off" maxLength={200} value={f[k]} readOnly={!editable} aria-invalid={invalido(k)} aria-describedby={desc(k, id(`${k}-h`))} onChange={(e) => poner({ [k]: e.target.value })} />
      <span id={id(`${k}-h`)} className="hint">{ayuda}</span>
    </div>
  );

  return (
    <form className="frm cta-form" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(editable ? { quedan: String(quedan ?? ""), valen: String(valen ?? "") } : undefined); }}>
      {!datos && <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudieron leer los artículos y las cuentas. <button type="button" className="enlace" onClick={() => ir.refresh()}>Volver a leer</button></span></p>}
      <fieldset className="eg-ben" disabled={!editable}>
        <legend>¿Qué quieres corregir?</legend>
        <div className="eg-modo">
          <label><input type="radio" name={id("que")} checked={!porValor} onChange={() => poner({ que: "unidades", valor: "", cuenta: "" })} />La cantidad</label>
          <label><input type="radio" name={id("que")} checked={porValor} onChange={() => poner({ que: "valor", contadas: "", valor: "", cuenta: "" })} />El costo</label>
        </div>
      </fieldset>
      <div className="frm-campos">
        <div className="field">
          <label htmlFor={id("articulo")}>Artículo</label>
          <select id={id("articulo")} className="input" value={f.articulo} disabled={!editable} aria-invalid={invalido("articulo")} aria-describedby={desc("articulo", id("articulo-h"))} onChange={(e) => poner({ articulo: e.target.value, valor: "", cuenta: "" })}>
            <option value="">Elige el artículo</option>
            {datos?.materiales.map((m) => <option key={m.codigo} value={m.codigo}>{m.nombre} ({m.unidad.toLowerCase()})</option>)}
          </select>
          <span id={id("articulo-h")} className="hint" role="status">
            {!articulo || quedan === undefined ? null : !porValor ? <>Según el sistema quedan <b className="num">{quedan}</b>.</>
              : quedan === 0 ? "No queda ninguna unidad: no hay nada que valorar."
              : <>Quedan <b className="num">{quedan}</b>, valen <b className="num">{formatearBs(aCentavos(Number(valen)))}</b> en total: <b className="num">{cadaUna(aCentavos(Number(valen)))}</b> cada una.</>}
          </span>
        </div>
        {porValor ? (
          <div className="field">
            <label htmlFor={id("valor")}>Costo total correcto (Bs)</label>
            <input id={id("valor")} className="input num" inputMode="decimal" autoComplete="off" value={f.valor} readOnly={!editable} aria-invalid={invalido("valor")} aria-describedby={desc("valor", id("valor-h"))} onChange={(e) => poner({ valor: e.target.value, cuenta: "" })} />
            <span id={id("valor-h")} className="hint" role="status">
              {!nuevo || !quedan ? "Lo que valen en total las unidades que quedan." : cambio === 0 ? "Es el valor que ya tienen: no hay nada que ajustar." : <>{cambio < 0 ? "Baja" : "Sube"} <b className="num">{formatearBs(Math.abs(cambio))}</b>. Cada una quedará en <b className="num">{cadaUna(nuevo)}</b>.</>}
            </span>
          </div>
        ) : <div className="field">
          <label htmlFor={id("contadas")}>Cantidad que contaste</label>
          <input id={id("contadas")} className="input num" inputMode="numeric" autoComplete="off" maxLength={6} value={f.contadas} readOnly={!editable} aria-invalid={invalido("contadas")} aria-describedby={desc("contadas", id("contadas-h"))} onChange={(e) => poner({ contadas: e.target.value, valor: "", cuenta: "" })} />
          <span id={id("contadas-h")} className="hint" role="status">{contadas === null || quedan === undefined ? "" : dif === 0 ? "Coincide: no hay nada que ajustar." : <>{dif < 0 ? "Faltan" : "Sobran"} <b className="num">{Math.abs(dif)}</b>, al costo promedio.</>}</span>
        </div>}
        {dif > 0 && (f.valor !== "" || Number(articulo?.valor ?? 0) === 0) && (
          <div className="field">
            <label htmlFor={id("valor")}>Cuánto costaron en total (Bs)</label>
            <input id={id("valor")} className="input num" inputMode="decimal" autoComplete="off" value={f.valor} readOnly={!editable} aria-invalid={invalido("valor")} aria-describedby={desc("valor", id("valor-h"))} onChange={(e) => poner({ valor: e.target.value })} />
            <span id={id("valor-h")} className="hint">Lo que costaron. No quedaba ninguna con valor para calcularlo.</span>
          </div>
        )}
        {campo("motivo", "Motivo", `${porValor ? "Costo mal cargado, pérdida de valor" : "Rotura, pérdida, error de conteo"}… Sin nombres: sale en el Libro Diario.`)}
        {campo("respaldo", "Respaldo", "Acta, nota o informe.")}
        {sentido !== 0 && (
          <>
            <div className="field">
              <label htmlFor={id("cuenta")}>{sentido < 0 ? "Cuenta del gasto" : "Cuenta del ingreso"}</label>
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
      {porValor && <p className="hint">Lo ya vendido no cambia; el costo nuevo vale desde ahora.</p>}
      <PieEnvio envio={envio} boton={!sentido ? "Registrar el ajuste" : porValor ? "Registrar el nuevo valor" : sentido < 0 ? "Registrar el faltante" : "Registrar el sobrante"} />
    </form>
  );
}
