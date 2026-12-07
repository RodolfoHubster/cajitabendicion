import { describe, expect, it } from 'vitest'
import {
  aplicarPlantilla,
  datosDePlantilla,
  plantillaDeDia,
  plantillaDeFormulario,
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

//  7 de diciembre de 2026: "Guardar tambien como plantilla" al crear una
//  fecha. Lo que se guarda, al usarse, llena el formulario igual.
describe('guardar el formulario de la fecha nueva como plantilla', () => {
  const formulario = {
    fecha: '2026-12-07',
    filas: 'ambas',
    horaInicio: '14:45',
    horaFin: '18:30',
    capacidad: '25',
    cuando: 'programar',
    abreEn: '2026-12-04T12:00',
    aPie: {
      hora: '14:30',
      sinLimite: false,
      cupo: '150',
      otraHora: true,
      abreEn: '2026-12-07T13:00',
      codigo: true,
      codigoConHora: true,
      codigoHasta: '15:00',
    },
  }

  it('guarda los horarios, la apertura en dias antes y la fila a pie con su codigo', () => {
    expect(plantillaDeFormulario(formulario)).toEqual({
      filas: 'ambas',
      horaInicio: '14:45',
      horaFin: '18:30',
      capacidad: '25',
      abreDiasAntes: 3,
      abreHora: '12:00',
      aPie: { hora: '14:30', sinLimite: false, cupo: '150', minutosAntes: 90, codigo: true, hasta: '15:00' },
    })
    expect(plantillaValida(plantillaDeFormulario(formulario))).toBe(true)
  })

  it('al usarla en otra fecha llena el formulario igual', () => {
    const valores = aplicarPlantilla(plantillaDeFormulario(formulario), '2026-12-14')
    expect(valores).toMatchObject({
      filas: 'ambas',
      horaInicio: '14:45',
      horaFin: '18:30',
      capacidad: '25',
      abreEn: '2026-12-11T12:00',
    })
    expect(valores.aPie).toMatchObject({
      hora: '14:30',
      sinLimite: false,
      cupo: '150',
      otraHora: true,
      abreEn: '2026-12-14T13:00',
      codigo: true,
      codigoConHora: true,
      codigoHasta: '15:00',
    })
  })

  it('la fila a pie con la hora recomendada no guarda minutos, y sin "hasta" no guarda hora', () => {
    const datos = plantillaDeFormulario({
      ...formulario,
      aPie: { ...formulario.aPie, otraHora: false, abreEn: '', codigoConHora: false },
    })
    expect(datos.aPie.minutosAntes).toBeNull()
    expect(datos.aPie.hasta).toBe('')
    expect(aplicarPlantilla(datos, '2026-12-14').aPie.otraHora).toBe(false)
  })

  it('solo carros no guarda la fila a pie', () => {
    const datos = plantillaDeFormulario({ ...formulario, filas: 'carro' })
    expect(datos.aPie).toBeNull()
    expect(plantillaValida(datos)).toBe(true)
  })

  it('sin fecha, o con "abrir ahora", los registros quedan 3 dias antes a las 12:00', () => {
    for (const cambio of [{ fecha: '' }, { cuando: 'ahora' }, { abreEn: '' }]) {
      const datos = plantillaDeFormulario({ ...formulario, ...cambio })
      expect(datos.abreDiasAntes).toBe(3)
      expect(datos.abreHora).toBe('12:00')
    }
  })

  it('una fila a pie con cupo sin escribir no se puede guardar', () => {
    const datos = plantillaDeFormulario({ ...formulario, aPie: { ...formulario.aPie, cupo: '' } })
    expect(plantillaValida(datos)).toBe(false)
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
