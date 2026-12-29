import type { TasaDia } from "@/lib/tasa";

export type Tasa = TasaDia;

// Solo para «los de hoy»; el día contable lo fija la base (app.hoy) al registrar.
export const hoyContable = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/La_Paz" });
