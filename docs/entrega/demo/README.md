# Datos de práctica (DEMO-02)

Una sola fuente: [`supabase/demo.sql`](../../../supabase/demo.sql). Todo es inventado y solo carga en la base local; se niega a correr en una base remota.

## Usarlo

Hace falta Docker. La primera vez: `corepack pnpm install` y crear `.env.local` como dice el [`README.md`](../../../README.md) del proyecto.

```bash
corepack pnpm exec supabase start      # enciende la base local
corepack pnpm exec supabase db reset   # la deja vacía
corepack pnpm db:demo                  # carga los datos de práctica (repetirlo no duplica)
corepack pnpm dev                      # abre el sistema en http://localhost:3000
```

Para volver al principio: `supabase db reset` y `pnpm db:demo` otra vez. La contadora practica en el equipo del CTO con [`practica.sh`](../capacitacion/practica.sh), que usa estos mismos datos.

## Usuarios

Contraseña de todos: `Demo-smtt-2026`.

| Rol | Correo |
|---|---|
| Superadministrador | adm@smtt.example |
| Contadora | con@smtt.example |
| Auxiliar | aux@smtt.example |
| Secretaria de ahorro | sec@smtt.example |
| Delegado (solo mira) | ven@smtt.example |
| Fiscalización (solo ve) | fis@smtt.example |

## Vehículos para probar

| Código | Placa | Modalidad | Situación |
|---|---|---|---|
| DEMO-V1 | 4821 KTR | Hoja de ruta | Al día, con dos semanas ya cobradas |
| DEMO-V2 | 2290 BPD | Hoja de ruta | **Debe cuatro gestiones** (40 hojas en cada una); cada una se nivela a su precio |
| DEMO-V3 | 3377 HNM | Hoja de ruta | Sin hojas previas cargadas: compra igual, lo anterior al sistema no se pide |
| DEMO-V4 | 1904 XCV | Hoja de ruta | Mismo titular que DEMO-V3 |
| DEMO-V5 | 5562 LKD | Hoja de ruta | Cambió de placa (antes 1180 ABC) |
| DEMO-V6 | 4096 TSR | Hoja de ruta | Dado de baja |
| DEMO-V7, DEMO-V8 | 6650 MNP, 7718 RTS | Hoja de ruta | Al día, con la semana actual cobrada; DEMO-V8 con ahorro (también DEMO-V4 y DEMO-V5, en las cajas por responsable) |
| DEMO-V9 | 8801 RDM | Radiomóvil | Al día |
| DEMO-V10 | 9902 VQT | Volqueta | Debe dos gestiones anuales |
| DEMO-V11 | 3105 CMT | Camioneta | Le faltan 12 semanas de la gestión actual |

También hay otros ingresos, egresos, deudas, préstamo en dólares, inventario, Canastón y traspasos.

Los precios son de prueba: no reemplazan el tarifario. El cargador anterior (`cargar-demo.sh` y sus CSV) se retiró el 23-dic porque ya no cargaba y repetía estos datos con otras reglas.
