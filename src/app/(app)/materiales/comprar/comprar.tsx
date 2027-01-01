"use client";

import { useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { Combobox } from "@/components/combobox";
import { Icono } from "@/components/icono";
import { FechaTexto } from "@/components/fecha-texto";
import { formatearMonto, parsearMonto } from "@/lib/dinero";
import { cambiarLinea, COMPRA_VACIA, leerLineas, validarCompra, type LineaCompra } from "@/lib/inventario-entrada";
import type { DocInventario } from "@/lib/inventario-rpc";
import { PieEnvio, useEnvio } from "../../cuentas/use-envio";
import { consultarCompra, registrarCompra } from "../acciones";
import type { Formulario } from "../formularios";
import { Hecho } from "../hecho";
import { EntraA, useCajas } from "../../caja/entra-a";
import { cajaElegida, type CajaCobro } from "@/lib/cajas-cobro";

const BLANCA: LineaCompra = { articulo: "", cantidad: "", unitario: "", importe: "" };

export function Comprar({ usuario, datos, cajas: leidas }: { usuario: string; datos: Formulario | null; cajas: CajaCobro[] | null }) {
  const [proveedor, setProveedor] = useState("");
  const buscador = useRef<ControlBusqueda>(null);
  const ir = useRouter();

  const envio = useEnvio<typeof COMPRA_VACIA, DocInventario>({
    llave: "compra-material-pendiente", usuario, vacia: COMPRA_VACIA, que: "la compra",
    validar: (e) => validarCompra(e),
    registrar: registrarCompra,
    consultar: consultarCompra,
    alRechazar: () => ir.refresh(),
    alRestaurar: (p) => setProveedor(p?.nombre ?? ""),
    trasDescartar: "lineas",
    enfocar: { lineas: () => document.querySelector<HTMLInputElement>(".inv-linea input")?.focus(), persona: () => buscador.current?.enfocar() },
  });
  const { f, poner, editable, fase, doc, id, invalido, desc } = envio;

  const escritas = leerLineas(f.lineas);
  const lineas = escritas.length ? escritas : [BLANCA];
  const cambiar = (nuevas: LineaCompra[]) => poner({ lineas: JSON.stringify(nuevas) });
  const total = lineas.reduce((s, l) => s + (parsearMonto(l.importe) ?? 0), 0);
  const credito = f.forma === "credito";
  const articulos = datos?.materiales.filter((m) => m.activo) ?? [];
  const cuentas = datos?.deuda.filter((c) => c.tipo === "pagar" && c.moneda === "BOB") ?? [];

  const cajas = useCajas(leidas);
  const caja = fase === "edicion" ? cajaElegida(cajas, "ingresos", "BOB", f.caja) : f.caja;

  function otra() {
    envio.nuevo();
    setProveedor("");
    buscador.current?.limpiar();
    ir.refresh();
  }

  if (fase === "hecho" && doc) {
    return <Hecho doc={doc} que="Compra" detalle={credito ? "Quedó como deuda por pagar." : "Salió de la caja general."} otra={otra} otraTexto="Registrar otra" />;
  }

  return (
    <form className="frm cta-form" noValidate onSubmit={(e) => { e.preventDefault(); void envio.enviar(fase === "edicion" ? { caja } : undefined); }}>
      {!datos && <p className="eg-aviso" role="alert"><Icono nombre="triangle-alert" /><span>No se pudieron leer los artículos y las cuentas. <button type="button" className="enlace" onClick={() => ir.refresh()}>Volver a leer</button></span></p>}
      <fieldset className="eg-ben" disabled={!editable}>
        <legend>¿Cómo se paga?</legend>
        <div className="eg-modo">
          <label><input type="radio" name="forma" checked={!credito} onChange={() => poner({ forma: "contado", cuenta: "", vencimiento: "" })} />Al contado, de la caja general</label>
          <label><input type="radio" name="forma" checked={credito} onChange={() => poner({ forma: "credito" })} />Al crédito</label>
        </div>
        {!credito && <EntraA cajas={cajas} etiqueta="Sale de" valor={caja} fijo={!editable} onChange={(c) => poner({ caja: c })} />}
      </fieldset>

      <fieldset className="eg-ben" disabled={!editable}>
        <legend>Qué se compró</legend>
        <p className="hint">El costo unitario admite hasta 4 decimales (33,3333); el total se redondea a centavos.</p>
        {lineas.map((l, i) => {
          const poneren = (c: Partial<LineaCompra>) => cambiar(lineas.map((x, n) => (n === i ? cambiarLinea(x, c) : x)));
          const attr = { "aria-invalid": invalido("lineas"), "aria-describedby": desc("lineas") };
          return (
            <div className="inv-linea" key={i}>
              <div className="field">
                <label htmlFor={id(`a${i}`)}>Artículo</label>
                <Combobox id={id(`a${i}`)} value={l.articulo} {...attr} vacio="Elige el artículo" onChange={(articulo) => poneren({ articulo })}
                  opciones={articulos.map((a) => ({ value: a.codigo, claves: [a.codigo, a.nombre], label: `${a.nombre} (${a.unidad.toLowerCase()})` }))} />
              </div>
              <div className="field">
                <label htmlFor={id(`c${i}`)}>Cantidad</label>
                <input id={id(`c${i}`)} className="input num" inputMode="numeric" autoComplete="off" maxLength={6} value={l.cantidad} {...attr} onChange={(e) => poneren({ cantidad: e.target.value })} />
              </div>
              <div className="field">
                <label htmlFor={id(`u${i}`)}>Costo unitario (Bs)</label>
                <input id={id(`u${i}`)} className="input num" inputMode="decimal" autoComplete="off" value={l.unitario} {...attr} onChange={(e) => poneren({ unitario: e.target.value })} />
              </div>
              <div className="field">
                <label htmlFor={id(`i${i}`)}>Costo total de compra (Bs)</label>
                <input id={id(`i${i}`)} className="input num inv-total" value={l.importe} readOnly />
              </div>
              <button type="button" className="btn" aria-label={`Quitar la línea ${i + 1}`} disabled={lineas.length === 1} onClick={() => cambiar(lineas.filter((_, n) => n !== i))}>Quitar</button>
            </div>
          );
        })}
        <div><button type="button" className="btn" disabled={lineas.length >= 20} onClick={() => cambiar([...lineas, BLANCA])}>Agregar otro artículo</button></div>
      </fieldset>

      <fieldset className="eg-ben" disabled={!editable}>
        <legend>{credito ? "Proveedor" : "Proveedor (opcional)"}</legend>
        <CajaBusqueda ref={buscador} etiqueta={credito ? "A quién le debemos" : "A quién se le compró"} placeholder="Nombre, documento o código" unaPorPersona ocupado={!editable} errorId={invalido("persona") ? id("falla") : undefined}
          alElegir={(x) => { envio.recordar({ nombre: x.nombre, codigo: x.persona_codigo }); setProveedor(x.nombre); poner({ persona: x.persona_id }); }}
          alEditar={() => { envio.recordar(null); setProveedor(""); poner({ persona: "" }); }} />
        <p className="hint" role="status">{proveedor ? `Proveedor: ${proveedor}.` : "El proveedor se registra como persona en Socios y vehículos."}</p>
      </fieldset>

      <div className="frm-campos">
        <div className="field">
          <label htmlFor={id("respaldo")}>Factura o recibo del proveedor (opcional)</label>
          <input id={id("respaldo")} className="input" autoComplete="off" maxLength={200} value={f.respaldo} readOnly={!editable} aria-invalid={invalido("respaldo")} aria-describedby={desc("respaldo")} onChange={(e) => poner({ respaldo: e.target.value })} />
        </div>
        {credito && (
          <>
            <div className="field">
              <label htmlFor={id("cuenta")}>Cuenta contable por pagar</label>
              <select id={id("cuenta")} className="input" value={f.cuenta} disabled={!editable} aria-invalid={invalido("cuenta")} aria-describedby={desc("cuenta")} onChange={(e) => poner({ cuenta: e.target.value })}>
                <option value="">Elige la cuenta</option>
                {cuentas.map((c) => <option key={c.cuenta_codigo} value={c.cuenta_codigo}>{c.cuenta_codigo} · {c.nombre}</option>)}
              </select>
            </div>
            <div className="field">
              <label htmlFor={id("vencimiento")}>Vence (opcional)</label>
              <FechaTexto id={id("vencimiento")} className="input" min={datos?.hoy} value={f.vencimiento} readOnly={!editable} aria-invalid={invalido("vencimiento")} aria-describedby={desc("vencimiento")} onChange={(e) => poner({ vencimiento: e.target.value })} />
            </div>
          </>
        )}
      </div>

      <div className="total"><span className="tl">Total Bs</span><span className="tv" aria-live="polite">{formatearMonto(total)}</span></div>
      <PieEnvio envio={envio} boton="Registrar compra" />
    </form>
  );
}
