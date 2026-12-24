import { ESCRIBE } from "@/lib/menu";
import { Pagina } from "../../pagina";
import { Ficha } from "../ficha";

export const metadata = { title: "Nuevo concepto" };

export default function Page() {
  return <Pagina titulo="Nuevo concepto" roles={ESCRIBE} hijo={async (rol) => <Ficha c={null} rol={rol} />} volver={{ href: "/configuracion/conceptos", texto: "Conceptos" }} />;
}
