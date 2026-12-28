import { Suspense } from "react";
import { redirect } from "next/navigation";
import { obtenerContexto } from "@/lib/sesion";
import { menuPara, ROLES } from "@/lib/menu";
import { Armazon } from "@/components/armazon";
import { Esqueleto } from "@/components/esqueleto";
import { crearCliente } from "@/lib/supabase/server";
import type { Tasa } from "@/app/(app)/ahorros/datos";

export default function Layout({ children }: LayoutProps<"/">) {
  return (
    <Suspense fallback={<Esqueleto />}>
      <ConSesion>{children}</ConSesion>
    </Suspense>
  );
}

async function ConSesion({ children }: { children: React.ReactNode }) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") redirect("/entrar");
  if (ctx.tipo === "sin_acceso") redirect("/sin-acceso");
  // Tasa BCB del día para mostrarla junto a la campana de notificaciones.
  let tasa: Tasa | null = null;
  try {
    const supabase = await crearCliente();
    const { data } = await supabase.rpc("tipo_cambio_del_dia");
    tasa = (data as Tasa) ?? null;
  } catch {
    tasa = null;
  }
  // key = usuario: Next conserva el estado de las pantallas ocultas (Activity); si entra otra persona en la misma pestaña, el árbol se monta de cero y no ve borradores ajenos.
  return (
    <Armazon key={ctx.userId} items={menuPara(ctx.rol, ctx.cobra)} nombre={ctx.nombre} rol={ROLES[ctx.rol]} tasa={tasa}>
      {children}
    </Armazon>
  );
}
