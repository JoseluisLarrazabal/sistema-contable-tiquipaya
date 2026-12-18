# DEMO-01 — Datos ficticios

Estos archivos son el insumo para cargar una base local de demostración. No contienen datos reales.

**El cargador oficial es `pnpm db:demo` (`supabase/demo.sql`).** Este script (`cargar-demo.sh`) es la versión de escenarios de QA-03 y no reemplaza al cargador oficial. Los escenarios nuevos que se necesiten en la demo se piden en un issue para mantener una sola fuente.

## Comandos

```bash
# Deja la base local con datos ficticios (usuarios, plan, catálogo, socios, vehículos, operaciones)
bash docs/entrega/demo/cargar-demo.sh

# Deja la base local vacía otra vez
bash docs/entrega/demo/limpiar-demo.sh
```

Ambos comandos se niegan a correr si `DB_URL` no apunta a localhost/127.0.0.1. Si la org demo ya existe, el cargador reinicia la base local antes de cargar.

Usuarios demo (contraseña `Demo-demo-2026`):

| Rol | Correo |
|---|---|
| ADM | admin.demo@example.test |
| CON | contadora.demo@example.test |
| AUX | auxiliar.demo@example.test |

## Reglas

- No ejecutar contra producción.
- Los precios son ficticios y solo sirven para probar; no reemplazan el tarifario de DEC-03.
- Los datos de negocio se crean con las RPC del sistema (`guardar_persona`, `registrar_vehiculo`, `guardar_concepto`, `guardar_tarifa`, `cobrar_hojas`, `app.registrar_operacion`, etc.). Solo el alta inicial de usuarios de Auth, la org y el primer rol ADM usan SQL directo porque no tienen RPC pública.
- El cargador verifica que la org demo quede con asientos contabilizados y muestra los saldos por caja.
- El cargador debe crecer con cada módulo; los escenarios nuevos se piden en un issue.

## Estado

- [x] Usuarios de los tres roles.
- [x] Plan de cuentas ficticio.
- [x] Fondos, cajas y reglas contables.
- [x] Conceptos con roles, importe libre y uso (`hoja`, `ahorro`).
- [x] Tarifas ficticias, incluida una tarifa con cambio de vigencia.
- [x] Socios (homónimos, socio con varios vehículos, proveedor).
- [x] Vehículos con cambio de placa, cambio de titular y baja.
- [x] Operaciones de un día (11 recibos: 5 HR, 1 AH, 4 MV, 1 EG) y sus asientos.
- [x] Un escenario documentado por funcionalidad: ver [`escenarios.md`](escenarios.md).
- [x] Segundo comando para dejar la base vacía (`limpiar-demo.sh`).
- [x] Verificado localmente: el 16-dic-2026 la carga deja ING Bs 613.95 y AHO Bs 15.00, con 11 asientos y 0 pendientes.

## Pendiente

Los módulos que aún no existen en `main` (arqueo, kardex/Canastón, inventario y compras, CxC/CxP, préstamo USD, banco/conciliación, planilla, activos, cierre) tienen su escenario y resultado esperado documentados en [`escenarios.md`](escenarios.md), pero sus datos se agregarán al cargador cuando existan las RPC del módulo.
