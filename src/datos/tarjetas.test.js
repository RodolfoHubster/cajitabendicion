import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('../lib/supabase', () => ({ supabase: { rpc: vi.fn() } }))

import { supabase } from '../lib/supabase'
import {
  anularTarjeta,
  asignarTarjeta,
  buscarTarjeta,
  contarTarjetas,
  crearTarjetas,
  enHojas,
  horaImpresa,
  horasParaTarjeta,
  listarTarjetas,
  normalizarCodigoTarjeta,
  qrDeTarjeta,
} from './tarjetas'
import { leerQR } from './escaneo'

beforeEach(() => {
  supabase.rpc.mockReset()
})

describe('imprimir tarjetas', () => {
  it('la de cita manda su hora; el fastpass nunca', async () => {
    supabase.rpc.mockResolvedValue({ data: [{ codigo: 'T-48219' }], error: null })
    await crearTarjetas('cita', '15:05', 8)
    expect(supabase.rpc).toHaveBeenLastCalledWith('crear_tarjetas', { p_tipo: 'cita', p_hora: '15:05', p_cantidad: 8 })
    await crearTarjetas('fastpass', '15:05', 16)
    expect(supabase.rpc).toHaveBeenLastCalledWith('crear_tarjetas', { p_tipo: 'fastpass', p_hora: null, p_cantidad: 16 })
  })

  it('los errores de la base llegan como su código', async () => {
    supabase.rpc.mockResolvedValue({ data: null, error: { message: 'HORA_REQUERIDA' } })
    await expect(crearTarjetas('cita', '', 8)).rejects.toThrow('HORA_REQUERIDA')
    supabase.rpc.mockResolvedValue({ data: null, error: { message: 'TARJETA_YA_ASIGNADA' } })
    await expect(asignarTarjeta('abc', { nombre: 'Doña Lupe' })).rejects.toThrow('TARJETA_YA_ASIGNADA')
  })

  it('un error que no es de negocio no sale crudo', async () => {
    supabase.rpc.mockResolvedValue({ data: null, error: { message: 'relation "tarjetas" does not exist' } })
    await expect(listarTarjetas()).rejects.toThrow(/^(?!relation)/)
  })

  it('las horas van de 2:45 a 6:30 PM cada 5 minutos', () => {
    const horas = horasParaTarjeta()
    expect(horas[0]).toBe('14:45')
    expect(horas.at(-1)).toBe('18:30')
    expect(horas).toContain('15:05')
    expect(horas).toHaveLength(46)
  })

  it('la hora impresa es de 12 horas', () => {
    expect(horaImpresa('15:05:00')).toEqual({ hora: '3:05', ampm: 'p.m.' })
    expect(horaImpresa('12:00')).toEqual({ hora: '12:00', ampm: 'p.m.' })
    expect(horaImpresa(null)).toBeNull()
  })

  it('se parten en hojas de 8', () => {
    const hojas = enHojas(Array.from({ length: 17 }, (_, i) => i))
    expect(hojas.map((h) => h.length)).toEqual([8, 8, 1])
  })

  it('el QR impreso sale en el azul de siempre', async () => {
    const url = await qrDeTarjeta('a'.repeat(48))
    expect(url).toMatch(/^data:image\/svg\+xml/)
    const svg = decodeURIComponent(url.split(',')[1])
    expect(svg).toMatch(/^<svg/)
    expect(svg.toLowerCase()).toContain('#1b3a6b')
  })

  it('el token de 48 letras, con la misma corrección, lo lee el lector del escáner', async () => {
    const token = 'a1b2'.repeat(12)
    //  Se dibuja la matriz en pixeles azules y se lee con jsQR, como el escaner.
    const { default: QRCode } = await import('qrcode')
    const matriz = QRCode.create(token, { errorCorrectionLevel: 'M' }).modules
    const escala = 4
    const lado = (matriz.size + 8) * escala
    const data = new Uint8ClampedArray(lado * lado * 4).fill(255)
    for (let y = 0; y < matriz.size; y++) {
      for (let x = 0; x < matriz.size; x++) {
        if (!matriz.get(y, x)) continue
        for (let dy = 0; dy < escala; dy++) {
          for (let dx = 0; dx < escala; dx++) {
            const i = (((y + 4) * escala + dy) * lado + (x + 4) * escala + dx) * 4
            data[i] = 27
            data[i + 1] = 58
            data[i + 2] = 107
          }
        }
      }
    }
    expect(leerQR({ data, width: lado, height: lado })).toBe(token)
  })
})

describe('asignar y buscar', () => {
  it('con el nombre manda nombre y teléfono, sin código de persona', async () => {
    supabase.rpc.mockResolvedValue({ data: [{ codigo: 'T-48219', codigo_corto: 'CB-50123' }], error: null })
    await expect(asignarTarjeta('tok', { nombre: '  Doña Lupe ', telefono: '+16195550177' })).resolves.toEqual({
      codigo: 'T-48219',
      codigo_corto: 'CB-50123',
    })
    expect(supabase.rpc).toHaveBeenLastCalledWith('asignar_tarjeta', {
      p_tarjeta: 'tok',
      p_nombre: 'Doña Lupe',
      p_telefono: '+16195550177',
      p_codigo_persona: null,
    })
  })

  it('con el código de quien ya está registrado no manda nombre', async () => {
    supabase.rpc.mockResolvedValue({ data: [{}], error: null })
    await asignarTarjeta('tok', { nombre: 'ignorado', telefono: '+1619', codigoPersona: ' T-11111 ' })
    expect(supabase.rpc).toHaveBeenLastCalledWith('asignar_tarjeta', {
      p_tarjeta: 'tok',
      p_nombre: null,
      p_telefono: null,
      p_codigo_persona: 'T-11111',
    })
  })

  it('buscar devuelve la tarjeta o null', async () => {
    supabase.rpc.mockResolvedValue({ data: [], error: null })
    await expect(buscarTarjeta('nada')).resolves.toBeNull()
    supabase.rpc.mockResolvedValue({ data: [{ estado: 'SIN_ASIGNAR' }], error: null })
    await expect(buscarTarjeta('tok')).resolves.toEqual({ estado: 'SIN_ASIGNAR' })
  })

  it('anular manda el motivo limpio', async () => {
    supabase.rpc.mockResolvedValue({ data: 'T-48219', error: null })
    await anularTarjeta('T-48219', '  Se perdió ')
    expect(supabase.rpc).toHaveBeenLastCalledWith('anular_tarjeta', { p_tarjeta: 'T-48219', p_motivo: 'Se perdió' })
    await anularTarjeta('T-48219', '   ')
    expect(supabase.rpc).toHaveBeenLastCalledWith('anular_tarjeta', { p_tarjeta: 'T-48219', p_motivo: null })
  })
})

describe('código T-', () => {
  it('se normaliza igual que en la base', () => {
    expect(normalizarCodigoTarjeta('t 4821 9')).toBe('T-48219')
    expect(normalizarCodigoTarjeta('T-4821O')).toBe('T-48210')
    expect(normalizarCodigoTarjeta('TL2345')).toBe('T-12345')
    expect(normalizarCodigoTarjeta('CB-48219')).toBeNull()
    expect(normalizarCodigoTarjeta('T-4821')).toBeNull()
    expect(normalizarCodigoTarjeta('48219')).toBeNull()
  })

  it('cuenta las tarjetas por estado', () => {
    expect(contarTarjetas([{ estado: 'SIN_ASIGNAR' }, { estado: 'SIN_ASIGNAR' }, { estado: 'ASIGNADA' }])).toEqual({
      SIN_ASIGNAR: 2,
      ASIGNADA: 1,
      PASE_RETIRADO: 0,
      YA_NO_SIRVE: 0,
      todas: 3,
    })
  })
})
