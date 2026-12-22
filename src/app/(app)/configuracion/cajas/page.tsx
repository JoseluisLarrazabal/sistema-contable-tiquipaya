import { escribe, type Rol } from "@/lib/menu";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { CAJA_TIPOS, MONEDAS } from "@/lib/configuracion-entrada";
import { guardarCaja, guardarCuentaBancaria } from "../acciones";
import { cajas } from "../datos";
import { Pagina, Tabla } from "../pagina";

export const metadata = { title: "Cajas" };

export default function Page() {
  return <Pagina titulo="Cajas" hijo={Cajas} />;
}

async function Cajas(rol: Rol) {
  const edita = escribe(rol);
  const lista = await cajas();
  return (
    <>
      {edita && (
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
      )}
      <p className="hint">Una sola caja por tipo y moneda. El tipo y la moneda no se pueden cambiar después.</p>
      {edita && (
        <div className="caja">
          <h2 className="sec">Cuenta de banco</h2>
          <p className="hint">Una cuenta de banco no se arquea ni recibe cobros: solo se mueve con traspasos. Puede haber varias por moneda.</p>
          <FormAccion accion={guardarCuentaBancaria} boton="Guardar cuenta de banco">
            <Campo id="bn-codigo" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} ayuda="Si ya existe, se cambia su nombre, el banco, el número y su cuenta." />
            <Campo id="bn-nombre" name="nombre" etiqueta="Nombre" required maxLength={80} ayuda="Como se verá en Cajas, por ejemplo «Banco Unión Bs»." />
            <Campo id="bn-banco" name="banco" etiqueta="Banco" required maxLength={80} />
            <Campo id="bn-numero" name="numero" spellCheck={false} etiqueta="Número de cuenta" required maxLength={40} />
            <div className="field">
              <label htmlFor="bn-moneda">Moneda</label>
              <select id="bn-moneda" name="moneda" className="input" defaultValue="BOB">
                {MONEDAS.map((m) => <option key={m} value={m}>{m === "BOB" ? "Bolivianos (Bs)" : "Dólares ($us)"}</option>)}
              </select>
            </div>
            <Campo id="bn-cuenta" name="cuenta" spellCheck={false} etiqueta="Cuenta contable" inputMode="numeric" required maxLength={7} ayuda="Código del plan de cuentas donde se registra esta cuenta de banco." />
          </FormAccion>
        </div>
      )}
      <h2 className="sec">Cajas</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay cajas.</p> : (
        <Tabla etiqueta="Cajas">
          <thead><tr><th>Código</th><th>Nombre</th><th>Tipo</th><th>Moneda</th><th>Cuenta</th><th>Banco y número</th></tr></thead>
          <tbody>{lista.map((c) => <tr key={c.id}><td>{c.codigo}</td><td>{c.nombre}</td><td>{c.tipo === "banco" ? "Banco" : (CAJA_TIPOS[c.tipo] ?? c.tipo)}</td><td>{c.moneda}</td><td>{c.cuenta_codigo}</td><td>{c.banco ? `${c.banco} · ${c.numero_cuenta}` : "—"}</td></tr>)}</tbody>
        </Tabla>
      )}
    </>
  );
}
