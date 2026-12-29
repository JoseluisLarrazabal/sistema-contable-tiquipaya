import { ahoraEmision, textoEmision } from "@/lib/libros";

// Hoja de reporte que solo sale en papel (.rep-solo). Va como hija directa de la sección .view, junto a su BotonImprimir.
export function HojaImpresa({ org, titulo, detalle, usuario, children }: { org: string; titulo: string; detalle: string; usuario: string; children: React.ReactNode }) {
  return (
    <article className="rep-hoja rep-v rep-solo">
      <header className="rep-cab">
        <div>
          <p className="rep-org">{org}</p>
          <h2 className="rep-titulo">{titulo}</h2>
          <p className="rep-periodo">{detalle}</p>
        </div>
      </header>
      {children}
      <footer className="rep-pie">{textoEmision(ahoraEmision(), usuario)}</footer>
    </article>
  );
}
