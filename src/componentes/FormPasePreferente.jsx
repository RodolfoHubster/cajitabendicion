import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { FaWheelchair } from 'react-icons/fa6'
import AvisoMismoNombre from './AvisoMismoNombre'
import Boton from './Boton'
import Campo from './Campo'
import { crearPasePreferente, pasesConMismoNombre } from '../datos/pases'
import { separarContacto, telefonoBonito } from '../datos/voluntarios'

//  Para saber si el aviso de "mismo nombre" ya se vio con este nombre.
const claveNombre = (texto) => String(texto ?? '').trim().replace(/\s+/g, ' ').toLowerCase()

/**
 * El pase preferente (seccion 50): tercera edad o movilidad reducida. Solo
 * su nombre, un telefono opcional y una nota para reconocerla.
 *
 * Seccion 61 (4 de diciembre de 2026): sale en Pases y en "Agregar persona"
 * de Personas, y antes de darlo avisa si ya hay un pase con ese nombre. El
 * aviso no detiene: el segundo toque da el pase.
 *
 * alTerminar(pase) con { codigo_corto, token }; alCancelar().
 */
export default function FormPasePreferente({ alTerminar, alCancelar }) {
  const { t } = useTranslation()
  const [datos, setDatos] = useState({ nombre: '', telefono: '', nota: '' })
  const [intento, setIntento] = useState(false)
  const [ocupado, setOcupado] = useState(false)
  const [error, setError] = useState(null)
  //  { clave, pases }: lo que se encontro con ese nombre.
  const [mismoNombre, setMismoNombre] = useState(null)

  //  El telefono es opcional, pero si se escribe tiene que estar completo.
  const telefono = separarContacto(datos.telefono)
  const telefonoMal = Boolean(datos.telefono.trim()) && (!telefono.telefono || Boolean(telefono.correo))
  const nombreMal = datos.nombre.trim().length < 2
  const avisado = mismoNombre?.clave === claveNombre(datos.nombre) ? mismoNombre.pases : null

  async function enviar(evento) {
    evento.preventDefault()
    setIntento(true)
    setError(null)
    if (nombreMal || telefonoMal) return

    setOcupado(true)
    try {
      if (!avisado) {
        //  Si no se pudo preguntar (sin senal, base sin actualizar), se da y ya.
        const iguales = await pasesConMismoNombre({ nombre: datos.nombre }).catch(() => [])
        if (iguales.length > 0) {
          setMismoNombre({ clave: claveNombre(datos.nombre), pases: iguales })
          return
        }
      }

      const pase = await crearPasePreferente(datos.nombre, { telefono: telefono.telefono, nota: datos.nota })
      setDatos({ nombre: '', telefono: '', nota: '' })
      setIntento(false)
      setMismoNombre(null)
      alTerminar?.(pase)
    } catch (e) {
      setError(e.message)
    } finally {
      setOcupado(false)
    }
  }

  return (
    <form className="aparecer space-y-3" noValidate onSubmit={enviar}>
      <div className="grid gap-3 sm:grid-cols-2">
        <Campo
          autoComplete="off"
          error={intento && nombreMal ? t('pases.preferente.faltaNombre') : undefined}
          etiqueta={t('pases.preferente.nombre')}
          id="preferente-nombre"
          maxLength={80}
          onChange={(e) => setDatos({ ...datos, nombre: e.target.value })}
          value={datos.nombre}
        />
        <Campo
          autoComplete="off"
          error={telefonoMal ? t('pases.preferente.telefonoMal') : undefined}
          etiqueta={t('pases.preferente.telefono')}
          id="preferente-telefono"
          inputMode="tel"
          onChange={(e) => setDatos({ ...datos, telefono: e.target.value })}
          placeholder="619 555 0101"
          value={datos.telefono}
        />
      </div>
      {telefono.telefono && !telefonoMal && (
        <p className="text-base font-semibold text-puede-pasar">
          {t('voluntarios.contacto.whatsapp', { telefono: telefonoBonito(telefono.telefono) })}
        </p>
      )}
      <Campo
        autoComplete="off"
        etiqueta={t('pases.preferente.nota')}
        id="preferente-nota"
        maxLength={200}
        onChange={(e) => setDatos({ ...datos, nota: e.target.value })}
        placeholder={t('pases.preferente.notaEjemplo')}
        value={datos.nota}
      />

      <AvisoMismoNombre pases={avisado} />

      {error && (
        <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
          {t(`citas.errores.${error}`, { defaultValue: t('citas.errores.ERROR_DESCONOCIDO') })}
        </p>
      )}

      <div className="flex flex-wrap gap-2">
        <Boton className="sm:w-auto sm:px-6" disabled={ocupado} type="submit">
          <FaWheelchair aria-hidden="true" className="h-5 w-5" />
          <span className="min-w-0">
            {ocupado
              ? t('pases.guardando')
              : avisado
                ? t('pases.mismoNombre.darIgual')
                : t('pases.preferente.boton')}
          </span>
        </Boton>
        {alCancelar && (
          <Boton className="sm:w-auto sm:px-6" onClick={alCancelar} type="button" variant="secondary">
            {t('pases.no')}
          </Boton>
        )}
      </div>
    </form>
  )
}
