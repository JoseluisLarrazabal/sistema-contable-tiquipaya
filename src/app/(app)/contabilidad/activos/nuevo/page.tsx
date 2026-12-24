import { Pagina } from "../../../configuracion/pagina";
import { crearCliente } from "@/lib/supabase/server";
import { exigirLectura, type Categoria } from "../datos";
import { FormActivo } from "../form-activo";

export const metadata = { title: "Nuevo activo" };

export default function Page() {
  return <Pagina titulo="Nuevo activo" roles={["CON", "ADM"]} volver={{ href: "/contabilidad/activos", texto: "Activos fijos" }} hijo={async () => <Formulario />} />;
}

// El código no se escribe: lo numera el sistema. Las categorías y su vida útil se definen en Configuración.
async function Formulario() {
  const supabase = await crearCliente();
  const r = await supabase.rpc("activo_categorias");
  exigirLectura(r.error);
  return <FormActivo activo={null} categorias={(r.data ?? []) as Categoria[]} />;
}
