"use client";

import { useState } from "react";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import type { Estado } from "@/lib/accion";
import { formatearFecha } from "@/lib/buscar";
import { precioEn } from "@/lib/conceptos";
import { textoPrecio, type FilaDistribucion } from "@/lib/distribucion";
import { fechaReal } from "@/lib/fechas";
import { Reparto, cuadra, type FondoOpcion } from "../../conceptos/reparto";

type Modo = "fondo" | "reparto" | "ninguno";
const MODOS: [Modo, string][] = [["fondo", "Todo a un fondo"], ["reparto", "Repartir entre varios, en bolivianos"], ["ninguno", "Sin fondo fijo"]];

// Marca conceptos y les pone el mismo destino, con una fecha. La base guarda todos o ninguno.
export function Distribucion({ filas, fondos, hoy, accion }: { filas: FilaDistribucion[]; fondos: FondoOpcion[]; hoy: string; accion: (f: FormData) => Promise<Estado> }) {
  const [marcados, setMarcados] = useState<string[]>([]);
  const [modo, setModo] = useState<Modo>("fondo");
  const [fondo, setFondo] = useState("");
  const [rep, setRep] = useState<Record<string, string>>({});
  const [fecha, setFecha] = useState(hoy);

  const elegidos = filas.filter((f) => marcados.includes(f.codigo));
  const fechaOk = fechaReal(fecha) && fecha >= hoy;
  // Repartir pide que todos cuesten lo mismo ese día: el reparto suma el precio.
  const precios = elegidos.map((f) => ({ codigo: f.codigo, precio: fechaOk ? precioEn(f.precios, fecha) : f.precio }));
  const sinPrecio = precios.filter((p) => p.precio === null).map((p) => p.codigo);
  const objetivo = precios[0]?.precio ?? null;
  const problema = modo !== "reparto" || elegidos.length === 0 ? null
    : sinPrecio.length ? `Solo se reparte un concepto con precio fijo. Desmarca: ${sinPrecio.join(", ")}.`
    : precios.some((p) => p.precio !== objetivo) ? "Los conceptos marcados tienen precios distintos: reparte cada precio por separado." : null;
  const conCambio = fechaOk ? elegidos.filter((f) => f.programados.some((d) => d > fecha)) : [];
  const listo = elegidos.length > 0 && fechaOk && !problema && (modo === "ninguno" || (modo === "fondo" ? fondo !== "" : cuadra(rep, objetivo)));
  const marcar = (codigo: string, si: boolean) => setMarcados((m) => (si ? [...m, codigo] : m.filter((x) => x !== codigo)));

  return (
    <FormAccion accion={accion} ancho deshabilitado={!listo} alGuardar={() => { setMarcados([]); setRep({}); setFondo(""); setFecha(hoy); }}
      boton={elegidos.length === 0 ? "Cambiar" : elegidos.length === 1 ? "Cambiar 1 concepto" : `Cambiar ${elegidos.length} conceptos`}>
      <p className="hint frm-todo">Marca los conceptos que van al mismo lugar, elige el fondo y la fecha. Lo ya registrado no cambia.</p>
      <div className="cfg-scroll dis-tabla cfg-apilada frm-todo" role="region" aria-label="Fondo de cada concepto" tabIndex={0} data-campo="conceptos">
        <table className="cfg-tabla">
          <thead><tr><th scope="col"><span className="sr-only">Marcar</span></th><th scope="col">Concepto</th><th scope="col" className="imp">Precio</th><th scope="col">Hoy va a</th><th scope="col">Próximo cambio</th></tr></thead>
          <tbody>{filas.map((f) => {
            const id = `dis-${f.codigo}`, si = marcados.includes(f.codigo);
            return (
              <tr key={f.codigo} className={si ? "dis-si" : undefined}>
                <td className="dis-marca"><label htmlFor={id}><input id={id} type="checkbox" name="conceptos" value={f.codigo} checked={si} aria-labelledby={`${id}-n`} onChange={(e) => marcar(f.codigo, e.target.checked)} /></label></td>
                <td><label htmlFor={id} id={`${id}-n`}>{f.codigo} · {f.nombre}</label>{!f.activo && <span className="hint"> (inactivo)</span>}</td>
                <td className="imp" data-rotulo="Precio: ">{textoPrecio(f)}</td>
                <td data-rotulo="Hoy va a: ">{f.destino}</td>
                <td data-rotulo="Próximo cambio: ">{f.proximo ? `${formatearFecha(f.proximo.desde)}: ${f.proximo.destino}` : "—"}</td>
              </tr>
            );
          })}</tbody>
        </table>
      </div>
      <ErrorCampo name="conceptos" />
      <fieldset className="field cfg-modos frm-todo">
        <legend>A dónde van</legend>
        {MODOS.map(([m, t]) => <label key={m}><input type="radio" name="modo" value={m} checked={modo === m} onChange={() => setModo(m)} /> {t}</label>)}
      </fieldset>
      {modo === "fondo" && (
        <div className="field">
          <label htmlFor="dis-fondo">Fondo</label>
          <select id="dis-fondo" name="fondo" className="input" value={fondo} onChange={(e) => setFondo(e.target.value)} required>
            <option value="">Elige el fondo…</option>
            {fondos.map((f) => <option key={f.codigo} value={f.codigo}>{f.codigo} · {f.nombre}</option>)}
          </select>
          <ErrorCampo name="fondo" />
        </div>
      )}
      {modo === "reparto" && (problema || elegidos.length === 0
        ? <p className="hint cfg-alerta frm-todo" role="status">{problema ?? "Marca primero los conceptos que se reparten."}</p>
        : <div className="frm-todo"><Reparto fondos={fondos} valores={rep} onCambio={(c, v) => setRep((r) => ({ ...r, [c]: v }))} objetivo={objetivo} /></div>)}
      {modo === "ninguno" && <p className="hint frm-todo">En los ingresos de importe libre, el fondo se elige al registrar. Lo demás queda sin fondo en los informes.</p>}
      <Campo id="dis-desde" name="desde" type="date" etiqueta="Rige desde" required min={hoy} value={fecha} onChange={(e) => setFecha(e.target.value)}
        ayuda="Hoy o después. Si hoy ya hubo movimientos, puede que tenga que ser mañana." />
      {conCambio.length > 0 && (
        <div key={`${fecha} ${conCambio.map((f) => f.codigo)}`} className="field cfg-confirma frm-todo"><label><input type="checkbox" name="confirmo" value="si" /> Confirmo guardar así</label>
          <span className="hint cfg-alerta">{conCambio.map((f) => `${f.codigo} (${formatearFecha(f.programados.find((d) => d > fecha)!)})`).join(", ")}: ya {conCambio.length === 1 ? "tiene" : "tienen"} un cambio programado después de esa fecha. Desde ese día vuelve a mandar el programado.</span>
          <ErrorCampo name="confirmo" /></div>
      )}
    </FormAccion>
  );
}
