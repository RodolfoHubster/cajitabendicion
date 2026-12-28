import QRCode from 'qrcode'
import { clasificarError } from './errores'
import { AZUL_QR } from './qrPase'
import { supabase } from '../lib/supabase'

/**
 * Tarjetas impresas con QR (seccion 66, 23 de diciembre de 2026).
 *
 * Las tarjetitas enmicadas del pastor, ahora con QR y codigo T-12345 (no CB:
 * el CB se copia facil). Se imprimen en blanco, 8 por hoja carta:
 *
 *   fastpass  pasa directo (su pase queda VIP)
 *   cita      lleva una hora impresa solo de referencia: hace fila igual
 *
 * Un administrador escanea una en blanco y pone el nombre: la tarjeta se
 * vuelve el pase permanente de esa persona. Por dentro ES un pase, asi que se
 * entrega con registrar_entrega() como cualquier pase (una caja por fecha).
 */

export const TIPOS_TARJETA = ['fastpass', 'cita']
export const POR_HOJA = 8
export const MAX_TARJETAS = 80

//  Errores de negocio que la base lanza como texto.
export const CODIGOS_TARJETA = [
  'TIPO_INVALIDO',
  'HORA_REQUERIDA',
  'CANTIDAD_INVALIDA',
  'TARJETA_NO_EXISTE',
  'TARJETA_YA_ASIGNADA',
  'TARJETA_ANULADA',
  'PERSONA_NO_EXISTE',
  'NOMBRE_INVALIDO',
  'TELEFONO_INVALIDO',
  'MOTIVO_REQUERIDO',
  'SIN_CODIGOS_DISPONIBLES',
]

//  Lo que dice buscar_tarjeta / listar_tarjetas de cada una.
export const ESTADOS_TARJETA = ['SIN_ASIGNAR', 'ASIGNADA', 'PASE_RETIRADO', 'YA_NO_SIRVE']

async function llamar(funcion, parametros) {
  const { data, error } = await supabase.rpc(funcion, parametros)

  if (error) {
    const deNegocio = CODIGOS_TARJETA.find((codigo) => error.message?.includes(codigo))
    throw new Error(deNegocio ?? clasificarError(error))
  }

  return data
}

const primera = (data) => (Array.isArray(data) ? data[0] : data) ?? null

/** Imprimir: crea las tarjetas en blanco. hora 'HH:MM' (solo las de cita). Solo admin. */
export async function crearTarjetas(tipo, hora, cantidad) {
  return (
    (await llamar('crear_tarjetas', {
      p_tipo: tipo,
      p_hora: tipo === 'cita' ? hora || null : null,
      p_cantidad: cantidad,
    })) ?? []
  )
}

/** Que tarjeta es, por su QR o su T- (null si no es tarjeta). Admin o voluntario. */
export async function buscarTarjeta(texto) {
  return primera(await llamar('buscar_tarjeta', { p_texto: texto }))
}

/**
 * Asigna una tarjeta en blanco. Con el nombre (telefono opcional) crea a la
 * persona; con codigoPersona (su CB o el T- de su tarjeta anterior) es esa
 * persona, y su tarjeta anterior deja de servir. Solo admin.
 */
export async function asignarTarjeta(tarjeta, { nombre = null, telefono = null, codigoPersona = null } = {}) {
  const quien = String(codigoPersona ?? '').trim() || null
  return primera(
    await llamar('asignar_tarjeta', {
      p_tarjeta: tarjeta,
      p_nombre: quien ? null : String(nombre ?? '').trim() || null,
      p_telefono: quien ? null : telefono || null,
      p_codigo_persona: quien,
    }),
  )
}

/** Anula una tarjeta (perdida), con motivo. Si era de alguien, su pase sigue con otro codigo. Solo admin. */
export async function anularTarjeta(tarjeta, motivo) {
  return llamar('anular_tarjeta', { p_tarjeta: tarjeta, p_motivo: String(motivo ?? '').trim() || null })
}

/** Todas las tarjetas impresas, las mas nuevas primero. Solo admin. */
export async function listarTarjetas() {
  return (await llamar('listar_tarjetas', {})) ?? []
}

// ------------------------------------------------------------
//  Puras: sin red
// ------------------------------------------------------------

/** 't 4821 9', 'T48219' -> 'T-48219'. Lo demas, null. Igual que normalizar_codigo_tarjeta(). */
export function normalizarCodigoTarjeta(texto) {
  const x = String(texto ?? '')
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '')
  if (!/^T[0-9OIL]{5}$/.test(x) || !/[0-9]/.test(x)) return null
  return `T-${x.slice(1).replace(/O/g, '0').replace(/[IL]/g, '1')}`
}

/**
 * Las horas que se pueden imprimir: de 2:45 a 6:30 PM cada 5 minutos (el
 * pastor ponia horas como 3:05). 'HH:MM' de 24 horas.
 */
export function horasParaTarjeta(desde = '14:45', hasta = '18:30', paso = 5) {
  const minutos = (h) => Number(h.slice(0, 2)) * 60 + Number(h.slice(3, 5))
  const horas = []
  for (let m = minutos(desde); m <= minutos(hasta); m += paso) {
    horas.push(`${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`)
  }
  return horas
}

/** '15:05' o '15:05:00' -> { hora: '3:05', ampm: 'p.m.' }. */
export function horaImpresa(hora) {
  const [h, m] = String(hora ?? '').split(':').map(Number)
  if (!Number.isFinite(h) || !Number.isFinite(m)) return null
  const h12 = h % 12 === 0 ? 12 : h % 12
  return { hora: `${h12}:${String(m).padStart(2, '0')}`, ampm: h < 12 ? 'a.m.' : 'p.m.' }
}

/** Parte la lista en hojas de 8 (2 columnas x 4 filas en carta). */
export function enHojas(lista, porHoja = POR_HOJA) {
  const hojas = []
  for (let i = 0; i < lista.length; i += porHoja) hojas.push(lista.slice(i, i + porHoja))
  return hojas
}

/** Cuantas hay en cada estado, para los filtros de la lista. */
export function contarTarjetas(lista) {
  const cuenta = Object.fromEntries(ESTADOS_TARJETA.map((e) => [e, 0]))
  for (const t of lista ?? []) if (t.estado in cuenta) cuenta[t.estado] += 1
  return { ...cuenta, todas: (lista ?? []).length }
}

/**
 * El QR de la tarjeta, en el azul de siempre: es solo el token, como el de un
 * pase. Como imagen SVG (data URL) para que salga nitido al imprimir.
 */
export async function qrDeTarjeta(token) {
  const svg = await QRCode.toString(token, {
    type: 'svg',
    margin: 0,
    errorCorrectionLevel: 'M',
    color: { dark: AZUL_QR, light: '#FFFFFF' },
  })
  return `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`
}
