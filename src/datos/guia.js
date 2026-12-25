import { supabase } from '../lib/supabase'

/**
 * La guia del panel: un paso a paso que se abre solo la primera vez que
 * alguien del equipo entra, y que se puede volver a ver desde el menu.
 *
 * Cada paso ensena una pantalla y solo le sale a quien la puede usar: un
 * voluntario que solo escanea ve lo del escaner; el administrador, todo.
 *
 * `desde` es la version en que se agrego o cambio el paso. Cuando cambie como
 * se trabaja (como el 24 de septiembre de 2026, cuando escanear paso a
 * entregar de una vez), se agrega o se cambia el paso con `desde` = la version
 * siguiente, y a quien ya vio la guia se le ensenan solo esas novedades.
 */
//  6 de octubre de 2026 (version 5): el menu por secciones, la lista de
//  hoy en el escaner, el codigo del dia y terminar la fila a pie, los pases
//  con "¿Ya tiene codigo CB?" y el reporte del ultimo dia de entrega.
//  9 de octubre de 2026 (version 6): la fila a pie mas agil: los botones del
//  turno arriba de la camara, entregar sin QR, el "CB-" ya puesto y "no se
//  presento" ya no pierde el turno.
//  16 de octubre de 2026 (version 7): llegar tarde ya no vale para siempre
//  (anular turno) y la busqueda de turnos en vivo debajo de la camara.
//  9 de noviembre de 2026 (version 9): "Empezar a entregar" y la ayuda de la
//  fila a pie en el escaner (el video y que hacer en cada caso).
//  4 de diciembre de 2026 (version 10): el escaner encuentra los pases y
//  marca la credencial de los voluntarios; Personas con los recientes y
//  "Agregar persona" (antes "Registrar persona" en el menu); Pases mas
//  limpio, con "Opciones"; y las plantillas de Horarios.
export const PASOS_GUIA = [
  { clave: 'bienvenida', desde: 1 },
  { clave: 'menu', desde: 5, conMenu: true },
  { clave: 'escanear', desde: 1, seccion: 'escanear' },
  { clave: 'colores', desde: 1, seccion: 'escanear' },
  { clave: 'deshacer', desde: 1, seccion: 'escanear' },
  { clave: 'buscar', desde: 10, seccion: 'escanear' },
  //  28 de septiembre de 2026: la fila a pie por turnos.
  { clave: 'elegirFila', desde: 2, seccion: 'escanear' },
  { clave: 'dosQr', desde: 2, seccion: 'escanear' },
  { clave: 'turnos', desde: 9, seccion: 'escanear' },
  { clave: 'sinCita', desde: 1, seccion: 'escanear', permiso: 'anotar_sin_cita' },
  { clave: 'citasHoy', desde: 1, seccion: 'citasHoy' },
  //  20 de octubre de 2026 (version 8): entrada y salida de los voluntarios.
  { clave: 'voluntarios', desde: 10, seccion: 'voluntarios' },
  { clave: 'personas', desde: 10, seccion: 'personas', permiso: 'ver_personas' },
  //  Seccion 61: dentro de Personas ("Agregar persona").
  { clave: 'registrar', desde: 10, seccion: 'personas', permiso: 'registrar_personas' },
  { clave: 'pases', desde: 10, seccion: 'pases' },
  //  23 de diciembre de 2026 (version 13): las tarjetas impresas con QR.
  { clave: 'tarjetas', desde: 13, seccion: 'tarjetas' },
  //  7 de diciembre de 2026 (version 11): las plantillas arriba de "Nueva
  //  fecha" y "Guardar tambien como plantilla" al crearla.
  { clave: 'horarios', desde: 12, seccion: 'horarios' },
  { clave: 'filaAPie', desde: 5, seccion: 'horarios' },
  { clave: 'reportes', desde: 5, seccion: 'reportes' },
  { clave: 'avisos', desde: 5, seccion: 'avisos' },
  { clave: 'equipo', desde: 1, seccion: 'equipo' },
  { clave: 'listo', desde: 1 },
]

/** La version de la guia: la del paso mas nuevo. */
export const VERSION_GUIA = Math.max(...PASOS_GUIA.map((paso) => paso.desde))

/** El "?" del encabezado, dentro del panel, abre la guia con este aviso. */
export const EVENTO_ABRIR_GUIA = 'cajita:abrir-guia'

/** Cada rol tiene su guia: si un voluntario pasa a administrador, ve la suya. */
export function guiaDeRol(rol) {
  return rol === 'admin' ? 'admin' : 'voluntario'
}

/**
 * Los pasos que le tocan a quien entro. `secciones`: las claves del menu que
 * puede ver (seccionesVisibles en rutas/menu.js).
 */
export function pasosDeGuia({ rol, permisos = [], secciones = [] }) {
  return PASOS_GUIA.filter((paso) => {
    //  Con una sola pantalla no hay menu que explicar.
    if (paso.conMenu && secciones.length < 2) return false
    if (paso.seccion && !secciones.includes(paso.seccion)) return false
    if (paso.permiso && rol !== 'admin' && !permisos.includes(paso.permiso)) return false
    return true
  })
}

/**
 * Los pasos de la pantalla en la que se esta (17 de noviembre de 2026): la
 * "Ayuda" del encabezado abre primero esos, como un mini tutorial de esa
 * pantalla; la guia completa queda a un toque. Si la pantalla no tiene
 * pasos propios, todos.
 */
export function pasosDeSeccion(pasos, seccion) {
  const deEsta = pasos.filter((paso) => paso.seccion && paso.seccion === seccion)
  return deEsta.length > 0 ? deEsta : pasos
}

/** Lo que falta por ver: todo la primera vez; despues, solo las novedades. */
export function pasosPendientes(pasos, versionVista = 0) {
  if (!versionVista) return pasos
  return pasos.filter((paso) => paso.desde > versionVista)
}

//  En este telefono, por cuenta: un telefono compartido no le esconde la
//  guia al segundo voluntario.
const llave = (guia, cuenta) => `cajita-guia-${guia}-${String(cuenta ?? '').toLowerCase()}`

export function versionVistaLocal(guia, cuenta) {
  try {
    return Number(localStorage.getItem(llave(guia, cuenta))) || 0
  } catch {
    return 0
  }
}

export function guardarVistaLocal(guia, cuenta, version) {
  try {
    localStorage.setItem(llave(guia, cuenta), String(version))
  } catch {
    // Sin almacenamiento del navegador: queda en la base, si ya tiene la migracion.
  }
}

/** Hasta que version la vio, segun la base. null si no se pudo saber. */
export async function versionVistaEnLaBase(guia) {
  try {
    const { data, error } = await supabase.rpc('mis_guias_vistas')
    if (error) return null
    return (data ?? []).find((g) => g.guia === guia)?.version ?? 0
  } catch {
    return null
  }
}

/**
 * Hasta que version vio la guia esta cuenta: lo mas alto entre este telefono
 * y la base. Si en este telefono ya vio la ultima, ni se pregunta.
 */
export async function versionVista(guia, cuenta) {
  const local = versionVistaLocal(guia, cuenta)
  if (local >= VERSION_GUIA) return local

  const vista = Math.max(local, (await versionVistaEnLaBase(guia)) ?? 0)
  if (vista > local) guardarVistaLocal(guia, cuenta, vista)
  return vista
}

/** Ya la vio (o la salto): en este telefono y en la base. Nunca truena. */
export async function marcarGuiaVista(guia, cuenta, version = VERSION_GUIA) {
  guardarVistaLocal(guia, cuenta, version)

  try {
    const { error } = await supabase.rpc('marcar_guia_vista', { p_guia: guia, p_version: version })
    return !error
  } catch {
    return false
  }
}
