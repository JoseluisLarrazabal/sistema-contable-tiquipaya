"use client";

import { useState } from "react";
import Link from "next/link";
import { CajaBusqueda } from "@/components/caja-busqueda";
import { Icono } from "@/components/icono";
import { RECLAS_VACIA, validarReclas } from "@/lib/obligaciones-entrada";
import { consultarReclas, registrarReclas } from "../acciones";
import { monto } from "../comun";
import type { Catalogos, Ficha } from "../datos";
import { PieEnvio, useEnvio } from "../use-envio";

// Corrige una deuda cargada en otra cuenta o a otra persona: el saldo pasa a una deuda nueva y lo ya pagado se queda en esta.
export function Reclasificar({ ficha, catalogos, usuario, puede, alCambiar }: { ficha: Ficha; catalogos: Catalogos; usuario: string; puede: boolean; alCambiar: () => void }) {
  const envio = useEnvio({
    llave: `obl-reclas-pendiente:${ficha.id}`, usuario, vacia: { ...RECLAS_VACIA, obligacion: ficha.id }, que: "el traslado",
    validar: (e) => validarReclas(e),
    registrar: registrarReclas,
    consultar: consultarReclas,
    trasDescartar: "cuenta",
    alRegistrar: alCambiar,
    alRechazar: alCambiar,
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;
  const [abierto, setAbierto] = useState(false);
  const [persona, setPersona] = useState("");
  if (!puede && fase === "edicion" && !envio.falla) return null;
  const cuentas = catalogos.deuda.filter((c) => c.tipo === ficha.tipo && c.moneda === ficha.moneda && c.cuenta_codigo !== ficha.cuenta);

  return (
    <details className="acc cta-acc" open={abierto || fase !== "edicion" || !!envio.falla} onToggle={(e) => setAbierto(e.currentTarget.open)}>
      <summary>Pasar a otra cuenta o persona</summary>
      {fase === "hecho" && doc ? (
        <div role="status" className="cta-cuerpo cta-hecho">
          <p className="ok-pagina okmsg"><Icono nombre="check" /><span>El saldo, {monto(doc.importe, doc.moneda)}, pasó a la deuda <Link href={`/cuentas/${doc.obligacion_id}`}>{doc.codigo}</Link>, con el asiento N.º {doc.asiento_numero}.</span></p>
          <p><button type="button" className="btn btn-primary" autoFocus onClick={envio.nuevo}>Listo</button></p>
        </div>
      ) : (
        <form className="frm cta-cuerpo" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(fase === "pendiente" ? undefined : { saldo: String(ficha.saldo) }); }}>
          <p className="hint">Para una deuda que se cargó en otra cuenta o a nombre de otra persona. El saldo, {monto(ficha.saldo, ficha.moneda)}, pasa a una deuda nueva con las cuotas que faltan; lo ya {ficha.tipo === "cobrar" ? "cobrado" : "pagado"} se queda en esta. No se mueve dinero. Si te equivocas, anula el origen de la deuda nueva mientras no tenga movimientos.</p>
          <div className="field">
            <label htmlFor={id("cuenta")}>Cuenta</label>
            <select id={id("cuenta")} className="input" value={f.cuenta} disabled={!editable} aria-invalid={invalido("cuenta")} aria-describedby={desc("cuenta")} onChange={(e) => poner({ cuenta: e.target.value })}>
              <option value="">La misma, {ficha.cuenta}</option>
              {cuentas.map((c) => <option key={c.cuenta_codigo} value={c.cuenta_codigo}>{c.cuenta_codigo} · {c.nombre}</option>)}
            </select>
          </div>
          <fieldset className="eg-ben" disabled={!editable}>
            <legend>Persona</legend>
            <CajaBusqueda etiqueta="Pasar a otra persona (opcional)" placeholder="Nombre, documento, código o placa" unaPorPersona ocupado={!editable}
              errorId={invalido("persona") ? id("falla") : undefined}
              alElegir={(x) => { setPersona(`${x.nombre} · Cód. ${x.persona_codigo}`); poner({ persona: x.persona_id }); }}
              alEditar={() => { setPersona(""); poner({ persona: "" }); }} />
            <p className="hint" role="status">{persona ? `Pasa a ${persona}.` : f.persona ? "Pasa a la persona que elegiste antes." : `Sigue a nombre de ${ficha.persona}.`}</p>
          </fieldset>
          <div className="field">
            <label htmlFor={id("motivo")}>Motivo</label>
            <input id={id("motivo")} className="input" maxLength={200} autoComplete="off" value={f.motivo} readOnly={!editable} aria-invalid={invalido("motivo")} aria-describedby={desc("motivo")} onChange={(e) => poner({ motivo: e.target.value })} />
          </div>
          <div className="field">
            <label htmlFor={id("respaldo")}>Respaldo</label>
            <input id={id("respaldo")} className="input" maxLength={200} autoComplete="off" value={f.respaldo} readOnly={!editable} aria-invalid={invalido("respaldo")} aria-describedby={desc("respaldo", id("respaldo-h"))} onChange={(e) => poner({ respaldo: e.target.value })} />
            <span id={id("respaldo-h")} className="hint">Acta, nota o informe. Sin nombres: sale en el Libro Diario.</span>
          </div>
          <PieEnvio envio={envio} bloqueado={!puede} boton={`Pasar ${monto(ficha.saldo, ficha.moneda)}`} />
        </form>
      )}
    </details>
  );
}
