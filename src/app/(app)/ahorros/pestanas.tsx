import Link from "next/link";
import type { Rol } from "@/lib/menu";

type Seccion = "devolucion" | "consulta" | "habitual" | "kardex";

// Las secciones de Ahorros que ve cada rol. Ocultar no es seguridad: cada página vuelve a exigir el suyo.
export function Pestanas({ activa, rol }: { activa: Seccion; rol: Rol }) {
  const secciones: [Seccion, string, string, boolean][] = [
    ["devolucion", "/ahorros/devolucion", "Devolución", rol !== "AUX"],
    ["consulta", "/ahorros/consulta", "Consulta", rol !== "VEN" && rol !== "FIS"],
    ["habitual", "/ahorros/habitual", "Ahorro habitual", true],
    ["kardex", "/ahorros/kardex", "Kardex", rol !== "AUX"],
  ];
  return (
    <nav className="rep-tabs" aria-label="Secciones de ahorros">
      {secciones.filter((s) => s[3]).map(([k, ruta, texto]) => <Link key={k} href={ruta} aria-current={k === activa ? "page" : undefined}>{texto}</Link>)}
    </nav>
  );
}
