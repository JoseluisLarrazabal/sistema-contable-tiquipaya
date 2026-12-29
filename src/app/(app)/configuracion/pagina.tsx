import Link from "next/link";
import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { LECTURA, type Rol } from "@/lib/menu";

// Marco común de las pantallas de configuración: los roles de lectura (o los `roles` que se pidan), migas de regreso (a la lista, o a `volver`) y título.
// `hijo` recibe el rol: a quien solo mira (VEN, FIS) no se le muestran formularios.
type Volver = { href: string; texto: string };
type Hijo = (rol: Rol, editar?: string) => Promise<React.ReactNode>;
type Busqueda = Promise<{ [k: string]: string | string[] | undefined }>; // searchParams de la página, solo si tiene «Editar»
export function Pagina({ titulo, hijo, roles = LECTURA, volver, searchParams }: { titulo: string; hijo: Hijo; roles?: Rol[]; volver?: Volver; searchParams?: Busqueda }) {
  return (
    <Suspense fallback={null}>
      <Cuerpo titulo={titulo} hijo={hijo} roles={roles} volver={volver} searchParams={searchParams} />
    </Suspense>
  );
}

async function Cuerpo({ titulo, hijo, roles, volver, searchParams }: { titulo: string; hijo: Hijo; roles: Rol[]; volver?: Volver; searchParams?: Busqueda }) {
  const ctx = await exigirRol(...roles);
  const editar = (await searchParams)?.editar;
  return (
    <section className="view soc" aria-labelledby="titulo">
      <p className="migas"><Link href={volver?.href ?? "/configuracion"}>← {volver?.texto ?? "Configuración"}</Link></p>
      <h1 id="titulo" className="h1-soc">{titulo}</h1>
      {await hijo(ctx.rol, typeof editar === "string" ? editar : undefined)}
    </section>
  );
}

// Tabla con su propio contenedor de scroll: en pantallas angostas se desplaza sin perder la semántica de tabla.
// apilada: en el teléfono cada fila es una tarjeta, para que sus botones no queden fuera de la vista.
export function Tabla({ etiqueta, ancha, apilada, children }: { etiqueta: string; ancha?: boolean; apilada?: boolean; children: React.ReactNode }) {
  return (
    <div className={ancha ? "cfg-scroll dis-tabla" : apilada ? "cfg-scroll cfg-apilada" : "cfg-scroll"} role="region" aria-label={etiqueta} tabIndex={0}>
      <table className="cfg-tabla">{children}</table>
    </div>
  );
}
