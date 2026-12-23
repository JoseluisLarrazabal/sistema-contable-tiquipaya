"use client";

import { useId, useState } from "react";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { MONEDAS } from "@/lib/configuracion-entrada";
import { buscarCuentas, CLASES, codigoSugerido, esMadre, heredado, largoHijo, naturalezaDe, rubroPara, type CuentaPlan } from "@/lib/cuentas-plan";
import { agregarCuenta, cambiarEstadoCuenta, renombrarCuenta } from "./acciones";

const TOPE = 50;

// CTB-10: las cuentas del plan vigente, plegadas por grupo (dos cifras) o filtradas al buscar, con sus cambios en la misma fila.
export function CuentasDelPlan({ plan, cuentas }: { plan: string; cuentas: CuentaPlan[] }) {
  const id = useId();
  const [texto, setTexto] = useState("");
  const [abierta, setAbierta] = useState<string | null>(null);
  const halladas = texto.trim() ? buscarCuentas(cuentas, texto) : null;
  const fila = (c: CuentaPlan) => (
    <Fila key={c.id} c={c} plan={plan} cuentas={cuentas} abierta={abierta === c.id} alternar={() => setAbierta((a) => (a === c.id ? null : c.id))} sangria={!halladas} />
  );
  return (
    <>
      <details className="acc" style={{ maxWidth: 720 }}>
        <summary>Agregar una cuenta</summary>
        <FormAgregar plan={plan} cuentas={cuentas} />
      </details>
      <div className="field" style={{ maxWidth: 720 }}>
        <label htmlFor={id}>Buscar por código o nombre</label>
        <input id={id} type="search" className="input" autoComplete="off" spellCheck={false} value={texto} onChange={(e) => setTexto(e.target.value)} />
        <span className="hint" role="status">{halladas ? `${halladas.length} ${halladas.length === 1 ? "cuenta" : "cuentas"}${halladas.length > TOPE ? `: se muestran ${TOPE}, escribe más` : ""}.` : ""}</span>
      </div>
      {halladas ? (
        halladas.length > 0 && <ul className="cfg-filas">{halladas.slice(0, TOPE).map(fila)}</ul>
      ) : (
        cuentas.filter((c) => c.codigo.length === 1).map((raiz) => (
          <div key={raiz.id} className="soc-col" style={{ maxWidth: 720 }}>
            <ul className="cfg-filas">{fila(raiz)}</ul>
            {cuentas.filter((g) => g.codigo.length === 2 && g.codigo.startsWith(raiz.codigo)).map((g) => {
              const dentro = cuentas.filter((c) => c.codigo.startsWith(g.codigo));
              return g.imputable ? <ul key={g.id} className="cfg-filas">{fila(g)}</ul> : (
                <details key={g.id} className="acc">
                  <summary><span className="num">{g.codigo}</span>&nbsp;· {g.nombre}&nbsp;<span className="hint">({dentro.length - 1})</span></summary>
                  <ul className="cfg-filas">{dentro.map(fila)}</ul>
                </details>
              );
            })}
          </div>
        ))
      )}
    </>
  );
}

function Fila({ c, plan, cuentas, abierta, alternar, sangria }: { c: CuentaPlan; plan: string; cuentas: CuentaPlan[]; abierta: boolean; alternar: () => void; sangria: boolean }) {
  const id = useId();
  const datos = [
    CLASES[c.clase], c.imputable ? null : "grupo", c.moneda === "USD" ? "en dólares" : null,
    c.requiere_auxiliar ? "subcuenta contable por persona" : null,
  ].filter(Boolean).join(" · ");
  return (
    <li className="cfg-fila">
      <span className="cfg-txt" style={{ paddingInlineStart: sangria ? Math.max(0, c.nivel - 2) * 12 : 0 }}>
        <span><b className="num">{c.codigo}</b> {c.nombre}</span>
        <span className="hint">{datos}</span>
      </span>
      {!c.activa && <span className="etq etq-aviso">Apagada</span>}
      <button type="button" className="btn" aria-expanded={abierta} aria-label={`${abierta ? "Cerrar" : "Cambiar"} ${c.codigo} ${c.nombre}`} onClick={alternar}>{abierta ? "Cerrar" : "Cambiar"}</button>
      {abierta && (
        <div className="acc">
          <FormAccion accion={renombrarCuenta} boton="Guardar cambios">
            <input type="hidden" name="cuenta" value={c.id} />
            <Campo id={`${id}n`} name="nombre" etiqueta="Nombre" defaultValue={c.nombre} required maxLength={120} />
            <Campo id={`${id}r`} name="rubro" etiqueta="Rubro en los estados financieros" defaultValue={c.rubro_eeff ?? ""} maxLength={120} />
          </FormAccion>
          <FormAccion accion={cambiarEstadoCuenta} boton={c.activa ? "Apagar cuenta" : "Encender cuenta"}>
            <input type="hidden" name="cuenta" value={c.id} />
            <input type="hidden" name="codigo" value={c.codigo} />
            <input type="hidden" name="activa" value={c.activa ? "no" : "si"} />
            <Campo id={`${id}m`} name="motivo" etiqueta={c.activa ? "Motivo para apagarla" : "Motivo para encenderla"} required maxLength={200}
              ayuda={c.activa ? "No se borra: deja de ofrecerse y se puede volver a encender." : undefined} />
          </FormAccion>
          {esMadre(c) && (
            <details className="acc">
              <summary>Agregar una cuenta dentro de {c.codigo}</summary>
              <FormAgregar plan={plan} cuentas={cuentas} madre={c.codigo} />
            </details>
          )}
        </div>
      )}
    </li>
  );
}

function FormAgregar({ plan, cuentas, madre }: { plan: string; cuentas: CuentaPlan[]; madre?: string }) {
  return (
    <FormAccion accion={agregarCuenta} boton="Agregar cuenta">
      <input type="hidden" name="plan" value={plan} />
      <CamposAgregar cuentas={cuentas} inicial={madre} />
    </FormAccion>
  );
}

// Se elige la cuenta madre y lo demás viene puesto: la contadora solo escribe el nombre. FormAccion los remonta al guardar.
function CamposAgregar({ cuentas, inicial }: { cuentas: CuentaPlan[]; inicial?: string }) {
  const id = useId();
  const [madre, setMadre] = useState(inicial ?? "");
  const [escrito, setEscrito] = useState<string | null>(null); // null: se muestra el sugerido, que sigue a la lista
  const [esGrupo, setEsGrupo] = useState<boolean | null>(null); // null: lo que se deduce de las hermanas
  const [tipo, setTipo] = useState<{ clase: string; naturaleza: string } | null>(null); // null: el de la madre
  const m = cuentas.find((c) => c.codigo === madre);
  const h = m && heredado(m, cuentas);
  const sugerido = codigoSugerido(madre, cuentas);
  const grupo = esGrupo ?? h?.grupo ?? false;
  const { clase, naturaleza } = tipo ?? h ?? { clase: "", naturaleza: "" };
  const rubro = rubroPara(h?.rubro ?? "", grupo);
  return (
    <>
      {inicial ? <input type="hidden" name="madre" value={inicial} /> : (
        <div className="field">
          <label htmlFor={`${id}p`}>Va dentro de</label>
          <select id={`${id}p`} name="madre" className="input" required value={madre} onChange={(e) => { setMadre(e.target.value); setEscrito(null); setEsGrupo(null); setTipo(null); }}>
            <option value="">Elige la cuenta</option>
            {cuentas.filter(esMadre).map((c) => <option key={c.id} value={c.codigo}>{"\u00a0\u00a0".repeat(c.nivel - 1)}{c.codigo} · {c.nombre}</option>)}
          </select>
        </div>
      )}
      {m && h && (
        <>
          <Campo id={`${id}c`} name="codigo" etiqueta="Código" inputMode="numeric" spellCheck={false} required maxLength={largoHijo(madre)}
            value={escrito ?? sugerido} onChange={(e) => setEscrito(e.target.value)}
            ayuda={sugerido ? "Es el siguiente libre; se puede cambiar." : `Ya no quedan códigos libres dentro de ${madre}.`} />
          <Campo id={`${id}n`} name="nombre" etiqueta="Nombre" required maxLength={120} />
          <div className="field" key={`mon${madre}`}>
            <label htmlFor={`${id}mo`}>Moneda</label>
            <select id={`${id}mo`} name="moneda" className="input" defaultValue={h.moneda}>
              {MONEDAS.map((x) => <option key={x} value={x}>{x === "BOB" ? "Bolivianos (Bs)" : "Dólares ($us)"}</option>)}
            </select>
          </div>
          <div className="field cfg-confirma" key={`aux${madre}`}>
            <label><input type="checkbox" name="auxiliar" value="si" defaultChecked={h.auxiliar} /><span>Lleva subcuenta contable por persona</span></label>
          </div>
          {(largoHijo(madre) ?? 7) < 7 && (
            <div className="field cfg-confirma">
              <label><input type="checkbox" name="grupo" value="si" checked={grupo} onChange={(e) => setEsGrupo(e.target.checked)} aria-describedby={`${id}gr`} /><span>Es un grupo: tendrá cuentas dentro y no recibe movimientos</span></label>
              <span id={`${id}gr`} className="hint">Revísalo ahora: después no se puede cambiar.</span>
            </div>
          )}
          <details className="acc" key={`mas${madre}`}>
            <summary>{CLASES[clase]} · {naturaleza}{rubro ? ` · ${rubro}` : ""}: cambiar</summary>
            <div className="frm-campos">
              {m.nivel === 1 ? (
                <div className="field">
                  <label htmlFor={`${id}cl`}>Tipo</label>
                  <select id={`${id}cl`} name="clase" className="input" value={clase} onChange={(e) => setTipo({ clase: e.target.value, naturaleza: naturalezaDe(e.target.value) })}>
                    {Object.entries(CLASES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
                  </select>
                </div>
              ) : <input type="hidden" name="clase" value={clase} />}
              <div className="field">
                <label htmlFor={`${id}na`}>Naturaleza</label>
                <select id={`${id}na`} name="naturaleza" className="input" value={naturaleza} onChange={(e) => setTipo({ clase, naturaleza: e.target.value })}>
                  <option value="deudora">Deudora</option>
                  <option value="acreedora">Acreedora</option>
                </select>
                <span className="hint">Cámbiala solo en cuentas que restan, como una depreciación acumulada.</span>
              </div>
              <Campo key={String(grupo)} id={`${id}ru`} name="rubro" etiqueta="Rubro en los estados financieros" defaultValue={rubro} maxLength={120} />
            </div>
          </details>
        </>
      )}
    </>
  );
}
