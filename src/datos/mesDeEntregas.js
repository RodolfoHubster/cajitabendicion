import { supabase } from '../lib/supabase'
import { idiomaDeFechas } from '../i18n/idiomas'
import { aFechaLocal, ahoraSanDiego, formatearHora } from './disponibilidad'
import { clasificarError } from './errores'
import { aplicarPlantilla } from './plantilla'

/**
 * Crear el mes de una vez (seccion 63, docs/creacion-mensual.md): todos
 * los lunes y jueves que vienen, cada uno con su plantilla (la de los
 * lunes o la de los jueves), los dias sin entrega con su motivo, y el
 * calendario del mes para el equipo.
 *
 * Las fechas se arman aqui igual que en "Nueva fecha" (aplicarPlantilla) y
 * la base las crea todas juntas, todo o nada (crear_mes).
 */

const dos = (n) => String(n).padStart(2, '0')

//  Los dias de entrega: lunes (1) y jueves (4), como Date.getDay().
export const DIAS_DE_ENTREGA = { 1: 'lunes', 4: 'jueves' }

//  Como en la base: el motivo de un dia sin entrega, de 2 a 80 letras.
export const MOTIVO_MIN = 2
export const MOTIVO_MAX = 80

/** Hoy en San Diego: '2026-12-10'. */
export function hoySanDiego() {
  return ahoraSanDiego().slice(0, 10)
}

/** '2026-12' y los que siguen: los meses que se pueden crear. */
export function mesesParaEscoger(hoy, cuantos = 3) {
  const [anio, mes] = hoy.split('-').map(Number)
  return Array.from({ length: cuantos }, (_, i) => {
    const total = mes - 1 + i
    return `${anio + Math.floor(total / 12)}-${dos((total % 12) + 1)}`
  })
}

/** 'lunes', 'jueves' o null para '2026-12-14'. */
export function diaDeEntrega(fecha) {
  return DIAS_DE_ENTREGA[aFechaLocal(fecha).getDay()] ?? null
}

/** Los lunes y jueves de un mes ('2026-12') que todavia vienen (despues de hoy). */
export function fechasDelMes(mes, hoy) {
  const [anio, numero] = mes.split('-').map(Number)
  const fechas = []
  for (let dia = 1; dia <= 31; dia++) {
    const f = new Date(anio, numero - 1, dia)
    if (f.getMonth() !== numero - 1) break
    const fecha = `${mes}-${dos(dia)}`
    if (DIAS_DE_ENTREGA[f.getDay()] && fecha > hoy) fechas.push(fecha)
  }
  return fechas
}

const sinAcentos = (texto) =>
  String(texto ?? '')
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()

/**
 * La plantilla que se propone para los lunes o los jueves: la que dice ese
 * dia en el nombre ("Lunes normal"); si ninguna, la primera. null sin
 * plantillas.
 */
export function plantillaPropuesta(plantillas, dia) {
  if (!plantillas?.length) return null
  return (plantillas.find((p) => sinAcentos(p.nombre).includes(dia)) ?? plantillas[0]).id
}

/**
 * Una fecha armada con su plantilla, como la pide crear_mes(): lo mismo que
 * haria "Nueva fecha" con esa plantilla (filaAPieParaGuardar y
 * prenderCodigoDeCampos).
 */
export function diaDesdePlantilla(fecha, datos) {
  const v = aplicarPlantilla(datos, fecha)
  const dia = { fecha, filas: v.filas }

  if (v.filas !== 'a_pie') {
    dia.hora_inicio = v.horaInicio
    dia.hora_fin = v.horaFin
    dia.capacidad = Number(v.capacidad)
    dia.abre_en = v.abreEn
  }

  if (v.filas !== 'carro' && v.aPie) {
    dia.a_pie = {
      hora: v.aPie.hora,
      cupo: v.aPie.sinLimite ? null : Number(v.aPie.cupo),
      abre_en: v.aPie.otraHora ? v.aPie.abreEn : null,
      codigo: Boolean(v.aPie.codigo),
      hasta: v.aPie.codigo && v.aPie.codigoConHora && v.aPie.codigoHasta ? v.aPie.codigoHasta : null,
    }
  }

  return dia
}

/** El motivo como lo guarda la base: sin espacios de mas. */
export function limpiarMotivo(motivo) {
  return String(motivo ?? '')
    .trim()
    .replace(/\s+/g, ' ')
}

/**
 * Lo que se manda a crear_mes() desde la lista: cada renglon palomeado es
 * una fecha con la plantilla de su dia; cada uno sin palomear, un dia sin
 * entrega con su motivo.
 *
 * renglones: [{ fecha, incluida, motivo }] (solo los que se pueden tocar).
 * plantillas: { lunes: datos | null, jueves: datos | null }.
 *
 * Devuelve { dias, sinEntrega, problema }. problema: { codigo, fecha } si
 * falta algo (SIN_PLANTILLA, MOTIVO_INVALIDO, SIN_FECHAS), o null.
 */
export function armarMes(renglones, plantillas) {
  const dias = []
  const sinEntrega = []

  for (const renglon of renglones) {
    if (renglon.incluida) {
      const datos = plantillas[diaDeEntrega(renglon.fecha)]
      if (!datos) return { dias: [], sinEntrega: [], problema: { codigo: 'SIN_PLANTILLA', fecha: renglon.fecha } }
      dias.push(diaDesdePlantilla(renglon.fecha, datos))
    } else {
      const motivo = limpiarMotivo(renglon.motivo)
      if (motivo.length < MOTIVO_MIN || motivo.length > MOTIVO_MAX) {
        return { dias: [], sinEntrega: [], problema: { codigo: 'MOTIVO_INVALIDO', fecha: renglon.fecha } }
      }
      sinEntrega.push({ fecha: renglon.fecha, motivo })
    }
  }

  if (dias.length === 0 && sinEntrega.length === 0) {
    return { dias, sinEntrega, problema: { codigo: 'SIN_FECHAS', fecha: null } }
  }
  return { dias, sinEntrega, problema: null }
}

// ------------------------------------------------------------
//  La base
// ------------------------------------------------------------

//  Errores de negocio que la base lanza como texto.
const CODIGOS = [
  'SIN_FECHAS',
  'DEMASIADAS_FECHAS',
  'FECHA_REPETIDA',
  'MOTIVO_INVALIDO',
  'DATOS_INVALIDOS',
  'DIA_YA_EXISTE',
  'FECHA_PASADA',
  'FECHA_INVALIDA',
  'HORARIO_INVALIDO',
  'CAPACIDAD_INVALIDA',
  'APERTURA_REQUERIDA',
  'APERTURA_DESPUES_DE_INICIO',
  'DIA_CERRADO',
  'DIA_NO_EXISTE',
  'FILA_A_PIE_NO_EXISTE',
]

/** Los errores que la pantalla traduce (diasAdmin.mes.errores). */
export const CODIGOS_CREAR_MES = [
  ...CODIGOS,
  'SIN_PLANTILLA',
  'FUNCION_NO_INSTALADA',
  'SIN_PERMISO',
  'SIN_CONEXION',
  'ERROR_DESCONOCIDO',
]

/**
 * El error con su codigo y, si la base lo dijo, la fecha que fallo (va en
 * el hint): error.message = 'DIA_YA_EXISTE', error.fecha = '2026-12-17'.
 */
function errorDeLaBase(error) {
  const codigo = CODIGOS.find((c) => error.message?.includes(c)) ?? clasificarError(error)
  const nuevo = new Error(codigo)
  nuevo.fecha = /^\d{4}-\d{2}-\d{2}$/.test(error.hint ?? '') ? error.hint : null
  return nuevo
}

/** Crea el mes: todo o nada. Devuelve { creadas, sin_entrega }. */
export async function crearMes({ dias, sinEntrega }) {
  const { data, error } = await supabase.rpc('crear_mes', { p_dias: dias, p_sin_entrega: sinEntrega })
  if (error) throw errorDeLaBase(error)
  return data ?? { creadas: 0, sin_entrega: 0 }
}

/** Lo que lleva el calendario de un mes ('2026-12'). Solo admin. */
export async function calendarioDelMes(mes) {
  const { data, error } = await supabase.rpc('calendario_del_mes', { p_mes: `${mes}-01` })
  if (error) throw errorDeLaBase(error)
  return data ?? []
}

// ------------------------------------------------------------
//  El calendario del mes, para el equipo
// ------------------------------------------------------------

const corta = (hora) => (hora ? String(hora).slice(0, 5) : null)

/**
 * Lo que dibuja el calendario, con los renglones de calendario_del_mes():
 *
 *   semanas    [[celda x 7]], de lunes a domingo. Celda: null fuera del
 *              mes, o { fecha, dia, tipo, codigo, motivo }; tipo null si
 *              ese dia no hay nada.
 *   grupos     "Citas en auto": las fechas de hoy en adelante con el mismo
 *              horario y los mismos cupos, juntas: { dias, desde, hasta,
 *              porHorario, horarios, cupos }.
 *   aperturas  [{ fecha, abreEn }]: cuando abren las citas de cada fecha
 *              con carros, de hoy en adelante.
 */
export function datosDelCalendario(renglones, mes, hoy) {
  const porFecha = new Map(renglones.map((r) => [r.fecha, r]))
  const [anio, numero] = mes.split('-').map(Number)
  const primero = new Date(anio, numero - 1, 1)
  const diasDelMes = new Date(anio, numero, 0).getDate()
  //  Lunes = 0 ... domingo = 6.
  const hueco = (primero.getDay() + 6) % 7

  const celdas = Array.from({ length: hueco }, () => null)
  for (let dia = 1; dia <= diasDelMes; dia++) {
    const fecha = `${mes}-${dos(dia)}`
    const r = porFecha.get(fecha)
    celdas.push({
      fecha,
      dia,
      tipo: r?.tipo ?? null,
      codigo: r?.tipo === 'entrega' ? (r.codigo_del_dia ?? null) : null,
      motivo: r && r.tipo !== 'entrega' ? (r.motivo ?? null) : null,
    })
  }
  while (celdas.length % 7) celdas.push(null)
  const semanas = []
  for (let i = 0; i < celdas.length; i += 7) semanas.push(celdas.slice(i, i + 7))

  const conCarros = renglones
    .filter((r) => r.tipo === 'entrega' && r.carros_horarios > 0 && r.fecha >= hoy)
    .sort((a, b) => a.fecha.localeCompare(b.fecha))

  const grupos = []
  for (const r of conCarros) {
    const grupo = {
      desde: corta(r.carros_desde),
      hasta: corta(r.carros_hasta),
      porHorario: r.carros_por_horario,
      horarios: r.carros_horarios,
      cupos: r.carros_cupos,
    }
    const igual = grupos.find((g) => ['desde', 'hasta', 'porHorario', 'horarios', 'cupos'].every((k) => g[k] === grupo[k]))
    if (igual) igual.dias.push(Number(r.fecha.slice(8)))
    else grupos.push({ dias: [Number(r.fecha.slice(8))], ...grupo })
  }

  const aperturas = conCarros
    .filter((r) => r.abre_en)
    .map((r) => ({ fecha: r.fecha, abreEn: String(r.abre_en).slice(0, 16) }))

  return { semanas, grupos, aperturas }
}

const mayuscula = (texto) => texto.charAt(0).toUpperCase() + texto.slice(1)

/** 'Diciembre 2026'. */
export function nombreDelMes(mes, idioma) {
  const [anio, numero] = mes.split('-').map(Number)
  const nombre = new Intl.DateTimeFormat(idiomaDeFechas(idioma), { month: 'long' }).format(new Date(anio, numero - 1, 1))
  return `${mayuscula(nombre)} ${anio}`
}

//  'lun.' -> 'LUN'
const diaCorto = (fecha, idioma) =>
  new Intl.DateTimeFormat(idiomaDeFechas(idioma), { weekday: 'short' }).format(aFechaLocal(fecha)).replace(/\.$/, '')

/** Los dias de la semana, de lunes a domingo: ['LUN', 'MAR', ...]. */
export function diasDeLaSemana(idioma) {
  //  El 7 de diciembre de 2026 es lunes.
  return Array.from({ length: 7 }, (_, i) => diaCorto(`2026-12-${dos(7 + i)}`, idioma).toUpperCase())
}

/**
 * Los textos ya armados del calendario, en el idioma del panel. `t` es el
 * de i18next. Lo que no depende del idioma (los numeros, los codigos) va
 * tal cual en `datos`.
 */
export function textosDelCalendario(t, datos, mes, idioma) {
  const lista = (numeros) => new Intl.ListFormat(idioma, { type: 'conjunction' }).format(numeros.map(String))
  return {
    programa: t('diasAdmin.calendario.imagen.programa'),
    mes: nombreDelMes(mes, idioma),
    subtitulo: t('diasAdmin.calendario.imagen.subtitulo'),
    chip: t('diasAdmin.calendario.imagen.chip'),
    semana: diasDeLaSemana(idioma),
    codigoAPie: t('diasAdmin.calendario.imagen.codigoAPie'),
    entrega: t('diasAdmin.calendario.imagen.entrega'),
    cerrado: t('diasAdmin.calendario.imagen.cerrado'),
    grupos: datos.grupos.map((g) => ({
      titulo: t('diasAdmin.calendario.imagen.citasEnAuto', { count: g.dias.length, dias: lista(g.dias) }).toUpperCase(),
      horario: t('diasAdmin.calendario.imagen.horario', {
        desde: formatearHora(g.desde),
        hasta: formatearHora(g.hasta),
        porHorario: g.porHorario,
      }),
      detalle: t('diasAdmin.calendario.imagen.detalle', { count: g.horarios, cupos: g.cupos }),
    })),
    aperturas: t('diasAdmin.calendario.imagen.aperturas'),
    aperturasDe: datos.aperturas.map((a) => ({
      dia: `${diaCorto(a.fecha, idioma).toUpperCase()} ${Number(a.fecha.slice(8))}`,
      cuando: `${mayuscula(diaCorto(a.abreEn.slice(0, 10), idioma))} ${Number(a.abreEn.slice(8, 10))} · ${formatearHora(a.abreEn.slice(11))}`,
    })),
    pie: [t('diasAdmin.calendario.imagen.pie1'), t('diasAdmin.calendario.imagen.pie2')],
  }
}

// ------------------------------------------------------------
//  La imagen
// ------------------------------------------------------------

const AZUL = '#1B3A6B'
const NARANJA = '#F5A03C'
const VERDE = '#1F6B43'
const ROJO = '#A8352E'
const GRIS = '#4A5F85'
const TITULO = '"Roboto Slab Variable", Georgia, serif'
const LETRA = 'system-ui, -apple-system, "Segoe UI", Roboto, Arial, sans-serif'

const ANCHO = 1080
const MARGEN = 40
const ESPACIO = 10
const CELDA_ALTO = 118
const ENCABEZADO = 198

/** "calendario-2026-12.png". */
export function nombreArchivoCalendario(mes) {
  return `cajita-calendario-${mes}.png`
}

function caja(ctx, x, y, ancho, alto, radio, relleno, borde = null, grosor = 2) {
  ctx.beginPath()
  ctx.roundRect(x, y, ancho, alto, radio)
  ctx.fillStyle = relleno
  ctx.fill()
  if (borde) {
    ctx.lineWidth = grosor
    ctx.strokeStyle = borde
    ctx.stroke()
  }
}

/** Escribe a la izquierda; si no cabe, achica la letra y al final corta con "…". */
function escribir(ctx, texto, x, y, { tamano, peso = 700, familia = LETRA, color = AZUL, maximo, alinear = 'left' }) {
  let actual = tamano
  let linea = String(texto ?? '')
  ctx.textAlign = alinear
  do {
    ctx.font = `${peso} ${actual}px ${familia}`
    if (!maximo || ctx.measureText(linea).width <= maximo) break
    actual -= 1
  } while (actual > 11)
  if (maximo) {
    while (linea.length > 1 && ctx.measureText(linea).width > maximo) linea = `${linea.slice(0, -2).trimEnd()}…`
  }
  ctx.fillStyle = color
  ctx.fillText(linea, x, y)
}

/** Que tan alta sale la imagen con estos datos. */
export function altoDelCalendario(datos) {
  let alto = ENCABEZADO + 62 + datos.semanas.length * (CELDA_ALTO + ESPACIO) + 14
  alto += datos.grupos.length * (132 + 16)
  if (datos.aperturas.length) alto += 46 + Math.ceil(datos.aperturas.length / 3) * (96 + 14)
  return alto + 96
}

/**
 * Dibuja el calendario del mes y lo devuelve como PNG. Como en
 * dibujarTarjetaCita(): la letra de los titulos se carga antes.
 */
export async function dibujarCalendario({ datos, textos, escala = 2, documento = globalThis.document }) {
  const alto = altoDelCalendario(datos)
  const lienzo = documento.createElement('canvas')
  lienzo.width = ANCHO * escala
  lienzo.height = alto * escala
  const ctx = lienzo.getContext('2d')
  ctx.scale(escala, escala)

  try {
    await documento.fonts?.load?.(`700 60px ${TITULO}`)
  } catch {
    // Sin la letra tambien se dibuja.
  }

  ctx.textBaseline = 'alphabetic'
  ctx.fillStyle = '#F6F8FB'
  ctx.fillRect(0, 0, ANCHO, alto)

  //  Encabezado azul con la raya naranja.
  ctx.fillStyle = AZUL
  ctx.fillRect(0, 0, ANCHO, ENCABEZADO - 8)
  ctx.fillStyle = NARANJA
  ctx.fillRect(0, ENCABEZADO - 8, ANCHO, 8)
  escribir(ctx, textos.programa, MARGEN, 58, { tamano: 22, color: NARANJA, maximo: 560 })
  escribir(ctx, textos.mes, MARGEN, 128, { tamano: 62, familia: TITULO, color: '#FFFFFF', maximo: 640 })
  escribir(ctx, textos.subtitulo, MARGEN, 168, { tamano: 26, peso: 500, color: '#DCE4F2', maximo: 640 })
  ctx.font = `700 18px ${LETRA}`
  const chip = Math.min(ctx.measureText(textos.chip).width + 40, 360)
  caja(ctx, ANCHO - MARGEN - chip, 34, chip, 42, 21, 'rgba(255,255,255,0.14)')
  escribir(ctx, textos.chip, ANCHO - MARGEN - chip / 2, 61, { tamano: 18, color: '#FFFFFF', maximo: chip - 24, alinear: 'center' })

  //  La cuadricula, de lunes a domingo.
  const celda = (ANCHO - 2 * MARGEN - 6 * ESPACIO) / 7
  let y = ENCABEZADO + 44
  textos.semana.forEach((nombre, i) => {
    escribir(ctx, nombre, MARGEN + i * (celda + ESPACIO) + celda / 2, y, {
      tamano: 19,
      color: GRIS,
      maximo: celda - 8,
      alinear: 'center',
    })
  })
  y += 18

  for (const semana of datos.semanas) {
    semana.forEach((c, i) => {
      const x = MARGEN + i * (celda + ESPACIO)
      if (!c) {
        caja(ctx, x, y, celda, CELDA_ALTO, 12, '#E9EDF3')
        return
      }
      const conCodigo = c.tipo === 'entrega' && c.codigo
      const cerrado = c.tipo === 'sin_entrega' || c.tipo === 'cancelada'
      const [fondo, borde, numero] = conCodigo
        ? ['#E4F3EA', '#2E8B57', VERDE]
        : c.tipo === 'entrega'
          ? ['#E8EEF7', AZUL, AZUL]
          : cerrado
            ? ['#FBE9E7', '#C4453D', ROJO]
            : ['#FFFFFF', '#D5DCE8', AZUL]
      caja(ctx, x, y, celda, CELDA_ALTO, 12, fondo, borde, c.tipo ? 2 : 1.5)
      escribir(ctx, String(c.dia), x + 12, y + 34, { tamano: 26, color: numero })
      if (conCodigo) {
        escribir(ctx, textos.codigoAPie, x + 12, y + 62, { tamano: 16, color: VERDE, maximo: celda - 20 })
        escribir(ctx, c.codigo, x + 12, y + 101, { tamano: 34, familia: TITULO, color: VERDE, maximo: celda - 20 })
      } else if (c.tipo === 'entrega') {
        escribir(ctx, textos.entrega, x + 12, y + 66, { tamano: 19, color: AZUL, maximo: celda - 20 })
      } else if (cerrado) {
        escribir(ctx, textos.cerrado, x + 12, y + 66, { tamano: 20, color: ROJO, maximo: celda - 20 })
        if (c.motivo) escribir(ctx, c.motivo, x + 12, y + 94, { tamano: 17, peso: 500, color: ROJO, maximo: celda - 20 })
      }
    })
    y += CELDA_ALTO + ESPACIO
  }
  y += 14

  //  Citas en auto: los dias con el mismo horario, juntos.
  for (const grupo of textos.grupos) {
    caja(ctx, MARGEN, y, ANCHO - 2 * MARGEN, 132, 18, AZUL)
    escribir(ctx, grupo.titulo, MARGEN + 26, y + 40, { tamano: 21, color: NARANJA, maximo: ANCHO - 2 * MARGEN - 52 })
    escribir(ctx, grupo.horario, MARGEN + 26, y + 84, { tamano: 32, color: '#FFFFFF', maximo: ANCHO - 2 * MARGEN - 52 })
    escribir(ctx, grupo.detalle, MARGEN + 26, y + 116, { tamano: 20, peso: 500, color: '#DCE4F2', maximo: ANCHO - 2 * MARGEN - 52 })
    y += 132 + 16
  }

  //  Apertura de citas al publico, de tres en tres.
  if (textos.aperturasDe.length) {
    escribir(ctx, textos.aperturas, MARGEN, y + 28, { tamano: 21, color: VERDE, maximo: ANCHO - 2 * MARGEN })
    y += 46
    const ancho = (ANCHO - 2 * MARGEN - 2 * 14) / 3
    textos.aperturasDe.forEach((a, i) => {
      const x = MARGEN + (i % 3) * (ancho + 14)
      const arriba = y + Math.floor(i / 3) * (96 + 14)
      caja(ctx, x, arriba, ancho, 96, 14, '#FFFFFF', '#D5DCE8', 1.5)
      escribir(ctx, a.dia, x + 20, arriba + 38, { tamano: 22, color: AZUL, maximo: ancho - 40 })
      escribir(ctx, a.cuando, x + 20, arriba + 76, { tamano: 25, color: VERDE, maximo: ancho - 40 })
    })
    y += Math.ceil(textos.aperturasDe.length / 3) * (96 + 14)
  }

  escribir(ctx, textos.pie[0], MARGEN, y + 36, { tamano: 19, peso: 500, color: GRIS, maximo: ANCHO - 2 * MARGEN })
  escribir(ctx, textos.pie[1], MARGEN, y + 68, { tamano: 19, color: GRIS, maximo: ANCHO - 2 * MARGEN })

  return new Promise((resolver, rechazar) => {
    lienzo.toBlob((blob) => (blob ? resolver(blob) : rechazar(new Error('SIN_IMAGEN'))), 'image/png')
  })
}
