import { reportarError } from "@/lib/acciones-error";

// Lo que falla al pulsar un botón no pasa por error.tsx ni por el servidor. Cada mensaje una vez, y pocos por página: un error en bucle no inunda.
const vistos = new Set<string>();
const anotar = (mensaje: string) => {
  if (!mensaje || vistos.has(mensaje) || vistos.size >= 5) return;
  vistos.add(mensaje);
  reportarError(location.pathname, mensaje).catch(() => {}); // sin red no hay a quién avisar
};
addEventListener("error", (e) => anotar(e.message));
addEventListener("unhandledrejection", (e) => anotar(e.reason instanceof Error ? e.reason.message : String(e.reason)));
