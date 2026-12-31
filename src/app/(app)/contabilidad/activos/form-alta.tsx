"use client";

import { useRef, useState } from "react";
import { CajaBusqueda, type ControlBusqueda } from "@/components/caja-busqueda";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import { bienesQueSePreguntan } from "@/lib/activos";
import { montoMoneda } from "@/lib/arqueo";
import { aCentavos } from "@/lib/dinero";
import { comprarActivo, guardarActivo } from "./acciones";
import type { Categoria } from "./datos";
import { OpcionesCategoria, vidaDe } from "./form-activo";

export type CajaPago = { codigo: string; nombre: string; moneda: "BOB" | "USD"; banco: boolean; saldo: number };

// Alta de un activo. Sin la casilla registra la compra (activo, egreso y asiento a la vez); con ella, solo el activo, sin mover dinero.
export function FormAlta({ categorias, cajas, hoy }: { categorias: Categoria[]; cajas: CajaPago[]; hoy: string }) {
  const [enLibros, setEnLibros] = useState(false);
  const [categoria, setCategoria] = useState("");
  const [bien, setBien] = useState("");
  const [vida, setVida] = useState("");
  const [caja, setCaja] = useState(cajas[0]?.codigo ?? "");
  const [modo, setModo] = useState<"libre" | "persona">("libre");
  const [persona, setPersona] = useState<{ id: string; nombre: string; codigo: string } | null>(null);
  const buscador = useRef<ControlBusqueda>(null);
  const elegida = categorias.find((c) => c.codigo === categoria);
  const bienes = bienesQueSePreguntan(elegida?.cuenta_activo);
  const pago = cajas.find((c) => c.codigo === caja);
  const dolares = !enLibros && pago?.moneda === "USD";
  const vaciar = () => { setEnLibros(false); setCategoria(""); setBien(""); setVida(""); setCaja(cajas[0]?.codigo ?? ""); setModo("libre"); setPersona(null); };
  return (
    <>
      <label className="lib-check">
        <input type="checkbox" checked={enLibros} onChange={(e) => setEnLibros(e.target.checked)} aria-describedby="en-libros-a" />
        Ya está en los libros (se compró antes o a crédito)
      </label>
      <p id="en-libros-a" className="hint">{enLibros ? "Solo se registra el activo: no sale dinero ni se hace ningún asiento." : "Sin marcar, se registra la compra: sale el dinero de la caja o del banco, con su comprobante y su asiento."}</p>
      <FormAccion accion={enLibros ? guardarActivo : comprarActivo} boton={enLibros ? "Registrar activo" : "Registrar la compra"} alGuardar={vaciar}>
        {/* La clave evita repetir al reintentar; si la página se recarga, la base avisa de la compra de hoy al mismo proveedor. */}
        <input type="hidden" name="clave" ref={(el) => { if (el && !el.value) el.value = crypto.randomUUID(); }} />
        <Campo id="codigo" etiqueta="Código" readOnly value="Se numera solo" ayuda="Lo asigna el sistema al registrar el activo y no cambia." />
        <div className="field">
          <label htmlFor="categoria">Categoría</label>
          <select id="categoria" name="categoria" className="input" required value={categoria} onChange={(e) => { setCategoria(e.target.value); setBien(""); setVida(""); }}>
            <option value="">Elige una categoría</option>
            <OpcionesCategoria categorias={categorias} texto={(c) => `${c.nombre} · ${vidaDe(c)}`} />
          </select>
          <ErrorCampo name="categoria" />
        </div>
        {bienes.length > 0 && (
          <div className="field">
            <label htmlFor="bien">¿Qué bien es?</label>
            <select id="bien" className="input" value={bien} onChange={(e) => { setBien(e.target.value); setVida(String(bienes.find((b) => b.bien === e.target.value)?.anios ?? "")); }} aria-describedby="bien-a">
              <option value="">Otro, o no está en la lista</option>
              {bienes.map((b) => <option key={b.bien} value={b.bien}>{b.bien} · {b.anios} años</option>)}
            </select>
            <span id="bien-a" className="hint">Llena la vida útil con la del D.S. 24051. Si es otro, escríbela a mano.</span>
          </div>
        )}
        <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={100} ayuda="Como saldrá en la lista y en los reportes." />
        <Campo id="fecha_compra" name="fecha_compra" etiqueta="Fecha de compra" type="date" required max={hoy}
          ayuda={enLibros ? "La de la factura o el recibo." : "La de la factura o el recibo. El dinero sale de la caja con la fecha de hoy."} />
        {!enLibros && (
          <>
            <Campo id="concepto" etiqueta="Concepto" readOnly value="Compra de activo fijo" />
            <div className="field">
              <label htmlFor="caja">Caja o banco</label>
              <select id="caja" name="caja" className="input" value={caja} onChange={(e) => setCaja(e.target.value)} aria-describedby="caja-a">
                {cajas.length === 0 && <option value="">No hay de dónde pagar</option>}
                {[false, true].map((banco) => {
                  const grupo = cajas.filter((c) => c.banco === banco);
                  return grupo.length > 0 && (
                    <optgroup key={String(banco)} label={banco ? "Bancos" : "Cajas"}>
                      {grupo.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre} · {c.moneda === "USD" ? "USD" : "Bs"}</option>)}
                    </optgroup>
                  );
                })}
              </select>
              <span id="caja-a" className="hint">{pago ? `Saldo: ${montoMoneda(aCentavos(pago.saldo), pago.moneda)}.` : "De dónde sale el dinero."}</span>
              <ErrorCampo name="caja" />
            </div>
          </>
        )}
        <Campo id="costo" name="costo" etiqueta={dolares ? "Costo ($us)" : "Costo (Bs)"} required inputMode="decimal"
          ayuda={dolares ? "Se paga en dólares; el activo queda en bolivianos, al tipo de cambio de hoy." : "Lo que costó al comprarlo, con hasta 2 decimales."} />
        {!enLibros && (
          <>
            <fieldset className="eg-ben">
              <legend>Proveedor</legend>
              <div className="eg-modo" role="radiogroup" aria-label="Tipo de proveedor">
                <label><input type="radio" name="proveedor" checked={modo === "libre"} onChange={() => { setModo("libre"); setPersona(null); buscador.current?.limpiar(); }} />Un nombre</label>
                <label><input type="radio" name="proveedor" checked={modo === "persona"} onChange={() => setModo("persona")} />Persona registrada</label>
              </div>
              {modo === "libre" && (
                <div className="field">
                  <label htmlFor="beneficiario" className="sr">Nombre del proveedor</label>
                  <input id="beneficiario" name="beneficiario" className="input" autoComplete="off" maxLength={200} placeholder="A quién se le paga" />
                </div>
              )}
              <div className="picker" hidden={modo !== "persona"} data-campo="beneficiario" tabIndex={-1}>
                <CajaBusqueda ref={buscador} etiqueta="Buscar persona" placeholder="Nombre, documento o código" unaPorPersona
                  alElegir={(x) => setPersona({ id: x.persona_id, nombre: x.nombre, codigo: x.persona_codigo })} alEditar={() => setPersona(null)} />
                <p className="hint" role="status">{persona ? `Pago a ${persona.nombre} · Cód. ${persona.codigo}.` : "Elige a la persona de la lista."}</p>
              </div>
              <input type="hidden" name="persona" value={modo === "persona" ? (persona?.id ?? "") : ""} />
              <ErrorCampo name="beneficiario" />
            </fieldset>
            <Campo id="respaldo" name="respaldo" etiqueta="Respaldo" required maxLength={200} ayuda="Factura o recibo, o «sin respaldo». Desde un banco, con el número del cheque o de la transferencia." />
            <div className="field">
              <label htmlFor="glosa">Glosa</label>
              <textarea id="glosa" name="glosa" className="input eg-glosa" rows={3} required maxLength={500} aria-describedby="glosa-a" />
              <span id="glosa-a" className="hint">El motivo del pago, como saldrá en el comprobante.</span>
              <ErrorCampo name="glosa" />
            </div>
          </>
        )}
        {enLibros && (
          <>
            <Campo id="dep_inicial" name="dep_inicial" etiqueta="Ya depreciado antes de usar el sistema (Bs)" inputMode="decimal" ayuda="Solo para lo comprado antes. Vacío si se compró este año o si no se deprecia." />
            <Campo id="dep_inicial_hasta" name="dep_inicial_hasta" etiqueta="Depreciado hasta" type="date" ayuda="El último mes ya depreciado, con cualquier día de ese mes. El cálculo sigue desde el siguiente." />
            <Campo id="asiento_numero" name="asiento_numero" etiqueta="Número del asiento de la compra" inputMode="numeric" maxLength={12}
              ayuda="Opcional. Si se compró a crédito o ya se anotó en un asiento, escribe su número: así no se anota dos veces." />
            <Campo id="asiento_anio" name="asiento_anio" etiqueta="Año del asiento" inputMode="numeric" maxLength={4} ayuda="Solo si el número se repite: cada año la numeración empieza de nuevo." />
          </>
        )}
        <Campo id="en_uso_desde" name="en_uso_desde" etiqueta="Disponible para usarse desde" type="date" ayuda="Vacío si es la fecha de compra. Se deprecia desde ese mes, entero." />
        <Campo id="valor_residual" name="valor_residual" etiqueta="Valor residual (Bs)" inputMode="decimal" ayuda="Lo que se espera que valga al final: no se deprecia. Vacío es cero." />
        <Campo id="vida_util_anios" name="vida_util_anios" etiqueta="Vida útil propia (años)" inputMode="numeric" maxLength={3} value={vida} onChange={(e) => setVida(e.target.value)} ayuda="Vacía es la de su categoría. Solo si este activo dura distinto." />
        <Campo id="ubicacion" name="ubicacion" etiqueta="Ubicación" maxLength={100} />
        <Campo id="responsable" name="responsable" etiqueta="Responsable" maxLength={100} />
      </FormAccion>
    </>
  );
}
