# Excel Planos: paso a paso (a mano)

Sacado del vídeo tutorial `Excel planos.Tutorial.mp4` (01/07/2025). Entre corchetes, el minuto del vídeo donde se
ve cada paso. El ejemplo es el gráfico 1 del artículo del Boletín «Efecto regulación», con dos paneles.
Donde el vídeo y las plantillas no coinciden, mandan las plantillas, que son más recientes.

**Para qué sirve el Excel plano**: para que quien lo descargue pueda **consultar el dato de cada leyenda y cada
fecha** del gráfico. No es para replicar el gráfico, así que solo lleva lo que se ve dibujado. [01:43]

## Antes de empezar

- Plantillas en la carpeta de recursos (carpeta de plantillas de la imagen 2024): **`ExcelPlanos2025.xlsx`**
  (castellano) y **`ExcelPlanos2025_Ing.xlsx`** (inglés). [00:41]
- Partes de la plantilla (hoja **D1**) [01:07]:
  - **A1**: publicación y título del artículo.
  - **A2**: «Gráfico X».
  - **A3**: título del gráfico (combinada A3:A7).
  - **A8**: «FUENTE: …» o «FUENTES: …» y las notas (combinada A8:A47).
  - Para cada panel: título del panel (fila 2), unidades (fila 3), leyendas (fila 4) y, debajo, las fechas (o lo
    que haya en el eje X) con sus datos.
- Plantillas arregladas el 11/12/2026: las dos traen 2 decimales en todos los datos (la de inglés, también las
  fechas en inglés) y ya no tienen vínculos a otros libros.
- El 95 % de los casos son gráficos de artículos del Boletín. Para otra publicación solo cambia el título de A1.

## 1. Guardar con su nombre [02:54]

Abre la plantilla y guárdala con este nombre: **publicación + año + periodo _ título corto _ número de gráfico**.

- Ejemplo: `AB253TR_EfectoRegulacion_01.xlsx` (AB = artículo del Boletín, 25 = 2025, 3TR = tercer trimestre,
  EfectoRegulacion = título del artículo, 01 = gráfico 1).

## 2. Título del artículo en A1 [03:47]

1. Busca el título del artículo. Suele venir en el correo que nos mandan.
2. Si no viene: carpeta de publicaciones → carpeta de Olga (con mucho cuidado) → abre el Word del artículo y
   copia el título.
3. Pégalo en A1, en la 2.ª línea, debajo de «BOLETÍN ECONÓMICO DEL BANCO DE ESPAÑA:» (con dos puntos,
   como en la plantilla).
4. Cierra el Word **sin guardar** y cierra también su carpeta, por si acaso.

## 3. Ajustar A1 a todo el ancho [04:44]

La celda A1 combinada tiene que llegar **hasta la última columna del plano**: con 18 paneles, hasta el panel 18.
Con 2 paneles, descombina y vuelve a combinar hasta donde llegue el segundo. Así el título queda centrado.
**Este paso se suele hacer mal.**

## 4. Número y título del gráfico [05:44]

1. En **A2** pon el número: «Gráfico 1».
2. En el Excel del gráfico, busca el título. Puede estar escrito directamente en un cuadro de texto o tomarse de
   una celda (en el ejemplo, la celda A5 de la hoja D2). Mira siempre adónde te lleva.
3. Copia el título en **A3**.

## 5. Fuentes y notas [06:17]

1. Las fuentes del gráfico siempre están en el mismo sitio. Cópialas en **A8**, con las notas debajo
   («a. …», «b. …»).
2. Usa **FUENTE** si se cita una sola entidad y **FUENTES** si se citan varias. «INE y Banco de España» lleva
   FUENTES. «Banco de España, con datos del INE» lleva FUENTE, porque lo que va detrás de «con datos de» o «a partir
   de» no cuenta, y lo que va entre paréntesis tampoco. Es la misma regla de las apps de Gráficos y Cuadros.
3. La fuente y las notas acaban siempre en punto.

## 6. Cada panel

Repite estos pasos para cada panel. Deja una columna estrecha vacía entre un panel y el siguiente.

### 6.1 Título del panel [06:54]

1. Mira siempre de dónde sale el título del panel. En los datos puede haber 18 paneles y no está claro cuál es el
   tuyo.
2. Cópialo en la fila 2 («1.a  …»), combinado sobre las columnas del panel.
3. **Novedad: no alinees a mano la primera letra del título con la fila de abajo.** Con otra resolución de
   pantalla se descuadra, y a veces se olvida. El título queda tal cual. [07:22]

### 6.2 Unidades [08:35]

1. En la fila 3, copia las unidades del eje izquierdo detrás de «Unidades escala izda.: ».
2. Si el panel tiene eje derecho, haz lo mismo en «Unidades escala dcha.: ». Si no lo tiene, **borra** esa celda.
3. Si las unidades ocupan poco, puedes bajar un poco el alto de la fila para que quede mejor. [13:46]

### 6.3 Mirar el panel dibujado [08:58]

Fíjate en dos cosas:

- **Desde qué fecha hasta qué fecha** se dibuja (en el ejemplo, de marzo de 2024 a febrero de 2025).
- **Cuántas leyendas** tiene (en el ejemplo, 6).

**Solo van las leyendas que aparecen en el gráfico dibujado.** Aunque en los datos haya 18 series, si el gráfico
muestra 6, se ponen 6. Inserta o borra columnas de leyenda hasta tener las que hacen falta.

### 6.4 Fechas (eje X) [09:44]

1. Mira qué datos tiene seleccionados el gráfico (Seleccionar datos).
2. Copia **solo las fechas que se ven en el gráfico**. Si en los datos hay años anteriores (2018, 2020, 2021…)
   que no se dibujan, no se copian.
3. Formato: **la fecha completa**, si el dato la tiene. Aunque el eje diga «mar-24», el plano lleva
   «31-mar.-2024», porque da más información a quien lo descargue. [10:29]
4. Ancho de la columna: con un poco de espacio, pero sin dejar un hueco grande. Si queda muy pegada, ábrela un
   poco. [11:01]

### 6.5 Leyendas y datos [11:36]

1. Escribe o copia el texto de cada leyenda en la fila 4.
2. Copia los datos de las series y pégalos **directamente** debajo. Ya no se pasan por el Word, como se hacía
   antes.
3. Se pegan con todos sus decimales. Si alguien quiere la cifra completa, la ve pinchando en la celda.
4. **Novedad: siempre 2 decimales.** Antes se ponía 1 decimal, o 2 si había un «0,0…». Ahora es siempre 2, sin
   ir buscando cifras. [11:48]
5. Comprueba que están todas las leyendas que tienen que estar. [13:10]

### 6.6 Paneles con el eje en dos niveles [14:08]

A veces el eje tiene dos alturas, por ejemplo años que agrupan meses, o años con un texto encima. La persona que
mira el plano tiene que saber qué está viendo, así que **esos textos también se pasan**:

1. Copia las columnas del nivel de arriba (años, etc.) al plano, delante de la columna de fechas.
2. Si salen con formato de fecha, ponles formato **General**. [15:27]
3. **Combina y centra** cada grupo sobre las filas que abarca, para que se entienda sin mirar el gráfico.
   [15:53]
4. Si alguna columna queda demasiado ancha, estréchala un poco. [16:33]

## 7. Limpiar [17:19]

- Borra las columnas de leyenda que hayan sobrado.
- Las columnas vacías que no sirven también se pueden quitar. No es grave dejarlas si separan bien un apartado
  de otro.

## 8. Zoom y guardar [17:47]

Deja el Excel con el **zoom normal**. Si hay muchos paneles, que se salgan por la derecha, pero **no lo guardes
alejado**: no se ve nada y queda fatal. Guarda.

## 9. Plano en inglés [18:23]

1. Copia el Excel plano en castellano a la carpeta de inglés y añade **`_Ing`** al nombre
   (`AB253TR_EfectoRegulacion_01_Ing.xlsx`).
2. Ten a mano el **título del artículo en inglés**, porque la macro lo pide. [19:16]
3. Ejecuta la macro: **Control + Mayúsculas + M**.
   - Escribe el título del informe en inglés para A1. Para el salto de línea, escribe una barra **/**. Ejemplo:
     `ECONOMIC BULLETIN OF BANCO DE ESPAÑA/Título del artículo`.
   - Acepta. A veces da un error, pero lo que ha hecho se queda hecho. [20:04]
4. La macro cambia sola:
   - el título de A1;
   - «Gráfico» → «Chart»;
   - el formato de las fechas;
   - «Unidades escala…» → «Units left-hand scale…».
5. **A mano**, con el gráfico en inglés delante, cambia [20:30]:
   - el título del gráfico;
   - las fuentes y las notas;
   - los títulos de los paneles;
   - las unidades, si hace falta;
   - las leyendas y cualquier otro texto que siga en castellano.
6. El plano en inglés no debería llevar más de **5 minutos**.

## Repaso final

- [ ] Nombre del archivo correcto (y `_Ing` en el inglés).
- [ ] A1 con el título del artículo y combinada hasta la última columna.
- [ ] Número y título del gráfico; FUENTE o FUENTES según las entidades citadas, y fuente y notas acabadas en punto.
- [ ] Cada panel: título (sin alinear a mano), unidades izda./dcha. (sin la dcha. si no hay eje derecho).
- [ ] Solo las leyendas dibujadas y solo las fechas que se ven, con la fecha completa.
- [ ] Datos con 2 decimales.
- [ ] Ejes de dos niveles: niveles de arriba copiados, combinados y centrados.
- [ ] Sin columnas sobrantes y guardado con zoom normal.
