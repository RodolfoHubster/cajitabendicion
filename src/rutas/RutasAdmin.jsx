import { Navigate, Route } from 'react-router-dom'
import Avisos from '../paginas/admin/Avisos'
import CitasDeHoy from '../paginas/admin/CitasDeHoy'
import CodigosQr from '../paginas/admin/CodigosQr'
import ConstanciaHoras from '../paginas/admin/ConstanciaHoras'
import Equipo from '../paginas/admin/Equipo'
import HorariosAdmin from '../paginas/admin/Horarios'
import ImprimirCredenciales from '../paginas/admin/ImprimirCredenciales'
import Login from '../paginas/admin/Login'
import Pases from '../paginas/admin/Pases'
import Permisos from '../paginas/admin/Permisos'
import Personas from '../paginas/admin/Personas'

import Reportes from '../paginas/admin/Reportes'
import Tarjetas from '../paginas/admin/Tarjetas'
import Voluntarios from '../paginas/admin/Voluntarios'
import Escanear from '../paginas/escaneo/Escanear'
import DisenoAdmin from './DisenoAdmin'
import RutaProtegida from './RutaProtegida'
import SoloRol from './SoloRol'

export default function RutasAdmin() {
  return (
    <>
      <Route element={<Login />} path="/admin/login" />

      {/* RutaProtegida exige sesion y averigua el rol. */}
      <Route element={<RutaProtegida />}>
        {/* DisenoAdmin pone la barra de navegacion alrededor de todo. */}
        <Route element={<DisenoAdmin />}>
          {/* Cada pantalla pide su palomita. Las mismas que revisa la base
              de datos, para que nadie vea un menu que luego le falla. */}
          <Route element={<SoloRol permiso="ver_citas_del_dia" />}>
            <Route element={<CitasDeHoy />} path="/admin" />
            <Route element={<CitasDeHoy />} path="/admin/citas-hoy" />
          </Route>

          {/* Seccion 61: tambien quien solo da pases preferentes. */}
          <Route element={<SoloRol permiso={['dar_pases', 'dar_pase_preferente']} />}>
            <Route element={<Pases />} path="/admin/pases" />
          </Route>

          {/* Seccion 61: "Registrar persona" ahora es "Agregar persona", aqui. */}
          <Route element={<SoloRol permiso={['ver_personas', 'registrar_personas']} />}>
            <Route element={<Personas />} path="/admin/personas" />
            <Route element={<Navigate replace to="/admin/personas?agregar=cita" />} path="/admin/registrar" />
          </Route>

          <Route element={<SoloRol permiso="ver_reportes" />}>
            <Route element={<Reportes />} path="/admin/reportes" />
          </Route>

          <Route element={<SoloRol permiso="editar_textos" />}>
            <Route element={<Avisos />} path="/admin/avisos" />
          </Route>

          {/* Estas tres no se abren con ninguna palomita: en Equipo se dan
              los roles, en Horarios se mueve el cupo de toda la comunidad,
              y en Permisos se reparte todo lo demas. */}
          <Route element={<SoloRol roles={['admin']} />}>
            <Route element={<HorariosAdmin />} path="/admin/horarios" />
            <Route element={<Equipo />} path="/admin/equipo" />
            <Route element={<Permisos />} path="/admin/permisos" />
            <Route element={<CodigosQr />} path="/admin/qr" />
            {/* Seccion 66: imprimir y asignar tarjetas, solo administradores. */}
            <Route element={<Tarjetas />} path="/admin/tarjetas" />
            <Route element={<ConstanciaHoras />} path="/admin/voluntarios/constancia/:id" />
          </Route>

          {/* El administrador, y quien "atiende voluntarios" (seccion 49). */}
          <Route element={<SoloRol permiso="atender_voluntarios" />}>
            <Route element={<Voluntarios />} path="/admin/voluntarios" />
            <Route element={<ImprimirCredenciales />} path="/admin/voluntarios/imprimir" />
          </Route>

          <Route element={<SoloRol roles={['admin', 'voluntario']} />}>
            <Route element={<Escanear />} path="/escanear" />
          </Route>
        </Route>
      </Route>
    </>
  )
}
