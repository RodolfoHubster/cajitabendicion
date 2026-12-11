# Creación mensual de fechas (pendiente)

Pedido del pastor, diciembre de 2026. **Todavía no se construye**: Rodolfo
avisa cuándo empezar. Este archivo guarda el pedido para no perder el contexto.

## El problema

Hoy cada fecha de entrega se crea aparte (Horarios y cupos → «Nueva fecha»),
aunque sea con plantilla o copiando la fecha anterior. Cada mes hay que andar
añadiendo día por día. El equipo quiere hacerlo **una sola vez al mes** y
tenerlo siempre listo.

## Lo que se quiere

1. **Crear el mes completo de una vez.** Se escoge el mes y el sistema arma
   todos los días de entrega con sus horarios y cupos, de **carros** y de la
   **fila a pie**: lo mismo que hoy hace «Nueva fecha», pero para todo el mes.
2. **Días fijos: lunes y jueves.** No se espera que cambien. Si algún día el
   pastor pide otros, debe poder ajustarse, así que los días de la semana van
   como ajuste, no escritos a fuego. No es prioridad.
3. **Revisión antes de crear.** Antes de confirmar se muestra la **lista de
   fechas del mes, todas palomeadas**. Se **despalomean** los días sin entrega
   (ejemplo: 24 y 31 de diciembre) y se escribe el **motivo** (Nochebuena, Fin
   de año…). El motivo sale como aviso donde toque (calendario, público). Ya
   revisado, se crea todo el mes.
4. **Todo editable después.** Cada día creado se sigue cambiando como hoy:
   horarios, cupos, apertura de registros, cerrar el día, «Hay un problema
   este día».
5. **Apertura de registros automática** en cada fecha, igual que hoy con «En
   una fecha y hora».
6. **Código del día de la fila a pie, uno distinto por día**, generado al crear
   el mes, para tenerlo listo. Se puede **editar o renovar** cualquier código
   (por ejemplo, si se filtró). Rodolfo cree que el código se pide antes de las
   2:00–3:00 PM: **confirmar con él la hora exacta** antes de construir.
7. **Calendario del mes para el equipo** (como la imagen que mandó el pastor):
   días de entrega, días cerrados con motivo, horario y cupos, apertura de
   citas de cada fecha y el código a pie de cada día. Descargable como imagen o
   PDF. **Solo administradores**, con el aviso «Uso interno · No publiques esta
   imagen», porque junta los códigos de todo el mes. Valorar también una
   versión sin códigos para compartir.

## Cómo encaja con lo que ya existe

- Reutilizar lo de «Nueva fecha» y las plantillas: crear el mes es crear cada
  día palomeado, **en una sola transacción**, para que no quede un mes a medias.
- Un día despalomeado no se omite sin más: queda registrado como cerrado con su
  motivo (ligarlo a «Hay un problema este día»).
- El código del día ya existe (`codigo_turno_a_pie`, sección 43, y
  `codigo_del_dia_vigente`). El calendario expone los códigos, así que respeta
  la regla de que el código es la prueba del turno sin datos: nada de mostrarlo
  fuera del panel de administración.
- No toca `reservar_cita()` ni `registrar_entrega()`: solo genera días, bloques
  y códigos. Al construirlo, actualizar los cuatro lugares de una regla y
  agregar sus pruebas (ver CLAUDE.md).
