import { escribe, type Rol } from "@/lib/menu";
import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { AvisoPagina } from "@/components/aviso-pagina";
import { CAJA_TIPOS, MONEDAS } from "@/lib/configuracion-entrada";
import { asignarCaja, guardarCaja, guardarCuentaBancaria, guardarDelegado, hacerHabitual, quitarCaja } from "../acciones";
import { asignaciones, cajas, cuentasImputables, delegadoCobra, usuariosDeCaja } from "../datos";
import { Pagina, Tabla } from "../pagina";

export const metadata = { title: "Cajas" };

export default function Page() {
  return <Pagina titulo="Cajas" hijo={Cajas} />;
}

async function Cajas(rol: Rol) {
  const edita = escribe(rol);
  const [lista, usuarios, asignadas, delegado, cuentas] = await Promise.all([cajas(), usuariosDeCaja(), asignaciones(), delegadoCobra(), edita ? cuentasImputables() : []]);
  const email = new Map(usuarios.map((u) => [u.id, u.nombre ?? u.email])); // el nombre; el correo solo para quien no lo tiene
  const responsables = (codigo: string) => asignadas.filter((a) => a.codigo === codigo).map((a) => email.get(a.user_id) ?? "Usuario inactivo").join(", ");
  const de = (tipo: string, moneda: string) => `${CAJA_TIPOS[tipo] ?? tipo} ${moneda === "USD" ? "$us" : "Bs"}`;
  return (
    <>
      <datalist id="cuentas-caja">{cuentas.map((c) => <option key={c.codigo} value={c.codigo}>{c.nombre} ({c.moneda})</option>)}</datalist>
      {edita && (
        <div className="caja">
          <FormAccion accion={guardarCaja} boton="Guardar caja">
            <Campo id="codigo" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} placeholder="Ej.: ING-AUX" ayuda="Un nombre corto que inventas para distinguir esta caja, por ejemplo «ING-AUX». No es la cuenta contable. Si repites uno que ya existe, se corrige esa caja." />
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
            <Campo id="cuenta" name="cuenta" spellCheck={false} etiqueta="Cuenta contable" inputMode="numeric" list="cuentas-caja" required maxLength={7} ayuda="Código del plan de cuentas donde se registra esta caja." />
          </FormAccion>
        </div>
      )}
      <p className="hint">Puede haber varias cajas de un mismo tipo, una por responsable, cada una con su propia cuenta contable. El tipo y la moneda no se pueden cambiar después.</p>
      {edita && (
        <div className="caja">
          <h2 className="sec">Cuenta de banco</h2>
          <p className="hint">Una cuenta de banco no se arquea: se mueve con traspasos, con egresos por cheque o transferencia y con sus comisiones e intereses. La de uso general recibe además los cobros de Otros ingresos y Vender material. Puede haber varias por moneda.</p>
          <FormAccion accion={guardarCuentaBancaria} boton="Guardar cuenta de banco">
            <Campo id="bn-codigo" name="codigo" spellCheck={false} etiqueta="Código" required maxLength={20} placeholder="Ej.: BCO-GENERAL" ayuda="Un nombre corto que inventas para distinguir esta cuenta, por ejemplo «BCO-GENERAL» o «BCO-AHORROS». No es el número del banco ni la cuenta contable. Si repites uno que ya existe, se corrige esa cuenta." />
            <Campo id="bn-nombre" name="nombre" etiqueta="Nombre" required maxLength={80} ayuda="Como se verá en Cajas, por ejemplo «Banco Unión Bs»." />
            <Campo id="bn-banco" name="banco" etiqueta="Banco" required maxLength={80} />
            <Campo id="bn-numero" name="numero" spellCheck={false} etiqueta="Número de cuenta" required maxLength={40} />
            <div className="field">
              <label htmlFor="bn-moneda">Moneda</label>
              <select id="bn-moneda" name="moneda" className="input" defaultValue="BOB">
                {MONEDAS.map((m) => <option key={m} value={m}>{m === "BOB" ? "Bolivianos (Bs)" : "Dólares ($us)"}</option>)}
              </select>
            </div>
            <div className="field">
              <label htmlFor="bn-uso">Uso</label>
              <select id="bn-uso" name="uso" className="input" defaultValue="">
                <option value="">General (si ya existe, no cambia)</option>
                <option value="general">Cuenta general</option>
                <option value="ahorro">Cuenta de ahorros</option>
              </select>
              <p className="hint">La cuenta de ahorros solo recibe y entrega dinero de las cajas de ahorro.</p>
            </div>
            <Campo id="bn-cuenta" name="cuenta" spellCheck={false} etiqueta="Cuenta contable" inputMode="numeric" list="cuentas-caja" required maxLength={7} ayuda="Código del plan de cuentas donde se registra esta cuenta de banco." />
          </FormAccion>
        </div>
      )}
      <h2 className="sec">Cajas</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay cajas.</p> : (
        <Tabla etiqueta="Cajas">
          <thead><tr><th>Código</th><th>Nombre</th><th>Tipo</th><th>Moneda</th><th>Responsable</th><th>Cuenta</th><th>Banco y número</th></tr></thead>
          <tbody>{lista.map((c) => <tr key={c.id}><td>{c.codigo}</td><td>{c.nombre}</td><td>{c.tipo === "banco" ? (c.uso === "ahorro" ? "Banco de ahorros" : "Banco general") : (CAJA_TIPOS[c.tipo] ?? c.tipo)}</td><td>{c.moneda}</td><td>{responsables(c.codigo) || "—"}</td><td>{c.cuenta_codigo}</td><td>{c.banco ? `${c.banco} · ${c.numero_cuenta}` : "—"}</td></tr>)}</tbody>
        </Tabla>
      )}
      <h2 className="sec">Quién usa cada caja</h2>
      <p className="hint">Cada usuario cobra y paga en sus cajas asignadas. Puede tener varias del mismo tipo y moneda: al cobrar elige en cuál, y la pantalla arranca en la habitual. Si de un tipo y moneda hay una sola caja y no es de nadie, se cobra ahí sin asignarla; la auxiliar y la secretaria solo cuentan en el arqueo las que tengan asignadas.</p>
      {edita && lista.some((c) => c.tipo !== "banco") && (
        <div className="caja">
          <FormAccion accion={asignarCaja} boton="Asignar caja">
            <div className="field">
              <label htmlFor="as-usuario">Usuario</label>
              <select id="as-usuario" name="usuario" className="input" required defaultValue="">
                <option value="" disabled>Elige el usuario</option>
                {usuarios.map((u) => <option key={u.id} value={u.id}>{u.nombre ? `${u.nombre} · ${u.email}` : u.email} ({u.rol})</option>)}
              </select>
            </div>
            <div className="field">
              <label htmlFor="as-caja">Caja</label>
              <select id="as-caja" name="caja" className="input" required defaultValue="">
                <option value="" disabled>Elige la caja</option>
                {lista.filter((c) => c.tipo !== "banco").map((c) => <option key={c.id} value={c.codigo}>{c.nombre} ({de(c.tipo, c.moneda)})</option>)}
              </select>
              <p className="hint">Se suma a las que ya tenga. La primera de cada tipo y moneda queda como habitual.</p>
            </div>
          </FormAccion>
        </div>
      )}
      {asignadas.length === 0 ? <p className="hint">Nadie tiene caja asignada.</p> : (
        <Tabla etiqueta="Cajas asignadas" apilada>
          <thead><tr><th>Usuario</th><th>Caja</th><th>Tipo</th><th>Habitual</th>{edita && <th><span className="sr-only">Acciones</span></th>}</tr></thead>
          <tbody>{asignadas.map((a) => ({ ...a, email: email.get(a.user_id) ?? "Usuario inactivo" })).sort((a, b) => a.email.localeCompare(b.email) || a.codigo.localeCompare(b.codigo)).map((a) => (
            <tr key={`${a.user_id}-${a.codigo}`}>
              <td>{a.email}</td><td>{a.nombre}</td><td>{de(a.tipo, a.moneda)}</td>
              <td>{a.habitual ? "Habitual" : !edita ? "—" : <FormAccion accion={hacerHabitual} boton={<>Hacer habitual<span className="sr-only"> {a.nombre} de {a.email}</span></>} aviso secundario>
                <input type="hidden" name="usuario" value={a.user_id} />
                <input type="hidden" name="caja" value={a.codigo} />
              </FormAccion>}</td>
              {edita && <td><FormAccion accion={quitarCaja} boton={<>Quitar<span className="sr-only"> {a.nombre} de {a.email}</span></>} aviso secundario>
                <input type="hidden" name="usuario" value={a.user_id} />
                <input type="hidden" name="caja" value={a.codigo} />
              </FormAccion></td>}
            </tr>
          ))}</tbody>
        </Tabla>
      )}
      <h2 className="sec">Delegado</h2>
      <p className="hint">Ve todo el sistema y no cobra. Si la dirigencia lo decide, se le habilita aquí; cada cobro entra en su propia caja, que se le asigna arriba. Para apagarlo, primero tiene que entregar el dinero de su caja.</p>
      {rol === "ADM" ? (
        <FormAccion accion={guardarDelegado} boton="Guardar delegado" secundario>
          <div className="field cfg-confirma"><label><input key={String(delegado.hojas)} type="checkbox" name="hojas" value="si" defaultChecked={delegado.hojas} /> Vende hojas de ruta</label></div>
          <div className="field cfg-confirma"><label><input key={String(delegado.ahorro)} type="checkbox" name="ahorro" value="si" defaultChecked={delegado.ahorro} /> Recibe ahorro (por separado; con la hoja necesita además «Vende hojas de ruta»)</label></div>
        </FormAccion>
      ) : <p>{delegado.hojas ? "Vende hojas de ruta" : "No vende hojas de ruta"} y {delegado.ahorro ? `recibe ahorro ${delegado.hojas ? "con la hoja y por separado" : "por separado"}` : "no recibe ahorro"}. Lo cambia Administración.</p>}
      <AvisoPagina />
    </>
  );
}
