import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { CAJA_TIPOS, MONEDAS } from "@/lib/configuracion-entrada";
import { guardarCaja } from "../acciones";
import { cajas } from "../datos";
import { Pagina, Tabla } from "../pagina";

export const metadata = { title: "Cajas" };

export default function Page() {
  return <Pagina titulo="Cajas" hijo={Cajas} />;
}

async function Cajas() {
  const lista = await cajas();
  return (
    <>
      <div className="caja">
        <FormAccion accion={guardarCaja} boton="Guardar caja">
          <Campo id="codigo" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} ayuda="Si ya existe, se cambia su nombre y su cuenta." />
          <Campo id="nombre" name="nombre" etiqueta="Nombre" required maxLength={80} />
          <div className="field">
            <label htmlFor="tipo">Tipo</label>
            <select id="tipo" name="tipo" className="input" defaultValue="ingresos">
              {Object.entries(CAJA_TIPOS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
            </select>
          </div>
          <div className="field">
            <label htmlFor="moneda">Moneda</label>
            <select id="moneda" name="moneda" className="input" defaultValue="BOB">
              {MONEDAS.map((m) => <option key={m} value={m}>{m === "BOB" ? "Bolivianos (Bs)" : "Dólares ($us)"}</option>)}
            </select>
          </div>
          <Campo id="cuenta" name="cuenta" spellCheck={false} etiqueta="Cuenta contable" inputMode="numeric" required maxLength={7} ayuda="Código del plan de cuentas donde se registra esta caja." />
        </FormAccion>
      </div>
      <p className="hint">Una sola caja por tipo y moneda. El tipo y la moneda no se pueden cambiar después.</p>
      <h2 className="sec">Cajas</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay cajas.</p> : (
        <Tabla etiqueta="Cajas">
          <thead><tr><th>Código</th><th>Nombre</th><th>Tipo</th><th>Moneda</th><th>Cuenta</th></tr></thead>
          <tbody>{lista.map((c) => <tr key={c.id}><td>{c.codigo}</td><td>{c.nombre}</td><td>{CAJA_TIPOS[c.tipo] ?? c.tipo}</td><td>{c.moneda}</td><td>{c.cuenta_codigo}</td></tr>)}</tbody>
        </Tabla>
      )}
    </>
  );
}
