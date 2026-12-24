import { escribe, type Rol } from "@/lib/menu";
import { FormAccion } from "@/components/form-accion";
import { formatearFecha } from "@/lib/buscar";
import { hoyIso } from "@/lib/fechas";
import { abrirGestion } from "../acciones";
import { gestiones } from "../datos";
import { Pagina, Tabla } from "../pagina";
import { CamposGestion } from "./campos-gestion";

export const metadata = { title: "Gestión contable" };

export default function Page() {
  return <Pagina titulo="Gestión contable" hijo={Gestion} />;
}

const ESTADO: Record<string, string> = { abierto: "Abierta", en_revision: "En revisión", cerrado: "Cerrada" };

async function Gestion(rol: Rol) {
  const edita = escribe(rol);
  const lista = await gestiones();
  const actual = Number(hoyIso().slice(0, 4));
  // Con la base vacía se propone el año en curso; después el campo queda vacío: abrir la siguiente exige escribirla y confirmarla.
  const ayuda = lista.length
    ? `La siguiente es ${lista[0].anio + 1} y se puede abrir hasta ${actual + 1}. Cada gestión sigue a la anterior, del 1 de enero al 31 de diciembre, con sus 12 periodos.`
    : `La primera puede ser ${actual - 1} o ${actual}. Del 1 de enero al 31 de diciembre, con sus 12 periodos. Cada gestión sigue a la anterior.`;
  return (
    <>
      {edita && (
        <div className="caja">
          <FormAccion accion={abrirGestion} boton="Abrir gestión">
            <CamposGestion key={lista.length} inicial={lista.length ? "" : String(actual)} ayuda={ayuda} />
          </FormAccion>
        </div>
      )}
      <h2 className="sec">Gestiones del sistema</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay ninguna.</p> : (
        <Tabla etiqueta="Gestiones del sistema">
          <thead><tr><th>Año</th><th>Inicio</th><th>Fin</th><th>Estado</th></tr></thead>
          <tbody>{lista.map((g) => <tr key={g.id}><td>{g.anio}</td><td>{formatearFecha(g.fecha_inicio)}</td><td>{formatearFecha(g.fecha_fin)}</td><td>{ESTADO[g.estado] ?? g.estado}</td></tr>)}</tbody>
        </Tabla>
      )}
    </>
  );
}
