import { notFound } from "next/navigation";
import { Suspense } from "react";
import { escribe } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { Pagina } from "../../../configuracion/pagina";
import { exigirLectura, type Activo, type Categoria } from "../datos";
import { FormActivo, FormBaja } from "../form-activo";

export const metadata = { title: "Activo" };

export default function Page({ params }: PageProps<"/contabilidad/activos/[id]">) {
  return (
    <Suspense fallback={null}>
      <Ficha params={params} />
    </Suspense>
  );
}

async function Ficha({ params }: { params: PageProps<"/contabilidad/activos/[id]">["params"] }) {
  const id = (await params).id;
  const supabase = await crearCliente();
  const [r, c] = await Promise.all([supabase.rpc("activos_fijos"), supabase.rpc("activo_categorias")]);
  exigirLectura(r.error ?? c.error);
  const activo = ((r.data ?? []) as Activo[]).find((a) => a.id === id);
  if (!activo) notFound();
  const categorias = (c.data ?? []) as Categoria[];
  return (
    <Pagina
      titulo={`${activo.codigo} · ${activo.nombre}`}
      volver={{ href: "/contabilidad/activos", texto: "Activos fijos" }}
      hijo={async (rol) =>
        escribe(rol) ? (
          <>
            <FormActivo activo={activo} categorias={categorias} />
            {activo.estado !== "baja" && <FormBaja id={activo.id} />}
          </>
        ) : (
          <p className="hint">Tu rol solo consulta los activos: no se pueden cambiar desde aquí.</p>
        )
      }
    />
  );
}
