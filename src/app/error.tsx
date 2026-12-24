"use client";

import { useEffect } from "react";
import { reportarError } from "@/lib/acciones-error";
import { salir } from "@/lib/acciones-sesion";

export default function Error({ error, retry }: { error: Error & { digest?: string }; retry: () => void }) {
  // Con digest el fallo fue del servidor y ya quedó anotado allí.
  useEffect(() => {
    if (!error?.digest) reportarError(location.pathname, error?.message ?? String(error)).catch(() => {});
  }, [error]);
  return (
    <main className="aviso" role="alert">
      <h1>No pudimos conectar con el servicio</h1>
      <p>Es un problema temporal, no de tu cuenta. Revisa la conexión e intenta de nuevo.</p>
      <div className="acciones">
        <button type="button" className="btn btn-primary" onClick={() => retry()}>
          Reintentar
        </button>
        {/* Salida si la sesión quedó inservible: borra la cookie y vuelve a /entrar */}
        <form action={salir}>
          <button type="submit" className="btn">Salir y entrar de nuevo</button>
        </form>
      </div>
    </main>
  );
}
