import { FormAccion } from "@/components/form-accion";
import { SERIES } from "@/lib/configuracion-entrada";
import { configurarSerie } from "../acciones";
import { series } from "../datos";
import { Pagina } from "../pagina";
import { CamposSerie } from "./campos-serie";

export const metadata = { title: "Series de recibos" };

export default function Page() {
  return <Pagina titulo="Series de recibos" hijo={Series} />;
}

async function Series(rol: string) {
  const lista = await series();
  const solo = lista.filter((s) => s.codigo in SERIES);
  return (
    <>
      {rol === "ADM" ? (
        <div className="caja">
          <p className="hint cfg-alerta">Cuidado: tras emitir el primer recibo, el número ya no se puede cambiar. Un error aquí corre la numeración para siempre.</p>
          <FormAccion accion={configurarSerie} boton="Guardar serie"><CamposSerie series={SERIES} /></FormAccion>
        </div>
      ) : <p className="hint">Solo Administración fija el número inicial de las series. Aquí puedes verlas.</p>}
      <h2 className="sec">Series configuradas</h2>
      {solo.length === 0 ? <p className="hint">Todavía no hay series.</p> : (
        <table className="cfg-tabla">
          <thead><tr><th>Serie</th><th>Nombre</th><th>Último emitido</th><th>Próximo recibo</th><th>Estado</th></tr></thead>
          <tbody>{solo.map((s) => (
            <tr key={s.codigo}><td>{s.codigo}</td><td>{s.nombre}</td><td>{s.ultimo}</td><td>{s.ultimo + 1}</td>
              <td>{s.usada ? "En uso: no se cambia" : "Sin usar"}</td></tr>
          ))}</tbody>
        </table>
      )}
    </>
  );
}
