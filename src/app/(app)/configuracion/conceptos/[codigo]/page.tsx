import { LECTURA } from "@/lib/menu";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { exigirRol } from "@/lib/sesion";
import { Pagina } from "../../pagina";
import { concepto } from "../../datos";
import { Ficha } from "../ficha";

export const metadata = { title: "Concepto" };

export default function Page({ params }: PageProps<"/configuracion/conceptos/[codigo]">) {
  return (
    <Suspense fallback={null}>
      <Cuerpo params={params} />
    </Suspense>
  );
}

async function Cuerpo({ params }: { params: PageProps<"/configuracion/conceptos/[codigo]">["params"] }) {
  await exigirRol(...LECTURA);
  const cod = decodeURIComponent((await params).codigo);
  const c = await concepto(cod);
  if (!c) notFound();
  return <Pagina titulo={`${c.codigo} · ${c.nombre}`} hijo={async (rol) => <Ficha c={c} rol={rol} />} volver={{ href: "/configuracion/conceptos", texto: "Conceptos" }} />;
}
