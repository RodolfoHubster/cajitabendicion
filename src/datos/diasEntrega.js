import { ahoraSanDiego, horasEntre, restarHoras } from './disponibilidad'
import { clasificarError } from './errores'
import { supabase } from '../lib/supabase'

export { bloquesDelDia } from './panel'

/**
 * Cuantas horas antes que el publico entran los suscriptores. Son opciones
 * fijas a proposito: elegir "1 dia antes" se entiende mejor que capturar
 * una segunda fecha y hora.
 */
export const ANTICIPOS = { unaHora: 1, dosHoras: 2, unDia: 24 }

/** Las opciones del selector: las fijas y, al final, una fecha y hora exacta. */
export const OPCIONES_ANTICIPO = [...Object.keys(ANTICIPOS), 'personalizado']

/**
 * El codigo solo se pide mientras la fecha no ha abierto al publico. Si la
 * apertura ya paso, activar suscriptores no tendria ningun efecto: todos
 * se registran sin codigo.
 */
export function suscriptoresSinEfecto(conSuscriptores, abreEn) {
  return Boolean(conSuscriptores && abreEn && abreEn.slice(0, 16) <= ahoraSanDiego())
}

/** La hora de acceso anticipado para una apertura, o null si no hay. */
export function calcularAnticipado(abreEn, anticipo, personalizado = null) {
  if (anticipo === 'personalizado') return personalizado || null
  const horas = ANTICIPOS[anticipo] ?? 0
  return abreEn && horas > 0 ? restarHoras(abreEn, horas) : null
}

/**
 * La opcion que corresponde a una fecha ya guardada. Sin acceso anticipado
 * devuelve la que se propone al activarlo.
 */
export function anticipoDe(abreEn, abreAnticipadoEn) {
  if (!abreEn || !abreAnticipadoEn) return 'unDia'
  const horas = horasEntre(abreAnticipadoEn.slice(0, 16), abreEn.slice(0, 16))
  return Object.keys(ANTICIPOS).find((clave) => ANTICIPOS[clave] === horas) ?? 'personalizado'
}

/**
 * Gestion de fechas de entrega y sus horarios. Solo admin: la base lo
 * revisa en cada funcion.
 *
 * Las horas viajan como hora local de San Diego sin zona
 * ("2026-09-11T12:00"), que es lo que da un <input type="datetime-local">.
 */

// Errores de negocio que la base lanza como texto.
const CODIGOS = [
  'FECHA_PASADA',
  'HORARIO_INVALIDO',
  'CAPACIDAD_INVALIDA',
  'APERTURA_REQUERIDA',
  'ANTICIPADO_DESPUES_DE_APERTURA',
  'DIA_YA_EXISTE',
  'DIA_NO_EXISTE',
  'DIA_CON_CITAS',
  'BLOQUE_YA_EXISTE',
  'BLOQUE_CON_CITAS',
  'BLOQUE_NO_EXISTE',
  //  Seccion 61: las plantillas.
  'NOMBRE_INVALIDO',
  'DESCRIPCION_MUY_LARGA',
  'DATOS_INVALIDOS',
  'DEMASIADAS_PLANTILLAS',
  'PLANTILLA_NO_EXISTE',
]

async function llamar(funcion, parametros) {
  const { data, error } = await supabase.rpc(funcion, parametros)

  if (error) {
    const deNegocio = CODIGOS.find((codigo) => error.message?.includes(codigo))
    throw new Error(deNegocio ?? clasificarError(error))
  }

  return data
}

/**
 * Las plantillas guardadas de Horarios (seccion 61): [{ id, nombre,
 * descripcion, datos, actualizada_en }]. `datos` es lo que arma
 * plantillaDeDia() en datos/plantilla.js.
 */
export async function listarPlantillasDia() {
  return (await llamar('listar_plantillas_dia', {})) ?? []
}

/** La guarda; con un nombre que ya existe, la reemplaza. Devuelve su id. */
export function guardarPlantillaDia({ nombre, datos, descripcion = null }) {
  return llamar('guardar_plantilla_dia', {
    p_nombre: String(nombre ?? '').trim(),
    p_datos: datos,
    p_descripcion: String(descripcion ?? '').trim() || null,
  })
}

export function borrarPlantillaDia(id) {
  return llamar('borrar_plantilla_dia', { p_id: id })
}

/** Las fechas de hoy en adelante; con `desde` ('2026-11-01'), tambien las de antes. */
export async function listarDiasEntrega(desde = null) {
  return (await llamar('listar_dias_entrega', { p_desde: desde })) ?? []
}

/** Crea la fecha y sus horarios. Devuelve el codigo de suscriptores. */
export function crearDiaEntrega({ fecha, horaInicio, horaFin, capacidad, abreEn, abreAnticipadoEn }) {
  return llamar('crear_dia_entrega', {
    p_fecha: fecha,
    p_hora_inicio: horaInicio,
    p_hora_fin: horaFin,
    p_capacidad: capacidad,
    p_abre_en: abreEn,
    p_abre_anticipado_en: abreAnticipadoEn || null,
  })
}

export function actualizarDiaEntrega({ fecha, abreEn, abreAnticipadoEn, cerrado }) {
  return llamar('actualizar_dia_entrega', {
    p_fecha: fecha,
    p_abre_en: abreEn,
    p_abre_anticipado_en: abreAnticipadoEn || null,
    p_cerrado: cerrado,
  })
}

export function regenerarCodigoAnticipado(fecha) {
  return llamar('regenerar_codigo_anticipado', { p_fecha: fecha })
}

/**
 * El interruptor general del registro para suscriptores de Facebook
 * (seccion 60; el pastor lo apago el 23 de noviembre de 2026). Apagado,
 * ninguna fecha tiene acceso anticipado y la pagina no ensena el boton.
 */
export async function accesoSuscriptoresActivo() {
  return (await llamar('acceso_suscriptores_activo')) === true
}

/** Lo prende o lo apaga (solo admin). Devuelve como quedo. */
export async function cambiarAccesoSuscriptores(activo) {
  return (await llamar('cambiar_acceso_suscriptores', { p_activo: Boolean(activo) })) === true
}

export function eliminarDiaEntrega(fecha) {
  return llamar('eliminar_dia_entrega', { p_fecha: fecha })
}

export function actualizarBloque({ bloqueId, capacidad = null, cerrado = null }) {
  return llamar('actualizar_bloque', {
    p_bloque_id: bloqueId,
    p_capacidad: capacidad,
    p_cerrado: cerrado,
  })
}

export function agregarBloque({ fecha, hora, capacidad }) {
  return llamar('agregar_bloque', { p_fecha: fecha, p_hora: hora, p_capacidad: capacidad })
}

/**
 * Cuantos horarios de 15 minutos caben entre dos horas, contando las dos
 * puntas: de 2:00 a 6:30 PM son 19, no 18. Es la misma cuenta que hace
 * crear_dia_entrega() en la base.
 *
 * Devuelve null si las horas no se entienden o la de fin va antes.
 */
export function contarHorarios(horaInicio, horaFin) {
  const minutos = (hora) => {
    const partes = /^(\d{1,2}):(\d{2})/.exec(String(hora ?? ''))
    if (!partes) return null

    const h = Number(partes[1])
    const m = Number(partes[2])
    return h > 23 || m > 59 ? null : h * 60 + m
  }

  const inicio = minutos(horaInicio)
  const fin = minutos(horaFin)

  if (inicio === null || fin === null || fin < inicio) return null

  return Math.floor((fin - inicio) / 15) + 1
}

/**
 * Cuanta gente cabe en total ese dia. Devuelve { horarios, porHorario,
 * total }, o null si todavia no se puede calcular.
 */
export function totalDeLugares(horaInicio, horaFin, capacidad) {
  const horarios = contarHorarios(horaInicio, horaFin)
  const porHorario = Number(capacidad)

  if (horarios === null) return null
  if (String(capacidad).trim() === '' || !Number.isInteger(porHorario) || porHorario < 0) return null

  return { horarios, porHorario, total: horarios * porHorario }
}

export function eliminarBloque(bloqueId) {
  return llamar('eliminar_bloque', { p_bloque_id: bloqueId })
}
