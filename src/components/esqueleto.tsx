// Mismo marco que Armazon (cabecera 48 px y lateral fijo) para que al llegar la sesión no salte el diseño.
export function Esqueleto() {
  return (
    <div className="shell" aria-busy="true">
      <header className="topbar">
        <span className="menu-btn" aria-hidden="true" />
        <div className="brand"><span className="brand-bar" aria-hidden="true" />SISTEMA CONTABLE SINDICATO MIXTO TIQUIPAYA</div>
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
