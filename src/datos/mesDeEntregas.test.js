import i18next from 'i18next'
import { beforeAll, beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('../lib/supabase', () => ({ supabase: { rpc: vi.fn() } }))

import en from '../i18n/en.json'
import es from '../i18n/es.json'
import vi_ from '../i18n/vi.json'
import { supabase } from '../lib/supabase'
import {
  CODIGOS_CREAR_MES,
  armarMes,
  calendarioDelMes,
  crearMes,
  datosDelCalendario,
  diaDeEntrega,
  diaDesdePlantilla,
  diasDeLaSemana,
  fechasDelMes,
  limpiarMotivo,
  mesesParaEscoger,
  nombreDelMes,
  plantillaPropuesta,
  textosDelCalendario,
} from './mesDeEntregas'
import { diasSinEntregaPublicos } from './incidencias'

//  El boletin de diciembre de 2026: lunes con carros, a pie sin limite y
//  codigo; las citas abren el sabado antes a las 5:00 AM.
const lunes = {
  filas: 'ambas',
  horaInicio: '14:30',
  horaFin: '18:30',
  capacidad: '25',
  abreDiasAntes: 2,
  abreHora: '05:00',
  aPie: { hora: '14:30', sinLimite: true, cupo: '', minutosAntes: 60, codigo: true, hasta: '15:00' },
}
//  Jueves: abren el martes antes a las 2:30 PM. Solo carros.
const jueves = { ...lunes, filas: 'carro', abreHora: '14:30', aPie: null }

beforeEach(() => {
  supabase.rpc.mockReset()
})

describe('las fechas del mes', () => {
  it('se puede escoger este mes y los dos que siguen, aunque cambie el año', () => {
    expect(mesesParaEscoger('2026-12-10')).toEqual(['2026-12', '2027-01', '2027-02'])
    expect(mesesParaEscoger('2026-05-31')).toEqual(['2026-05', '2026-06', '2026-07'])
  })

  it('solo los lunes y jueves que todavía vienen (hoy ya no)', () => {
    expect(fechasDelMes('2026-12', '2026-12-10')).toEqual([
      '2026-12-14',
      '2026-12-17',
      '2026-12-21',
      '2026-12-24',
      '2026-12-28',
      '2026-12-31',
    ])
    expect(fechasDelMes('2027-02', '2026-12-10')).toEqual([
      '2027-02-01',
      '2027-02-04',
      '2027-02-08',
      '2027-02-11',
      '2027-02-15',
      '2027-02-18',
      '2027-02-22',
      '2027-02-25',
    ])
    expect(fechasDelMes('2026-11', '2026-12-10')).toEqual([])
  })

  it('sabe si es lunes o jueves', () => {
    expect(diaDeEntrega('2026-12-14')).toBe('lunes')
    expect(diaDeEntrega('2026-12-17')).toBe('jueves')
    expect(diaDeEntrega('2026-12-15')).toBeNull()
  })

  it('propone la plantilla que dice el día en el nombre, sin importar acentos ni mayúsculas', () => {
    const plantillas = [
      { id: 'a', nombre: 'Jueves normal' },
      { id: 'b', nombre: 'LÚNES con código' },
    ]
    expect(plantillaPropuesta(plantillas, 'lunes')).toBe('b')
    expect(plantillaPropuesta(plantillas, 'jueves')).toBe('a')
    expect(plantillaPropuesta([{ id: 'c', nombre: 'Normal' }], 'lunes')).toBe('c')
    expect(plantillaPropuesta([], 'lunes')).toBeNull()
  })
})

describe('cada fecha con su plantilla, como la pide la base', () => {
  it('carros y a pie, con código hasta las 3:00 PM', () => {
    expect(diaDesdePlantilla('2026-12-21', lunes)).toEqual({
      fecha: '2026-12-21',
      filas: 'ambas',
      hora_inicio: '14:30',
      hora_fin: '18:30',
      capacidad: 25,
      abre_en: '2026-12-19T05:00',
      a_pie: { hora: '14:30', cupo: null, abre_en: null, codigo: true, hasta: '15:00' },
    })
  })

  it('solo carros: sin fila a pie', () => {
    expect(diaDesdePlantilla('2026-12-17', jueves)).toEqual({
      fecha: '2026-12-17',
      filas: 'carro',
      hora_inicio: '14:30',
      hora_fin: '18:30',
      capacidad: 25,
      abre_en: '2026-12-15T14:30',
    })
  })

  it('solo a pie, con cupo, abriendo a otra hora y código sin hora', () => {
    const datos = {
      ...lunes,
      filas: 'a_pie',
      aPie: { hora: '14:30', sinLimite: false, cupo: '150', minutosAntes: 120, codigo: true, hasta: '' },
    }
    expect(diaDesdePlantilla('2026-12-21', datos)).toEqual({
      fecha: '2026-12-21',
      filas: 'a_pie',
      a_pie: { hora: '14:30', cupo: 150, abre_en: '2026-12-21T12:30', codigo: true, hasta: null },
    })
  })

  it('el motivo sin espacios de más', () => {
    expect(limpiarMotivo('  Noche   buena ')).toBe('Noche buena')
    expect(limpiarMotivo(null)).toBe('')
  })
})

describe('armar el mes desde la lista', () => {
  const plantillas = { lunes, jueves }

  it('lo palomeado es fecha; lo demás, día sin entrega con su motivo', () => {
    const { dias, sinEntrega, problema } = armarMes(
      [
        { fecha: '2026-12-17', incluida: true },
        { fecha: '2026-12-21', incluida: true },
        { fecha: '2026-12-24', incluida: false, motivo: '  Nochebuena ' },
      ],
      plantillas,
    )
    expect(problema).toBeNull()
    expect(dias.map((d) => [d.fecha, d.filas])).toEqual([
      ['2026-12-17', 'carro'],
      ['2026-12-21', 'ambas'],
    ])
    expect(sinEntrega).toEqual([{ fecha: '2026-12-24', motivo: 'Nochebuena' }])
  })

  it('un día sin entrega sin motivo no pasa, y dice cuál', () => {
    expect(armarMes([{ fecha: '2026-12-24', incluida: false, motivo: ' x ' }], plantillas).problema).toEqual({
      codigo: 'MOTIVO_INVALIDO',
      fecha: '2026-12-24',
    })
    expect(armarMes([{ fecha: '2026-12-24', incluida: false, motivo: 'a'.repeat(81) }], plantillas).problema.codigo).toBe(
      'MOTIVO_INVALIDO',
    )
  })

  it('sin plantilla para los jueves no se arma', () => {
    expect(armarMes([{ fecha: '2026-12-17', incluida: true }], { lunes, jueves: null }).problema).toEqual({
      codigo: 'SIN_PLANTILLA',
      fecha: '2026-12-17',
    })
  })

  it('sin nada que crear', () => {
    expect(armarMes([], plantillas).problema.codigo).toBe('SIN_FECHAS')
  })
})

describe('la base', () => {
  it('crea el mes en una sola llamada', async () => {
    supabase.rpc.mockResolvedValue({ data: { creadas: 2, sin_entrega: 1 }, error: null })
    const dias = [diaDesdePlantilla('2026-12-17', jueves)]
    const sinEntrega = [{ fecha: '2026-12-24', motivo: 'Nochebuena' }]
    await expect(crearMes({ dias, sinEntrega })).resolves.toEqual({ creadas: 2, sin_entrega: 1 })
    expect(supabase.rpc).toHaveBeenCalledWith('crear_mes', { p_dias: dias, p_sin_entrega: sinEntrega })
  })

  it('si una fecha falla, dice el error y cuál fecha', async () => {
    supabase.rpc.mockResolvedValue({ data: null, error: { message: 'DIA_YA_EXISTE', hint: '2026-12-17' } })
    const error = await crearMes({ dias: [], sinEntrega: [] }).catch((e) => e)
    expect(error.message).toBe('DIA_YA_EXISTE')
    expect(error.fecha).toBe('2026-12-17')
  })

  it('la fila a pie que falla dentro de una fecha también se entiende', async () => {
    supabase.rpc.mockResolvedValue({ data: null, error: { message: 'APERTURA_DESPUES_DE_INICIO', hint: '2026-12-21' } })
    const error = await crearMes({ dias: [], sinEntrega: [] }).catch((e) => e)
    expect(error.message).toBe('APERTURA_DESPUES_DE_INICIO')
  })

  it('sin la migración, avisa que falta activarla', async () => {
    supabase.rpc.mockResolvedValue({ data: null, error: { code: 'PGRST202', message: 'Could not find' } })
    const error = await crearMes({ dias: [], sinEntrega: [] }).catch((e) => e)
    expect(error.message).toBe('FUNCION_NO_INSTALADA')
    expect(error.fecha).toBeNull()
  })

  it('el calendario se pide por el primer día del mes', async () => {
    supabase.rpc.mockResolvedValue({ data: [], error: null })
    await calendarioDelMes('2026-12')
    expect(supabase.rpc).toHaveBeenCalledWith('calendario_del_mes', { p_mes: '2026-12-01' })
  })

  it('el aviso al público nunca truena', async () => {
    supabase.rpc.mockResolvedValueOnce({ data: [{ fecha: '2026-12-24', motivo: 'Nochebuena' }], error: null })
    await expect(diasSinEntregaPublicos()).resolves.toHaveLength(1)
    supabase.rpc.mockResolvedValueOnce({ data: null, error: { message: 'x' } })
    await expect(diasSinEntregaPublicos()).resolves.toEqual([])
    supabase.rpc.mockRejectedValueOnce(new Error('sin red'))
    await expect(diasSinEntregaPublicos()).resolves.toEqual([])
  })

  it('cada error tiene su texto en español, inglés y vietnamita', () => {
    for (const idioma of [es, en, vi_]) {
      for (const codigo of CODIGOS_CREAR_MES) {
        expect(idioma.diasAdmin.mes.errores[codigo], codigo).toBeTruthy()
      }
    }
  })
})

//  Diciembre de 2026, como el boletin: 10 y 14 sin codigo, 17, 21 y 28 con
//  codigo, 24 y 31 cerrados.
const entrega = (fecha, extra = {}) => ({
  fecha,
  tipo: 'entrega',
  motivo: null,
  carros_desde: '14:30:00',
  carros_hasta: '18:30:00',
  carros_horarios: 17,
  carros_por_horario: 25,
  carros_cupos: 425,
  abre_en: null,
  con_a_pie: false,
  a_pie_hora: null,
  codigo_del_dia: null,
  codigo_hasta: null,
  ...extra,
})
const diciembre = [
  entrega('2026-12-10', { abre_en: '2026-12-08T14:30:00' }),
  entrega('2026-12-14', { abre_en: '2026-12-12T05:00:00' }),
  entrega('2026-12-17', { abre_en: '2026-12-15T14:30:00', codigo_del_dia: '8481', con_a_pie: true }),
  entrega('2026-12-21', { abre_en: '2026-12-19T05:00:00', codigo_del_dia: '9111', con_a_pie: true }),
  { fecha: '2026-12-24', tipo: 'sin_entrega', motivo: 'Nochebuena' },
  entrega('2026-12-28', { abre_en: '2026-12-26T05:00:00', codigo_del_dia: '4666', con_a_pie: true }),
  { fecha: '2026-12-31', tipo: 'cancelada', motivo: 'Fin de año' },
]

describe('el calendario del mes', () => {
  it('las semanas van de lunes a domingo, con todas las fechas', () => {
    const { semanas } = datosDelCalendario(diciembre, '2026-12', '2026-12-15')
    expect(semanas).toHaveLength(5)
    //  El 1 de diciembre de 2026 es martes.
    expect(semanas[0][0]).toBeNull()
    expect(semanas[0][1]).toMatchObject({ fecha: '2026-12-01', dia: 1, tipo: null })
    const celdas = semanas.flat().filter(Boolean)
    expect(celdas).toHaveLength(31)
    expect(celdas.find((c) => c.dia === 10)).toMatchObject({ tipo: 'entrega', codigo: null })
    expect(celdas.find((c) => c.dia === 17)).toMatchObject({ tipo: 'entrega', codigo: '8481' })
    expect(celdas.find((c) => c.dia === 24)).toMatchObject({ tipo: 'sin_entrega', motivo: 'Nochebuena' })
    expect(celdas.find((c) => c.dia === 31)).toMatchObject({ tipo: 'cancelada', motivo: 'Fin de año' })
  })

  it('«Citas en auto» y las aperturas, solo de hoy en adelante', () => {
    const { grupos, aperturas } = datosDelCalendario(diciembre, '2026-12', '2026-12-15')
    expect(grupos).toEqual([
      { dias: [17, 21, 28], desde: '14:30', hasta: '18:30', porHorario: 25, horarios: 17, cupos: 425 },
    ])
    expect(aperturas).toEqual([
      { fecha: '2026-12-17', abreEn: '2026-12-15T14:30' },
      { fecha: '2026-12-21', abreEn: '2026-12-19T05:00' },
      { fecha: '2026-12-28', abreEn: '2026-12-26T05:00' },
    ])
  })

  it('los días con otro horario o con horarios cerrados van en otro grupo', () => {
    const cambio = diciembre.map((r) => (r.fecha === '2026-12-21' ? { ...r, carros_horarios: 16, carros_cupos: 400 } : r))
    const { grupos } = datosDelCalendario(cambio, '2026-12', '2026-12-15')
    expect(grupos.map((g) => [g.dias, g.cupos])).toEqual([
      [[17, 28], 425],
      [[21], 400],
    ])
  })

  it('un día solo a pie no entra en «Citas en auto»', () => {
    const soloAPie = [entrega('2026-12-17', { carros_horarios: 0, carros_cupos: 0, carros_desde: null, carros_hasta: null })]
    expect(datosDelCalendario(soloAPie, '2026-12', '2026-12-15').grupos).toEqual([])
  })

  describe('los textos', () => {
    let t
    beforeAll(async () => {
      const espanol = i18next.createInstance()
      await espanol.init({ lng: 'es', resources: { es: { translation: es } }, interpolation: { escapeValue: false } })
      t = espanol.t.bind(espanol)
    })

    it('el mes y los días de la semana', () => {
      expect(nombreDelMes('2026-12', 'es')).toBe('Diciembre 2026')
      expect(nombreDelMes('2026-12', 'en')).toBe('December 2026')
      expect(diasDeLaSemana('es')[0]).toBe('LUN')
      expect(diasDeLaSemana('en')[3]).toBe('THU')
    })

    it('como el boletín: «días 17, 21 y 28», el horario y los cupos, y las aperturas', () => {
      const datos = datosDelCalendario(diciembre, '2026-12', '2026-12-15')
      const textos = textosDelCalendario(t, datos, '2026-12', 'es')
      expect(textos.mes).toBe('Diciembre 2026')
      expect(textos.grupos).toHaveLength(1)
      expect(textos.grupos[0].titulo).toContain('17, 21 Y 28')
      expect(textos.grupos[0].horario).toContain('2:30 PM')
      expect(textos.grupos[0].horario).toContain('6:30 PM')
      expect(textos.grupos[0].detalle).toContain('17')
      expect(textos.grupos[0].detalle).toContain('425')
      expect(textos.aperturasDe[0]).toEqual({ dia: 'JUE 17', cuando: 'Mar 15 · 2:30 PM' })
      expect(textos.aperturasDe[1]).toEqual({ dia: 'LUN 21', cuando: 'Sáb 19 · 5:00 AM' })
    })
  })
})
