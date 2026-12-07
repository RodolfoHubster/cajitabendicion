import { sumarDias } from './disponibilidad'
import { aperturaRecomendada, esSinLimite } from './filaAPie'

/**
 * Las plantillas de "Nueva fecha" en Horarios. El pastor capturaba a mano
 * lo mismo cada semana, y la fila a pie se le pasaba.
 *
 * Una plantilla guarda, con un nombre ("Lunes normal"), los horarios, los
 * carros por horario, cuantos dias antes y a que hora se abren los
 * registros, y la fila a pie: su hora, sus turnos, su apertura y si pide el
 * codigo del dia (y hasta que hora). El codigo en si no se guarda: cada
 * fecha saca uno nuevo al crearse.
 *
 * Se guarda al crear una fecha (plantillaDeFormulario) o desde una que ya
 * existe (plantillaDeDia), y arriba de "Nueva fecha" se escoge con un toque.
 * El 30 de noviembre de 2026 habia "Copiar lo de la fecha anterior"; se
 * quito el 7 de diciembre: copiaba tambien lo que se cambio esa vez, y se
 * pidieron plantillas fijas.
 */

const dos = (n) => String(n).padStart(2, '0')

//  'YYYY-MM-DD' y 'YYYY-MM-DDTHH:MM' como minutos, sin zona horaria: solo
//  se comparan entre si.
function aMinutos(marca) {
  const [dia, hora = '00:00'] = String(marca).split('T')
  const [a, m, d] = dia.split('-').map(Number)
  const [h, mi] = hora.slice(0, 5).split(':').map(Number)
  return Date.UTC(a, m - 1, d, h, mi) / 60000
}

function deMinutos(minutos) {
  const f = new Date(minutos * 60000)
  return `${f.getUTCFullYear()}-${dos(f.getUTCMonth() + 1)}-${dos(f.getUTCDate())}T${dos(f.getUTCHours())}:${dos(f.getUTCMinutes())}`
}


//  El numero que mas se repite (los carros por horario de casi todos).
function masComun(numeros) {
  const cuenta = new Map()
  for (const n of numeros) cuenta.set(n, (cuenta.get(n) ?? 0) + 1)
  let mejor = null
  for (const [n, veces] of cuenta) if (mejor === null || veces > cuenta.get(mejor)) mejor = n
  return mejor
}

/**
 * Lo que se guarda de una fecha (una fila de listar_dias_entrega), con sus
 * horarios (bloques_del_dia) y su codigo del dia (codigo_turno_a_pie y
 * codigo_turno_a_pie_hasta, de solo lectura).
 */
export function plantillaDeDia(dia, bloques = [], { codigo = null, hasta = null } = {}) {
  const deCarro = (bloques ?? []).filter((b) => (b.fila ?? 'carro') === 'carro')
  const horas = deCarro.map((b) => String(b.hora).slice(0, 5)).sort()
  const conCarros = horas.length > 0
  const conAPie = Boolean(dia.a_pie_bloque_id)

  const abre = dia.abre_en ? String(dia.abre_en).slice(0, 16) : ''

  let aPie = null
  if (conAPie) {
    const hora = String(dia.a_pie_hora ?? '').slice(0, 5)
    const abreAPie = dia.a_pie_abre_en ? String(dia.a_pie_abre_en).slice(0, 16) : ''
    const sinLimite = esSinLimite(dia.a_pie_capacidad)
    aPie = {
      hora,
      sinLimite,
      cupo: sinLimite ? '100' : String(dia.a_pie_capacidad),
      minutosAntes: abreAPie && hora ? aMinutos(`${dia.fecha}T${hora}`) - aMinutos(abreAPie) : null,
      codigo: Boolean(codigo),
      hasta: codigo && hasta ? String(hasta).slice(0, 5) : '',
    }
  }

  return {
    fecha: dia.fecha,
    filas: conCarros && conAPie ? 'ambas' : conAPie ? 'a_pie' : 'carro',
    horaInicio: horas[0] ?? '14:00',
    horaFin: horas.at(-1) ?? '18:30',
    capacidad: String(masComun(deCarro.map((b) => b.capacidad)) ?? 20),
    abreDiasAntes: abre ? Math.round((aMinutos(dia.fecha) - aMinutos(abre.slice(0, 10))) / 1440) : 3,
    abreHora: abre ? abre.slice(11, 16) : '12:00',
    aPie,
  }
}

// ------------------------------------------------------------
//  Las plantillas guardadas (seccion 61, 4 de diciembre de 2026)
// ------------------------------------------------------------
//  Con nombre y descripcion ("Lunes normal"); en "Nueva fecha" se usa con
//  un toque. Se guarda lo de plantillaDeDia o plantillaDeFormulario, sin la
//  fecha de donde salio.

/** Lo que se guarda en la base: lo de plantillaDeDia, sin la fecha. */
export function datosDePlantilla(plantilla) {
  const datos = { ...plantilla }
  delete datos.fecha
  return datos
}

/**
 * Lo que se guarda desde el formulario de "Nueva fecha" ("Guardar tambien
 * como plantilla", 7 de diciembre de 2026): lo mismo que plantillaDeDia,
 * con los valores que tiene escritos. aPie es el de camposFilaAPie().
 *
 * Las aperturas se guardan como "cuantos dias antes, a que hora" (los
 * registros) y "cuantos minutos antes" (la fila a pie, solo si se escogio
 * otra hora). Sin fecha todavia, o con "abrir ahora", los registros quedan
 * como siempre: 3 dias antes a las 12:00 PM.
 */
export function plantillaDeFormulario({
  fecha = '',
  filas,
  horaInicio,
  horaFin,
  capacidad,
  cuando = 'programar',
  abreEn = '',
  aPie = null,
}) {
  const programada = cuando !== 'ahora' && Boolean(fecha) && Boolean(abreEn)

  let datosAPie = null
  if (filas !== 'carro' && aPie) {
    const propia = Boolean(aPie.otraHora && aPie.abreEn && fecha && aPie.hora)
    datosAPie = {
      hora: aPie.hora,
      sinLimite: Boolean(aPie.sinLimite),
      cupo: String(aPie.cupo ?? ''),
      minutosAntes: propia ? aMinutos(`${fecha}T${aPie.hora}`) - aMinutos(aPie.abreEn) : null,
      codigo: Boolean(aPie.codigo),
      hasta: aPie.codigo && aPie.codigoConHora ? aPie.codigoHasta || '' : '',
    }
  }

  return {
    filas,
    horaInicio,
    horaFin,
    capacidad: String(capacidad),
    abreDiasAntes: programada ? Math.round((aMinutos(fecha) - aMinutos(abreEn.slice(0, 10))) / 1440) : 3,
    abreHora: programada ? abreEn.slice(11, 16) : '12:00',
    aPie: datosAPie,
  }
}

const HORA = /^([01]\d|2[0-3]):[0-5]\d$/
const CUPO = /^\d{1,4}$/

/**
 * Si una plantilla guardada se puede usar: trae todo lo que pide
 * aplicarPlantilla(). Una que no (de otra version, o armada a mano) no se
 * ofrece, para no llenar el formulario a medias.
 */
export function plantillaValida(datos) {
  if (!datos || typeof datos !== 'object' || Array.isArray(datos)) return false
  if (!['carro', 'a_pie', 'ambas'].includes(datos.filas)) return false
  if (![datos.horaInicio, datos.horaFin, datos.abreHora].every((hora) => HORA.test(String(hora ?? '')))) return false
  if (!CUPO.test(String(datos.capacidad ?? ''))) return false
  if (!Number.isInteger(datos.abreDiasAntes) || datos.abreDiasAntes < 0 || datos.abreDiasAntes > 60) return false

  const p = datos.aPie
  if (datos.filas !== 'carro' && !p) return false
  if (p) {
    if (typeof p !== 'object' || !HORA.test(String(p.hora ?? '')) || !CUPO.test(String(p.cupo ?? ''))) return false
    if (typeof p.sinLimite !== 'boolean' || typeof p.codigo !== 'boolean') return false
    if (p.minutosAntes !== null && p.minutosAntes !== undefined && !Number.isFinite(p.minutosAntes)) return false
    if (p.hasta && !HORA.test(String(p.hasta))) return false
  }
  return true
}

/**
 * Lo que trae una plantilla, para ensenarlo antes de usarla o de guardarla:
 * { carros: { desde, hasta, porHorario } | null, abre: { dias, hora }
 * | null, aPie: { hora, cupo | null, codigo, hasta } | null }. Las horas en
 * 'HH:MM'; cupo null es sin limite.
 */
export function resumenPlantilla(datos) {
  const conCarros = datos.filas !== 'a_pie'
  const p = datos.filas !== 'carro' ? datos.aPie : null
  return {
    carros: conCarros
      ? {
          desde: datos.horaInicio,
          hasta: datos.horaFin,
          porHorario: Number(datos.capacidad),
        }
      : null,
    abre: conCarros ? { dias: datos.abreDiasAntes, hora: datos.abreHora } : null,
    aPie: p ? { hora: p.hora, cupo: p.sinLimite ? null : Number(p.cupo), codigo: p.codigo, hasta: p.hasta || '' } : null,
  }
}

/**
 * Los valores del formulario para la fecha nueva. Sin fecha todavia, las
 * aperturas quedan vacias y se calculan al escogerla (con esta misma funcion).
 */
export function aplicarPlantilla(plantilla, fecha = '') {
  const p = plantilla.aPie
  let aPie = null
  if (p) {
    const recomendada = fecha && p.hora ? aperturaRecomendada(fecha, p.hora) : ''
    const propia = fecha && p.hora && p.minutosAntes !== null ? deMinutos(aMinutos(`${fecha}T${p.hora}`) - p.minutosAntes) : ''
    const otraHora = Boolean(propia && propia !== recomendada)
    aPie = {
      hora: p.hora,
      sinLimite: p.sinLimite,
      cupo: p.cupo,
      otraHora,
      abreEn: otraHora ? propia : '',
      codigo: p.codigo,
      codigoConHora: Boolean(p.codigo && p.hasta),
      codigoHasta: p.codigo ? p.hasta : '',
    }
  }

  return {
    filas: plantilla.filas,
    horaInicio: plantilla.horaInicio,
    horaFin: plantilla.horaFin,
    capacidad: plantilla.capacidad,
    abreEn: fecha ? `${sumarDias(fecha, -plantilla.abreDiasAntes)}T${plantilla.abreHora}` : '',
    aPie,
  }
}
