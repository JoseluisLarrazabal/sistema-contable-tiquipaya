import { reportarError } from "@/lib/reportar-error";

// Lo que falla al pulsar un botón no pasa por error.tsx ni por el servidor.
addEventListener("error", (e) => reportarError(e.message));
addEventListener("unhandledrejection", (e) => reportarError(e.reason instanceof Error ? e.reason.message : String(e.reason)));
