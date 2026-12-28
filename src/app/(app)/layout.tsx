import { Suspense } from "react";
import { redirect } from "next/navigation";
import { obtenerContexto } from "@/lib/sesion";
import { escribe, menuPara, ROLES } from "@/lib/menu";
import { Armazon } from "@/components/armazon";
import { Esqueleto } from "@/components/esqueleto";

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
  // key = usuario: Next conserva el estado de las pantallas ocultas (Activity); si entra otra persona en la misma pestaña, el árbol se monta de cero y no ve borradores ajenos.
  return (
    <Armazon key={ctx.userId} items={menuPara(ctx.rol, ctx.cobra)} nombre={ctx.nombre} rol={ROLES[ctx.rol]} registra={escribe(ctx.rol)}>
      {children}
    </Armazon>
  );
}
