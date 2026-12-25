"use client";

import { useState } from "react";
import { Icono } from "@/components/icono";
import { aCentavos, formatearMonto, parsearMonto } from "@/lib/dinero";
import { LINEA_VACIA, leerLineas, RENDICION_VACIA, validarRendicion, type LineaRendicion } from "@/lib/obligaciones-entrada";
import { consultarRendicion, registrarRendicion } from "../acciones";
import { monto, simbolo } from "../comun";
import type { Catalogos, Ficha } from "../datos";
import { PieEnvio, useEnvio } from "../use-envio";

export function Rendicion({ ficha, catalogos, usuario, puede, alCambiar }: { ficha: Ficha; catalogos: Catalogos; usuario: string; puede: boolean; alCambiar: () => void }) {
  const cobrar = ficha.tipo === "cobrar";
  const saldo = aCentavos(Number(ficha.saldo));
  const envio = useEnvio({
    llave: `obl-rend-pendiente:${ficha.id}`, usuario, vacia: { ...RENDICION_VACIA, obligacion: ficha.id, clase: cobrar ? "rendicion" : "condonacion" },
    que: cobrar ? "la rendición o condonación" : "la condonación",
    validar: (e, reintento) => validarRendicion(e, reintento ? undefined : { saldo }),
    registrar: registrarRendicion,
    consultar: consultarRendicion,
    trasDescartar: "l0-importe",
    alRegistrar: alCambiar,
    alRechazar: alCambiar,
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;
  const [abierto, setAbierto] = useState(false);
  const anulado = !!doc && (doc.anulado || ficha.movimientos.some((m) => m.id === doc.movimiento_id && m.anulado));
  const lineas = leerLineas(f.lineas) ?? [LINEA_VACIA];
  const total = lineas.reduce((s, l) => s + (parsearMonto(l.importe) ?? 0), 0);
  const condona = f.clase === "condonacion";
  const titulo = cobrar ? "Rendir o condonar" : "Condonar";
  const ponerLineas = (l: LineaRendicion[]) => poner({ lineas: JSON.stringify(l) });
  const cambiar = (i: number, c: Partial<LineaRendicion>) => ponerLineas(lineas.map((l, j) => (j === i ? { ...l, ...c } : l)));
  const conFondo = (cuenta: string) => ["ingreso", "gasto"].includes(catalogos.contrapartidas.find((c) => c.codigo === cuenta)?.clase ?? "");

  if (!puede && fase === "edicion" && !envio.falla) return null;

  return (
    <details className="acc cta-acc" open={abierto || fase !== "edicion" || !!envio.falla} onToggle={(e) => setAbierto(e.currentTarget.open)}>
      <summary>{titulo}</summary>
      {fase === "hecho" && doc ? (
        <div role="status" className="cta-cuerpo cta-hecho">
          <p className={anulado ? "ok-pagina avisomsg" : "ok-pagina okmsg"}><Icono nombre={anulado ? "triangle-alert" : "check"} /><span>{anulado ? `El asiento N.º ${doc.asiento_numero} está anulado: la deuda no bajó.` : `Registrado con el asiento N.º ${doc.asiento_numero}. La deuda baja ${monto(doc.importe, doc.moneda)}.`}</span></p>
          <p><button type="button" className="btn btn-primary" autoFocus onClick={envio.nuevo}>Listo</button></p>
        </div>
      ) : (
        <form className="frm cta-cuerpo" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(); }}>
          <p className="hint">{cobrar
            ? "Rendir: la persona entrega los comprobantes de lo que gastó con el dinero; el vuelto se cobra aparte, con un cobro. Condonar: se le perdona lo que se indique. No se mueve dinero."
            : "Condonar: nos perdonan lo que se indique, o una garantía se retiene entera. No se mueve dinero."}</p>
          {cobrar && (
            <div className="field">
              <label htmlFor={id("clase")}>Qué es</label>
              <select id={id("clase")} className="input" value={f.clase} disabled={!editable} aria-invalid={invalido("clase")} aria-describedby={desc("clase")} onChange={(e) => poner({ clase: e.target.value })}>
                <option value="rendicion">Rendición de gastos</option>
                <option value="condonacion">Condonación</option>
              </select>
            </div>
          )}
          {lineas.map((l, i) => {
            const c = (k: string) => `l${i}-${k}`;
            return (
              <fieldset key={i} className="cta-linea" disabled={!editable}>
                <legend>Línea {i + 1}</legend>
                <div className="field"><label htmlFor={id(c("cuenta"))}>Cuenta</label>
                  <select id={id(c("cuenta"))} className="input" value={l.cuenta} aria-invalid={invalido(c("cuenta"))} aria-describedby={desc(c("cuenta"))} onChange={(e) => cambiar(i, { cuenta: e.target.value, fondo: "" })}>
                    <option value="">Elige la cuenta</option>
                    {catalogos.contrapartidas.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
                  </select></div>
                {conFondo(l.cuenta) && (
                  <div className="field"><label htmlFor={id(c("fondo"))}>Fondo</label>
                    <select id={id(c("fondo"))} className="input" value={l.fondo} aria-invalid={invalido(c("fondo"))} aria-describedby={desc(c("fondo"))} onChange={(e) => cambiar(i, { fondo: e.target.value })}>
                      <option value="">Elige el fondo</option>
                      {catalogos.fondos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nombre}</option>)}
                    </select></div>
                )}
                <div className="field"><label htmlFor={id(c("importe"))}>Importe ({simbolo(ficha.moneda)})</label>
                  <input id={id(c("importe"))} className="input num" inputMode="decimal" autoComplete="off" value={l.importe} aria-invalid={invalido(c("importe"))} aria-describedby={desc(c("importe"))} onChange={(e) => cambiar(i, { importe: e.target.value })} /></div>
                <div className="field"><label htmlFor={id(c("comprobante"))}>{condona ? "Acta o respaldo" : "Comprobante"}</label>
                  <input id={id(c("comprobante"))} className="input" maxLength={200} autoComplete="off" value={l.comprobante} aria-invalid={invalido(c("comprobante"))} aria-describedby={desc(c("comprobante"))} onChange={(e) => cambiar(i, { comprobante: e.target.value })} /></div>
                {lineas.length > 1 && <button type="button" className="enlace enlace-peligro" aria-label={`Quitar la línea ${i + 1}`} onClick={() => ponerLineas(lineas.filter((_, j) => j !== i))}>Quitar</button>}
              </fieldset>
            );
          })}
          {editable && lineas.length < 50 && <p><button type="button" id={id("lineas")} className="btn" onClick={() => ponerLineas([...lineas, LINEA_VACIA])}>Agregar línea</button></p>}
          <p className={total > saldo ? "eg-quedaria bad" : "hint"} role="status">
            Total {monto(total / 100, ficha.moneda)} de un saldo de {monto(ficha.saldo, ficha.moneda)}.{total > saldo ? " Lo gastado de más se registra aparte, como egreso." : total > 0 && total < saldo ? ` Quedarán ${monto((saldo - total) / 100, ficha.moneda)}.` : ""}
          </p>
          <div className="field">
            <label htmlFor={id("glosa")}>Glosa (opcional)</label>
            <input id={id("glosa")} className="input" maxLength={400} autoComplete="off" value={f.glosa} readOnly={!editable} aria-invalid={invalido("glosa")} aria-describedby={desc("glosa")} onChange={(e) => poner({ glosa: e.target.value })} />
          </div>
          <PieEnvio envio={envio} bloqueado={!puede} boton={`Registrar ${condona ? "condonación" : "rendición"}${total > 0 ? ` de ${simbolo(ficha.moneda)} ${formatearMonto(total)}` : ""}`} />
        </form>
      )}
    </details>
  );
}
