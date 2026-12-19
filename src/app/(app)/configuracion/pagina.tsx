import Link from "next/link";
import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import type { Rol } from "@/lib/menu";

// Marco común de las pantallas de configuración: CON y ADM (o los `roles` que se pidan), migas de regreso a la lista y título. `hijo` recibe el rol para ocultar lo que solo ADM escribe.
export function Pagina({ titulo, hijo, roles = ["CON", "ADM"] }: { titulo: string; hijo: (rol: Rol) => Promise<React.ReactNode>; roles?: Rol[] }) {
  return (
    <Suspense fallback={null}>
      <Cuerpo titulo={titulo} hijo={hijo} roles={roles} />
    </Suspense>
  );
}

async function Cuerpo({ titulo, hijo, roles }: { titulo: string; hijo: (rol: Rol) => Promise<React.ReactNode>; roles: Rol[] }) {
  const ctx = await exigirRol(...roles);
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href="/configuracion">← Configuración</Link></p>
      <h1 id="titulo" className="h1-soc">{titulo}</h1>
      {await hijo(ctx.rol)}
    </section>
  );
}

// Tabla con su propio contenedor de scroll: en pantallas angostas se desplaza sin perder la semántica de tabla.
export function Tabla({ etiqueta, children }: { etiqueta: string; children: React.ReactNode }) {
  return (
    <div className="cfg-scroll" role="region" aria-label={etiqueta} tabIndex={0}>
      <table className="cfg-tabla">{children}</table>
    </div>
  );
}
