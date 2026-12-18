import { FormAccion } from "@/components/form-accion";
import { Campo } from "@/components/campo";
import { hoyIso } from "@/lib/fechas";
import { abrirGestion } from "../acciones";
import { gestiones } from "../datos";
import { Pagina } from "../pagina";

export const metadata = { title: "Gestión contable" };

export default function Page() {
  return <Pagina titulo="Gestión contable" hijo={Gestion} />;
}

async function Gestion() {
  const lista = await gestiones();
  const siguiente = lista.length ? Math.max(...lista.map((g) => g.anio)) + 1 : Number(hoyIso().slice(0, 4));
  return (
    <>
      <div className="caja">
        <FormAccion accion={abrirGestion} boton="Abrir gestión">
          <Campo id="anio" name="anio" etiqueta="Año" inputMode="numeric" required maxLength={4} defaultValue={String(siguiente)}
            ayuda="Del 1 de enero al 31 de diciembre, con sus 12 periodos. Cada gestión sigue a la anterior." />
        </FormAccion>
      </div>
      <h2 className="sec">Gestiones abiertas en el sistema</h2>
      {lista.length === 0 ? <p className="hint">Todavía no hay ninguna.</p> : (
        <table className="cfg-tabla">
          <thead><tr><th>Año</th><th>Inicio</th><th>Fin</th><th>Estado</th></tr></thead>
          <tbody>{lista.map((g) => <tr key={g.id}><td>{g.anio}</td><td>{g.fecha_inicio}</td><td>{g.fecha_fin}</td><td>{g.estado}</td></tr>)}</tbody>
        </table>
      )}
    </>
  );
}
