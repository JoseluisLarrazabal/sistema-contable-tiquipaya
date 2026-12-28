"use client";

import { useId, useState } from "react";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { MONEDAS } from "@/lib/configuracion-entrada";
import { CLASES, codigoSugerido, esMadre, heredado, largoHijo, naturalezaDe, rubroPara, type CuentaPlan } from "@/lib/cuentas-plan";
import { usoDeCuenta, type Hecho } from "@/lib/plan-uso";
import { agregarCuenta, cambiarEstadoCuenta, quitarCuenta, renombrarCuenta } from "./acciones";
import { DondeAparece, ParaQue, type DatosUso } from "./uso";

// CTB-10: los cambios de un plan (el vigente o un borrador). Se abren desde la fila de cada cuenta del árbol.
export function Cambios({ plan, c, cuentas, borrador, usos }: { plan: string; c: CuentaPlan; cuentas: CuentaPlan[]; borrador?: boolean; usos?: DatosUso }) {
  const id = useId();
  const conHijas = cuentas.some((x) => x.codigo !== c.codigo && x.codigo.startsWith(c.codigo));
  return (
    <div className="acc">
      <FormAccion accion={renombrarCuenta} boton="Guardar cambios">
        <input type="hidden" name="cuenta" value={c.id} />
        <Campo key={`n${c.nombre}`} id={`${id}n`} name="nombre" etiqueta="Nombre" defaultValue={c.nombre} required maxLength={120} />
        <Campo key={`r${c.rubro_eeff}`} id={`${id}r`} name="rubro" etiqueta="Rubro en los estados financieros" defaultValue={c.rubro_eeff ?? ""} maxLength={120} />
      </FormAccion>
      {/* aviso: al apagarla la fila puede dejar de verse, y con ella el resultado */}
      <FormAccion accion={cambiarEstadoCuenta} boton={c.activa ? "Apagar cuenta" : "Encender cuenta"} aviso>
        <input type="hidden" name="cuenta" value={c.id} />
        <input type="hidden" name="codigo" value={c.codigo} />
        <input type="hidden" name="activa" value={c.activa ? "no" : "si"} />
        <Campo id={`${id}m`} name="motivo" etiqueta={c.activa ? "Motivo para apagarla" : "Motivo para encenderla"} required maxLength={200}
          ayuda={c.activa ? "No se borra: deja de ofrecerse y se puede volver a encender." : undefined} />
      </FormAccion>
      {esMadre(c) && (
        <details className="acc">
          <summary>Agregar una cuenta dentro de {c.codigo}</summary>
          <FormAgregar plan={plan} cuentas={cuentas} madre={c.codigo} usos={usos} />
        </details>
      )}
      {borrador && (conHijas ? <p className="hint">Para quitarla del borrador, quita primero las cuentas de dentro.</p> : (
        <FormAccion accion={quitarCuenta} boton="Quitar del borrador" aviso secundario>
          <input type="hidden" name="cuenta" value={c.id} />
          <input type="hidden" name="codigo" value={c.codigo} />
        </FormAccion>
      ))}
    </div>
  );
}

// `usos`: solo en el plan vigente. Sin él (un borrador), el alta es la de siempre.
export function FormAgregar({ plan, cuentas, madre, raiz, usos }: { plan: string; cuentas: CuentaPlan[]; madre?: string; raiz?: boolean; usos?: DatosUso }) {
  const [hecho, setHecho] = useState<Hecho | null>(null);
  return (
    <>
      <FormAccion boton="Agregar cuenta" accion={async (f) => {
        setHecho(null);
        const r = await agregarCuenta(f);
        if (r.valor) setHecho(JSON.parse(r.valor) as Hecho);
        return r;
      }}>
        <input type="hidden" name="plan" value={plan} />
        <CamposAgregar cuentas={cuentas} inicial={madre} raiz={raiz} usos={usos} />
      </FormAccion>
      {/* La región está siempre: así el lector de pantalla anuncia lo que entra en ella. */}
      <div role="status">{hecho && <DondeAparece hecho={hecho} />}</div>
    </>
  );
}

// La «madre» de una clase: no es ninguna cuenta. Tipo y naturaleza se eligen, no se suponen.
const RAIZ: CuentaPlan = { id: "raiz", codigo: "", nombre: "", nivel: 0, naturaleza: "", clase: "", imputable: false, requiere_auxiliar: false, moneda: "BOB", rubro_eeff: null, activa: true };

// Se elige la cuenta madre y lo demás viene puesto: la contadora solo escribe el nombre. FormAccion los remonta al guardar.
function CamposAgregar({ cuentas, inicial, raiz, usos }: { cuentas: CuentaPlan[]; inicial?: string; raiz?: boolean; usos?: DatosUso }) {
  const id = useId();
  const [madre, setMadre] = useState(inicial ?? (raiz && cuentas.length === 0 ? "raiz" : ""));
  const [escrito, setEscrito] = useState<string | null>(null); // null: se muestra el sugerido, que sigue a la lista
  const [esGrupo, setEsGrupo] = useState<boolean | null>(null); // null: lo que se deduce de las hermanas
  const [tipo, setTipo] = useState<{ clase: string; naturaleza: string } | null>(null); // null: el de la madre
  const [monedaElegida, setMonedaElegida] = useState<string | null>(null); // null: la de las hermanas
  const esClase = madre === "raiz";
  const m = esClase ? RAIZ : cuentas.find((c) => c.codigo === madre);
  const h = m && heredado(m, cuentas);
  const sugerido = m ? codigoSugerido(m.codigo, cuentas) : "";
  const largo = m ? largoHijo(m.codigo) : undefined;
  const grupo = esClase || (esGrupo ?? h?.grupo ?? false);
  const { clase, naturaleza } = tipo ?? h ?? { clase: "", naturaleza: "" };
  const rubro = rubroPara(h?.rubro ?? "", grupo);
  const moneda = monedaElegida ?? h?.moneda ?? "BOB";
  // Mientras se corrige el código, la pregunta sigue la del sugerido: así no se borra lo ya contestado.
  const paraQue = usos && !grupo ? usoDeCuenta(/^\d{7}$/.test(escrito ?? "") ? escrito! : sugerido, clase, naturaleza) : {};
  return (
    <>
      {inicial ? <input type="hidden" name="madre" value={inicial} /> : (
        <div className="field">
          <label htmlFor={`${id}p`}>Va dentro de</label>
          <select id={`${id}p`} name="madre" className="input" required value={madre} onChange={(e) => { setMadre(e.target.value); setEscrito(null); setEsGrupo(null); setTipo(null); setMonedaElegida(null); }}>
            <option value="">Elige la cuenta</option>
            {raiz && <option value="raiz">Nada: es una clase (1 cifra)</option>}
            {cuentas.filter(esMadre).map((c) => <option key={c.id} value={c.codigo}>{"\u00a0\u00a0".repeat(c.nivel - 1)}{c.codigo} · {c.nombre}</option>)}
          </select>
        </div>
      )}
      {m && h && (
        <>
          <Campo id={`${id}c`} name="codigo" etiqueta="Código" inputMode="numeric" spellCheck={false} required maxLength={largo}
            value={escrito ?? sugerido} onChange={(e) => setEscrito(e.target.value)}
            ayuda={sugerido ? "Es el siguiente libre; se puede cambiar." : esClase ? "Ya no quedan clases libres." : `Ya no quedan códigos libres dentro de ${madre}.`} />
          <Campo id={`${id}n`} name="nombre" etiqueta="Nombre" required maxLength={120} />
          {esClase ? <input type="hidden" name="grupo" value="si" /> : (
            <>
              <div className="field" key={`mon${madre}`}>
                <label htmlFor={`${id}mo`}>Moneda</label>
                <select id={`${id}mo`} name="moneda" className="input" value={moneda} onChange={(e) => setMonedaElegida(e.target.value)}>
                  {MONEDAS.map((x) => <option key={x} value={x}>{x === "BOB" ? "Bolivianos (Bs)" : "Dólares ($us)"}</option>)}
                </select>
              </div>
              <div className="field cfg-confirma" key={`aux${madre}`}>
                <label><input type="checkbox" name="auxiliar" value="si" defaultChecked={h.auxiliar} /><span>Lleva subcuenta contable por persona</span></label>
              </div>
              {(largo ?? 7) < 7 && (
                <div className="field cfg-confirma">
                  <label><input type="checkbox" name="grupo" value="si" checked={grupo} onChange={(e) => setEsGrupo(e.target.checked)} aria-describedby={`${id}gr`} /><span>Es un grupo: tendrá cuentas dentro y no recibe movimientos</span></label>
                  <span id={`${id}gr`} className="hint">Revísalo ahora: después no se puede cambiar.</span>
                </div>
              )}
            </>
          )}
          {esClase && <input type="hidden" name="moneda" value="BOB" />}
          <details className="acc" key={`mas${madre}`} open={esClase || undefined}>
            <summary>{clase ? `${CLASES[clase]} · ${naturaleza}${rubro ? ` · ${rubro}` : ""}: cambiar` : "Elige el tipo de la clase"}</summary>
            <div className="frm-campos">
              {m.nivel <= 1 ? (
                <div className="field">
                  <label htmlFor={`${id}cl`}>Tipo</label>
                  <select id={`${id}cl`} name="clase" className="input" required value={clase} onChange={(e) => setTipo({ clase: e.target.value, naturaleza: naturalezaDe(e.target.value) })}>
                    {esClase && <option value="" disabled>Elige…</option>}
                    {Object.entries(CLASES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
                  </select>
                </div>
              ) : <input type="hidden" name="clase" value={clase} />}
              <div className="field">
                <label htmlFor={`${id}na`}>Naturaleza</label>
                <select id={`${id}na`} name="naturaleza" className="input" required value={naturaleza} onChange={(e) => setTipo({ clase, naturaleza: e.target.value })}>
                  {esClase && <option value="" disabled>Elige el tipo primero</option>}
                  <option value="deudora">Deudora</option>
                  <option value="acreedora">Acreedora</option>
                </select>
                <span className="hint">Cámbiala solo en cuentas que restan, como una depreciación acumulada.</span>
              </div>
              <Campo key={String(grupo)} id={`${id}ru`} name="rubro" etiqueta="Rubro en los estados financieros" defaultValue={rubro} maxLength={120} />
            </div>
          </details>
          {usos && <ParaQue key={`${madre} ${paraQue.uso ?? ""} ${moneda}`} {...paraQue} codigo={sugerido} moneda={moneda} datos={usos} cuentas={cuentas} />}
        </>
      )}
    </>
  );
}
