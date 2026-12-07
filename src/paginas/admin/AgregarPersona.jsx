import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { FaWheelchair } from 'react-icons/fa6'
import { LuCalendarPlus, LuStar, LuUserPlus, LuX } from 'react-icons/lu'
import { useOutletContext } from 'react-router-dom'
import FormPasePreferente from '../../componentes/FormPasePreferente'
import Tarjeta from '../../componentes/Tarjeta'
import { opcionesParaAgregar } from '../../datos/personas'
import RegistrarPersona from './RegistrarPersona'

const ICONOS = { cita: LuCalendarPlus, pase: LuStar, preferente: FaWheelchair }

/**
 * "Agregar persona", en Personas (seccion 61, 4 de diciembre de 2026). Antes
 * era "Registrar persona" en el menu, y el pase se daba aparte en Pases;
 * ahora todo sale de aqui, y cada quien ve lo que su palomita le deja:
 *
 *  - Cita para un dia: los datos y un horario (registrar personas).
 *  - Pase permanente: los mismos datos, sin fecha (y dar pases). VIP si es
 *    el administrador.
 *  - Pase preferente: solo nombre y nota (dar pases o solo preferentes).
 *
 * inicial: la opcion con la que abre. alRegistrar(): se hizo una cita.
 * alDarPase({ codigo, token, vip, preferente }). alCerrar().
 */
export default function AgregarPersona({ inicial = null, alRegistrar, alDarPase, alCerrar }) {
  const { t } = useTranslation()
  const { rol, permisos = [] } = useOutletContext() ?? {}
  const opciones = opcionesParaAgregar(rol, permisos)
  const [tipo, setTipo] = useState(() =>
    opciones.includes(inicial) ? inicial : opciones.length === 1 ? opciones[0] : null,
  )

  return (
    <div className="aparecer space-y-4">
      <Tarjeta>
        <div className="flex items-start justify-between gap-2">
          <h2 className="flex items-center gap-2 text-xl font-bold text-principal">
            <LuUserPlus aria-hidden="true" className="h-6 w-6 shrink-0 text-accion" />
            <span className="min-w-0">{t('personas.agregar.titulo')}</span>
          </h2>
          {alCerrar && (
            <button
              aria-label={t('personas.agregar.cerrar')}
              className="inline-flex min-h-12 min-w-12 shrink-0 items-center justify-center rounded-xl text-principal transition hover:bg-principal/10"
              onClick={alCerrar}
              type="button"
            >
              <LuX aria-hidden="true" className="h-6 w-6" />
            </button>
          )}
        </div>
        <p className="mb-3 text-base text-principal/70">{t('personas.agregar.pregunta')}</p>

        <div className={`grid gap-2 ${opciones.length > 2 ? 'sm:grid-cols-3' : 'sm:grid-cols-2'}`} role="group">
          {opciones.map((clave) => {
            const Icono = ICONOS[clave]
            const elegida = tipo === clave
            return (
              <button
                aria-pressed={elegida}
                className={`flex min-h-16 flex-col items-start gap-1 rounded-xl border-2 p-3 text-left transition ${
                  elegida ? 'border-marca bg-principal/5' : 'border-principal/20 bg-superficie hover:border-principal'
                }`}
                key={clave}
                onClick={() => setTipo(clave)}
                type="button"
              >
                <span className="flex items-center gap-2 text-base font-bold text-principal">
                  <Icono aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
                  <span className="min-w-0">{t(`personas.agregar.${clave}.titulo`)}</span>
                </span>
                <span className="text-chica text-principal/70">{t(`personas.agregar.${clave}.ayuda`)}</span>
              </button>
            )
          })}
        </div>
      </Tarjeta>

      {tipo === 'cita' && <RegistrarPersona alTerminar={alRegistrar} />}

      {tipo === 'pase' && (
        <Tarjeta className="max-w-3xl">
          <h2 className="mb-3 flex items-center gap-2 text-xl font-bold text-principal">
            <LuStar aria-hidden="true" className="h-6 w-6 shrink-0 text-accion" />
            <span className="min-w-0">{t('personas.agregar.pase.titulo')}</span>
          </h2>
          <RegistrarPersona alTerminar={alDarPase} modo="pase" />
        </Tarjeta>
      )}

      {tipo === 'preferente' && (
        <Tarjeta className="max-w-3xl">
          <h2 className="mb-1 flex items-center gap-2 text-xl font-bold text-principal">
            <FaWheelchair aria-hidden="true" className="h-6 w-6 shrink-0" />
            <span className="min-w-0">{t('pases.preferente.titulo')}</span>
          </h2>
          <p className="mb-3 text-base text-principal/80">{t('pases.preferente.ayuda')}</p>
          <FormPasePreferente
            alCancelar={() => setTipo(null)}
            alTerminar={(pase) =>
              alDarPase?.({ codigo: pase.codigo_corto, token: pase.token, vip: false, preferente: true })
            }
          />
        </Tarjeta>
      )}
    </div>
  )
}
