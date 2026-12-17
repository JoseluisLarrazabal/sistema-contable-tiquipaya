// Siembra datos de demostración SOLO en la base local. Ignora cualquier argumento (p. ej. `--remote`) y no hay forma de apuntarlo a otro destino;
// además supabase/demo.sql se niega si la base no es local (ssl apagado).
import { spawnSync } from "node:child_process";

const r = spawnSync("pnpm", ["exec", "supabase", "db", "query", "--file", "supabase/demo.sql"], { stdio: "inherit" });
process.exit(r.status ?? 1);
