import { clasificarError } from './errores'
import { supabase } from '../lib/supabase'

/**
 * "Personas" en el panel: buscar a alguien en todos los registros.
 *
 * Cada registro publico crea un codigo CB nuevo, asi que la misma persona
 * sale varias veces. La base marca con el mismo `grupo` los registros con
 * el mismo nombre (sin acentos ni mayusculas) y el mismo telefono; aqui se
 * juntan para mostrarlos como una sola persona. El mismo nombre con otro
 * telefono queda aparte: puede ser otra persona.
 */

/** Lo minimo para buscar: con una letra saldria medio padron. */
export const MINIMO_BUSQUEDA = 2

export function sePuedeBuscar(texto) {
  return String(texto ?? '').trim().length >= MINIMO_BUSQUEDA
}

/** Por nombre, telefono o codigo CB. */
export async function buscarPersonas(texto) {
  if (!sePuedeBuscar(texto)) return []

  const { data, error } = await supabase.rpc('buscar_personas', { p_texto: String(texto).trim() })

  if (error) {
    throw new Error(clasificarError(error))
  }

  return data ?? []
}

/**
 * Los registros mas recientes (seccion 61), sin buscar: lo mas nuevo
 * arriba, con su ciudad, su cita y como se registro (origen: 'sola',
 * 'panel' o 'pase').
 */
export async function personasRecientes(limite = 200) {
  const { data, error } = await supabase.rpc('personas_recientes', { p_limite: limite })

  if (error) {
    throw new Error(clasificarError(error))
  }

  return data ?? []
}

//  El dia de San Diego de una marca de tiempo: '2026-12-03T23:30:00Z' -> '2026-12-03'.
export function diaLocal(marca) {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Los_Angeles',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(new Date(marca))
}

/**
 * Los recientes, por dia de registro, en el orden en que llegan (el mas
 * nuevo primero): [{ dia: '2026-12-03', filas: [...] }].
 */
export function recientesPorDia(filas) {
  const dias = []
  for (const fila of filas ?? []) {
    const dia = diaLocal(fila.registrada_en)
    const ultimo = dias.at(-1)
    if (ultimo?.dia === dia) ultimo.filas.push(fila)
    else dias.push({ dia, filas: [fila] })
  }
  return dias
}

/**
 * "Agregar persona" (seccion 61): lo que puede dar quien entro, en orden.
 * 'cita' pide registrar personas; 'pase', ademas dar pases; 'preferente',
 * dar pases o solo los preferentes. Al administrador, todo.
 */
export function opcionesParaAgregar(rol, permisos = []) {
  const esAdmin = rol === 'admin'
  const registrar = esAdmin || permisos.includes('registrar_personas')
  const pases = esAdmin || permisos.includes('dar_pases')
  return [
    registrar && 'cita',
    registrar && pases && 'pase',
    (pases || permisos.includes('dar_pase_preferente')) && 'preferente',
  ].filter(Boolean)
}

const masReciente = (a, b) => (a > b ? a : b)

/**
 * Junta los registros de la misma persona, en el orden en que llegaron (la
 * base los manda por nombre y del mas reciente al mas viejo).
 */
export function agruparPersonas(filas) {
  const grupos = new Map()

  for (const fila of filas ?? []) {
    const grupo = grupos.get(fila.grupo) ?? {
      grupo: fila.grupo,
      nombre: fila.nombre,
      nombreClave: fila.nombre_clave,
      telefonoFinal: fila.telefono_final,
      ciudad: fila.ciudad,
      registros: [],
      citas: 0,
      cajas: 0,
      ultimaFecha: null,
      paseActivo: false,
      vip: false,
      mismoNombre: false,
    }

    grupo.registros.push(fila)
    grupo.citas += fila.citas ?? 0
    grupo.cajas += fila.cajas ?? 0
    if (fila.ultima_fecha) grupo.ultimaFecha = masReciente(grupo.ultimaFecha ?? '', fila.ultima_fecha)
    grupo.paseActivo ||= Boolean(fila.pase_activo)
    grupo.vip ||= Boolean(fila.vip)
    grupo.ciudad ??= fila.ciudad
    grupos.set(fila.grupo, grupo)
  }

  const lista = [...grupos.values()]

  //  Mismo nombre en otro grupo: es otro telefono, puede ser otra persona.
  const porNombre = new Map()
  for (const grupo of lista) porNombre.set(grupo.nombreClave, (porNombre.get(grupo.nombreClave) ?? 0) + 1)
  for (const grupo of lista) grupo.mismoNombre = porNombre.get(grupo.nombreClave) > 1

  return lista
}

/** Cuantas personas desplegadas a la vez: mas satura la pantalla. */
export const MAXIMO_ABIERTOS = 3

/**
 * Abre o cierra una persona. Al abrir la cuarta se cierra la que se abrio
 * primero. `abiertos` va en el orden en que se abrieron.
 */
export function alternarAbierto(abiertos, grupo, maximo = MAXIMO_ABIERTOS) {
  if (abiertos.includes(grupo)) return abiertos.filter((otro) => otro !== grupo)
  return [...abiertos, grupo].slice(-maximo)
}

/**
 * El codigo CB al que va el pase: el que ya lo tiene, para no dar dos; si
 * no, el registro mas reciente, que es el que la persona trae a la mano.
 */
export function codigoParaPase(grupo) {
  const registros = grupo?.registros ?? []
  const conPase = registros.find((registro) => registro.pase_activo)
  if (conPase) return conPase.codigo_corto

  const reciente = [...registros].sort((a, b) => String(b.registrada_en).localeCompare(String(a.registrada_en)))[0]
  return reciente?.codigo_corto ?? null
}
