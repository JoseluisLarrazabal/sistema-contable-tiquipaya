import Link from "next/link";
import { Suspense } from "react";
import { LECTURA, soloMira } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { BuscarSocio } from "./formularios";

export const metadata = { title: "Socios y vehículos" };

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Socios />
    </Suspense>
  );
}

async function Socios() {
  const mira = soloMira((await exigirRol(...LECTURA)).rol);
  return (
    <section className="view soc" aria-labelledby="titulo">
      <h1 id="titulo" className="h1-soc">Socios y vehículos</h1>
      <BuscarSocio />
      <div className="soc-alta">
        <Link href="/socios/lista" className="btn">Ver la lista</Link>
        {!mira && <>
          <Link href="/socios/persona/nueva" className="btn">Registrar persona</Link>
          <Link href="/socios/vehiculo/nuevo" className="btn">Registrar vehículo</Link>
        </>}
      </div>
      <p className="hint">Busca por placa (también las anteriores), nombre, documento o código.{!mira && " Para registrar un vehículo, la persona titular debe existir primero."}</p>
    </section>
  );
}
