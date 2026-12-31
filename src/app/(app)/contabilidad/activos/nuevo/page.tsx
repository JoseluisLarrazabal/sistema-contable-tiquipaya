import { Pagina } from "../../../configuracion/pagina";
import { propiaPrimero } from "@/lib/caja-propia";
import { hoyIso } from "@/lib/fechas";
import type { Rol } from "@/lib/menu";
import { crearCliente } from "@/lib/supabase/server";
import { exigirLectura, type Categoria } from "../datos";
import { FormAlta, type CajaPago } from "../form-alta";

export const metadata = { title: "Nuevo activo" };

export default function Page() {
  return <Pagina titulo="Nuevo activo" roles={["CON", "ADM"]} volver={{ href: "/contabilidad/activos", texto: "Activos fijos" }} hijo={async (rol) => <Formulario rol={rol} />} />;
}

type CajaDiaria = { codigo: string; nombre: string; tipo: string; moneda: "BOB" | "USD"; saldo_final: number | string };

// El código no se escribe: lo numera el sistema. Las categorías y su vida útil se definen en Configuración.
// Paga una caja general o, solo para Contabilidad, el banco general: las mismas reglas de un egreso, también en dólares.
async function Formulario({ rol }: { rol: Rol }) {
  const supabase = await crearCliente();
  const [categorias, cajas, bancos] = await Promise.all([
    supabase.rpc("activo_categorias"),
    supabase.rpc("caja_diaria"),
    supabase.from("v_cajas_catalogo").select("codigo").eq("tipo", "banco").eq("uso", "general"),
  ]);
  exigirLectura(categorias.error ?? cajas.error ?? bancos.error);
  const pagan = new Set(rol === "CON" ? (bancos.data ?? []).map((b) => b.codigo as string) : []);
  const lista = await propiaPrimero(supabase, (cajas.data as CajaDiaria[]).filter((c) => c.tipo === "ingresos" || pagan.has(c.codigo))
    .map((c): CajaPago => ({ codigo: c.codigo, nombre: c.nombre, moneda: c.moneda, banco: c.tipo === "banco", saldo: Number(c.saldo_final) })));
  return <FormAlta categorias={(categorias.data ?? []) as Categoria[]} cajas={lista} hoy={hoyIso()} />;
}
