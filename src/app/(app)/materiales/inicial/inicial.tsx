"use client";

import { useRouter } from "next/navigation";
import { Icono } from "@/components/icono";
import { INICIAL_VACIA, validarInicial } from "@/lib/inventario-entrada";
import type { DocInventario } from "@/lib/inventario-rpc";
import { PieEnvio, useEnvio } from "../../cuentas/use-envio";
import { consultarInicial, registrarInicial } from "../acciones";
import type { Formulario } from "../formularios";
import { Hecho } from "../hecho";

export function Inicial({ usuario, datos, puente }: { usuario: string; datos: Formulario | null; puente: string }) {
  const ir = useRouter();
  const envio = useEnvio<typeof INICIAL_VACIA, DocInventario>({
    llave: "existencia-inicial-pendiente", usuario, vacia: { ...INICIAL_VACIA, cuenta: puente }, que: "la existencia inicial",
    validar: (e) => validarInicial(e),
    registrar: registrarInicial,
    consultar: consultarInicial,
    alRechazar: () => ir.refresh(),
    trasDescartar: "articulo",
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;

  if (fase === "hecho" && doc) {
    return <Hecho doc={doc} que="Existencia inicial" detalle="" otra={() => { envio.nuevo(); ir.refresh(); }} otraTexto="Cargar otro artículo" />;
  }

  const contra = datos?.contrapartidas.find((c) => c.codigo === f.cuenta);
  const conFondo = contra?.clase === "ingreso" || contra?.clase === "gasto";
  return (
    <form className="frm cta-form" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(); }}>
      {!datos && <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudieron leer los artículos y las cuentas. <button type="button" className="enlace" onClick={() => ir.refresh()}>Volver a leer</button></span></p>}
      <div className="frm-campos">
        <div className="field">
          <label htmlFor={id("articulo")}>Artículo</label>
          <select id={id("articulo")} className="input" value={f.articulo} disabled={!editable} aria-invalid={invalido("articulo")} aria-describedby={desc("articulo")} onChange={(e) => poner({ articulo: e.target.value })}>
            <option value="">Elige el artículo</option>
            {datos?.materiales.filter((m) => m.activo && m.cantidad === 0).map((m) => <option key={m.codigo} value={m.codigo}>{m.nombre} ({m.unidad.toLowerCase()})</option>)}
          </select>
        </div>
        <div className="field">
          <label htmlFor={id("cantidad")}>Cantidad que hay</label>
          <input id={id("cantidad")} className="input num" inputMode="numeric" autoComplete="off" maxLength={6} value={f.cantidad} readOnly={!editable} aria-invalid={invalido("cantidad")} aria-describedby={desc("cantidad")} onChange={(e) => poner({ cantidad: e.target.value })} />
        </div>
        <div className="field">
          <label htmlFor={id("valor")}>Cuánto costaron en total (Bs)</label>
          <input id={id("valor")} className="input num" inputMode="decimal" autoComplete="off" value={f.valor} readOnly={!editable} aria-invalid={invalido("valor")} aria-describedby={desc("valor", id("valor-h"))} onChange={(e) => poner({ valor: e.target.value })} />
          <span id={id("valor-h")} className="hint">Lo que costaron, no el precio de venta.</span>
        </div>
        <div className="field">
          <label htmlFor={id("cuenta")}>Cuenta de contrapartida</label>
          <select id={id("cuenta")} className="input" value={f.cuenta} disabled={!editable} aria-invalid={invalido("cuenta")} aria-describedby={desc("cuenta", id("cuenta-h"))} onChange={(e) => poner({ cuenta: e.target.value, fondo: "" })}>
            <option value="">Elige la cuenta</option>
            {/* Las de inventario no sirven de contrapartida: la base las rechaza. */}
            {datos?.contrapartidas.filter((c) => !datos.materiales.some((m) => m.cuenta === c.codigo)).map((c) => <option key={c.codigo} value={c.codigo}>{c.codigo} · {c.nombre}</option>)}
          </select>
          <span id={id("cuenta-h")} className="hint">{puente && f.cuenta === puente ? "Es la cuenta puente de los saldos de apertura." : "De dónde viene ese valor; normalmente una cuenta de patrimonio."}</span>
        </div>
        {conFondo && (
          <div className="field">
            <label htmlFor={id("fondo")}>Fondo</label>
            <select id={id("fondo")} className="input" value={f.fondo} disabled={!editable} aria-invalid={invalido("fondo")} aria-describedby={desc("fondo")} onChange={(e) => poner({ fondo: e.target.value })}>
              <option value="">Elige el fondo</option>
              {datos?.fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.nombre}</option>)}
            </select>
          </div>
        )}
      </div>
      <PieEnvio envio={envio} boton="Cargar existencia inicial" />
    </form>
  );
}
