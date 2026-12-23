# Liven't: Especificacion del Proyecto

**Nombre de la app:** Liven't
**Nombre de repositorio recomendado:** `livent` (evitar apostrofos en rutas y URLs)
**Visibilidad del repositorio:** Publico (aprovecha runners `macos` gratuitos en GitHub Actions sin depender de la cuota de repositorios privados)

## 1. Contexto y Problema
- En pruebas propias con apps tipo **Cleanup**, se observo perdida de metadatos (fecha original y ubicacion GPS) al recomprimir videos. Si ya ocurrio, recuperar los originales desde **Eliminado recientemente** (30 dias) en la app Fotos antes de borrar las copias sin metadatos.
- **Objetivo principal:** Herramienta gratuita (0 EUR), de uso personal y ejecutada directamente en el iPhone sin depender de un Mac ni de pagar la cuenta de Apple Developer (99 EUR/ano).
- **Dispositivo de referencia (MVP):** iPhone 13 (iOS 27.3). Fijar `IPHONEOS_DEPLOYMENT_TARGET` en `project.yml` compatible con el SDK de Xcode del runner `macos` en GitHub Actions.

## 2. Objetivos Funcionales (MVP: solo Live Photos)

> **Alcance del MVP:** La primera version se centra **exclusivamente en quitar el componente Live de las Live Photos** (sin recomprimir imagenes ni videos). La compresion de videos queda pospuesta a una **Fase 2**.

1. **Extraccion de Live Photos y edicion aplanada:**
   - Detectar Live Photos y extraer solo la imagen estatica sin recomprimir (descartando el `.mov`).
   - Mediciones orientativas en 3 muestras con Metapho (iPhone 13): fotos normales ~1,6 MB frente a Live Photos con `.MOV` de 2,5 a 5,6 MB (ahorro observado del 60% al 77%).
   - Si la foto tiene ediciones aplicadas en Fotos (recorte, filtro), priorizar `fullSizePhoto`. Se acepta explicitamente que **la edicion visual queda aplanada/horneada** en el nuevo archivo (se conserva el aspecto editado, pero se pierde el boton *Revertir* dentro de Fotos).
   - **Regla iCloud (guardarraíl):** Aunque actualmente no se usa Fotos en iCloud, si un recurso no esta disponible localmente en el iPhone se omite del lote en el MVP (sin logica de descarga, timeouts ni reintentos).
2. **Interfaz minima (una sola vista):**
   - Listado de Live Photos con ahorro estimado, opcion de exclusion por foto (persistida en `UserDefaults` o en memoria segun conveniencia de la primera build) y accion de limpieza.
   - Sin pantalla de ajustes vacia en el MVP (los ajustes de resolucion y calidad HEVC pertenecen a Fase 2).
3. **Flujo transaccional, integridad y borrado seguro:**
   - Comprobar espacio libre minimo disponible antes de iniciar un lote.
   - Validar que el archivo extraido es decodificable/integro (por ejemplo con `CGImageSource`, verificando dimensiones) y que pesa menos que el original antes de aceptarlo.
   - Registrar los pares `(original, copia)` creados, filtrar albumes editables con `canPerform(.addContent)` y ejecutar una **unica llamada a `deleteAssets`** al final del lote (evita un dialogo de confirmacion del sistema por cada foto).
   - Avisar en la UI de que `deleteAssets` mueve los originales a **Eliminado recientemente** (30 dias), por lo que el espacio ocupado en el iPhone **aumenta temporalmente** hasta vaciar esa carpeta o cumplirse los 30 dias.
   - El borrado es reversible durante 30 dias en el propio iPhone; si se usa Fotos en iCloud, tras 30 dias tambien se elimina de la nube.
4. **Limites conocidos del MVP:**
   - No contempla permiso `limited` de `PhotoKit` mas alla de operar sobre los activos concedidos.
   - No recupera metadatos perdidos previamente por Cleanup.
   - No conserva pies de foto ni ediciones revertibles.

## 3. Alternativas Evaluadas y Decision de Stack

| Opcion | Estado | Motivo |
| :--- | :--- | :--- |
| **PWA (Progressive Web App)** | Descartada | Sin acceso real a `PhotoKit`, no puede reemplazar ni borrar originales y `ffmpeg.wasm` no es viable en Safari iOS. |
| **Script en Python + FFmpeg (PC/NAS)** | Alternativa externa | Util para procesar videos en el PC, pero obliga a sacar archivos del iPhone. |
| **Atajos de iOS (Shortcuts)** | Descartada para el MVP | No ofrece control fiable sobre lotes grandes de Live Photos, exclusiones selectivas ni restauracion verificable de albumes y favoritos. |
| **Expo (React Native) + EAS Build** | Descartada | Evita mantener doble cadena de herramientas y librerias nativas de terceros menos fiables para metadatos y `PhotoKit`. |
| **SwiftUI nativo + GitHub Actions** | **Elegida** | Control total sobre `PhotoKit` (`PHAssetResourceManager` y `PHAssetChangeRequest`), compilacion gratuita en repositorio publico y 0 EUR para uso personal. |

## 4. Arquitectura Tecnica en iOS (SwiftUI / PhotoKit)

1. **Lectura y estimacion de tamano (`PhotoKit`):**
   - Consultar `PHAsset` filtrado a Live Photos.
   - Para ordenar o estimar ahorro antes de extraer, usar `fileSize` via KVC con fallback seguro (aceptable en uso personal) o calcular el ahorro real tras escribir el archivo temporal.
2. **Procesado de Live Photos (`PHAssetResourceManager`):**
   - Escribir directamente a archivo temporal (en streaming, evitando cargar imagenes completas en memoria) usando `fullSizePhoto` si hay edicion aplicada o el recurso de foto original en caso contrario.
   - Restaurar siempre `UIApplication.shared.isIdleTimerDisabled = false` mediante `defer` al terminar, cancelar o pausar el lote.
   - Si un activo no presenta el par estandar foto + `.mov`, omitirlo de forma defensiva.
3. **Guardado y restauracion de atributos (`PHPhotoLibrary` / `PHAssetChangeRequest`):**
   - Confiar en los metadatos embebidos del recurso extraido y asignar explicitamente en el nuevo `PHAsset`:
     - `request.creationDate = original.creationDate`
     - `request.location = original.location`
     - `request.isFavorite = original.isFavorite`
   - Anadir el nuevo `PHAsset` unicamente a albumes de usuario donde `collection.canPerform(.addContent)` sea verdadero.

## 5. Compilacion e Instalacion Gratis desde Windows

1. **Compilacion en la nube (GitHub Actions):**
   - Repositorio publico con `project.yml` (XcodeGen) y workflow en `.github/workflows/build.yml` ejecutado en un runner `macos`.
   - Compila el proyecto con `xcodebuild` sin firma y genera el `.ipa` como artefacto descargable.
   - Higiene de repo publico: no subir credenciales, datos personales ni volcados sensibles en logs o artefactos.
2. **Firma e instalacion local (Windows):**
   - Usar **IPAForge + SideStore** (gratuitos y de codigo abierto) con un Apple ID gratuito.
   - Limites del Apple ID gratuito: maximo 3 apps instaladas y caducidad de certificado cada 7 dias.
   - Prerrequisitos de renovacion automatica en SideStore/IPAForge: archivo de emparejamiento generado en Windows, VPN local en el iPhone y conexion a red para renovar antes de los 7 dias (plan B: reinstalacion manual desde Windows si alguna actualizacion de iOS rompe la renovacion).
   - Sin Mac ni Xcode local, los fallos de compilacion se depuran revisando los logs de GitHub Actions.

## 6. Impacto Esperado en la Galeria de iOS
Al crear un archivo nuevo y eliminar el original, iOS genera un nuevo identificador interno (`localIdentifier`):

### Lo que SI se conserva
- **Mapa y ubicacion:** Mismo punto si se conservan coordenadas GPS en el archivo y en `request.location`.
- **Fecha y orden cronologico:** Mismo dia y hora al copiar `creationDate`.
- **Favoritos y albumes editables:** Se mantienen al copiar `isFavorite` y reanadir el asset donde `canPerform(.addContent)` sea verdadero.

### Lo que cambia
- **Ediciones aplicadas:** Se ven igual visualmente, pero quedan aplanadas (sin opcion de revertir).
- **Recuerdos ya creados:** Apuntan al `localIdentifier` antiguo; al sustituir archivos, iOS puede quitar clips o rehacer el recuerdo al reindexar (portada, orden o musica).
- **Widget de Fotos:** Tarda 1 o 2 noches (cargando y bloqueado) en reindexar y volver a mostrar las fotos sustituidas.
- **Movimiento de Live Photos:** Los recuerdos mostraran esas fotos fijas en lugar de clips en movimiento.

## 7. Protocolo de Pruebas y Validacion
1. Probar primero con **2 o 3 Live Photos sueltas** (con ubicacion, fecha antigua, alguna editada y alguna en favoritos o album).
2. Revisar en la app **Fotos** (icono **i**) que fecha, hora, mapa, calidad, edicion visual aplanada, albumes y estado de favorito coinciden, y que ya no es Live Photo.
3. Antes de procesar lotes grandes, probar con un solo dia o recuerdo, dejar el iPhone cargando una noche y comprobar como reindexa Fotos.

## 8. Seguridad y Privacidad (desde el minuto 1)
La app es 100% local y sin backend, asi que el riesgo real esta en **OWASP Mobile** (sandbox y datos del usuario) y en la **cadena de suministro** (repo publico, CI y sideloading):
- **Cero red y cero dependencias externas:** solo `SwiftUI`, `PhotoKit` e `ImageIO` (sin HTTP, analiticas ni paquetes de terceros).
- **Permisos minimos:** solicitar unicamente acceso a **Fotos** (`NSPhotoLibraryUsageDescription`).
- **Archivos temporales seguros:** escribir en `tmp/` con nombres `UUID()` (evita *path traversal*), validar la imagen con `CGImageSource` antes de sustituir y borrar siempre el temporal con `defer`.
- **Cero logs sensibles:** no registrar coordenadas GPS, fechas, nombres de albumes ni metadatos de fotos en `print`/`os_log`.
- **Higiene en GitHub Actions (repo publico):** `permissions: contents: read`, fijar actions por SHA de commit, no incluir Apple ID/tokens/UDID y bloquear en `.gitignore` cualquier `*.ipa`, `*.xcarchive`, `*.p12`, `*.mobileprovision` y `*.mobiledevicepairing`.
- **Descargas verificadas en Windows:** usar unicamente releases oficiales de `IPAForge/ipaforge` y `SideStore` (con firma Sigstore cuando aplique).

## 9. Fase 2 (Pospuesto)
- Compresion de video HEVC (`AVFoundation`, `AVAssetExportSession` o `AVAssetReader`/`AVAssetWriter`) con soporte HDR/Dolby Vision (`dvcC`/`dvvC`, `BT_2020`, `ITU_R_2100_HLG`, `preferredTransform`) y etiqueta `HDR` en la UI.
- Eventual revision de marca, subtitulo y cumplimiento para App Store si en el futuro se decide publicar con cuenta Apple Developer (99 EUR/ano).