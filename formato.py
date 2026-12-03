# Arregla la estructura de capítulos de un EPUB antes de convertirlo para el
# Kindle. Corre dentro de Calibre:
#   calibre-debug formato.py <entrada.epub> <salida.epub>
#
# Muchos EPUB marcan "CAPÍTULO 3" como un párrafo común: el Kindle no empieza
# página nueva y el encabezado se ve como texto. Aquí:
#   - un párrafo cuyo texto completo es un encabezado ("Capítulo 3", "CAPÍTULO
#     UNO", "Parte II", "Prólogo"...) pasa a ser título de capítulo;
#   - el párrafo corto que lo sigue, si parece nombre (sin punto final), pasa a
#     ser su subtítulo;
#   - si el encabezado quedó suelto al final de un archivo (el EPUB se partió
#     ahí), se mueve al inicio del siguiente, junto a su nombre;
#   - el capítulo empieza en página nueva, salvo que ya abra archivo.
# No se cambia ninguna palabra del texto. Imprime cuántos cambios hizo.
import re
import sys

from calibre.ebooks.oeb.base import XHTML_NS
from calibre.ebooks.oeb.polish.container import get_container

H = '{%s}' % XHTML_NS
BLOCKS = {H + 'p', H + 'div'}
INLINE = {H + t for t in ('b', 'strong', 'i', 'em', 'span', 'a', 'br', 'small', 'big', 'u', 'sup')}
HEADING = re.compile(
    r'^(?:(?:cap[ií]tulo|chapter|parte|part|libro|book)\s+(?:\d+|[ivxlcdm]+|[a-záéíóúñ]+)'
    r'|pr[oó]logo|ep[ií]logo|prologue|epilogue|introducci[oó]n|introduction)[.:]?$',
    re.I,
)
CSS = '''
h2.k4all-capitulo { text-align: center; font-size: 1em; font-weight: normal; letter-spacing: .15em;
  text-indent: 0; margin: 3em 0 .4em; }
h2.k4all-salto { page-break-before: always; break-before: page; }
h3.k4all-titulo { text-align: center; font-size: 1.35em; font-weight: bold; text-indent: 0; margin: 0 0 2em; }
'''


def text(e):
    return re.sub(r'\s+', ' ', ''.join(e.itertext())).strip()


def simple(e):
    """Párrafo sin bloques adentro (solo texto con formato)."""
    return e.tag in BLOCKS and all(child.tag in INLINE for child in e)


def is_heading(e):
    t = text(e)
    return simple(e) and 0 < len(t) < 40 and HEADING.match(t)


def next_content(e):
    """El siguiente hermano con texto, saltando párrafos vacíos."""
    n = e.getnext()
    while n is not None and n.tag in BLOCKS and not text(n) and not len(n.xpath('.//*[local-name()="img"]')):
        n = n.getnext()
    return n


def first_content(body):
    for child in body:
        if text(child) or len(child.xpath('.//*[local-name()="img"]')):
            return child
    return None


def looks_like_title(e):
    t = text(e)
    return e is not None and simple(e) and 0 < len(t) <= 90 and not t.endswith(('.', ',', ';', ':', '…'))


def main(src, dst):
    c = get_container(src, tweak_mode=True)
    names = [n for n, _ in c.spine_names]
    stats = {'capitulos': 0, 'nombres': 0, 'movidos': 0}
    touched = set()

    # 1) Encabezados sueltos al final de un archivo: al inicio del siguiente.
    for i, name in enumerate(names[:-1]):
        body = c.parsed(name).find(H + 'body')
        if body is None or not len(body):
            continue
        last = None
        for child in body:
            if text(child):
                last = child
        if last is not None and is_heading(last) and next_content(last) is None:
            nxt = c.parsed(names[i + 1]).find(H + 'body')
            if nxt is None:
                continue
            body.remove(last)
            last.tail = None
            nxt.insert(0, last)
            touched.update((name, names[i + 1]))
            stats['movidos'] += 1

    # 2) Encabezados y nombres de capítulo como títulos.
    for name in names:
        root = c.parsed(name)
        body = root.find(H + 'body')
        if body is None:
            continue
        opening = first_content(body)
        for e in list(body.iter(H + 'p', H + 'div')):
            if not is_heading(e):
                continue
            first = e is opening
            e.tag = H + 'h2'
            e.attrib.clear()
            e.set('class', 'k4all-capitulo' if first else 'k4all-capitulo k4all-salto')
            stats['capitulos'] += 1
            n = next_content(e)
            if looks_like_title(n) and not is_heading(n):
                n.tag = H + 'h3'
                n.attrib.clear()
                n.set('class', 'k4all-titulo')
                stats['nombres'] += 1
            touched.add(name)

    # 3) Estilo de los títulos en cada archivo tocado.
    for name in touched:
        root = c.parsed(name)
        head = root.find(H + 'head')
        if head is None:
            continue
        style = head.makeelement(H + 'style', {'type': 'text/css'})
        style.text = CSS
        head.append(style)
        c.dirty(name)

    c.commit(dst)
    print('capitulos=%(capitulos)d nombres=%(nombres)d movidos=%(movidos)d' % stats)


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
