# Roadmap e ideas — Liven't

Documento de brainstorming y prioridades para evolucionar **Liven't** más allá del MVP.

---

## v0.2 (completado, pendiente de validar en iPhone)
- [x] Empezar con **todo deseleccionado** y botón **Seleccionar todo / Deseleccionar todo**.
- [x] Conservar **`originalFilename`** (`IMG_XXXX`) y **`isHidden`** en la copia estática.
- [x] **Carga progresiva en tandas** de 25 fotos con cancelación segura al recargar.
- [x] **Actualización inmediata tras limpiar** (quita checks y filas procesadas sin bloquear con otro escaneo completo).
- [x] Pantalla de **Ajustes** (`@AppStorage`) con:
  - Toggle **Mover originales a Eliminado recientemente**.
  - Toggle **Incluir fotos ocultas** (conserva el flag de oculta).
  - Toggle **Añadir copias a un álbum** con nombre editable (por defecto `Liven't`, se crea si no existe), manteniendo además los álbumes originales.
- [x] **Confirmación previa** antes de ejecutar (cantidad, ahorro est., destino de originales y álbum).
- [x] **Vista previa en grande** al tocar la miniatura o mantener pulsada la fila (archivo, pesos, fecha, GPS, favorita/oculta y álbumes).
- [x] **Contador de espacio libre** del iPhone encima del botón *Limpiar*.
- [x] **Recordatorio de `Eliminado recientemente`** + botón **Abrir Fotos** en el diálogo de resultado.

---

## Límite importante de iOS (borrado definitivo)
> **Nota técnica:** Ninguna app de iOS (tampoco las de la App Store) puede borrar fotos saltándose *Eliminado recientemente* (30 días). `PHAssetChangeRequest.deleteAssets` siempre pasa por esa papelera.
>
> **Solución práctica:** procesar en **tandas pequeñas** (por ejemplo 25–50 fotos) → vaciar *Eliminado recientemente* en Fotos → siguiente tanda.

---

## v0.3 — Selección inteligente y control
- **Selección por lotes rápidos:** botones para seleccionar las **10 / 25 / 50 más pesadas**, solo de un **año concreto**, o **solo hasta X MB/GB**.
- **Filtros y ordenación:** ordenar por ahorro estimado, peso total, fecha (más nuevas / más antiguas); filtrar por rango de fechas, tamaño mínimo o excluir **favoritas** por defecto.
- **Procesamiento por tandas automáticas (para no quedarse sin espacio):**
  - El usuario elige tamaño de tanda (ej. 25 fotos) o presupuesto temporal de espacio (ej. máx. 500 MB).
  - Al terminar cada tanda, aviso con recordatorio para vaciar *Eliminado recientemente* antes de lanzar la siguiente.
- *(Ya hecho en v0.2: vista previa en grande y carga progresiva.)*

---

## v0.4 — Seguridad, informes y estadísticas
- **Modo "Dry run" / informe exportable:** simular el lote antes de tocar la galería y exportar un resumen (cuánto ocupa cada cosa, qué se omitiría y por qué).
- **Estadísticas acumuladas:** contador histórico local (UserDefaults) con total de Live Photos limpiadas y **GB totales ahorrados** a lo largo del tiempo.
- **Verificación post-creación:** opción de comprobar en un álbum temporal que todas las copias conservan fecha, GPS y dimensiones antes de habilitar el borrado de originales.
- **Registro de errores legible:** mostrar al final del lote por qué se omitió cada foto (iCloud no descargada, ya no era más pequeña, error de escritura, falta de espacio, etc.).

---

## v1.0+ — Suite de ahorro de espacio (más allá de Live Photos)
- **Compresión de fotos normales:** convertir fotos pesadas (ej. PNG/JPEG/HEIC antiguos) a HEIC/JPEG con calidad configurable y comparador visual antes/después (siempre conservando metadatos EXIF/GPS/fecha).
- **Herramientas de vídeo:**
  - Recomprimir vídeos 4K/60fps a 1080p/30fps o HEVC.
  - Quitar la pista de audio en clips que no la necesitan.
  - Extraer un fotograma clave como foto fija (y opcionalmente mover el vídeo a *Eliminado recientemente*).
  - Recorte rápido (inicio/fin) sin pasar por editores pesados.
- **Limpieza inteligente de galería:**
  - Detector de **duplicados exactos y similares** (perceptual hash en local).
  - Selector rápido de **ráfagas** (quedarse con la favorita/mejor y limpiar el resto).
  - Limpiador de **capturas de pantalla viejas** (filtrar por antigüedad y tamaño).
  - Detección de vídeos/fotos descargados de mensajería (baja resolución, sin GPS, sin cámara).
- **Atajos de iOS (App Intents):** acción tipo "Limpiar últimas N Live Photos locales" desde Atajos o Widget.

---

## Checklist si algún día se sube a la App Store
- Reemplazar las dos claves KVC privadas en `Sources/LivePhotoService.swift` (`locallyAvailable` y `fileSize`) por API pública de PhotoKit.
- Revisar marca/nombre comercial (**Liven't** y referencias a *"Live Photos"* en metadatos: usar *"compatible con Live Photos"*).
- Mantener el icono original actual (`Assets.xcassets/AppIcon.appiconset/AppIcon.png`), sin glifos ni SF Symbols de Apple.
- Añadir pantalla de privacidad clara (100% local, sin red ni telemetría).
