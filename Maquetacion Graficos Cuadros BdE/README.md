# Maquetacion Graficos Cuadros BdE

Une en **una sola app** «Gráficos Excel BdE», «Cuadros Excel BdE» y el script de Illustrator de
«Graficos Illus BdE»: del Excel del AUTOR al Excel maquetado, su PDF y el **.ai** sobre la plantilla, listo para
corregir en Windows y publicar.

## App «Maquetacion Excels BdE» (desde 2026-12-16)

Decisión del usuario: se hace ya la app final y él prueba a mano el proceso completo con los gráficos y cuadros de
los Documentos Ocasionales y después con las demás publicaciones. Las apps «Gráficos Excel BdE» y «Cuadros Excel
BdE» se quedan como están hasta que la nueva esté probada.

- **Código** en `app/`: `Graficos.swift` y `Cuadros.swift` son copias de las dos apps (sin su `@main`), cada una
  compilada como módulo aparte (sus nombres repetidos no chocan) con `-enable-testing`; `MaquetacionExcels.swift` es
  la ventana común (`@testable import`), con «Gráficos | Cuadros» arriba. Un archivo abierto en el módulo que no es
  pasa al suyo por el nombre: cuadro si empieza por «C_»/«CIng_» o lleva «_C3»; si no, gráfico.
  `app/compilar_app.sh` deja «Maquetacion Excels BdE.app» en esta carpeta (y la actualiza en Aplicaciones si está).
- **Motores**: los de «Graficos Excel BdE/motor» y «Cuadros Excel BdE/motor» (los mismos que usan las apps viejas),
  buscados desde la carpeta de encima de esta; instalada en Aplicaciones, con
  `defaults write es.estudioencuadre.maquetacion-excels raiz "/Volumes/DATOS/Proyectos Codex"`. Ajustes de cada
  módulo aparte (`es.estudioencuadre.maquetacion-excels.graficos` / `.cuadros`).
- **Nombres**: el terminado es el original con «_EXCEL» («G_DO2624_01_EXCEL.xlsx»); la app lo pide a los motores con
  la variable `BDE_SUFIJO_EXCEL=_EXCEL` (las apps viejas siguen con « EXCEL»; los motores reconocen los dos). El .ai
  lleva el nombre del original («G_DO2624_01.ai»). Los dos, junto al original del autor.
- **Tarjeta «Illustrator y Google Drive»** (gráficos): tras «Guardar como EXCEL» (o «Elegir EXCEL terminado…»),
  «Generar .ai» saca la ficha (en `~/Library/Application Support/Maquetacion Excels BdE/fichas`), dibuja el .ai con
  `dibujar_ficha.jsx` y `plantillas/Plantilla Graficos.ait` y lo deja abierto en Illustrator (si ya existía, pregunta
  antes de sustituirlo); «Subir a Google Drive» copia el «_EXCEL» y el .ai a la carpeta elegida de Google Drive para
  escritorio (hay que instalarlo; decisión del usuario).
- Pendiente: el .ai de los cuadros (fase 3: el cuadro publicado se pegó desde un PDF, 1.488 letras sueltas; hay que
  dibujarlo desde una ficha), casos B y C, recuadros. Excel Planos: macro dentro de Excel (Mac y Windows) tras
  publicar; la app, como mucho, la llama.

## Decisiones (2026-12-10)

- **Una sola app**: reconoce gráfico o cuadro por el nombre (G_/C_) y usa por debajo los motores de las dos apps.
- **Ficha** (JSON) entre Excel e Illustrator: tipo, idioma, número, título, paneles (título, unidades, leyendas
  con texto y trama/línea), fuente y notas, publicación y color. Sale del EXCEL terminado junto con el PDF.
- **Script de Illustrator nuevo**, copia del V3 de «Graficos Illus BdE» (el original no se toca): abre la
  plantilla, lee la ficha, traslada el dibujo del PDF y pone todos los textos; las ventanas, ya rellenas, solo
  para revisar. Lo máximo automático.
- **Reglas ortotipográficas en el motor de Excel**: el .ai copia los textos tal cual.
- Se ejecuta en el **Mac**, pero el script tiene que funcionar también en el **Illustrator de Windows** (ahí se
  harán correcciones mínimas directamente en el .ai): solo ExtendScript, sin AppleScript ni rutas de Mac.
- Rama `maquetacion-graficos-cuadros-bde` (creada desde `cuadros-excel-bde`, que lleva lo último de las dos apps).

- **Medidas: las de la plantilla**, que es lo que se publica (2026-12-10). El script encaja el gráfico en el panel de
  la plantilla; no copia las medidas del Excel maquetado.
- **El gráfico se dibuja entero en Illustrator desde la ficha** (barras, líneas, ejes, rejilla, textos) con las
  muestras de la plantilla: el PDF de Excel del Mac no sirve para trasladarlo (ver la comparación más abajo). El PDF
  se sigue sacando para la primera corrección.
- **Recuadros**: el script de recuadros no existe; se hace desde cero (decisión mía, a falta de otra del usuario):
  plantilla de recuadros sacada de un .ai publicado, con los mismos nombres de capas que la de gráficos para que el
  mismo código dibuje en las dos. Después de que funcione la de gráficos.

## Casos

- **A**: AUTOR → maquetado → EXCEL + PDF + ficha → .ai.
- **B**: se entrega el PDF de Excel, vuelve el mismo Excel corregido → se parte del corregido (no desde cero) →
  ficha y PDF de nuevo → .ai.
- **C**: correcciones tras el .ai → se corrigen en el EXCEL TERMINADO (la app guarda lo tocado a mano) y a mano en
  el .ai; ayuda propuesta: «Comparar .ai con Excel» (avisa de los textos que no coinciden, no regenera).

## Fases (no se pasa a la siguiente sin aprobarla)

1. Ficha + PDF desde Gráficos (un panel).
2. Script de Illustrator que dibuja desde la ficha: un panel; luego varios paneles, leyendas y tramas.
3. Cuadros (en Illustrator: título y fuente).
3 bis. Recuadros: plantilla nueva desde un .ai publicado.
4. Unir las dos apps en una.
5. Caso B y comparador del caso C.

## Pareja de prueba

`Graficos Excel BdE/Recuadros Memoria Supervision/Español/`: «Graficos AUTOR/Rec_MemoriaSupervision_3.2_G2
EXCEL.xlsx» y su publicado «Graficos ILUSTRATOR/Rec_MemoriaSupervision_3.2_G2.ai» (también en Inglés).

Ojo: las formas del Excel no llevan nombres útiles («CuadroTexto 66», «Rectángulo 2») y quedan restos de la
plantilla («Título gráfico»); la ficha debe salir de la misma identificación que ya hace el motor, no de otra nueva.

## Comparación PDF de Excel (Mac) ↔ .ai publicado (2026-12-10)

Parejas: Rec_IA2025_2.1_G1 (barras verticales con barras de error), Rec_MemoriaSupervision_3.2_G2 (barras
horizontales con trama por punto) y G_IA2025_1.1 (líneas continua, discontinua y punteada; dos paneles). Inventario
con `inventario.jsx` (scratchpad de la sesión): capas, objetos, trazados, colores y textos.

- **Textos del PDF de Excel del Mac: inservibles en Illustrator.** Salen con una codificación propia del subconjunto
  de la fuente («4)651(98…»): todos los textos tienen que salir de la ficha. Sus **posiciones** sí valen.
- **Barras: hay que redibujarlas.** Excel no rellena cada barra: dibuja un rectángulo con su propia trama de píxeles
  («Unnamed Pattern», una por barra) recortado por la forma de las barras. El publicado lleva cada barra como
  trazado con la muestra de la plantilla («Trama puntos», «Trama lineas oblicuas arriba», «Trama franjas
  horizontales»), también punto a punto. Las barras de error vienen dobles (trazo 1,25 pt + relleno; publicado 1 pt).
- **Líneas: también conviene redibujarlas.** Cada serie llega partida en 4 trozos de ~90 puntos, se sale del área
  del gráfico (recortada por máscaras) y **la punteada llega como 74 puntos rellenos**, no como trazo. Las
  discontinuas sí conservan el guion (6,75/2,25). En el publicado las líneas salieron de un PDF de Windows
  (punteada como trazo 2,25/2,25) y solo se pasaron a CMYK.
- **Ejes, marcas y rejilla**: la geometría vale, pero cada uno va en su grupo de recorte y en RGB. Equivalencias:
  RGB 127 0,5 pt → CMYK 50/39/39/21 0,5 pt (ejes y marcas); RGB 166 0,3 pt → CMYK 37/29/29/8 0,3 pt (rejilla);
  verde 125/183/73 → 58/3/87/0; amarillo 255/219/147 → 0/16/50/0; negro → 91/79/62/97 (o spot Negro).
- Documento del PDF en RGB; la plantilla y los publicados en CMYK.
- Los .ai de **Recuadros** publicados no usan «Plantilla Pruebas.ait» (capas «CASTELLANO» y retícula de recuadros);
  los de Gráficos sí (Panel 1-3, leyendas panel N, FUENTES, Colores, «Lineas y tramas dibujos»).

## Pendientes

- **Opciones de exportación a PDF desde Excel** (2026-12-11). En Windows se imprime con la impresora «Adobe PDF»,
  ajuste «Excel» (Excel.joboptions: no incrusta BdE Neue Helvetica, Arial…; «solo fuentes del sistema»), A4, hojas
  activas. Página (Guía gráficos v4, p. 4): vertical, 100 %, 600 ppp, márgenes superior 1,7 cm e izquierdo 1,9 cm,
  el resto 0, sin centrar; la retícula ya los trae. En el Mac no hay impresora Adobe PDF. Probado con el 1.1:
  PDF de Excel → textos revueltos en Illustrator; PDF de Excel → PostScript (cupsfilter) → Distiller con
  Excel.joboptions → textos convertidos en dibujo (ningún marco de texto) y página en Carta si no se fuerza A4.
  **Decisión (usuario, 2026-12-11): el PDF del Mac, sacado desde Excel, solo sirve para comprobar medidas; el .ai
  se dibuja entero desde la ficha.**
- **Excel Planos** (otra conversación, carpeta `Excel Planos`): el plano de datos de cada gráfico se sacará desde
  esta app, AL FINAL, tras las fases de aquí (macro VBA común Windows/Mac que la app llama). Tenerlo en cuenta en la
  ficha: los datos de las series ya estarán ahí.

## Fase 1: `ficha.py` (2026-12-10)

`python3 ficha.py «… EXCEL.xlsx» [salida.json]`. Solo lee; usa el motor de Gráficos (`MOTOR_GRAFICOS` para otra
ruta) sin modificarlo. Lleva: número, continuación, título, cabecera del recuadro, fuente y notas (separadas, con
cursivas/negritas/superíndices como trozos), y por panel: título, unidades (también las que van dentro del gráfico
y las del final del eje en barras horizontales), grupos (barras/líneas…, dirección, agrupación, hueco, solape, eje
secundario), series (estilo de la guía —Negro, Verde, Amarillo, Naranja, Azul, Rosa, Marrón—, también por punto;
valores; barras de error; etiquetas de datos; anotaciones tomadas de un rango de celdas), ejes de valores (escala
que pone Excel, formato, rejilla), eje de categorías (textos, números o fechas con las etiquetas calculadas como
Excel: desde el mínimo del eje, cada «majorUnit» meses), leyenda y textos interiores con posición relativa.
`herramientas/inventario_ai.jsx`: inventario de un .ai o PDF abierto en Illustrator (capas, objetos, colores, textos).

Probado con las tres parejas: estilos de series, escalas, fechas, categorías, leyendas y notas iguales que en el
publicado. Lo que no coincide son **correcciones hechas después en el .ai** (títulos reescritos, «EEUU»,
«Índices», «país», «Tasa de variación (%)», escala del 1.1 b de −20 a 140 en vez de −10 a 130, anotaciones
fusionadas). **Reglas confirmadas por el usuario (2026-12-10), para TODOS los gráficos y cuadros** (en el motor de Excel): título de panel de recuadro «1.a␣␣» y no
«1.»; llamadas «(a) (b)» sin coma; espacio fino antes de «%» («10 %» con U+200A en el .ai); guion duro U+2011
(«Case‑Shiller») frente a guion normal en el .ai.

Pendiente en la ficha: flechas y líneas dibujadas (y las guías de las anotaciones), posición de etiquetas de datos
y anotaciones, marcadores, áreas y tartas/anillos (sin probar), recuadros con varios gráficos.

## Fase 2: `dibujar_ficha.jsx` (2026-12-10, en curso: barras verticales y horizontales, líneas con la plantilla de Gráficos)

Script de Illustrator (solo ExtendScript, también para Windows). Abre la plantilla, dibuja desde la ficha y guarda
el .ai. Desde la app o una prueba: `$.global.BDE_FICHA`, `BDE_PLANTILLA`, `BDE_SALIDA` y `BDE_PRUEBA` (sin avisos
en pantalla); sin ellas, pide los archivos con ventanas.

- `plantillas/Plantilla Recuadros.ai`: sacada del Rec_IA2025_2.1_G1 publicado, sin el contenido del gráfico (capas
  CASTELLANO y «BdeE Reticula Oficial», tramas, estilos de línea, tintas planas, retícula de 172 mm).
- Medidas de la plantilla de recuadros (mm), sacadas del publicado: «Gráfico N» → título 3,38; título → título del
  panel 7,51 (+3,387 por cada línea más, 9,6 pt); panel → unidades 5,89; unidades → área del gráfico 3,71; área →
  categorías 1,76; categorías → FUENTE 9,37; texto de los valores → eje 2,27; marcas 0,76 (valores, «in») y 1,57
  (categorías, «cross»); remate de las barras de error 1,61. Letras: Roboto Regular 8 (número, título, panel),
  7 (unidades y ejes); FUENTE Roboto Light 7,5 con tracking 10 (rótulo y letras de nota en Medium, sangría 8,5 pt).
  Ejes 0,5 pt CMYK 50/39/39/21; rejilla 0,3 pt CMYK 37/29/29/8; barras de error 1 pt «Negro linea».
- Barras: la muestra de trama de la plantilla como relleno (el estilo gráfico del mismo nombre la pone en el trazo).
  Sin división de palabras en títulos y FUENTE.
- Rec_IA2025_2.1_G1 dibujado: mismas x que el publicado (eje a 5,13 mm, ancho 166,96 frente a 167,05); lo de
  debajo del título baja una línea porque el título del Excel tiene dos (el publicado se corrigió después).
- Barras horizontales (Rec_MemoriaSupervision_3.2_G2, del «… EXCEL.xlsx» de la app; los TERMINADOS de Memoria se
  hicieron a mano antes de la app): categorías a la izquierda alineadas a la derecha (eje a 2,27 de la más larga),
  primera categoría abajo; números del eje debajo, centrados, a 1,76; marcas 0,76; una trama por barra
  (`estilos_por_punto`); etiquetas de datos («outEnd») a 2,1 del final de la barra, Roboto 6,5; unidades al final
  del eje, debajo de los números (3,85) y a la derecha; sin unidades encima, el área del gráfico a 9,36 de la
  última línea del título. Dibujado: área arriba a 12,43 (igual que el publicado), eje a 48,27 (48,39).
  Diferencias, del Excel de la app: alto del área 39,2 mm (publicado 52), hueco entre barras 150 % (100), «%» en
  los números del eje y en las etiquetas además de en las unidades (el publicado, solo en las unidades) y título
  «Cuota de mercado por sector de actividad» (el de «Gráfico 2⏎…» del autor; el publicado lleva el que la app puso
  como título del recuadro).
- `ficha.py`: «Gráfico N⏎título» encima del gráfico da el número y el título (no un título de panel); el otro
  título pasa a `cabecera_recuadro`, con aviso. Las etiquetas de datos llevan `formato` y `cuerpo`.
- `%` con formato de porcentaje: espacio fino U+200A delante en castellano, pegado en inglés.
- G2, después: el título lo arregla ya el motor (`grafico_n_sin_subtitulo`: en un recuadro de un solo gráfico,
  «Gráfico N⏎subtítulo» que repite palabras del título queda en «Gráfico N», con aviso). Alto del área y hueco entre
  barras no se tocan: valen las posiciones del Excel colocado, no las del .ai publicado (se colocó a mano). El «%»
  repetido se quita en el .ai: números del eje y etiquetas sin «%» cuando las unidades del panel lo llevan (el
  Excel no se toca). Dos decimales en las etiquetas: regla de la guía, se dejan.

### Plantilla de Gráficos (`plantillas/Plantilla Graficos.ait`, copia de «Graficos Illus BdE/Plantilla Pruebas.ait»)

Si la plantilla tiene la capa «GRÁFICOS-CUADROS», `principal()` va a `principalGraficos`:

- Banda de título: grupo «Título» > «Textos» («Gráfico N» y el título); se deja visible el fondo de 1, 2 o 3 líneas
  según las líneas del título (`ajustarAlto` agranda antes el marco a 200 mm para contarlas bien). La guía
  horizontal de la marca «Base del título del panel» del fondo visible es la línea base del título del panel 1: se
  baja lo que baja respecto a la del fondo de 1 línea (se usa el trazado horizontal más largo de la marca: la del
  fondo de 1 línea trae un trazado suelto de longitud cero a −77,57 mm).
- Vertical: todo desde el Excel colocado, contado desde el título del panel 1. Horizontal: el área del gráfico del
  Excel; títulos, leyenda y FUENTE en la x de la plantilla.
- Paneles: capas «Panel N» con su marco «X.a/X.b/X.c Título del panel» (estilo de párrafo y «Color del tema»);
  leyenda con los elementos de la plantilla («Leyenda k» y «Texto leyenda k», 4,94 mm de separación), el primer
  texto arriba al nivel del área del gráfico; unidades a −0,19 del eje y 3,71 por encima del área.
- Líneas con los estilos gráficos de la plantilla y máscara de recorte al área; eje de fechas como Excel
  (x = xEje + (v − min + ½·entre)/(max − min + entre)·ancho); eje secundario.
- Anotaciones: a la derecha del punto (1 mm) más el desplazamiento del Excel (dx·ancho, −dy·alto del gráfico);
  línea guía hasta el borde más cercano del texto, 0,5 pt, color del eje.
- FUENTE y notas en «FUENTE: SIN BOTÓN» con los estilos «Fuente»/«Notas»; el grupo «Filete Inferior» se baja con su
  guía «Límite texto» al final del texto.
- G_IA2025_1.1 dibujado: banda de 2 líneas, dos paneles de líneas con fechas, leyendas, seis anotaciones con guía,
  FUENTE y notas.

- G_IA2025_1.2 (barras con rombos y rayas encima, categorías en dos niveles): la ficha lleva `niveles` en el eje
  de categorías (multiLvlStrRef: cada grupo con su primera y última categoría) y el estilo de las series solo de
  marcadores por su color. El script dibuja los marcadores (rombo, raya, círculo, triángulo; si no, cuadrado; el
  tamaño de Excel en pt es el ancho) con el color de la muestra «<Estilo> linea», también en la leyenda (centrado
  en la muestra, que se oculta); la muestra de leyenda de una barra lleva el estilo gráfico «<Estilo> trama»; los
  niveles van centrados debajo de sus categorías, con separadores desde el eje hasta el final de su nivel (entre
  grupos, hasta el final del último). El PDF de Excel del Mac pinta mal los marcadores (también el del autor): el
  .ai sale de la ficha. Colores: los del orden de la guía (barra negra; el publicado, amarillo, se hizo a mano).

- Tipos nuevos (2026-12-10), uno por gráfico del Informe Anual:
  - **G_IA2025_1.20, barras apiladas**: cada serie desde lo acumulado en su categoría (positivos arriba, negativos
    abajo, desde 0; al 100 % sobre el total). Leyenda a un lado: las apiladas al revés, como Excel. Líneas con el
    grosor del Excel (2,25 pt; el estilo de la plantilla trae 1). **Cruce de los ejes**: `crosses/crossesAt` va en
    las unidades del eje que se cruza; el cruce del eje de valores se lee en el eje de categorías (antes se leía el
    «crossesAt 1» del eje de valores, que es la categoría 1, y el eje salía a la altura de 1).
  - **G_IA2025_1.7, áreas apiladas**: la serie invisible solo suma (la base de una banda); recortadas al área.
    `lineas_dibujadas` de la ficha: conectores y líneas dentro del gráfico (userShapes), con grosor, color y trazo,
    donde estaban en el Excel.
  - **G_IA2025_1.15, eje derecho visible**: línea, marcas y números a la derecha con su escala; los números de los
    ejes desde el mínimo (−50, −30…), no redondeados al paso. Categorías: «&amp;» y demás entidades convertidas,
    espacios del autor al empezar o acabar cada línea quitados, y partidas por los espacios si no caben en su hueco
    (como Excel). Leyenda: las entradas de la leyenda de Excel (sin las borradas), cada nombre una vez.
  - **G_IA2025_1.17, etiquetas en barras verticales**: centradas, por fuera del final de la barra a 2,1 mm (abajo
    si es negativa; en las apiladas, en el centro de su trozo); Roboto 6,5. Eje de valores oculto en el Excel: sin
    línea, marcas ni números.
  - Líneas dibujadas por el autor: el motor respeta ya su trazo (petición del usuario, 2026-12-10); en el .ai, los
    guiones de Excel en múltiplos del grosor (dash 4:3, sysDash 3:1, sysDot 1:1, lgDash 8:3…).
  - **G_IA2025_1.10, anillo**: la ficha lleva de cada tarta o anillo sus `categorias`, la trama de cada porción
    (`estilos_por_punto`, de los dPt), `agujero` (holeSize) y `angulo` (firstSliceAng), y las etiquetas movidas a
    mano (`sueltas`: x, y en fracciones del gráfico; None si se borró). El script dibuja las porciones desde las 12 en
    el sentido de las agujas, las etiquetas en el centro del aro (a 0,6 del radio en las tartas) más su
    desplazamiento, sin «%» si va en las unidades, y la leyenda con una entrada por porción.
  - **G_IA2025_1.31**: (a) **dispersión**: eje X de valores abajo y eje Y a la izquierda, cada uno cruzado por el
    otro donde dice el Excel; números «low» en el borde del área; marcadores con su estilo por punto, líneas (la
    diagonal) recortadas, anotaciones con guía y **títulos de los ejes** (la ficha los lleva en cada eje: `titulo`,
    `titulo_rel` x, y en fracciones del gráfico, `titulo_giro`) donde estaban. (b) **barras en un eje de fechas**:
    en unidades de su base (meses: cada barra en su mes), y etiquetas giradas (`giro_etiquetas`: −90 de Excel →
    de abajo arriba). «Otros» y demás colores: los de la guía por orden; se revisan a mano (usuario, 2026-12-10).
- Prueba de toda la cadena (2026-12-16; antes `hacer.sh` en el scratchpad, que se perdió):
  `herramientas/probar.sh <…/Graficos AUTOR/N.xlsx> [id_publicacion] [dibujar]`. Motor (empezar, pasos 1-5,
  terminar) → «N EXCEL.xlsx» → ficha → dibujo con la plantilla → «N.ai» y PNG del dibujado y del .ai publicado
  (si existe en «Graficos ILUSTRATOR»), todo en la carpeta «Graficos APP» hermana de la de AUTOR. Publicación por
  defecto: documentos-ocasionales-y-de-trabajo; «dibujar», sin el motor.
- **Comparar también con el Excel** (2026-12-16, petición del usuario): el Excel terminado y el .ai deben llevar la
  misma información y parecerse a la vista (correcciones por PDF del Excel o por .ai: el otro se pone al día).
  `probar.sh` saca además «N-EXCEL.png» (PDF del Mac de la hoja del gráfico, solo para comparar). Con lo
  publicado no cuentan como error los textos corregidos después ni las distancias (colocado a mano).
- **Puntos con atributos** (2026-12-16, G_DO2624_01, panel 1.b): Excel escribe a veces `<c:pt idx="2"
  formatCode="General">`; el motor y la ficha solo leían `<c:pt idx="2">` y la escala automática de las barras
  apiladas salía con la mitad de los datos (0-18 de 2 en 2 en vez de 0-25 de 5 en 5, y la barra se salía). Ahora
  admiten atributos en todas partes.
- **Categorías de dos niveles sin etiquetas de varios niveles** (`noMultiLvlLbl`, 2026-12-16, G_DO2624_01 c):
  Excel junta el texto del nivel de fuera solo a la primera categoría de su grupo («Falta de personal cualificado
  PYMEs», las otras dos sin «PYMEs»). El motor (`etiquetas_categorias`) se lo ponía a todas, y la ficha y el .ai
  también; corregido en el motor (sirve también para medir si caben).
- **G_DO2624_02** (2026-12-16): una categoría vacía (el hueco entre grupos del 2.c) paraba el script («Illegal
  Argument» al alinear un texto vacío): ya no. En el motor (ver su README): intervalo fijado cuando el autor fija el
  máximo o el mínimo (opción A) y alto de la leyenda con la regla de la plantilla del .ai (4,94 mm por entrada).
  Queda la diferencia del 2.a: entradas de 1 a 3 líneas; Excel da a todas el hueco de la más alta.
- **Color del tema** (2026-12-16, G_DO2624_01): la ficha lleva `color_pastilla` (la pastilla del Excel) y el script
  cambia con él la tinta «Color del tema» de la plantilla (banda, filetes, «Gráfico N», títulos): FFE0C9 → Naranja
  (DO), B3D9FF → Azul, F3CED3 → Rojo/Cobre, CECDB7 → Marrón, BAFFFC → Celeste, D9D9D9 → Gris (valores del V3).
- **Paneles lado a lado y más de 3** (2026-12-16, G_DO2628_01, 2×2 de dispersión): la plantilla trae 3 capas de
  panel con los títulos en la primera columna. El script crea «Panel 4»… copiando la «Panel 3» (título «X.d» y sus
  leyendas), mueve cada título a su columna (`titulo_caja_mm` x) y pone en fila, de izquierda a derecha, la leyenda que
  el Excel tiene debajo del trazado (`leyenda.rel` y > 0,5), midiendo el texto real (el cuadro de área mide todo su ancho).
- **Cruce del eje fuera de la escala** (2026-12-16, G_DO2628_01 c y G_DO2628_03): «cruza en 0» con la escala de 40 a
  140 o de 6 a 9 dibujaba el eje fuera del trazado; Excel lo pone en el extremo, y el script también (barras, líneas
  y dispersión).
- **Resto de gráficos de los DO** (2026-12-16): G_DO2628_01, 02, 03 y A_DO2628_G_01 hechos; listado de lo que la app
  cambia respecto al AUTOR en `Documentos Ocasionales/Español/Graficos APP/Modificaciones.md`. El PDF del Excel del
  Mac descoloca o pierde los puntos de las dispersiones grandes y los marcadores de las líneas (también con el Excel
  del autor): no sirve para comparar esos.

## Documentos Ocasionales (desde 2026-12-10)

Carpeta `Documentos Ocasionales/` aparte de las de Gráficos y Cuadros Excel BdE, para no mezclar: por idioma
(`Español`, `Ingles`), `Graficos AUTOR` / `Graficos TERMINADOS` (Excel, PDF y ficha) / `Graficos ILUSTRATOR` y lo
mismo para `Cuadros`.

Material de prueba (2026-12-16), copiado de `~/Desktop/Cuadros  y Graficos BdE` con el número del documento en
el nombre. AUTOR = el Excel que mandó el autor; TERMINADOS = el hecho a mano en su día; ILUSTRATOR = el .ai
publicado. Así se compara cómo deja la app cada gráfico/cuadro.

- **DO2624 Hess-Posada** (uso de la IA; en el escritorio, `Documentos Ocasionales/2624_Hess-Posada`):
  `G_DO2624_01…05`. AUTOR ← `CopiaSeguridad/29-09-2026/Gráfico_N.xlsx` (hay también un `Gráfico_5_v2`, no
  copiado); TERMINADOS ← `DO26XX_Hess-Posada TERMINADOS/G_DO26XX_0N`; .ai ← `Graficos/`. Inglés: solo el
  terminado traducido (`INGLES/COPIASEGURIDAD/GIng_DO26XX_0N`) y sus .ai: para probar la traducción.
  El usuario quitó (2026-12-16) los 03, 04 y 05 en español y en inglés: eran imágenes pegadas en el Excel, no gráficos.
  Los AUTOR 01 y 02 de aquí y los 02 y 03 del DO2628 los «reseteó» el usuario (13:01-13:02) para ver qué
  cambia la app.
- **DO2628 Basso-Denis-García Miralles-Labeaga** (microsimulador de pensiones; `26XX_Basso-…`): los del autor
  están en `CopiaSeguridad/03-11-2026` (la carpeta «ORIGINALES» no lo es: su 01 y su anejo son iguales a los
  terminados). Gráficos: `G_DO2628_01` ← G1_rentasObsSimul (se publicó partido en 01 y 01_cont: el 01_cont no
  tiene AUTOR propio), `02` ← G2_resultadosMNL, `03` ← G3_dumEdadProcIng, `A_DO2628_G_01` ← GA1_propAltas….
  Cuadros (por el título): `C_DO2628_01` ← C1_resultadosMNL_1, `02` ← C2_parProcIng…, `03` ← C3_MNLsimple,
  `04` ← C4_agregadosPensiones2021; C1_resultadosMNL_2 no se publicó.
- **DO2621/2622 González-Linares**: sin Excel del autor (mandó PowerPoint y PNG); no sirve.

Páginas publicadas, juntas para comparar al final (de `bde.es/f/webbe/SES/Secciones/Publicaciones/
PublicacionesSeriadas/DocumentosOcasionales/26/Fich/do26NN.pdf`; inglés `…/Files/do26NNe.pdf`):
`Español/DO2624_graficos_publicados.pdf` (5 págs.), `Ingles/DO2624_charts_published_Ing.pdf` (5),
`Español/DO2628_graficos_cuadros_publicados.pdf` (8: Gráfico 1 en dos páginas, Cuadros 1-4, Gráficos 2, 3 y A.1;
la del Cuadro 2 lleva también el Gráfico 3).

## Reglas comunes en los motores (2026-12-10)

Puestas en los dos motores (petición del usuario): espacio fino U+200A entre cifra y «%» (antes, el de no
separación), «(a) (b)» sin coma y guion normal en vez del duro U+2011. Gráficos: `reglas_comunes`,
`reglas_comunes_hoja` (al final del paso 1, en todos los textos de la hoja del gráfico), `orto_texto` y
`nombre_leyenda`. Cuadros: `corregir_texto` y las regex del «%». «1.a␣␣» en recuadros ya lo hacía el motor de
Gráficos. Comprobado: el 2.1_G1 maquetado de nuevo y dibujado sale con «1.a  … Case-Shiller … (a) (b)» y «95 %».
