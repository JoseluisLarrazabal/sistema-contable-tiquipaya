import Link from "next/link";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import type { Rol } from "@/lib/menu";
import { agruparReglas, cuentaDe, NATURALEZAS, reglaVigente, repartoDe, USOS, type Concepto } from "@/lib/conceptos";
import { formatearFecha } from "@/lib/buscar";
import { formatearBs } from "@/lib/dinero";
import { hoyIso } from "@/lib/fechas";
import { cuentasImputables, fondos, reglas, series, tarifas } from "../datos";
import { Tabla } from "../pagina";
import { guardarConcepto, guardarCuenta, guardarPrecio, guardarUso } from "./acciones";
import { FormCuenta } from "./form-cuenta";
import { FormPrecio } from "./form-precio";

const bs = (n: number) => formatearBs(Math.round(n * 100));

// Ficha de un concepto (c = null: concepto nuevo). Cada bloque se guarda por separado; los de precio y cuenta aparecen cuando el concepto ya existe.
export async function Ficha({ c, rol }: { c: Concepto | null; rol: Rol }) {
  const hoy = hoyIso();
  const [lista, fnd] = await Promise.all([series(), fondos()]);
  const vigentes = fnd.filter((f) => f.vigente_desde <= hoy && (!f.vigente_hasta || f.vigente_hasta >= hoy));
  const opcionesSerie = lista.filter((s) => s.codigo !== "AS");
  return (
    <>
      <div className="caja">
        <h2 className="sec">Datos del concepto</h2>
        {opcionesSerie.length === 0 ? (
          <p className="hint cfg-alerta">Primero configura las <Link href="/configuracion/series">series de recibos</Link>: cada concepto numera sus recibos con una serie.</p>
        ) : (
          <FormAccion accion={guardarConcepto} boton={c ? "Guardar concepto" : "Crear concepto"}>
            {c ? <><input type="hidden" name="codigo" value={c.codigo} /><p className="num cfg-codigo"><b>Código {c.codigo}</b></p></>
              : <Campo id="codigo" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} ayuda="Letras y números, sin espacios. No se puede cambiar después." />}
            <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={80} defaultValue={c?.nombre} />
            <div className="field">
              <label htmlFor="naturaleza">Tipo de concepto</label>
              <select id="naturaleza" name="naturaleza" className="input" defaultValue={c?.naturaleza ?? "ingreso_libre"}>
                {Object.entries(NATURALEZAS).map(([k, v]) => <option key={k} value={k}>{v.etiqueta}</option>)}
              </select>
              <ErrorCampo name="naturaleza" />
            </div>
            <div className="field">
              <label htmlFor="serie">Serie de los recibos</label>
              <select id="serie" name="serie" className="input" defaultValue={c?.serie ?? opcionesSerie[0].codigo}>
                {opcionesSerie.map((s) => <option key={s.codigo} value={s.codigo}>{s.codigo} · {s.nombre}</option>)}
              </select>
              <ErrorCampo name="serie" />
            </div>
            <div className="field">
              <label htmlFor="cobro">Cómo se cobra</label>
              <select id="cobro" name="cobro" className="input" defaultValue={c?.importe_libre ? "libre" : "precio"}>
                <option value="precio">Precio fijo (tarifa)</option>
                <option value="libre">Importe libre</option>
              </select>
              <ErrorCampo name="cobro" />
            </div>
            <div className="field">
              <label htmlFor="fondo">Fondo habitual (opcional)</label>
              <select id="fondo" name="fondo" className="input" defaultValue={c?.fondo ?? ""}>
                <option value="">Ninguno</option>
                {vigentes.map((f) => <option key={f.id} value={f.codigo}>{f.codigo} · {f.nombre}</option>)}
              </select>
            </div>
            <div className="field cfg-confirma"><label><input type="checkbox" name="activo" value="si" defaultChecked={c?.activo ?? true} /> Activo (se puede cobrar)</label></div>
            <div className="field cfg-confirma"><label><input type="checkbox" name="exige_persona" value="si" defaultChecked={c?.exige_persona} /> Pedir el socio o persona en cada operación</label></div>
            <div className="field cfg-confirma"><label><input type="checkbox" name="ventanilla" value="si" defaultChecked={c?.roles_habilitados.includes("AUX")} /> Se cobra en ventanilla</label>
              <span className="hint">Solo ingresos y materiales con precio fijo.</span><ErrorCampo name="ventanilla" /></div>
            <div className="field cfg-confirma"><label><input type="checkbox" name="estable" value="si" defaultChecked={c?.precio_estable} /> Precio estable</label>
              <span className="hint">Cambiar su precio pide una confirmación aparte.</span></div>
          </FormAccion>
        )}
      </div>
      {c ? <Resto c={c} rol={rol} hoy={hoy} vigentes={vigentes} /> : <p className="hint">Al crear el concepto podrás poner su precio, su cuenta contable y su uso.</p>}
    </>
  );
}

async function Resto({ c, rol, hoy, vigentes }: { c: Concepto; rol: Rol; hoy: string; vigentes: { codigo: string; nombre: string }[] }) {
  const [precios, lineas, cuentas] = await Promise.all([tarifas(c.codigo), reglas(c.codigo), cuentasImputables()]);
  const versiones = agruparReglas(lineas);
  const regla = reglaVigente(versiones, c.naturaleza);
  const rep = regla ? repartoDe(regla) : null;
  const fondosOp = vigentes.map((f) => ({ codigo: f.codigo, nombre: f.nombre }));
  const valores = (r: { fondo: string; importe: number }[] | null) => Object.fromEntries((r ?? []).map((x) => [x.fondo, String(x.importe).replace(".", ",")]));
  const simple = NATURALEZAS[c.naturaleza]?.simple;
  const lineasRegla = regla?.lineas.length ?? 0;
  const usosPosibles = Object.entries(USOS).filter(([, u]) => u.aplica(c));
  return (
    <>
      {!c.importe_libre && (
        <div className="caja">
          <h2 className="sec">Precio</h2>
          <p>{c.precio_vigente !== null ? <>Hoy cobra <b className="num">{bs(c.precio_vigente)}</b>.</> : <b className="cfg-alerta">Todavía no tiene precio.</b>}</p>
          {rol === "CON" ? (
            <FormPrecio
              key={`${c.precio_vigente}|${rep ? JSON.stringify(rep) : ""}`} accion={guardarPrecio} concepto={c.codigo} hoy={hoy} precioInicial={c.precio_vigente !== null ? String(c.precio_vigente).replace(".", ",") : ""}
              fondos={rep ? fondosOp : null} repartoInicial={valores(rep)} pideConfirmar={c.precio_estable && precios.length > 0}
            />
          ) : <p className="hint">Solo Contabilidad cambia los precios. Aquí puedes verlos.</p>}
          {precios.length > 0 && (
            <Tabla etiqueta="Historial de precios">
              <thead><tr><th>Rige desde</th><th>Precio</th><th>Estado</th></tr></thead>
              <tbody>{precios.map((t) => (
                <tr key={t.id}><td>{formatearFecha(t.vigente_desde)}</td><td>{bs(t.precio)}</td>
                  <td>{t.vigente ? "Rige hoy" : t.vigente_desde > hoy ? "Programado" : "Anterior"}</td></tr>
              ))}</tbody>
            </Tabla>
          )}
        </div>
      )}
      <div className="caja">
        <h2 className="sec">Cuenta contable</h2>
        {!simple ? (
          <p className="hint">La regla contable de un concepto de {NATURALEZAS[c.naturaleza]?.etiqueta.toLowerCase()} lleva más de una cuenta y se crea en su propio módulo.</p>
        ) : lineasRegla > 2 ? (
          <p className="hint">La regla de este concepto tiene {lineasRegla} líneas y no se edita desde esta pantalla.</p>
        ) : cuentas.length === 0 ? (
          <p className="hint cfg-alerta">No hay un plan de cuentas activo con cuentas de detalle. Actívalo en Contabilidad antes de elegir la cuenta.</p>
        ) : (
          <>
            <p>{regla ? <>Hoy {c.naturaleza === "egreso" ? "paga" : "cobra"} con la cuenta <b className="num">{cuentaDe(regla)}</b>
              {" "}({cuentas.find((x) => x.codigo === cuentaDe(regla))?.nombre ?? "cuenta que ya no está disponible"}).</> : <b className="cfg-alerta">Todavía no tiene cuenta.</b>}</p>
            <FormCuenta
              key={regla?.id ?? "nueva"} accion={guardarCuenta} concepto={c.codigo} cuentas={cuentas} cuentaInicial={regla ? cuentaDe(regla) : null}
              personaInicial={!!regla?.lineas.some((l) => l.con_persona)} fondos={fondosOp} hoy={hoy} puedeRepartir={c.naturaleza !== "egreso" && !c.importe_libre}
              modoInicial={rep ? "reparto" : regla?.lineas.some((l) => l.con_fondo) ? "operacion" : "ninguno"} repartoInicial={valores(rep)}
              objetivo={c.precio_vigente === null ? null : Math.round(c.precio_vigente * 100)}
            />
          </>
        )}
        {versiones.length > 0 && (
          <Tabla etiqueta="Historial de la cuenta">
            <thead><tr><th>Rige desde</th><th>Cuenta</th><th>Reparto</th><th>Estado</th></tr></thead>
            <tbody>{versiones.map((v) => (
              <tr key={v.id}><td>{formatearFecha(v.desde)}</td><td className="num">{cuentaDe(v) ?? "—"}{v.lineas.length > 2 ? ` (+${v.lineas.length - 2} líneas)` : ""}</td>
                <td>{repartoDe(v)?.map((x) => `${x.fondo} ${bs(x.importe)}`).join(" · ") ?? "—"}</td>
                <td>{v.vigente ? "Rige hoy" : v.desde > hoy ? "Programada" : "Anterior"}</td></tr>
            ))}</tbody>
          </Tabla>
        )}
      </div>
      <div className="caja">
        <h2 className="sec">Uso</h2>
        <p className="hint">Algunos conceptos tienen un papel especial en la ventanilla. Solo un concepto puede tener cada uso.</p>
        {usosPosibles.length === 0 && !c.uso ? <p className="hint">Este concepto no tiene usos disponibles: {Object.values(USOS).map((u) => `«${u.etiqueta}» pide ${u.requisito}`).join("; ")}.</p> : (
          <FormAccion accion={guardarUso} boton="Guardar uso">
            <input type="hidden" name="concepto" value={c.codigo} />
            <input type="hidden" name="actual" value={c.uso ?? ""} />
            <div className="field">
              <label htmlFor="uso">Uso de este concepto</label>
              <select id="uso" name="uso" className="input" defaultValue={c.uso ?? ""}>
                <option value="">{c.uso ? "Quitar el uso" : "Ninguno"}</option>
                {usosPosibles.map(([k, u]) => <option key={k} value={k}>{u.etiqueta}</option>)}
              </select>
              <ErrorCampo name="uso" />
              <span className="hint">{c.uso ? `Hoy es el concepto de «${USOS[c.uso]?.etiqueta ?? c.uso}».` : "Si otro concepto ya tiene el uso, lo pierde."}</span>
            </div>
          </FormAccion>
        )}
      </div>
    </>
  );
}
