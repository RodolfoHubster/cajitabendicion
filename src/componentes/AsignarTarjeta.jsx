import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuIdCard } from 'react-icons/lu'
import Boton from './Boton'
import Campo from './Campo'
import CampoTelefono from './CampoTelefono'
import { asignarTarjeta } from '../datos/tarjetas'
import { normalizarTelefono } from '../datos/telefono'

/**
 * Asignar una tarjeta en blanco (seccion 66). Solo administradores: la base
 * lo revisa (asignar_tarjeta), esto solo es la pantalla.
 *
 * Dos caminos:
 *   nueva       solo el nombre; el telefono es opcional
 *   registrada  su codigo CB, o el T- de la tarjeta que ya traia: la
 *               anterior deja de servir (cambiar de tarjeta)
 *
 * tarjeta: el token o el codigo T-. alAsignada(resultado) al terminar.
 */
export default function AsignarTarjeta({ tarjeta, alAsignada }) {
  const { t } = useTranslation()
  const [modo, setModo] = useState('nueva')
  const [nombre, setNombre] = useState('')
  const [pais, setPais] = useState('US')
  const [telefono, setTelefono] = useState('')
  const [codigoPersona, setCodigoPersona] = useState('')
  const [error, setError] = useState(null)
  const [ocupado, setOcupado] = useState(false)

  async function guardar(evento) {
    evento.preventDefault()
    setError(null)

    let e164 = null
    if (modo === 'nueva') {
      if (nombre.trim().length < 2) return setError('NOMBRE_INVALIDO')
      if (telefono.trim()) {
        const revisado = normalizarTelefono(pais, telefono)
        if (!revisado.valido) return setError('TELEFONO_INVALIDO')
        e164 = revisado.e164
      }
    } else if (!codigoPersona.trim()) {
      return setError('PERSONA_NO_EXISTE')
    }

    setOcupado(true)
    try {
      const resultado = await asignarTarjeta(
        tarjeta,
        modo === 'nueva' ? { nombre, telefono: e164 } : { codigoPersona },
      )
      alAsignada?.(resultado)
    } catch (e) {
      setError(e.message)
    } finally {
      setOcupado(false)
    }
  }

  return (
    <form className="space-y-3" onSubmit={guardar}>
      <fieldset>
        <legend className="text-base font-bold text-principal">{t('tarjetas.asignar.quien')}</legend>
        <div className="mt-2 grid grid-cols-[repeat(auto-fit,minmax(9rem,1fr))] gap-2">
          {['nueva', 'registrada'].map((m) => (
            <label
              className={`flex min-h-14 cursor-pointer items-center gap-2 rounded-xl border-2 px-3 text-base font-semibold ${
                modo === m ? 'border-principal bg-principal/5' : 'border-principal/20'
              }`}
              key={m}
            >
              <input checked={modo === m} className="h-5 w-5" name="modo-tarjeta" onChange={() => setModo(m)} type="radio" />
              <span className="min-w-0">{t(`tarjetas.asignar.${m}`)}</span>
            </label>
          ))}
        </div>
      </fieldset>

      {modo === 'nueva' ? (
        <>
          <Campo
            autoComplete="off"
            etiqueta={t('tarjetas.asignar.nombre')}
            id="tarjeta-nombre"
            maxLength={80}
            onChange={(e) => setNombre(e.target.value)}
            value={nombre}
          />
          <CampoTelefono
            alCambiarPais={setPais}
            alCambiarValor={setTelefono}
            etiqueta={t('tarjetas.asignar.telefono')}
            id="tarjeta-telefono"
            pais={pais}
            valor={telefono}
          />
          <p className="text-base text-principal/70">{t('tarjetas.asignar.sinNombreImpreso')}</p>
        </>
      ) : (
        <>
          <Campo
            autoCapitalize="characters"
            autoComplete="off"
            etiqueta={t('tarjetas.asignar.codigoPersona')}
            id="tarjeta-codigo-persona"
            onChange={(e) => setCodigoPersona(e.target.value)}
            placeholder="CB-48213 · T-48219"
            value={codigoPersona}
          />
          <p className="text-base text-principal/70">{t('tarjetas.asignar.cambiarAyuda')}</p>
        </>
      )}

      {error && (
        <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
          {t(`tarjetas.errores.${error}`, { defaultValue: t('tarjetas.errores.ERROR_DESCONOCIDO') })}
        </p>
      )}

      <Boton disabled={ocupado} type="submit">
        <LuIdCard aria-hidden="true" className="h-5 w-5" />
        <span className="min-w-0">{ocupado ? t('tarjetas.asignar.guardando') : t('tarjetas.asignar.boton')}</span>
      </Boton>
    </form>
  )
}
