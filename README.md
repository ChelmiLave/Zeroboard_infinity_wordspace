# ZeroBoard — Fase 1 (Fundación) · v0.1.0

Offline-first. Fase 1 + Notes (esquema v2) + Canvas (subfases 2.1-2.6 salvo exportación 2.7; esquema v3). Base según *Documento Maestro de producto y desarrollo v1.0* (18-nov-2026) y PRD v1.4.

## Primer arranque (necesita Flutter SDK >= 3.32 y red)
```bash
flutter create . --platforms=android,ios --org com.zeroboard --project-name zeroboard
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # genera app_database.g.dart
flutter gen-l10n                                           # genera lib/l10n/app_localizations*.dart
dart format . && flutter analyze
flutter test
flutter run
```
`flutter create .` no pisa `lib/` ni `pubspec.yaml`; si cambia `test/widget_test.dart` o `main.dart`, conserva los de este repo.
Android: en `android/app/build.gradle*` fija `minSdk = 26`. iOS: `platform :ios, '15.0'` en `ios/Podfile`.

## Incluido
Navegación adaptable (barra inferior < 600 dp, rail en tablet), tema Claro/Oscuro/Automático con tokens,
español/inglés (ARB), SQLite/Drift (esquema v1: projects, project_content, assets, sync_queue, sync_metadata, app_settings),
proyectos: crear, listar, filtrar, renombrar, eliminar (tombstone), estado de sync "Solo local", ajustes persistentes.
Notes: crear/editar/eliminar, 5 colores, categorías, etiquetas, búsqueda, orden por modificación, autoguardado (600 ms + al salir/segundo plano). Migración de BD v1→v2.
Canvas: lienzo con pan/zoom (2 dedos), texto, rectángulo, elipse y línea; seleccionar, mover, redimensionar; panel de estilo (colores, grosor, tamaño de texto, duplicar, orden, eliminar; hoja en teléfono, panel lateral ≥ 840 dp); deshacer/rehacer (100 pasos); autoguardado en project_content (JSON versionado, schema 1) que no sobrescribe contenido ilegible; culling por viewport. Papel blanco fijo en ambos temas.
Canvas 2.4: menú Insertar con nota adhesiva, imagen (galería; se copia a almacenamiento local de la app, máx. 25 MB, jpg/png/webp/gif) y nota de Notes. La referencia guarda solo el id de la nota y muestra su título/contenido/color en vivo; si la nota se borra, se ve «Nota no disponible». Nuevos paquetes: `image_picker`, `path_provider`, `crypto` (ejecuta `flutter pub get`). iOS: añade `NSPhotoLibraryUsageDescription` en `ios/Runner/Info.plist`; Android no requiere permisos. Migración automática de esquema v2→v3 (tabla `canvas_note_refs`).
Canvas 2.5 + extras: herramienta Lápiz (trazo libre suavizado y simplificado), Flecha libre (trazo que termina en punta; se puede activar/desactivar en el panel), Seleccionar varios (toque para añadir/quitar, arrastre en vacío = rectángulo de selección, arrastrar la selección la mueve entera), agrupar/desagrupar (tocar un miembro selecciona el grupo), orden de capas (al frente, subir, bajar, al fondo), duplicar/eliminar la selección. El panel de propiedades en teléfono es una hoja no modal que se arrastra para cambiar su altura (o se cierra con la flecha); el lienzo sigue usable con ella abierta. La barra de herramientas hace scroll horizontal. Límites conocidos: los grupos y selecciones múltiples se mueven pero no se redimensionan; no hay grupos anidados. Estas herramientas (lápiz/flecha libre) no estaban en el PRD v1.4: son ampliación pedida por el usuario.

## No incluido (siguientes fases)
2.7 (exportación PDF/PNG/JPG), Slides/Docs (F3), exportación de Notes a PDF/PNG (con los exportadores), referencias desde Canvas, Google/Drive y sync (F4), compartir (V1.1), exportaciones, .zboard.

## Decisiones propias a validar
- `accentStrong` (#0B7F74) en claro para botones: #0F9F91 + texto blanco da 3.3:1 (<4.5).
- Eliminar = confirmación + tombstone (30 días de retención aún no implementada, D-08).
- Sin fuentes empaquetadas todavía (sin red); se usa la fuente del sistema.

## Canvas UX (ajustes tras prueba en dispositivo)

- **Edición directa**: herramienta Texto (toque) o doble toque sobre cualquier forma/texto/nota adhesiva edita en el propio lienzo; se confirma al tocar fuera. Un texto vacío no se guarda.
- **Menú de formas**: un solo botón con rectángulo, redondeado, elipse, rombo (decisión), paralelogramo (E/S), triángulo, hexágono, línea, flecha recta y flecha libre (icono ∞). Todas las formas admiten texto centrado.
- **Acciones rápidas**: barra sobre la barra de herramientas con borrar, duplicar, copiar, pegar, editar texto, agrupar/desagrupar y abrir estilo.
- **Panel de estilo**: se arrastra desde el encabezado, conserva el tamaño elegido, su contenido se desplaza de forma independiente y se cierra al soltarlo por debajo de ~12 % de la altura.

No verificado por falta de compilador en el entorno: ejecutar `flutter analyze` y `flutter test`.

## 2.7 Exportación del lienzo (PDF / PNG / JPG)

Botón **Exportar** en la barra superior del editor. Opciones: formato, área (todo el lienzo con margen, o el área visible) y resolución (1×, 2×, 3×). Muestra el tamaño de salida y avisa si la resolución se redujo para respetar los límites de memoria (lado máximo 8192 px, 12 Mpx). Al terminar ofrece **Compartir o guardar** mediante la hoja del sistema (Archivos, Drive, otras apps).

- Funciona sin conexión y no modifica el proyecto; el tema claro/oscuro no afecta al resultado (papel blanco, sin cuadrícula).
- Se dibuja con el mismo pintor del editor (`CanvasPainter`), fuera de pantalla. JPG y PDF se codifican en un isolate.
- **PDF**: una página del tamaño de la región (96→72 dpi, máx. 200 in) con el dibujo como imagen a la resolución elegida; el texto no es seleccionable (limitación conocida; vectorial queda como mejora).
- **Política para notas no disponibles** (pendiente 20.2 del PRD): se exporta la misma tarjeta "Nota no disponible" que muestra el editor. Imágenes que no cargan: tarjeta "Imagen no disponible".
- Errores tipados (`ExportFailure`): sin espacio, fallo genérico, nada que exportar.
- Dependencias nuevas: `image`, `pdf`, `share_plus` (ejecutar `flutter pub get`).

## Escalado de grupos y S Pen

- Con varios elementos seleccionados (o un grupo) aparecen asas en las 4 esquinas del cuadro; arrastrar escala todo proporcionalmente (el texto escala; el grosor de trazo no).
- **S Pen / lápiz capacitivo**: se detecta `PointerDeviceKind.stylus`. Con la herramienta lápiz o flecha libre: el lápiz dibuja con más fidelidad (paso y simplificación en píxeles de pantalla); mientras el lápiz está en rango se ignora la palma; tras detectar un lápiz, un dedo desplaza el lienzo en lugar de dibujar (botón **Dibujar con el dedo** para revertirlo); con el botón del S Pen pulsado se desplaza el lienzo. No hay sensibilidad a la presión (el modelo guarda un grosor por trazo).

## Ajustes tras la prueba en dispositivo (22-nov)

- **Selección**: el recuadro y las asas se recortan a la superficie y ya no se dibujan sobre las barras.
- **Mover**: arrastrar un elemento *no seleccionado* desplaza el lienzo; primero se toca para seleccionar y luego se arrastra. Lo ya seleccionado tiene prioridad aunque haya otro delante. Las asas de esquina tienen más área (30 px; menos en elementos pequeños para poder agarrar el cuerpo).
- **Lápiz**: el trazo empieza con el primer contacto (eventos de puntero crudos, no esperan al reconocedor de gestos). Al soltar solo se eliminan puntos redundantes (tolerancia 0.2 px dedo / 0.12 px S Pen): el trazo conserva la forma dibujada. Trazos muy largos se compactan en vez de cortarse. Un toque con el S Pen deja un punto.
- **Exportar**: la opción principal es **Ajustar al contenido**: detecta con una vista previa de baja resolución dónde hay tinta, recorta el espacio vacío y deja el contenido centrado con margen uniforme (igual para PDF, que usa esa región como página). Calidad **Baja / Media / Alta** = lado más largo de 1280 / 2560 / 4096 px (con tope de 8× de zoom y de memoria), renderizado vectorialmente, así que un dibujo pequeño sale nítido. Por defecto: Alta. Las imágenes insertadas se muestran como mucho a 1600 px de ancho (límite de la caché), por lo que una foto muy grande no gana nitidez en Alta.

## Fase 3 — Slides (3.1: edición, presentación, autoguardado)

- Modelo `SlideDocument` (JSON v1 en `project_contents`): diapositivas 16:9 de 1920×1080 con fondo y elementos (`CanvasElement`: texto, rectángulo, redondeado, elipse). Límites: 100 diapositivas, 200 elementos por diapositiva. Contenido corrupto o de un esquema más nuevo no se sobrescribe.
- Editor: miniaturas, añadir/duplicar/eliminar/reordenar, fondo, texto (diálogo), relleno, color de texto, tamaño de fuente, traer adelante, deshacer/rehacer, autoguardado (800 ms).
- Mover/redimensionar solo sobre el elemento ya seleccionado (esquinas, proporcional).
- Modo presentación a pantalla completa (deslizar o tocar los lados).
- Reutiliza `CanvasPainter` (nuevo parámetro `paper`).
- Pendiente: imágenes, plantillas, exportar PDF/PNG/JPG y PPTX.

### Slides 3.1 — ajustes tras la primera prueba

- Escritura directa sobre la diapositiva (sin diálogo): al añadir un texto se escribe de inmediato; un segundo toque sobre un elemento ya seleccionado edita su texto. Tocar fuera termina la edición; un texto libre vacío se elimina. Mientras se escribe solo queda visible la diapositiva.
- Diseño horizontal: tira de miniaturas y acciones de diapositiva a la izquierda, herramientas de elementos a la derecha y la diapositiva con el resto del espacio.
- Exportación (`slides_exporter.dart`): PDF de toda la presentación (una página 16:9 por diapositiva, raster; "alta" baja a "media" para cuidar la memoria) y PNG/JPG de la diapositiva actual.

### Ajustes de la segunda prueba (formato, viñetas, forma libre, teclado)

- **Forma libre (Slides):** arrastrar una esquina de un elemento seleccionado cambia ancho y alto por separado (antes era proporcional). Con varios elementos seleccionados (Canvas) el escalado sigue siendo proporcional.
- **Formato de texto (Slides y Canvas):** negrita, cursiva, subrayado, tachado, alineación (inicio, centro, final, justificado) y tamaño. Se aplica a todo el texto del elemento. Campos nuevos en el JSON de cada elemento (`bold`, `italic`, `underline`, `strike`, `list`, `tv`); el contenido anterior se abre igual (las etiquetas de formas antiguas siguen centradas).
- **Listas:** viñetas •, guiones, flechas, marcas ✓, números (1.), letras (a.) y romanos (i.), con sangría francesa. Cada línea es un párrafo; las líneas vacías no cuentan en la numeración.
- **Barra de formato:** aparece sobre el teclado al escribir (en Canvas y Slides) y no termina la edición al usarla; también está en el panel de estilo del Canvas y bajo la diapositiva.
- **Teclado:** al cerrarlo (por ejemplo con el gesto de atrás) termina la edición y vuelven las opciones de estilo, las acciones rápidas y la tira de miniaturas.
- Limitación conocida: mientras se escribe, las viñetas/números no se ven en el campo de texto; se dibujan al terminar la edición.

## Ajustes de la tercera ronda (formato por selección, Canvas horizontal) y Slides 3.2

- **Formato por selección (Slides y Canvas):** al escribir, negrita, cursiva, subrayado y tachado se aplican solo al texto seleccionado (se guardan como `runs` por rango en el JSON del elemento); sin selección —cursor suelto— o con solo el objeto seleccionado, se aplican a todo el texto y borran las excepciones. Tamaño, color, alineación y lista siguen siendo del elemento completo.
- **Canvas en horizontal:** el panel de estilo solo aparece al seleccionar algo (ya no ocupa espacio fijo) y las herramientas pasan a una barra vertical a la derecha, con las acciones de la selección encima.
- **Imágenes en Slides:** botón *Añadir imagen* (selector → `AssetRepository` → centrada y ajustada a 1100×700 conservando la proporción). Se exportan a PDF/PNG/JPG y PPTX.
- **Diseños y temas** (botón del panel de miniaturas): 6 diseños (en blanco, título, título y lista, dos columnas, sección, imagen y pie; con textos localizados) que crean una diapositiva nueva con el fondo de la actual, y 5 temas (claro, oscuro, océano, bosque, atardecer) que cambian el fondo de todas las diapositivas y el color del texto libre en un solo paso de deshacer. Formas e imágenes conservan sus colores.
- **Exportar a PPTX:** `lib/features/slides/export/` (`pptx_writer.dart`, `zip_writer.dart`, `pptx_parts.dart`), sin dependencias nuevas. Texto y formas quedan como objetos editables (negritas por tramo, listas con numeración, alineación, formas prediseñadas, relleno con transparencia); las imágenes se incrustan (PNG/JPEG/GIF tal cual, otros formatos se convierten a PNG). Se omiten líneas, trazos a mano y tarjetas de nota (no existen en Slides). Fuente: la del dispositivo que abra el archivo (Calibri por defecto), así que el ajuste de líneas puede variar un poco.
- Validación del PPTX: la misma estructura XML se generó con un prototipo y se abrió con python-pptx y LibreOffice (texto, forma, lista, imagen). El código Dart no se ha ejecutado aquí.

## Cuarta ronda (zoom, alineación, viñetas por renglón, barra)

- **Alineación que no se veía:** el texto se maquetaba con ancho mínimo 0, así que una línea corta quedaba pegada al borde izquierdo aunque estuviera centrada/derecha/justificada (solo se notaba al exportar). Ahora cada párrafo se maqueta al ancho completo del cuadro, en el editor, en la presentación y en la exportación. Prueba: `alignment moves a short line inside its box`.
- **Viñetas por renglón:** cada línea puede tener su propio estilo de lista (`lineLists` en el JSON, clave `lines`); si todas coinciden se guarda como estilo del cuadro completo (`list`). Al escribir, los botones de lista actúan sobre la línea del cursor o las líneas seleccionadas; con solo el objeto seleccionado, sobre todo el texto. Enter dentro de una lista la continúa; la numeración se reinicia cuando cambia el estilo o hay una línea sin lista, y las líneas vacías no cuentan. Los estilos extra (guion, flecha, ✓, a., i.) se muestran en línea al pulsar «…» (ya no es un menú, para no cerrar la edición). PPTX respeta el estilo de cada línea.
- **Zoom en Slides:** pellizcar con dos dedos (de 100 % a 400 %), botones −/porcentaje/+ en la esquina de la diapositiva (tocar el porcentaje vuelve a ajustar) y, con zoom, arrastrar espacio vacío mueve la vista. Mover/redimensionar elementos y escribir funcionan igual con zoom. Lógica en `SlideZoom` (probada aparte).
- **Barra de herramientas de Slides:** botones con icono y nombre corto; las acciones del objeto seleccionado van en su propia fila (arriba en vertical, columna interior en horizontal) con fondo distinto, separadas de las herramientas de insertar; en la tira de miniaturas, mover antes/después y fondo pasaron al menú ⋮.
- Limitación conocida: mientras se escribe siguen sin verse las viñetas/números (se dibujan al terminar la edición).

## Quinta ronda (ajustes de Slides, barra de texto) y Fase 4 — Docs

### Ajustes tras la prueba en Android
- **Pruebas corregidas:** el arrastre vertical de 20 px no superaba el umbral de 36 px del gesto de escala (la prueba ahora arrastra 40 px) y una lista vacía no contaba como «activa» (`linesHaveList` decide por la primera línea cuando todas están en blanco).
- **Slides — acciones a la vista:** mover antes/después, fondo, duplicar, diseños, eliminar y contador están todos en la tira de miniaturas (ya no hay menú ⋮).
- **Enviar al fondo** (además de traer al frente) en la fila de acciones del objeto.
- **Barra de texto (Slides, Canvas y Docs):** los botones de tamaño (A−/A+) van antes de la negrita; la alineación y las viñetas son un solo botón cada uno que se despliega en línea y se pliega al elegir (así no se cierra la edición).
- **Zoom:** se puede alejar hasta 50 % y acercar hasta 400 %; la diapositiva usa todo el espacio libre (no un rectángulo fijo) y el porcentaje solo aparece mientras se cambia el zoom, arriba a la izquierda. Los botones −/ajustar/+ quedan en la esquina inferior.

### Docs (documentos)
- **Modelo (`DocDocument`, JSON v1):** lista de bloques (`paragraph`, `heading1-3`, `quote`, `image`), cada uno con texto, `runs` por carácter (negrita, cursiva, subrayado, tachado), alineación y estilo de lista. Un párrafo = un bloque (sin saltos dentro). Límite de bloques; contenido corrupto o de un esquema más nuevo no se sobrescribe.
- **Editor:** editor propio de bloques (sin dependencias nuevas; reutiliza `RunStyle/StyleRun` y las listas de Canvas/Slides) en lugar de `flutter_quill`. Enter parte el bloque (un título continúa como párrafo, una lista continúa la lista, Enter en un elemento vacío la termina); pegar varias líneas crea varios bloques; Retroceso al inicio quita primero la viñeta, luego el título y luego une con el bloque anterior; imágenes con tamaño y alineación, y un párrafo siempre debajo para seguir escribiendo.
- **Barra de formato** sobre el teclado: tipo de bloque (párrafo, títulos 1-3, cita), negrita/cursiva/subrayado/tachado (por selección), alineación, listas e imagen; con una imagen seleccionada: más pequeña, más grande y eliminar.
- **Deshacer/rehacer** (agrupa lo escrito en un segundo), **autoguardado** con indicador y reintento, y cierre del editor guarda lo pendiente.
- **Exportar:** DOCX editable (estilos reales de Word para títulos y citas, formato por tramo, listas con sangría francesa, imágenes incrustadas) y PDF A4 con texto seleccionable. El PDF usa la fuente incluida (Latin-1): letras de otros alfabetos y emoji no se dibujan; para eso, DOCX. `lib/core/export/` ahora tiene `zip_writer.dart` y `xml_escape.dart` compartidos con el PPTX.
- **Pruebas:** `doc_document_test`, `docs_editor_notifier_test`, `docs_export_test` (partes del DOCX, estilos, escapes, imágenes, PDF, exportador) y `docs_flow_test` (pantalla, formato, lista, imagen, exportación, error de carga).
- No verificado aquí: no hay Flutter/Dart en este entorno, así que nada se compiló ni se ejecutó; la estructura del DOCX se validó con python-docx y LibreOffice a partir de un prototipo.

## Sexta ronda — Docs v2 (escritura fluida, página, encabezado y pie)

- **Escritura fluida:** el documento se ve como una hoja continua (sin tarjetas por bloque); los bloques siguen siendo la estructura interna, pero el foco se conserva al reflujar. Dos vistas (botón de ajustes de página): *Adaptable* (la hoja se ajusta al ancho de pantalla, texto cómodo) y *Hoja real* (tamaño verdadero del papel, con zoom 100–300 % y desplazamiento horizontal). Los saltos de página se calculan midiendo el texto, con encabezado y pie visibles en cada hoja.
- **Papel y márgenes:** A4, A3, A5, Carta, Oficio, Legal y Ejecutivo; vertical/horizontal; márgenes estrecho/normal/ancho.
- **Encabezado, pie y número de página:** texto y alineación propios, número en encabezado o pie (simple o «3 / 12»), y opción de no mostrarlos en la primera página.
- **Interlineado:** predeterminado del documento (1, 1.15, 1.5, 2) y por párrafo desde la barra de formato. Limitación: no hay selección entre párrafos, así que el interlineado se aplica al párrafo del cursor.
- **Imágenes:** además de tamaño y alineación, botón *Ajuste* para que el texto fluya junto a la imagen (izquierda/derecha) o dejarla en su propia línea.
- **Salto de página** e **Índice automático** (de los títulos 1-3, se actualiza al editar; sin números de página).
- **Exportación:** DOCX con tamaño/orientación, márgenes, partes de encabezado y pie con campos PAGE/NUMPAGES, página de título, saltos, índice, interlineado e imágenes ancladas con ajuste cuadrado. PDF con los mismos ajustes (el texto junto a una imagen se estima porque la librería no mide por adelantado).
- Limitaciones: los saltos de página del editor son una aproximación (exactos solo en Word/PDF); el ajuste de texto junto a la imagen en el editor es aproximado; el índice no lleva números de página; el PDF solo dibuja Latin-1.
- No verificado: no hay Flutter/Dart en este entorno; nada se compiló ni se ejecutó.

## Séptima ronda — Docs v3 (selección entre párrafos, índice con páginas)

- **Por qué no se podía seleccionar entre párrafos:** cada párrafo es un campo de texto propio y Flutter no permite una selección nativa que cruce campos distintos. Solución: un *modo de selección* (botón «Seleccionar varios párrafos» de la barra de formato, junto al interlineado). Al entrar, el párrafo actual queda seleccionado y los párrafos se dibujan como texto fijo con el resaltado. **Mantén pulsado y arrastra** para seleccionar desde cualquier carácter hasta cualquier otro (en cualquier dirección; cerca del borde superior/inferior la hoja se desplaza). **Tocar** vuelve a escribir en ese punto.
- **Sobre la selección:** negrita/cursiva/subrayado/tachado, tipo de bloque, alineación, lista e interlineado se aplican a todo el rango (una sola acción de deshacer); *Copiar*, *Cortar*, *Borrar* (une el texto de antes y después, y quita imágenes y saltos intermedios), *Seleccionar todo* y *Terminar*. Lógica pura y probada en `doc_range.dart`.
- **Índice con números de página:** en el editor sale de la paginación medida (con puntos guía); en DOCX cada título tiene un marcador y el índice usa campos `PAGEREF` con el número estimado (Word lo actualiza con F9 o al imprimir; LibreOffice al abrir); en PDF se hacen dos pasadas y se escribe la página donde cada título quedó de verdad.
- Limitaciones: la selección entre párrafos es un modo aparte (no hay asas para ajustar los extremos; se vuelve a arrastrar); no se puede escribir encima de una selección (usa Borrar o toca); los números de página del DOCX son estimados hasta que Word los actualice; en el PDF dependen de que la librería informe la página al maquetar (no verificado).
- No verificado: no hay Flutter/Dart en este entorno; nada se compiló ni se ejecutó.


## Octava ronda — Slides y Docs más cómodos

**Slides**
- Viñetas visibles mientras se edita el texto (marcadores junto al editor en línea).
- La vista ya no se desplaza al seleccionar (anclada arriba); la selección funciona al entrar sin hacer zoom (el hit-test usa la vista acotada).
- Contorno de figuras (grosor y color) y **rotación** (asa superior y botón de 90°). Se exporta a PPTX (`rot`).
- Alineación y viñetas se despliegan **hacia arriba** en un panel de máximo 2 filas (`UpwardPanel`).

**Docs**
- Tamaño de letra ±, color de texto y marcatextos (también en DOCX/PDF).
- Barra con paneles hacia arriba, con texto breve en cada botón.
- **Mantener pulsado** sobre la hoja inicia la selección entre párrafos; arrastrar la extiende.
- Encabezado y pie se editan con **doble toque**.
- Ajustes de página compactos (máx. 55 % de la altura) con botón de cerrar.

**Exportación:** botones separados *Compartir* y *Guardar en…* (selector de ruta con `file_picker`; ejecuta `flutter pub get`).

**Sin verificar:** no se compiló ni se ejecutaron tests. La pulsación larga depende de un `Listener` sobre la hoja; los números de página del PDF usan `pw.Builder`.

## Novena ronda — Google Sign-In y sincronización con Drive (Android)

**Qué hace**
- Ajustes → *Sincronización en la nube*: iniciar sesión con Google, *Sincronizar ahora*, cerrar sesión.
- Guarda cada proyecto como `p_<id>.json` (y sus imágenes como `a_<id>`) en la carpeta oculta de la app en Drive (`drive.appdata`). No lee ningún otro archivo del usuario.
- Sincroniza canvas, slides y docs con sus imágenes. **Las notas todavía no se sincronizan** (los canvas que las referencian muestran el estado "no disponible" en el otro dispositivo).
- Reglas (función pura `planSync`): lo que cambió en un solo lado se propaga; si cambió en **ambos**, la versión de la nube se guarda como copia "(copia de la nube)" y se sube la local, así no se pierde nada; un borrado local pierde contra una edición hecha en otro dispositivo; un proyecto editado mientras se sube queda pendiente.
- Sin red o sin sesión: se aborta la corrida y no se toca nada local.

**Configuración necesaria en Android**
1. `android/app/src/main/AndroidManifest.xml`: añade `<uses-permission android:name="android.permission.INTERNET"/>` antes de `<application>` (en debug ya existe; en release hace falta).
2. `applicationId` = `com.example.zeroboard` (debe coincidir con el cliente Android de la consola).
3. `minSdk` 23 o superior (Credential Manager).
4. El ID de cliente **web** está en `lib/core/config/google_config.dart` (se puede cambiar con `--dart-define=ZB_GOOGLE_SERVER_CLIENT_ID=...`).
5. Para un APK de release, añade su SHA-1 al cliente Android en Google Cloud (`./gradlew signingReport`, variante `release`), o el inicio de sesión fallará.
6. Mientras la pantalla de consentimiento esté en modo *Prueba*, solo inician sesión los correos agregados como usuarios de prueba.
7. `flutter pub get` (nuevas: `google_sign_in`, `http`, `file_picker`).

**Sin verificar:** no se compiló. La API de `google_sign_in` 7.x (`initialize`, `authenticate`, `authorizationClient`) está escrita de memoria; si el analizador marca algo ahí, el cambio es local a `google_cloud_auth.dart`. Tampoco se probó contra Drive real.

**Límites conocidos:** sincronización manual (sin automática al abrir o al guardar); si dos dispositivos suben a la vez entre el listado y la subida, gana el último; las imágenes huérfanas de proyectos borrados quedan en la nube.

## Décima ronda — Sincronización automática y APK

**Sincronización automática** (Ajustes → *Sincronizar automáticamente*, activada por defecto): corre 15 s después del último cambio local, al volver a la app (2 s) y al abrirla con una cuenta vinculada. Tras un fallo espera 2 min antes de reintentar por sí sola; *Sincronizar ahora* siempre funciona. Un proyecto en estado "error" no provoca bucles. Pruebas en `test/unit/sync_auto_test.dart`.

**Empaquetar un APK** — ver los pasos entregados en el chat: keystore propio, `key.properties`, firma en `android/app/build.gradle.kts`, permiso `INTERNET`, SHA-1 de release en Google Cloud, `flutter build apk --release`.

## Undécima ronda — Vista previa en el menú principal

Cada tarjeta muestra una miniatura de 128×88: primera diapositiva (slides), todo el contenido ajustado (canvas) o los primeros títulos y párrafos (docs). Se vuelve a leer cuando cambia la revisión del proyecto; mientras carga, si está vacío o si no se puede leer, se ve el icono del tipo. Código en `projects/presentation/widgets/project_preview.dart`.
**Sin verificar:** no se compiló; las miniaturas reutilizan el mismo pintor del editor.

## Duodécima ronda — Compartir proyectos como `.zboard`

- Menú de cada tarjeta: **Compartir como .zboard** (hoja del sistema) y **Guardar .zboard en…** (elige carpeta). Botón **Importar .zboard** en la barra superior del menú principal.
- Formato: JSON comprimido con gzip (`zboard`: 1) con el proyecto, su contenido y las imágenes en base64. Cada imagen se valida contra su SHA-256; un archivo dañado, ajeno o de una versión más nueva se rechaza con mensaje claro.
- Importar **siempre crea un proyecto nuevo** (nunca sobrescribe) y queda pendiente de sincronizar. Las notas referenciadas por un canvas no viajan en el archivo (se verán como "no disponible").
- Código: `lib/features/sharing/`. Pruebas: `test/unit/zboard_test.dart`.
- **Sin verificar:** no se compiló. Abrir un `.zboard` tocándolo desde WhatsApp/Archivos requiere un intent-filter en `AndroidManifest.xml` y un paquete que reciba el archivo; por ahora se importa desde el botón de la app.

## Decimotercera ronda — Abrir `.zboard` desde fuera y firma de release

- `android/app/src/main/AndroidManifest.xml`: nombre «ZeroBoard» y filtro para abrir archivos (`VIEW`, `content`/`file`, `application/octet-stream`).
- `MainActivity.kt`: canal `zeroboard/incoming_file` (`takeInitial` y `file`); lee el archivo en un hilo aparte (máx. 150 MB) e ignora el intent repetido al reabrir desde Recientes.
- Dart: `core/services/incoming_file_gateway.dart` y `app/app.dart` (importa y avisa con un mensaje).
- `android/app/build.gradle.kts`: la firma de release se toma de `android/key.properties` si existe; si no, usa la llave de depuración.
- Estos archivos van aparte (`android_cambios.zip`) porque `android/` no forma parte de este proyecto. **Sin verificar:** no se compiló ni se probó en un dispositivo.

## Decimocuarta ronda — Exportar un área elegida de la pizarra

- En la hoja de exportación del canvas, el selector de área tiene ahora tres opciones: *Ajustar al contenido*, *Área visible* y **Área elegida**.
- *Área elegida* abre una pantalla completa con todo el dibujo: arrastra sobre él para marcar el rectángulo, y ajústalo con las esquinas y los bordes o muévelo desde dentro. *Listo* vuelve a la hoja con el tamaño resultante; *Cambiar área* la reabre.
- Código: `canvas/domain/canvas_area.dart` (geometría pura), `canvas/presentation/export/canvas_area_picker.dart`. Pruebas: `test/unit/canvas_area_test.dart`.
- **Sin verificar:** no se compiló ni se probó en un dispositivo.

## Decimoquinta ronda — Estadísticas de uso (minería de datos, lado app)

**Qué hace**
- Al abrir la app por primera vez pregunta (una sola vez) si quieres compartir estadísticas anónimas y para qué la usas (*Estudiante, Docente, Diseño, Negocio*; opcional). *Ahora no* guarda un "no": no se cuenta ni se envía nada. Se puede cambiar en Ajustes → *Estadísticas de uso*.
- Con permiso, cuenta **en el teléfono**: segundos de uso con y sin internet (por día), sesiones, exportaciones, `.zboard` compartidos e importados, y por proyecto: número de elementos, caracteres de texto, imágenes y estado de sincronización. Un proyecto es **simple** (hasta 10 elementos), **medio** (11–20) o **complejo** (más de 20); también se calcula la banda de densidad (vacío, minimalista, estándar, detallado, complejo). En documentos, un elemento = una imagen o 150 caracteres.
- **Qué NO sale nunca:** títulos, contenidos, correo, nombre, ni el id real de los proyectos (se manda un seudónimo `sha256(installId:projectId)`, 16 hex). El `installId` es aleatorio y no se liga a la cuenta de Google.
- Ajustes muestra un resumen de tu propio uso y **«Ver qué se enviaría»** (el JSON exacto). Retirar el permiso borra los contadores locales.
- Envío por lotes: 20 s después de abrir o volver a tener internet, al salir de la app, y con *Enviar ahora*; mínimo 1 h entre envíos automáticos. Los lotes son idempotentes (hechos por `día|projectKey` con firma; el tiempo viaja como diferencia desde el último envío aceptado), así que reintentar nunca duplica. Si el servidor no responde 2xx, todo queda pendiente.
- Sin conexión no se pierde nada: los contadores viven en `app_settings` (sin migración de esquema).

**Servidor:** la app no envía nada hasta que le des una dirección al compilar: `flutter run --dart-define=ZB_ANALYTICS_URL=http://192.168.1.50:8080/api/telemetry` (opcional `--dart-define=ZB_ANALYTICS_KEY=...`, va en `X-Api-Key`). En el emulador de Android, `10.0.2.2` es la PC. Con `http://` (sin TLS) en Android hace falta `android:usesCleartextTraffic="true"` en el manifiesto, solo para la demostración. El contrato JSON está en `zeroboard-panel/CONTRATO_JSON.md`.

**Código:** `lib/features/analytics/` (dominio, `data/` con Drift y HTTP, `presentation/`), `lib/core/services/connectivity_gateway.dart` (sondeo DNS cada 30 s, sin plugin nuevo), `lib/core/export/counting_share_gateway.dart` (cuenta exportaciones y `.zboard` compartidos). Pruebas: `test/unit/analytics_test.dart`, `test/widget/analytics_flow_test.dart`.

**Sin verificar:** no se compiló ni se ejecutaron pruebas (no hay Flutter en este entorno). Puntos a mirar si el analizador protesta: el `switch` de `failureMessage` (nuevos casos `AnalyticsFailure`) y el `join` de Drift en `drift_analytics_stores.dart`.
