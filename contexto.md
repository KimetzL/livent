# Liven't: Especificación del Proyecto

**Nombre de la app:** Liven't
**Subtítulo sugerido (si se publica en App Store):** Liven't: Photo & Video Shrink
**Nombre de repositorio recomendado:** `livent` (evitar apóstrofos en rutas y URLs)

## 1. Contexto y Problema
- Las apps comerciales tipo **Cleanup** prometen ahorrar espacio comprimiendo vídeos, pero se ha confirmado en pruebas reales que **borran los metadatos** (fecha original y ubicación GPS), lo que desordena la galería y rompe el mapa.
- Si ya se comprimió algún archivo con Cleanup, se debe recuperar el original desde **Eliminado recientemente** en la app Fotos (donde permanece 30 días) y borrar la copia sin metadatos.
- **Objetivo principal:** Disponer de una herramienta gratuita (0 €), de uso personal y ejecutada directamente en el iPhone sin depender de un Mac ni de pagar la cuenta de Apple Developer (99 €/año).
- **Dispositivo de referencia (MVP):** iPhone 13 (iOS 27.3). Primero se valida ahí y, si más adelante hace falta, se adapta a otros modelos/versiones de iOS.

## 2. Objetivos Funcionales

> **Alcance del MVP:** La primera versión se centra **exclusivamente en quitar el componente Live de las Live Photos** (sin recomprimir imágenes ni vídeos). La compresión de vídeos queda documentada para una **Fase 2** posterior.

Ahorrar espacio en el almacenamiento del iPhone manteniendo el orden cronológico y los metadatos:

1. **Fotos con Live Photo (MVP — Fase 1):**
   - Detectar fotos con componente Live (el vídeo `.mov` de 2 a 3 segundos suele añadir entre 2,5 y 5,6 MB por foto).
   - *Mediciones reales con Metapho (iPhone 13):* Fotos normales ~`1,6 MB`. Live Photos: `1,7 MB` + `5,6 MB` `.MOV` (**~77 % ahorro**), `2,5 MB` + `4,6 MB` `.MOV` (**~65 % ahorro**), `1,7 MB` + `2,5 MB` `.MOV` (**~60 % ahorro**). Esto confirma que solo quitar el `.MOV` ya aporta un ahorro enorme sin recomprimir la imagen.
   - Extraer **solo la imagen estática** sin recomprimirla (conservando los píxeles y metadatos originales intactos) si al quitar el Live se ahorra espacio.
   - Si la foto tiene ediciones aplicadas en Fotos (recorte, filtro), priorizar el recurso editado (`fullSizePhoto`) para no perderlas.
   - *Nota de respaldo (importante con iCloud):* Al borrar con `deleteAssets`, el archivo pasa a **Eliminado recientemente** durante 30 días. Si se usa **Fotos en iCloud**, ese borrado también se replica en la nube y eliminará el Live original pasados los 30 días (por tanto, para recuperar un Live en el futuro se requiere una copia de seguridad externa a iCloud).
2. **Interfaz mínima:**
   - **MVP:** Listado de Live Photos, ahorro estimado y opción de exclusión + pantalla/sección básica de ajustes.
   - **Fase 2 (futuro):** Pestaña de vídeos pesados (ordenados por tamaño, con opción de exclusión y etiqueta `HDR`) y ajustes de resolución/calidad HEVC.
3. **Borrado seguro y comprobación de ahorro:**
   - Antes de sustituir cualquier archivo, comprobar que la versión resultante es realmente más pequeña (si no ahorra espacio o sale más grande, se descarta automáticamente y se deja el original intacto).
   - Nunca borrar de forma irreversible. Usar `deleteAssets` de `PhotoKit`, que mueve el archivo original a **Eliminado recientemente** durante 30 días (por lo que no hace falta un modo de "copia sin borrar" en la app).
4. **Vídeos (Pospuesto a Fase 2):**
   - Listar los vídeos ordenados por tamaño para priorizar los más pesados.
   - Recomprimir usando **HEVC (H.265)** (en 1080p o 4K con menor bitrate) mediante aceleración por hardware del propio iPhone.
   - Preservar explícitamente fecha/hora original (`creationDate`), ubicación GPS (`location`) y metadatos internos.
   - Tener en cuenta vídeos **HDR / Dolby Vision** y la rotación (`preferredTransform`) antes de activar la compresión en la app (ver detalles en la sección 5).

## 3. Alternativas Evaluadas y Descartadas

| Opción | Motivo de descarte o uso |
| :--- | :--- |
| **PWA (Progressive Web App)** | Descartada por limitaciones de iOS/Safari: no tiene acceso real al carrete (`PhotoKit`), no puede reemplazar ni borrar originales, `ffmpeg.wasm` es lento, calienta el móvil, consume demasiada RAM (Safari cierra la pestaña con vídeos 4K largos) y conservar etiquetas propietarias de Apple (`com.apple.quicktime.location.ISO6709`) y EXIF es muy frágil. |
| **Script en Python + FFmpeg (PC/NAS)** | Alternativa válida y rápida (`-map_metadata 0` y copia de tags QuickTime), sin límites de memoria, pero obliga a mover archivos fuera del iPhone. |
| **Atajos de iOS (Shortcuts)** | Útil para quitar Live Photos o redimensionar imágenes sin instalar nada, pero ofrece menos control sobre códec y bitrate en vídeo. |

## 4. Comparativa de Stack para App iOS (sin Mac, 0 €)

| Criterio | SwiftUI Nativo + GitHub Actions | Expo (React Native) + EAS Build |
| :--- | :--- | :--- |
| **Facilidad de desarrollo** | Media (Swift puro, sin vista previa visual hasta compilar). | Alta (TypeScript/JS, prototipado rápido de UI con Expo Go). |
| **Control de metadatos y Live Photos** | **Total** (acceso directo a `PhotoKit`, `AVFoundation` e `ImageIO`). | Media (requiere librerías de terceros como `react-native-compressor` o módulos nativos propios en Swift con Expo Modules API). |
| **Límite de compilaciones gratis** | GitHub Actions: 2.000 min/mes (macOS multiplica x10, unos **200 min reales/mes**, aprox. 15 a 20 builds). | EAS Build: **15 builds iOS/mes** en plan gratuito. |
| **Límite de Expo Go** | No aplica. | En cuanto se añaden librerías nativas fuera del estándar de Expo, **Expo Go deja de servir** y hay que compilar un Development Build en la nube. |
| **Publicación en App Store / TestFlight** | Requiere 99 €/año. | Posible con EAS Build + EAS Submit, pero requiere igualmente 99 €/año. |
| **Coste para uso personal** | **0 €** (con SideStore/IPAForge). | **0 €** (con SideStore/IPAForge). |

**Decisión / Estrategia:**
- Para máxima fiabilidad en metadatos, vídeos HEVC y Live Photos, **SwiftUI nativo + GitHub Actions** es la opción más limpia.
- Si se quiere validar primero la interfaz muy rápido, se puede prototipar en Expo y, si las librerías nativas fallan en preservar metadatos, pasar a Swift puro o integrar un módulo nativo en Swift.

## 5. Arquitectura Técnica en iOS (Swift / APIs Nativas)

1. **Lectura y orden (`PhotoKit`):**
   - Consultar `PHAsset` (en el MVP, filtrado a Live Photos; en Fase 2, también vídeos) y ordenar por tamaño de archivo.
2. **Procesado de Live Photos (`PHAssetResourceManager`) — MVP:**
   - Extraer únicamente el recurso de imagen fija sin recomprimir (descartar el `.mov`), usando `fullSizePhoto` si existe una edición aplicada o el recurso de foto original en caso contrario, conservando todos sus metadatos EXIF/TIFF/GPS.
   - Mantener la pantalla activa (`UIApplication.shared.isIdleTimerDisabled = true`) durante lotes largos para que iOS no pause el procesado.
3. **Guardado y restauración de atributos (`PHPhotoLibrary` / `PHAssetChangeRequest`):**
   - Asignar manualmente al nuevo `PHAsset`:
     - `request.creationDate = original.creationDate`
     - `request.location = original.location`
     - `request.isFavorite = original.isFavorite`
   - Añadir el nuevo `PHAsset` a los mismos álbumes de usuario en los que estaba el original.
4. **Compresión de vídeo (`AVFoundation` / `AVAssetExportSession`) — Pospuesto a Fase 2:**
   - Exportar a HEVC (H.265) aprovechando el codificador por hardware del iPhone.
   - Copiar `metadata`, `creationDate` y `location`.
   - Verificar que el vídeo exportado ocupa menos que el original antes de sustituirlo (si no ahorra espacio, descartar la copia).
   - Mantener la pantalla activa (`UIApplication.shared.isIdleTimerDisabled = true`) durante lotes largos para que iOS no pause la exportación.
   - **Notas técnicas HDR / Dolby Vision y rotación (para cuando se implemente):**
     - Los iPhone recientes (iPhone 12+) graban por defecto en **HDR (Dolby Vision perfil 8.4 / HLG 10-bit)**. Si se recomprime a 8-bit SDR sin *tone mapping* correcto, los vídeos quedan "lavados" o con altas luces quemadas. Si se mantiene 10-bit pero se descartan los metadatos de Dolby Vision (`dvcC`/`dvvC`), queda en HDR10/HLG estándar.
     - `AVAssetExportSession` con presets modernos (`AVAssetExportPresetHEVC1920x1080`, `AVAssetExportPresetHEVC3840x2160`) suele preservar HLG/HDR y la orientación (`preferredTransform`), pero no permite fijar un bitrate exacto.
     - Si en el futuro se usa `AVAssetReader` + `AVAssetWriter` para controlar el bitrate, habrá que configurar explícitamente `AVVideoColorPropertiesKey` (`BT_2020`, `ITU_R_2100_HLG`, perfil `Main10`) y copiar `videoTrack.preferredTransform` para que los vídeos verticales no salgan tumbados.
     - En la UI de Fase 2, conviene detectar HDR mediante `CMFormatDescription` y mostrar una etiqueta `HDR` en la lista de vídeos.

## 6. Compilación e Instalación Gratis desde Windows

1. **Compilación en la nube (GitHub Actions):**
   - Workflow en `.github/workflows/build.yml` ejecutado en un runner `macos`.
   - Compila el proyecto con `xcodebuild` sin firma y genera el archivo `.ipa` como artefacto descargable.
2. **Firma e instalación local (Windows):**
   - Usar **IPAForge + SideStore** (gratuitos y de código abierto) con un Apple ID gratuito.
3. **Límites del Apple ID gratuito y cómo gestionarlos:**
   - Máximo **3 apps** instaladas por este método.
   - Los certificados caducan cada **7 días**.
   - **SideStore / IPAForge** renuevan los certificados automáticamente antes de que caduquen para evitar conectar el iPhone al PC cada semana.
4. **Inconveniente principal sin Mac:**
   - No hay Xcode ni simulador local. Si falla una compilación, la depuración se hace revisando los logs de GitHub Actions (o EAS Build).

## 7. Impacto Esperado en la Galería de iOS
Al crear un archivo nuevo y eliminar el original, iOS genera un nuevo identificador interno (`localIdentifier`). Esto es lo que ocurre si la app copia los metadatos correctamente:

### Lo que SÍ se conserva igual
- **Mapa y ubicación:** Mismo punto exacto si se guardan coordenadas GPS en archivo y en `request.location`.
- **Fecha y orden cronológico:** Mismo día y hora si se copia `creationDate` al archivo y al `PHAssetChangeRequest`.
- **Favoritos y álbumes:** Se mantienen solo si el código copia explícitamente `isFavorite` y reañade el asset a los mismos álbumes.

### Lo que NO será idéntico al milímetro
- **Recuerdos ya creados** (ej. *"Junto al mar 2026"*, *"Fraga y Cenicero viaje jul 2025"*): Apuntan a los `localIdentifier` antiguos. Al sustituir archivos, iOS puede quitar clips del recuerdo actual o rehacerlo más adelante al reindexar (cambiando portada, orden de escenas o música).
- **Widget de Fotos:** Depende de la indexación automática en segundo plano (caras, paisajes, viajes). Tras sustituir archivos, el iPhone tarda una o dos noches (cargando y bloqueado) en reindexar y volver a mostrarlos.
- **Movimiento de Live Photos en recuerdos:** Los recuerdos pasarán a mostrar esas fotos fijas en lugar de pequeños clips en movimiento.
- **Pies de foto y ediciones previas:** Las descripciones de texto o ediciones revertibles no se transfieren salvo que se programen explícitamente.

## 8. Branding y Notas Legales (de cara a futura publicación)
- **Disponibilidad en App Store:** El nombre exacto **Liven't** está libre. Existe una app llamada *Livent* en la categoría *Estilo de vida* (seguimiento de vida en semanas), un sector distinto al de fotografía y utilidades.
- **Uso del nombre:** No hace falta patentarlo ni registrar la marca para uso personal o un primer lanzamiento indie. Si se publica, añadir un subtítulo descriptivo claro (por ejemplo, `Liven't: Photo & Video Shrink`) para evitar confusión.
- **Icono y marcas de Apple:** No usar el símbolo oficial de *Live Photo* de Apple ni dar a entender que es una app oficial. Usar un diseño propio (por ejemplo, un círculo punteado minimalista tachado).

## 9. Protocolo de Pruebas y Validación
1. **MVP (Live Photos):** Probar primero con **2 o 3 Live Photos sueltas** con ubicación, fecha antigua y alguna en favoritos o álbum. El original queda en **Eliminado recientemente** 30 días para poder comparar y recuperar.
2. En la app **Fotos**, abrir cada copia generada y revisar en el icono de información (**i**) que fecha, hora, mapa, calidad, ediciones, álbumes y estado de favorito coinciden, y que ya no es Live Photo.
3. Si se quiere proteger un recuerdo concreto, permitir **excluir** sus fotos de la limpieza por lote.
4. Antes de procesar toda la galería, probar con un solo día o recuerdo, dejar el iPhone cargando una noche y comprobar cómo reindexa Fotos.
5. **Fase 2 (Vídeos, cuando se implemente):** Repetir la validación con un vídeo SDR y otro HDR para comprobar que brillo, color y orientación no se degradan.

## 10. Próximos Pasos para Antigravity
1. Definir la estructura base del proyecto SwiftUI (MVP centrado en Live Photos), `project.yml` (XcodeGen) y las clases de servicio para `PhotoKit` (`PHAssetResourceManager` + restauración de metadatos/álbumes).
2. Crear el archivo `.github/workflows/build.yml` para compilar el `.ipa` sin firma en macOS (si el repositorio es público, los runners de macOS en GitHub Actions son gratuitos).
3. Configurar IPAForge y SideStore en Windows para instalar y probar la primera versión en el iPhone.
4. *(Fase 2, más adelante)* Añadir la pestaña de vídeos pesados y la compresión HEVC con `AVFoundation`.