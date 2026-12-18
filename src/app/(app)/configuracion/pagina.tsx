import Link from "next/link";
import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import type { Rol } from "@/lib/menu";

// Marco común de las pantallas de configuración: CON y ADM, migas de regreso a la lista y título. `hijo` recibe el rol para ocultar lo que solo ADM escribe.
export function Pagina({ titulo, hijo }: { titulo: string; hijo: (rol: Rol) => Promise<React.ReactNode> }) {
  return (
    <Suspense fallback={null}>
      <Cuerpo titulo={titulo} hijo={hijo} />
    </Suspense>
  );
}

async function Cuerpo({ titulo, hijo }: { titulo: string; hijo: (rol: Rol) => Promise<React.ReactNode> }) {
  const ctx = await exigirRol("CON", "ADM");
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/configuracion">← Configuración</Link></p>
      <h1 id="titulo" className="h1-soc">{titulo}</h1>
      {await hijo(ctx.rol)}
    </section>
  );
}
