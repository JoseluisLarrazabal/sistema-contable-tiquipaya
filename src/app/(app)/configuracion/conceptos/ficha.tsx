import Link from "next/link";
import { Campo } from "@/components/campo";
import { ErrorCampo, FormAccion } from "@/components/form-accion";
import { escribe, ROLES, type Rol } from "@/lib/menu";
import { agruparReglas, COBRADORES, cobradoresDe, cuentaDe, NATURALEZAS, reglaVigente, repartoDe, USOS, centavos, llevaRequisito, modoDeRegla, REQUISITOS, type Concepto, type Requisito } from "@/lib/conceptos";
import { formatearFecha } from "@/lib/buscar";
import { formatearBs } from "@/lib/dinero";
import { hoyIso } from "@/lib/fechas";
import { cuentasImputables, noEsDinero, fondos, reglas, series, tarifas } from "../datos";
import { Tabla } from "../pagina";
import { guardarConcepto, guardarCuenta, guardarPrecio, guardarRequisito, guardarUso } from "./acciones";
import { FormCuenta } from "./form-cuenta";
import { FormPrecio } from "./form-precio";

const bs = (n: number) => formatearBs(Math.round(n * 100));

// Ficha de un concepto (c = null: concepto nuevo). Cada bloque se guarda por separado; los de precio y cuenta aparecen cuando el concepto ya existe.
export async function Ficha({ c, rol }: { c: Concepto | null; rol: Rol }) {
  const hoy = hoyIso();
  const [lista, fnd] = await Promise.all([series(), fondos()]);
  const vigentes = fnd.filter((f) => f.vigente_desde <= hoy && (!f.vigente_hasta || f.vigente_hasta >= hoy));
  const opcionesSerie = lista.filter((s) => s.codigo !== "AS");
  const edita = escribe(rol);
  return (
    <>
      <div className="caja">
        <h2 className="sec">Datos del concepto</h2>
        {c && !edita ? (
          <dl className="cta-datos">
            <dt>Código</dt><dd className="num">{c.codigo}</dd>
            <dt>Nombre</dt><dd>{c.nombre}</dd>
            <dt>Tipo</dt><dd>{NATURALEZAS[c.naturaleza]?.etiqueta ?? c.naturaleza}</dd>
            <dt>Serie</dt><dd>{c.serie}</dd>
            <dt>Cómo se cobra</dt><dd>{c.importe_libre ? "Importe libre" : "Precio fijo (tarifa)"}</dd>
            <dt>Fondo habitual</dt><dd>{c.fondo ?? "Ninguno"}</dd>
            <dt>Quién puede cobrarlo</dt><dd>{c.roles_habilitados.map((r) => ROLES[r as Rol] ?? r).join(", ")}</dd>
            <dt>Estado</dt><dd>{c.activo ? "Activo" : "Inactivo"}</dd>
          </dl>
        ) : opcionesSerie.length === 0 ? (
          <p className="hint cfg-alerta">Primero configura las <Link href="/configuracion/series">series de recibos</Link>: cada concepto numera sus recibos con una serie.</p>
        ) : (
          <FormAccion accion={guardarConcepto} boton={c ? "Guardar concepto" : "Crear concepto"}>
            {c ? <><input type="hidden" name="codigo" value={c.codigo} /><div className="field"><span className="etq-campo">Código</span><p className="num cfg-codigo"><b>{c.codigo}</b></p></div></>
              : <><input type="hidden" name="nuevo" value="si" /><Campo id="codigo" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} ayuda="Letras y números, sin espacios. No se puede cambiar después." /></>}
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
              <select id="serie" name="serie" className="input" required defaultValue={c?.serie ?? ""}>
                <option value="" disabled>Elige la serie…</option>
                {opcionesSerie.map((s) => <option key={s.codigo} value={s.codigo}>{s.codigo} · {s.nombre}</option>)}
              </select>
              <ErrorCampo name="serie" />
            </div>
            {!c && rol === "CON" ? (
              <Campo id="precio" name="precio" className="input num" inputMode="decimal" etiqueta="Monto fijo (Bs, opcional)" ayuda="Con monto, se cobra siempre ese precio desde hoy. Vacío: el importe lo escribe quien cobra." />
            ) : (
            <div className="field">
              <label htmlFor="cobro">Cómo se cobra</label>
              <select id="cobro" name="cobro" className="input" defaultValue={c?.importe_libre ? "libre" : "precio"}>
                <option value="precio">Precio fijo (tarifa)</option>
                <option value="libre">Importe libre</option>
              </select>
              <ErrorCampo name="cobro" />
            </div>
            )}
            {c ? (
              <div className="field"><span className="etq-campo">Fondo habitual</span><input type="hidden" name="fondo" value={c.fondo ?? ""} />
                <p className="cfg-codigo"><b>{c.fondo ?? "Ninguno"}</b></p><span className="hint">{c.uso === "activo_compra" ? "La compra de activos no lleva fondo." : <>Se cambia en <Link href="/configuracion/fondos/distribucion">Distribución por fondo</Link>.</>}</span></div>
            ) : (
              <div className="field">
                <label htmlFor="fondo">Fondo habitual (opcional)</label>
                <select id="fondo" name="fondo" className="input" defaultValue="">
                  <option value="">Ninguno</option>
                  {vigentes.map((f) => <option key={f.id} value={f.codigo}>{f.codigo} · {f.nombre}</option>)}
                </select>
              </div>
            )}
            <div className="field cfg-confirma"><label><input type="checkbox" name="activo" value="si" defaultChecked={c?.activo ?? true} /> Activo (se puede cobrar)</label></div>
            <div className="field cfg-confirma"><label><input type="checkbox" name="exige_persona" value="si" defaultChecked={c?.exige_persona} /> Pedir el socio o persona en cada operación</label><ErrorCampo name="exige_persona" /></div>
            <div className="field">
              <label htmlFor="quien">Quién puede cobrarlo</label>
              <select id="quien" name="quien" className="input" defaultValue={c ? cobradoresDe(c.roles_habilitados) : "adm_con"}>
                {Object.entries(COBRADORES).map(([k, v]) => <option key={k} value={k}>{v.etiqueta}</option>)}
                {c && cobradoresDe(c.roles_habilitados) === "otro" && <option value="otro">Se conserva: {c.roles_habilitados.join(", ")}</option>}
              </select>
              <span className="hint">«También ventanilla» solo vale para ingresos y materiales con precio fijo, y para la reposición de material (10016).</span><ErrorCampo name="quien" />
            </div>
            <div className="field cfg-confirma"><label><input type="checkbox" name="estable" value="si" defaultChecked={c?.precio_estable} /> Precio estable</label>
              <span className="hint">Cambiar su precio pide una confirmación aparte.</span></div>
          </FormAccion>
        )}
        {c?.uso && USOS[c.uso]?.serie && USOS[c.uso].serie !== c.serie && (
          <p className="hint cfg-alerta" role="status">El uso «{USOS[c.uso].etiqueta}» numera sus recibos con la serie {USOS[c.uso].serie}, y este concepto usa la serie {c.serie}.</p>
        )}
      </div>
      {c ? <Resto c={c} rol={rol} hoy={hoy} vigentes={vigentes} /> : <p className="hint">Al crear el concepto podrás poner su precio, su cuenta contable y su uso.</p>}
    </>
  );
}

async function Resto({ c, rol, hoy, vigentes }: { c: Concepto; rol: Rol; hoy: string; vigentes: { codigo: string; nombre: string }[] }) {
  const edita = escribe(rol);
  const [precios, lineas, cuentas] = await Promise.all([tarifas(c.codigo), reglas(c.codigo), cuentasImputables()]);
  const versiones = agruparReglas(lineas).filter((r) => c.naturaleza !== "ahorro" || r.sentido === "entrada"); // la de devolver el ahorro es la misma cuenta, invertida
  const regla = reglaVigente(versiones, c.naturaleza);
  const rep = regla ? repartoDe(regla) : null;
  const fondosOp = vigentes.map((f) => ({ codigo: f.codigo, nombre: f.nombre }));
  const valores = (r: { fondo: string; importe: number }[] | null | undefined) => Object.fromEntries((r ?? []).map((x) => [x.fondo, String(x.importe).replace(".", ",")]));
  // Con precio (Bs) no se ofrecen las cuentas en dólares (la base las rechaza); la cuenta que ya tiene la regla se conserva en la lista.
  const actual = regla ? cuentaDe(regla) : null;
  const ofrecida = (x: { codigo: string; moneda: string }) => c.importe_libre || x.moneda === "BOB" || x.codigo === actual;
  const sinDinero = cuentas.filter(noEsDinero);
  const opcionesCuenta = sinDinero.filter(ofrecida), ocultas = sinDinero.filter((x) => !ofrecida(x));
  const simple = NATURALEZAS[c.naturaleza]?.simple;
  const lineasRegla = regla?.lineas.length ?? 0;
  const usosPosibles = Object.entries(USOS).filter(([, u]) => u.aplica(c));
  // El de la compra de activos no tiene cuenta propia ni cambia de uso.
  if (c.uso === "activo_compra") return <p className="hint">Lo usa «Nuevo activo», en Contabilidad, Activos fijos: la cuenta de cada compra es la de la categoría del activo. No se cobra ni se paga desde otra pantalla.</p>;
  return (
    <>
      {!c.importe_libre && (
        <div className="caja">
          <h2 className="sec">Precio</h2>
          <p>{c.precio_vigente !== null ? <>Hoy cobra <b className="num">{bs(c.precio_vigente)}</b>.</> : <b className="cfg-alerta">Todavía no tiene precio.</b>}</p>
          {rol === "CON" ? (
            <FormPrecio
              accion={guardarPrecio} concepto={c.codigo} naturaleza={c.naturaleza} hoy={hoy} precioInicial={c.precio_vigente !== null ? String(c.precio_vigente).replace(".", ",") : ""}
              fondos={fondosOp} reglas={versiones} precios={precios} pideConfirmar={c.precio_estable && precios.length > 0}
            />
          ) : <p className="hint">Solo Contabilidad cambia los precios. Aquí puedes verlos.</p>}
          {precios.length > 0 && (
            <Tabla etiqueta="Historial de precios">
              <thead><tr><th>Rige desde</th><th>Precio</th><th>Estado</th><th>Reparto guardado</th></tr></thead>
              <tbody>{precios.map((t) => (
                <tr key={t.id}><td>{formatearFecha(t.vigente_desde)}</td><td>{bs(t.precio)}</td>
                  <td>{t.vigente ? "Rige hoy" : t.vigente_desde > hoy ? "Programado" : "Anterior"}</td>
                  <td>{t.reparto?.map((x) => `${x.fondo} ${bs(x.importe)}`).join(" · ") ?? "—"}</td></tr>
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
          <p className="hint cfg-alerta">No hay un plan de cuentas activo con cuentas de detalle. Actívalo en «Plan de cuentas» antes de elegir la cuenta.</p>
        ) : (
          <>
            <p>{regla ? <>Hoy {c.naturaleza === "egreso" ? "paga" : "cobra"} con la cuenta <b className="num">{cuentaDe(regla)}</b>
              {" "}({cuentas.find((x) => x.codigo === cuentaDe(regla))?.nombre ?? "cuenta que ya no está disponible"}).</> : <b className="cfg-alerta">Todavía no tiene cuenta.</b>}</p>
            {edita && precios.some((t) => t.vigente && t.vigente_desde < hoy) && (
              <p className="hint">Corregir aquí el reparto no cambia el de las gestiones pasadas que se cobran con el precio vigente: para eso, guarda ese mismo precio con fecha de hoy (o de mañana, si hoy ya se cobró) y luego corrige el reparto del precio anterior.</p>
            )}
            {edita && <FormCuenta
              accion={guardarCuenta} concepto={c.codigo} naturaleza={c.naturaleza} cuentas={opcionesCuenta} cuentaInicial={regla ? cuentaDe(regla) : null}
              personaInicial={!!regla?.lineas.some((l) => l.con_persona)} exigePersona={c.exige_persona} importeLibre={c.importe_libre} ocultas={ocultas} versiones={versiones} cambiaFondo={rol === "CON" || !regla} fondos={fondosOp} hoy={hoy} puedeRepartir={c.naturaleza !== "egreso" && !c.importe_libre}
              modoInicial={modoDeRegla(regla)} repartoInicial={valores(rep)}
              precios={precios.map((t) => ({ desde: t.vigente_desde, centavos: centavos(t.precio) }))}
            />}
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
        {!edita ? <p>{c.uso ? `Hoy es el concepto de «${USOS[c.uso]?.etiqueta ?? c.uso}».` : "Sin uso especial."}</p> : usosPosibles.length === 0 && !c.uso ? <p className="hint">Este concepto no tiene usos disponibles: {Object.entries(USOS).filter(([k]) => k !== "activo_compra").map(([, u]) => `«${u.etiqueta}» pide ${u.requisito}`).join("; ")}.</p> : (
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
              {usosPosibles.some(([, u]) => u.serie && u.serie !== c.serie) && (
                <span className="hint">Si le das un uso: {usosPosibles.filter(([, u]) => u.serie && u.serie !== c.serie).map(([, u]) => `«${u.etiqueta}» numera con la serie ${u.serie}`).join("; ")}. Este concepto usa la serie {c.serie}, que se cambia arriba.</span>
              )}
              <span className="hint">{c.uso ? `Hoy es el concepto de «${USOS[c.uso]?.etiqueta ?? c.uso}».` : "Si otro concepto ya tiene el uso, lo pierde."}</span>
            </div>
          </FormAccion>
        )}
      </div>
      {(llevaRequisito(c) || c.requisito) && (
        <div className="caja">
          <h2 className="sec">Requisito del Canastón</h2>
          <p className="hint">La cuota sindical y el Pro-Canastón se cobran indicando la gestión. Una multa impide recibir el Canastón mientras se deba.</p>
          {!edita ? <p>{c.requisito ? `Cuenta como «${REQUISITOS[c.requisito as Requisito]}».` : "No es un requisito."}</p> : (
            <FormAccion accion={guardarRequisito} boton="Guardar requisito">
              <input type="hidden" name="concepto" value={c.codigo} />
              <div className="field">
                <label htmlFor="requisito">Este concepto es</label>
                <select id="requisito" name="requisito" className="input" defaultValue={c.requisito ?? ""}>
                  <option value="">Ningún requisito</option>
                  {Object.entries(REQUISITOS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
                </select>
                <ErrorCampo name="requisito" />
              </div>
            </FormAccion>
          )}
        </div>
      )}
    </>
  );
}
