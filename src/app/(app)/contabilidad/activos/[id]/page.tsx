import { notFound } from "next/navigation";
import { Suspense } from "react";
import { formatearFecha } from "@/lib/buscar";
import { aCentavos, formatearMonto } from "@/lib/dinero";
import { ESTADOS } from "@/lib/activos-entrada";
import { escribe } from "@/lib/menu";
import { UUID } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { Pagina } from "../../../configuracion/pagina";
import { asientoDe, exigirLectura, type Activo, type Categoria } from "../datos";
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
  if (!UUID.test(id)) notFound();
  const supabase = await crearCliente();
  const [r, c] = await Promise.all([supabase.rpc("activos_fijos").eq("id", id), supabase.rpc("activo_categorias")]);
  exigirLectura(r.error ?? c.error);
  const activo = ((r.data ?? []) as Activo[])[0];
  if (!activo) notFound();
  const categorias = (c.data ?? []) as Categoria[];
  return (
    <Pagina
      titulo={`${activo.codigo} · ${activo.nombre}`}
      volver={{ href: "/contabilidad/activos", texto: "Activos fijos" }}
      hijo={async (rol) =>
        escribe(rol) && activo.estado !== "baja" ? (
          <>
            <FormActivo activo={activo} categorias={categorias} />
            <FormBaja id={activo.id} />
          </>
        ) : (
          <Datos a={activo} />
        )
      }
    />
  );
}

// Quien solo consulta, y cualquiera si el activo ya está de baja: los datos, sin formulario.
function Datos({ a }: { a: Activo }) {
  return (
    <dl className="cta-datos">
      <dt>Estado</dt><dd>{ESTADOS[a.estado]}{a.baja_motivo && `: ${a.baja_motivo}`}</dd>
      <dt>Categoría</dt><dd>{a.categoria_nombre} · {a.deprecia ? `se deprecia en ${a.vida_util_anios} años` : "no se deprecia"}</dd>
      <dt>Compra</dt><dd>{formatearFecha(a.fecha_compra)}</dd>
      <dt>Costo</dt><dd>Bs {formatearMonto(aCentavos(Number(a.costo)))}</dd>
      <dt>Ubicación</dt><dd>{a.ubicacion ?? "—"}</dd>
      <dt>Responsable</dt><dd>{a.responsable ?? "—"}</dd>
      <dt>Asiento de la compra</dt><dd>{asientoDe(a)}</dd>
    </dl>
  );
}
