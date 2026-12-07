import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { LuBookmarkPlus, LuTriangleAlert } from 'react-icons/lu'
import Campo from './Campo'
import ResumenPlantilla from './ResumenPlantilla'
import { guardarPlantillaDia, listarPlantillasDia } from '../datos/diasEntrega'
import { codigoHastaAPie, codigoTurnoAPie } from '../datos/filaAPie'
import { datosDePlantilla, plantillaDeDia, plantillaValida } from '../datos/plantilla'

const BOTON =
  'inline-flex min-h-12 items-center justify-center gap-2 rounded-xl border border-principal/25 bg-superficie px-4 text-base font-semibold text-principal transition hover:border-principal disabled:cursor-not-allowed disabled:opacity-50'

const BOTON_FUERTE =
  'inline-flex min-h-12 items-center justify-center gap-2 rounded-xl bg-marca px-4 text-base font-semibold text-white transition hover:brightness-110 disabled:cursor-not-allowed disabled:opacity-50'

/**
 * "Guardar como plantilla", dentro de una fecha de Horarios (seccion 61, 4
 * de diciembre de 2026): sus horarios, sus lugares, cuando abre y la fila a
 * pie, con un nombre ("Lunes normal") y una descripcion, para crear otras
 * fechas igual con un toque. Con un nombre que ya existe, la reemplaza
 * (y lo avisa antes).
 *
 * bloques: los horarios de la fecha (null mientras se cargan).
 */
export default function GuardarPlantilla({ dia, bloques }) {
  const { t } = useTranslation()
  //  null cerrado; si no, lo que se va a guardar (o 'preparando').
  const [datos, setDatos] = useState(null)
  const [nombre, setNombre] = useState('')
  const [descripcion, setDescripcion] = useState('')
  const [existentes, setExistentes] = useState([])
  const [ocupado, setOcupado] = useState(false)
  const [error, setError] = useState(null)
  const [guardada, setGuardada] = useState(null)

  async function abrir() {
    setError(null)
    setGuardada(null)
    setDatos('preparando')
    //  El codigo del dia solo se lee: si se pide y hasta que hora.
    const [codigo, hasta] = dia.a_pie_bloque_id
      ? await Promise.all([
          codigoTurnoAPie(dia.fecha).catch(() => null),
          codigoHastaAPie(dia.fecha).catch(() => null),
        ])
      : [null, null]
    setDatos(datosDePlantilla(plantillaDeDia(dia, bloques ?? [], { codigo, hasta })))
    setExistentes(await listarPlantillasDia().catch(() => []))
  }

  const limpio = nombre.trim()
  const repetida = existentes.find((p) => p.nombre.trim().toLowerCase() === limpio.toLowerCase())

  async function guardar(evento) {
    evento.preventDefault()
    setError(null)
    if (limpio.length < 2 || limpio.length > 60) {
      setError('NOMBRE_INVALIDO')
      return
    }
    if (!plantillaValida(datos)) {
      setError('DATOS_INVALIDOS')
      return
    }
    setOcupado(true)
    try {
      await guardarPlantillaDia({ nombre: limpio, datos, descripcion })
      setGuardada(limpio)
      setDatos(null)
      setNombre('')
      setDescripcion('')
    } catch (e) {
      setError(e.message)
    } finally {
      setOcupado(false)
    }
  }

  if (datos === null) {
    return (
      <div>
        <button className={BOTON} disabled={bloques === null} onClick={abrir} type="button">
          <LuBookmarkPlus aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
          <span className="min-w-0">{t('diasAdmin.plantillas.guardarComo')}</span>
        </button>
        <p className="mt-1 text-base text-principal/70">{t('diasAdmin.plantillas.guardarAyuda')}</p>
        {guardada && (
          <p className="mt-1 text-base font-semibold text-puede-pasar" role="status">
            {t('diasAdmin.plantillas.guardada', { nombre: guardada })}
          </p>
        )}
      </div>
    )
  }

  if (datos === 'preparando') {
    return <p className="text-base text-principal/70">{t('diasAdmin.plantillas.preparando')}</p>
  }

  return (
    <form className="aparecer space-y-3 rounded-xl border-2 border-principal/20 p-4" noValidate onSubmit={guardar}>
      <p className="flex items-center gap-2 text-lg font-bold text-principal">
        <LuBookmarkPlus aria-hidden="true" className="h-5 w-5 shrink-0 text-accion" />
        <span className="min-w-0">{t('diasAdmin.plantillas.guardarComo')}</span>
      </p>
      <div className="rounded-xl bg-principal/5 p-3">
        <ResumenPlantilla datos={datos} />
      </div>
      <Campo
        autoComplete="off"
        etiqueta={t('diasAdmin.plantillas.nombre')}
        id={`plantilla-nombre-${dia.fecha}`}
        maxLength={60}
        onChange={(e) => setNombre(e.target.value)}
        placeholder={t('diasAdmin.plantillas.nombreEjemplo')}
        value={nombre}
      />
      <Campo
        autoComplete="off"
        etiqueta={t('diasAdmin.plantillas.descripcion')}
        id={`plantilla-descripcion-${dia.fecha}`}
        maxLength={300}
        onChange={(e) => setDescripcion(e.target.value)}
        placeholder={t('diasAdmin.plantillas.descripcionEjemplo')}
        value={descripcion}
      />
      {repetida && (
        <p className="flex items-start gap-2 rounded-xl bg-accion/15 p-3 text-base text-principal" role="status">
          <LuTriangleAlert aria-hidden="true" className="mt-0.5 h-5 w-5 shrink-0 text-accion" />
          <span className="min-w-0">{t('diasAdmin.plantillas.yaExiste', { nombre: repetida.nombre })}</span>
        </p>
      )}
      {error && (
        <p className="rounded-xl bg-ya-recibio/10 p-3 text-base text-ya-recibio" role="alert">
          {t(`diasAdmin.errores.${error}`, { defaultValue: t('diasAdmin.errores.ERROR_DESCONOCIDO') })}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button className={BOTON_FUERTE} disabled={ocupado} type="submit">
          {ocupado
            ? t('diasAdmin.plantillas.guardando')
            : repetida
              ? t('diasAdmin.plantillas.reemplazar')
              : t('diasAdmin.plantillas.guardar')}
        </button>
        <button className={BOTON} disabled={ocupado} onClick={() => setDatos(null)} type="button">
          {t('diasAdmin.cancelar')}
        </button>
      </div>
    </form>
  )
}
