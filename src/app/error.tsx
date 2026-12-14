"use client";

export default function Error({ retry }: { error: unknown; retry: () => void }) {
  return (
    <main className="aviso" role="alert">
      <h1>No pudimos conectar con el servicio</h1>
      <p>Es un problema temporal, no de tu cuenta. Revisa la conexión e intenta de nuevo.</p>
      <button type="button" className="btn btn-primary" onClick={() => retry()}>
        Reintentar
      </button>
    </main>
  );
}
