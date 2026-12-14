import { exigirRol } from "@/lib/sesion";
import { Buscador } from "./buscador";

export const metadata = { title: "Cobrar" };

export default async function Page() {
  await exigirRol("AUX", "CON", "ADM");
  return (
    <section className="view" aria-labelledby="titulo">
      <h1 id="titulo" className="sr">Cobrar hoja de ruta</h1>
      <div className="vent">
        <Buscador />
      </div>
    </section>
  );
}
