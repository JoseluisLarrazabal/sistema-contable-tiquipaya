import { AvisoPagina } from "@/components/aviso-pagina";
import { Campo } from "@/components/campo";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { ROLES, type Rol as CodigoRol } from "@/lib/menu";
import { hoyIso } from "@/lib/fechas";
import { hayClaveServicio } from "@/lib/supabase/admin";
import { exigirRol } from "@/lib/sesion";
import { PUEDE_ROL, ROLES_USUARIO } from "@/lib/usuarios-entrada";
import { usuarios } from "../datos";
import { Pagina, Tabla } from "../pagina";
import { cambiarRol, crearUsuario, desactivarUsuario, guardarDatos, restablecerClave } from "./acciones";
import { CampoClave } from "./campo-clave";
import { CamposUsuario } from "./campos-usuario";

export const metadata = { title: "Usuarios" };

export default function Page() {
  return <Pagina titulo="Usuarios" hijo={Usuarios} roles={["ADM"]} />;
}

function Rol({ id, defecto }: { id: string; defecto?: string }) {
  return (
    <div className="field">
      <label htmlFor={id}>Rol</label>
      <select id={id} name="rol" className="input" required defaultValue={defecto ?? ""}>
        {!defecto && <option value="" disabled>Elige…</option>}
        {Object.entries(ROLES_USUARIO).map(([c, n]) => <option key={c} value={c}>{n} ({c})</option>)}
      </select>
    </div>
  );
}

async function Usuarios() {
  const [lista, { userId }] = await Promise.all([usuarios(), exigirRol("ADM")]);
  const clave = hayClaveServicio();
  // Las marcas vienen en UTC: pasadas las 20:00 de La Paz ya son «mañana» en UTC, así que el día se calcula en la zona de la organización.
  const fecha = (s: string) => formatearFecha(hoyIso(new Date(s)));
  const rol = (c: string) => ROLES[c as CodigoRol] ?? c;
  return (
    <>
      <AvisoPagina />
      {clave ? (
        <div className="caja">
          <FormAccion accion={crearUsuario} boton="Crear usuario" aviso><CamposUsuario /></FormAccion>
        </div>
      ) : (
        <p className="hint cfg-alerta" role="status">
          Todavía no se pueden crear usuarios ni restablecer contraseñas: falta configurar la clave de servicio en el servidor (SUPABASE_SERVICE_ROLE_KEY).
          Avisa a soporte. Cambiar roles y desactivar usuarios sí funciona.
        </p>
      )}
      <h2 className="sec">Qué puede cada rol</h2>
      <ul className="cfg-detalle">{Object.entries(ROLES_USUARIO).map(([c, n]) => <li key={c}><b>{n} ({c}).</b> {PUEDE_ROL[c]}</li>)}</ul>
      <h2 className="sec">Usuarios de la organización</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay usuarios.</p> : (
        <Tabla etiqueta="Usuarios de la organización">
          <thead><tr><th>Correo</th><th>Nombre</th><th>Rol</th><th>Estado</th><th>Alta</th></tr></thead>
          <tbody>{lista.map((u) => (
            <tr key={u.user_id}>
              <td>{u.correo}{u.user_id === userId && <span className="hint"> (tú)</span>}</td>
              <td>{u.firma ?? "—"}</td>
              <td>{rol(u.rol)}</td>
              <td>{u.activo ? "Activo" : `Desactivado el ${fecha(u.desactivado_at ?? u.alta)}`}</td>
              <td>{fecha(u.alta)}</td>
            </tr>
          ))}</tbody>
        </Tabla>
      )}
      {lista.length > 0 && (
        <>
          <h2 className="sec">Datos, rol y acceso</h2>
          <p className="hint">En las firmas de los arqueos y de los pagos sale el nombre para firmar y, si no lo trae ya, el primer apellido. Sin nombre para firmar, la línea queda en blanco. El C.I. y el celular solo los ve Administración. Cada persona usa su propia cuenta; cambiar el nombre cambia lo que sale al reimprimir.</p>
          <ul className="cfg-filas">{lista.map((u) => (
            <li key={u.user_id} className="cfg-fila">
              <div className="cfg-txt"><b>{u.correo}</b><span className="hint">{u.activo ? `Activo · ${rol(u.rol)}` : "Desactivado"}{u.firma ? ` · ${u.firma}` : ""}</span></div>
              <details className="acc">
                <summary>{u.activo ? "Gestionar" : "Reactivar"}<span className="sr-only"> a {u.correo}</span></summary>
                <FormAccion key={JSON.stringify([u.nombre, u.primer_apellido, u.segundo_apellido, u.celular, u.ci])} accion={guardarDatos} boton="Guardar datos" aviso secundario>
                  <input type="hidden" name="usuario" value={u.user_id} />
                  <Campo id={`n${u.user_id}`} name="nombre" etiqueta="Nombre para firmar" maxLength={80} defaultValue={u.nombre ?? ""} />
                  <Campo id={`pa${u.user_id}`} name="primer_apellido" etiqueta="Primer apellido" maxLength={80} defaultValue={u.primer_apellido ?? ""} />
                  <Campo id={`sa${u.user_id}`} name="segundo_apellido" etiqueta="Segundo apellido" maxLength={80} defaultValue={u.segundo_apellido ?? ""} />
                  <Campo id={`c${u.user_id}`} name="celular" etiqueta="Celular" type="tel" maxLength={30} defaultValue={u.celular ?? ""} />
                  <Campo id={`ci${u.user_id}`} name="ci" etiqueta="C.I." maxLength={30} defaultValue={u.ci ?? ""} />
                </FormAccion>
                {u.user_id === userId ? null : u.activo ? (
                  <>
                    <FormAccion accion={cambiarRol} boton="Cambiar rol" aviso>
                      <input type="hidden" name="usuario" value={u.user_id} />
                      <Rol id={`r${u.user_id}`} defecto={u.rol} />
                    </FormAccion>
                    {clave && (
                      <FormAccion accion={restablecerClave} boton="Restablecer contraseña" aviso>
                        <input type="hidden" name="usuario" value={u.user_id} />
                        <CampoClave id={`p${u.user_id}`} />
                      </FormAccion>
                    )}
                    <FormAccion accion={desactivarUsuario} boton="Desactivar usuario" aviso>
                      <input type="hidden" name="usuario" value={u.user_id} />
                      <p className="hint">Ya no podrá entrar ni usar el sistema. Su historial se conserva y se puede reactivar. La base impide dejar la organización sin administrador.</p>
                    </FormAccion>
                  </>
                ) : (
                  <FormAccion accion={cambiarRol} boton="Reactivar usuario" aviso>
                    <input type="hidden" name="usuario" value={u.user_id} />
                    <Rol id={`a${u.user_id}`} defecto={u.rol} />
                  </FormAccion>
                )}
              </details>
            </li>
          ))}</ul>
        </>
      )}
    </>
  );
}
