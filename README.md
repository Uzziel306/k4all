# Kindle 4 All

App para Mac que pasa tus libros EPUB al Kindle por USB, **revisados con antivirus**, y te deja ver y ordenar lo que hay en el Kindle arrastrando portadas.

## Instalar

En Terminal, pega esta línea y presiona Enter:

```bash
curl -fsSL https://raw.githubusercontent.com/Uzziel306/k4all/main/instalar.sh | bash
```

El script baja el último instalador, verifica su huella SHA-256, copia la app a Aplicaciones y la abre. No usa `sudo` ni Homebrew. La primera vez, un asistente:

- descarga las firmas del antivirus (ClamAV viene incluido, unos 110 MB);
- instala [Calibre](https://calibre-ebook.com) desde su página oficial si no lo tienes, solo después de verificar que lo firmó su autor y que Apple lo notarizó.

También puedes bajar `Kindle-4-All.dmg` de [Releases](https://github.com/Uzziel306/k4all/releases) y arrastrar la app a Aplicaciones. Como la app no está firmada por Apple, macOS pedirá autorizarla una vez en *Ajustes → Privacidad y seguridad → Abrir de todos modos*.

**Requisitos:** Mac con chip Apple (M1 o más nuevo) y macOS 14 o más nuevo. Funciona con Kindles de cualquier modelo (MTP en los nuevos, disco USB en los viejos).

## Qué hace

- **Doble chequeo de cada libro** antes de que llegue al Kindle: ClamAV local y el registro público de malware de Team Cymru (por DNS, solo el hash). VirusTotal es opcional.
- **Tu carpeta y el Kindle lado a lado.** Arrastras para enviar, quitar o restaurar; los cambios se juntan en un plan y se aplican en una sola conexión.
- **El Kindle es la fuente de verdad:** lo que tiene se lee del aparato. Cada Kindle se reconoce por su número de serie.
- **Traer a tu carpeta** los libros que están en el Kindle y no en tu Mac (por ejemplo, pasados desde otra Mac): se copian a una cuarentena, pasan el doble chequeo, se convierten a EPUB, se revisan otra vez y solo entonces entran a tu carpeta.
- **Respaldo antes de quitar:** el libro y su página y notas quedan en la Mac, con historial y botón para restaurar.
- **Portadas que sí se ven:** los libros se envían como documento personal y con su portada.
- **Capítulos en su página:** al convertir, los encabezados de capítulo que el EPUB trae como texto común ("CAPÍTULO 3") pasan a ser títulos y empiezan página nueva; si el EPUB se partió entre el encabezado y su nombre, se juntan. El texto no cambia.
- **Lector integrado** para EPUB, AZW3, MOBI, FB2, CBZ y PDF, que recuerda dónde ibas.
- Lo comprado en Amazon se muestra como solo lectura (viene cifrado para tu cuenta).

## Compilar desde el código

Necesitas Xcode Command Line Tools y, solo para compilar, Homebrew con `clamav` y `android-file-transfer-linux`:

```bash
./build-app             # build.noindex/Kindle 4 All.app
./build-app --instalar  # y la copia a /Applications
./build-app --dmg       # y arma build.noindex/Kindle-4-All.dmg con su .sha256
```

`kindle-send` es el script que hace todo el trabajo (revisar, convertir, enviar, respaldar); la app en `app/` solo lo muestra y lo dispara. `./kindle-send --help` lista sus comandos.

## Licencias de terceros

Incluye ClamAV (GPL-2.0), android-file-transfer-linux (LGPL-2.1) y foliate-js (MIT); sus licencias van dentro de la app en `Contents/Resources/licencias`. Calibre (GPL-3.0) no se incluye: se descarga de su sitio oficial.

Kindle es una marca de Amazon; este proyecto no está afiliado a Amazon.
