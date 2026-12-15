import { Suspense } from "react";
import { redirect } from "next/navigation";
import { obtenerContexto } from "@/lib/sesion";
import { menuPara, ROLES } from "@/lib/menu";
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
  return (
    <Armazon items={menuPara(ctx.rol)} nombre={ctx.nombre} rol={ROLES[ctx.rol]}>
      {children}
    </Armazon>
  );
}
