import { describe, expect, it } from 'vitest'
import {
  aplicarPlantilla,
  datosDePlantilla,
  fechaBase,
  plantillaDeDia,
  plantillaValida,
  resumenPlantilla,
} from './plantilla'

//  2026-11-23 y 2026-11-30 son lunes; 2026-11-26 y 2026-12-03, jueves.
const lunes = {
  fecha: '2026-11-30',
  abre_en: '2026-11-27T12:00:00',
  a_pie_bloque_id: 'pie-1',
  a_pie_hora: '14:30:00',
  a_pie_capacidad: 150,
  a_pie_abre_en: '2026-11-30T13:30:00',
}
const jueves = { fecha: '2026-11-26', abre_en: '2026-11-24T09:00:00', a_pie_bloque_id: null }

const bloques = [
  { hora: '14:45:00', capacidad: 25, fila: 'carro' },
  { hora: '15:00:00', capacidad: 25, fila: 'carro' },
  { hora: '15:15:00', capacidad: 20, fila: 'carro' },
  { hora: '18:30:00', capacidad: 25, fila: 'carro' },
  { hora: '14:30:00', capacidad: 150, fila: 'a_pie' },
]

describe('de que fecha se copia', () => {
  it('la mas reciente del mismo dia de la semana', () => {
    const dias = [jueves, lunes, { fecha: '2026-11-23' }, { fecha: '2026-12-03' }]
    expect(fechaBase(dias, '2026-12-07').fecha).toBe('2026-11-30')
    expect(fechaBase(dias, '2026-12-10').fecha).toBe('2026-12-03')
  })

  it('sin ese dia de la semana, o sin fecha escogida, la mas reciente', () => {
    expect(fechaBase([jueves, lunes], '2026-12-05').fecha).toBe('2026-11-30')
    expect(fechaBase([jueves, lunes]).fecha).toBe('2026-11-30')
  })

  it('nunca la misma fecha que se esta creando, y null si no hay', () => {
    expect(fechaBase([lunes], '2026-11-30')).toBeNull()
    expect(fechaBase([], '2026-12-07')).toBeNull()
    expect(fechaBase(null)).toBeNull()
  })
})

describe('lo que se copia', () => {
  it('carros y a pie: horarios, carros por horario, apertura y la fila a pie con su codigo', () => {
    const p = plantillaDeDia(lunes, bloques, { codigo: '4821', hasta: '15:00:00' })
    expect(p).toEqual({
      fecha: '2026-11-30',
      filas: 'ambas',
      horaInicio: '14:45',
      horaFin: '18:30',
      capacidad: '25',
      abreDiasAntes: 3,
      abreHora: '12:00',
      aPie: { hora: '14:30', sinLimite: false, cupo: '150', minutosAntes: 60, codigo: true, hasta: '15:00' },
    })
  })

  it('solo carros, y sin codigo del dia', () => {
    const p = plantillaDeDia(jueves, bloques.slice(0, 2))
    expect(p.filas).toBe('carro')
    expect(p.aPie).toBeNull()
    expect(p.abreDiasAntes).toBe(2)
    expect(p.abreHora).toBe('09:00')
  })

  it('solo a pie: se queda con los horarios de siempre para los carros', () => {
    const p = plantillaDeDia({ ...lunes, a_pie_capacidad: 99999 }, [bloques[4]])
    expect(p.filas).toBe('a_pie')
    expect(p.horaInicio).toBe('14:00')
    expect(p.aPie.sinLimite).toBe(true)
    expect(p.aPie.codigo).toBe(false)
    expect(p.aPie.hasta).toBe('')
  })
})

describe('el formulario de la fecha nueva', () => {
  it('la apertura cae los mismos dias antes, a la misma hora', () => {
    const v = aplicarPlantilla(plantillaDeDia(lunes, bloques, { codigo: '4821' }), '2026-12-07')
    expect(v.abreEn).toBe('2026-12-04T12:00')
    expect(v.filas).toBe('ambas')
    expect(v.horaInicio).toBe('14:45')
    expect(v.capacidad).toBe('25')
  })

  it('la fila a pie con la hora recomendada no se marca como "otra hora"', () => {
    const v = aplicarPlantilla(plantillaDeDia(lunes, bloques, { codigo: '4821', hasta: '15:00' }), '2026-12-07')
    expect(v.aPie).toEqual({
      hora: '14:30',
      sinLimite: false,
      cupo: '150',
      otraHora: false,
      abreEn: '',
      codigo: true,
      codigoConHora: true,
      codigoHasta: '15:00',
    })
  })

  it('una apertura propia de la fila a pie se mueve con la fecha', () => {
    const v = aplicarPlantilla(plantillaDeDia({ ...lunes, a_pie_abre_en: '2026-11-30T12:00:00' }, bloques), '2026-12-07')
    expect(v.aPie.otraHora).toBe(true)
    expect(v.aPie.abreEn).toBe('2026-12-07T12:00')
  })

  it('sin fecha todavia, las aperturas quedan vacias', () => {
    const v = aplicarPlantilla(plantillaDeDia(lunes, bloques))
    expect(v.abreEn).toBe('')
    expect(v.aPie.abreEn).toBe('')
  })
})

describe('las plantillas guardadas (seccion 61)', () => {
  const guardada = datosDePlantilla(plantillaDeDia(lunes, bloques, { codigo: '4821', hasta: '15:00:00' }))

  it('se guarda sin la fecha de donde salio, y se usa igual en otra', () => {
    expect(guardada.fecha).toBeUndefined()
    expect(guardada.filas).toBe('ambas')
    expect(aplicarPlantilla(guardada, '2026-12-07')).toEqual(
      aplicarPlantilla(plantillaDeDia(lunes, bloques, { codigo: '4821', hasta: '15:00:00' }), '2026-12-07'),
    )
  })

  it('la de carros y a pie, la de solo carros y la de solo a pie se pueden usar', () => {
    expect(plantillaValida(guardada)).toBe(true)
    expect(plantillaValida(datosDePlantilla(plantillaDeDia(jueves, bloques.slice(0, 2))))).toBe(true)
    expect(plantillaValida(datosDePlantilla(plantillaDeDia(lunes, bloques.slice(4))))).toBe(true)
  })

  it('una incompleta o de otra forma no se ofrece', () => {
    expect(plantillaValida(null)).toBe(false)
    expect(plantillaValida([])).toBe(false)
    expect(plantillaValida({ ...guardada, filas: 'bici' })).toBe(false)
    expect(plantillaValida({ ...guardada, horaInicio: '2 PM' })).toBe(false)
    expect(plantillaValida({ ...guardada, capacidad: 'veinte' })).toBe(false)
    expect(plantillaValida({ ...guardada, abreDiasAntes: -1 })).toBe(false)
    expect(plantillaValida({ ...guardada, aPie: null })).toBe(false)
    expect(plantillaValida({ ...guardada, aPie: { ...guardada.aPie, hora: '' } })).toBe(false)
    expect(plantillaValida({ ...guardada, aPie: { ...guardada.aPie, codigo: 'si' } })).toBe(false)
  })

  it('el resumen: carros, cuando abre y la fila a pie con su codigo', () => {
    expect(resumenPlantilla(guardada)).toEqual({
      carros: { desde: '14:45', hasta: '18:30', porHorario: 25 },
      abre: { dias: 3, hora: '12:00' },
      aPie: { hora: '14:30', cupo: 150, codigo: true, hasta: '15:00' },
    })
  })

  it('el resumen de solo a pie no habla de carros, y sin limite es cupo null', () => {
    const soloAPie = datosDePlantilla(plantillaDeDia({ ...lunes, a_pie_capacidad: 100000 }, bloques.slice(4)))
    const resumen = resumenPlantilla(soloAPie)
    expect(resumen.carros).toBeNull()
    expect(resumen.abre).toBeNull()
    expect(resumen.aPie.cupo).toBeNull()
  })
})
