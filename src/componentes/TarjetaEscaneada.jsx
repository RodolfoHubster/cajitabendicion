import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuCircleCheck, LuPackageCheck } from 'react-icons/lu'
import AsignarTarjeta from './AsignarTarjeta'
import Boton from './Boton'
import { horaImpresa } from '../datos/tarjetas'

/**
 * En el escaner, una tarjeta impresa que todavia no es el pase de nadie
 * (seccion 66). Las asignadas no llegan aqui: el escaner las reconoce como
 * pase y entrega como siempre.
 *
 *   SIN_ASIGNAR  el administrador pone el nombre ahi mismo; despues puede
 *                entregarle su caja de hoy. A un voluntario se le dice que
 *                la asigne un administrador (la base tampoco lo deja).
 *   YA_NO_SIRVE  se cambio por otra o se anulo: no entrega.
 *
 * alEntregar(): vuelve a leer la tarjeta, que ya es un pase.
 */
export default function TarjetaEscaneada({ tarjeta, esAdmin, alEntregar }) {
  const { t } = useTranslation()
  const [asignada, setAsignada] = useState(null)
  const hora = horaImpresa(tarjeta.hora)
  const detalle = `${tarjeta.codigo} · ${t(`tarjetas.tipos.${tarjeta.tipo}`)}${hora ? ` · ${hora.hora} ${hora.ampm}` : ''}`

  if (asignada) {
    return (
      <div className="rounded-xl border-2 border-puede-pasar bg-puede-pasar/10 p-4 text-principal" role="status">
        <p className="flex items-center gap-2 text-2xl font-bold text-puede-pasar">
          <LuCircleCheck aria-hidden="true" className="h-7 w-7 shrink-0" />
          <span className="min-w-0">{t('tarjetas.escaner.asignada')}</span>
        </p>
        <p className="mt-1 text-xl font-bold">{asignada.nombre}</p>
        <p className="text-base text-principal/80">
          {asignada.codigo} · {asignada.codigo_corto}
        </p>
        {asignada.cambio_de && (
          <p className="mt-2 text-base">{t('tarjetas.escaner.viejaYaNo', { vieja: asignada.cambio_de })}</p>
        )}
        <Boton className="mt-3" onClick={alEntregar}>
          <LuPackageCheck aria-hidden="true" className="h-5 w-5" />
          <span className="min-w-0">{t('tarjetas.escaner.entregarHoy')}</span>
        </Boton>
      </div>
    )
  }

  if (tarjeta.estado === 'SIN_ASIGNAR') {
    return (
      <div className="rounded-xl border-2 border-accion bg-accion/15 p-4 text-principal" role="status">
        <p className="text-2xl font-bold">{t('tarjetas.escaner.sinAsignar')}</p>
        <p className="mt-1 text-base font-semibold">{detalle}</p>
        {esAdmin ? (
          <div className="mt-3 rounded-xl bg-superficie p-3">
            <AsignarTarjeta alAsignada={setAsignada} tarjeta={tarjeta.codigo} />
          </div>
        ) : (
          <p className="mt-2 text-base">{t('tarjetas.escaner.pideAdmin')}</p>
        )}
      </div>
    )
  }

  return (
    <div className="rounded-xl border-2 border-ya-recibio bg-ya-recibio/10 p-4 text-ya-recibio" role="alert">
      <p className="text-2xl font-bold">{t(`tarjetas.escaner.${tarjeta.estado}`, { defaultValue: t('tarjetas.escaner.YA_NO_SIRVE') })}</p>
      <p className="mt-1 text-base font-semibold text-principal">{detalle}</p>
      {tarjeta.nombre && (
        <p className="mt-1 text-base text-principal">
          {tarjeta.nombre} · {tarjeta.codigo_corto}
        </p>
      )}
      <p className="mt-2 text-base text-principal/80">{t(`tarjetas.escaner.${tarjeta.estado}Ayuda`, { defaultValue: '' })}</p>
    </div>
  )
}
