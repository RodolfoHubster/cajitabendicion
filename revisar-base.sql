-- Desde cual actualizacion le falta a esta base. Solo lee: no cambia nada.
with marcas(orden, actualizacion, tipo, nombre) as (values
  ( 1, '2026-09-24-errores-humanos', 'f', 'normalizar_texto'),
  ( 2, '2026-09-24-ver-qr-desde-el-panel', 'f', 'qr_de_cita'),
  ( 3, '2026-09-24-telefono-sin-cita', 'c', 'entradas_sin_cita.telefono'),
  ( 4, '2026-09-25-entregas-a-mano', 'f', 'marcar_entregada_panel'),
  ( 5, '2026-09-25-incidencias', 'f', 'dia_ya_resuelto'),
  ( 6, '2026-09-27-guia-del-panel', 'f', 'mis_guias_vistas'),
  ( 7, '2026-09-28-fila-a-pie-turnos', 'f', 'cupo_sin_limite'),
  ( 9, '2026-09-28-acompanantes', 'f', 'reservar_cita'),
  (10, '2026-09-28-pases-vip', 'f', 'marcar_pase_vip'),
  (12, '2026-09-30-buscar-personas', 'f', 'buscar_personas'),
  (15, '2026-10-06-turno-a-pie-sin-datos', 'f', 'crear_turno_anonimo'),
  (16, '2026-10-09-fila-a-pie-mas-agil', 'f', 'entregar_turno'),
  (18, '2026-10-16-turnos-anulados', 'f', 'anular_turno'),
  (19, '2026-10-19-codigo-del-dia-por-hora', 'f', 'codigo_del_dia_vigente'),
  (20, '2026-10-20-voluntarios', 'f', 'limpiar_nombre_voluntario'),
  (21, '2026-10-23-voluntarios-envio-y-atiende', 'f', 'exigir_atender_voluntarios'),
  (23, '2026-10-24-pases-preferentes', 'f', 'crear_pase_preferente'),
  (25, '2026-10-26-fila-en-vivo', 'f', 'fila_a_pie_en_vivo'),
  (26, '2026-10-27-voluntarios-solo-entrada', 'f', 'limpiar_texto_voluntario'),
  (27, '2026-10-27-turno-repetido-y-entrega-de-pase', 'f', 'cancelar_turno_repetido'),
  (28, '2026-10-28-correos-y-boletin', 'f', 'anotar_en_boletin'),
  (29, '2026-11-05-escaner-cajas-de-hoy', 'f', 'cajas_de_hoy'),
  (30, '2026-11-05-ya-viniste-antes', 'f', 'abrir_mis_datos'),
  (31, '2026-11-05-empezar-y-espera', 'f', 'fila_empezo_en'),
  (32, '2026-11-09-lista-de-personas', 'f', 'lista_de_personas'),
  (33, '2026-11-10-cambiar-mi-turno', 'f', 'cambiar_mi_turno'),
  (34, '2026-11-23-suscriptores-apagado', 'f', 'acceso_suscriptores_activo'),
  (35, '2026-12-04-panel-mas-a-la-mano', 'f', 'exigir_algun_permiso')
), revisadas as (
  select m.*,
         case m.tipo
           when 'f' then exists (select 1 from pg_proc p
                                  where p.pronamespace = 'public'::regnamespace and p.proname = m.nombre)
           when 't' then to_regclass('public.' || m.nombre) is not null
           when 'c' then exists (select 1 from information_schema.columns c
                                  where c.table_schema = 'public'
                                    and c.table_name = split_part(m.nombre, '.', 1)
                                    and c.column_name = split_part(m.nombre, '.', 2))
         end as existe
    from marcas m
)
select coalesce((array_agg(actualizacion order by orden) filter (where not existe))[1],
                'Ninguna: esta al dia') as le_falta_desde
  from revisadas;
