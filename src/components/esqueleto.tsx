import Image from "next/image";

// Mismo marco que Armazon (cabecera 48 px y lateral fijo) para que al llegar la sesión no salte el diseño.
export function Esqueleto() {
  return (
    <div className="shell" aria-busy="true">
      <header className="topbar on-dark">
        <span className="menu-btn" aria-hidden="true" />
        <div className="brand"><Image className="brand-logo" src="/emblema-rueda.webp" alt="Emblema del sindicato" width={62} height={32} unoptimized loading="eager" /><span>SISTEMA CONTABLE SINDICATO MIXTO TIQUIPAYA</span></div>
      </header>
      <aside className="side" aria-hidden="true">
        <ul className="nav">
          {Array.from({ length: 5 }, (_, i) => (
            <li key={i}><span className="sk-item"><span className="sk-ic" /><span className="sk-txt" /></span></li>
          ))}
        </ul>
      </aside>
      <main className="main"><p className="sr" role="status">Cargando…</p></main>
    </div>
  );
}
