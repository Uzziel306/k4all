// Lector de Kindle 4 All: abre el libro con foliate-js (EPUB, MOBI, AZW3, FB2,
// CBZ) y le avisa a la app dónde se quedó, para retomar ahí la próxima vez.
// La app sirve estos archivos y el libro por el esquema k4all://.
import './foliate/view.js'

const $ = id => document.getElementById(id)
const post = msg => window.webkit?.messageHandlers?.k4all?.postMessage(msg)

const COLORES = {
    claro: { bg: '#fbfbf8', fg: '#1d1d1f', link: '#0066cc' },
    sepia: { bg: '#f4ecd8', fg: '#3b2f20', link: '#8a5a00' },
    oscuro: { bg: '#1c1c1e', fg: '#e5e5e7', link: '#64d2ff' },
}

// Estilo que se inyecta en el libro: colores del tema y tamaño de letra.
const css = ({ tema, letra }) => {
    const c = COLORES[tema] ?? COLORES.claro
    return `
    @namespace epub "http://www.idpf.org/2007/ops";
    html { color-scheme: ${tema === 'oscuro' ? 'dark' : 'light'}; font-size: ${letra}% !important; }
    html, body { background: ${c.bg} !important; color: ${c.fg} !important; }
    body * { color: inherit; }
    a:link, a:visited { color: ${c.link} !important; }
    p, li, blockquote, dd { line-height: 1.55; hyphens: auto; -webkit-hyphens: auto; }
    img, svg { max-width: 100%; }`
}

let prefs = { tema: 'claro', letra: 100 }
let view

function aplicar() {
    document.documentElement.dataset.tema = prefs.tema
    for (const b of document.querySelectorAll('.tema')) b.classList.toggle('on', b.dataset.tema === prefs.tema)
    view?.renderer?.setStyles?.(css(prefs))
    post({ tipo: 'preferencias', ...prefs })
}

function indice(items, nivel = 0) {
    const ol = document.createElement('ol')
    for (const item of items ?? []) {
        const li = document.createElement('li')
        const a = document.createElement('a')
        a.textContent = item.label?.trim() || '—'
        a.href = '#'
        a.dataset.href = item.href ?? ''
        a.onclick = e => {
            e.preventDefault()
            if (item.href) view.goTo(item.href).catch(console.error)
            cerrarIndice()
        }
        li.append(a)
        if (item.subitems?.length) li.append(indice(item.subitems, nivel + 1))
        ol.append(li)
    }
    return ol
}

const abrirIndice = () => { $('indice').classList.add('abierto'); $('velo').classList.add('abierto') }
const cerrarIndice = () => { $('indice').classList.remove('abierto'); $('velo').classList.remove('abierto') }

function minutos(m) {
    if (m == null || !isFinite(m)) return ''
    if (m < 1) return 'menos de un minuto'
    if (m < 60) return `${Math.round(m)} min`
    return `${Math.floor(m / 60)} h ${Math.round(m % 60)} min`
}

async function main() {
    const estado = await (await fetch('k4all://app/estado')).json()
    prefs = { tema: estado.tema || 'claro', letra: estado.letra || 100 }
    document.documentElement.dataset.tema = prefs.tema
    $('titulo').textContent = estado.titulo || estado.nombre

    const datos = await (await fetch('k4all://app/libro')).blob()
    view = document.createElement('foliate-view')
    $('libro').append(view)
    await view.open(new File([datos], estado.nombre))
    // El texto vive en un iframe por sección: teclado y mouse se escuchan también ahí.
    view.addEventListener('load', ({ detail: { doc } }) => {
        doc.addEventListener('keydown', teclas)
        doc.addEventListener('mousemove', despertar)
    })
    view.renderer.setAttribute('flow', 'paginated')
    view.renderer.setAttribute('gap', '6%')
    view.renderer.setAttribute('max-inline-size', '720px')
    view.renderer.setAttribute('max-column-count', '2')
    aplicar()

    const titulo = view.book.metadata?.title
    if (titulo && !estado.titulo) {
        const texto = typeof titulo === 'string' ? titulo : Object.values(titulo)[0]
        $('titulo').textContent = texto
        post({ tipo: 'titulo', titulo: texto })
    }
    $('lista').replaceWith(Object.assign(indice(view.book.toc), { id: 'lista' }))

    view.addEventListener('relocate', ({ detail }) => {
        const { fraction, tocItem, time, cfi } = detail
        $('avance').value = fraction ?? 0
        $('capitulo').textContent = tocItem?.label?.trim() ?? ''
        const falta = minutos(time?.section)
        $('resta').textContent = `${Math.round((fraction ?? 0) * 100)}%` + (falta ? ` · ${falta} para terminar el capítulo` : '')
        for (const a of document.querySelectorAll('#indice a'))
            a.classList.toggle('actual', !!tocItem?.href && a.dataset.href === tocItem.href)
        post({ tipo: 'avance', cfi, fraccion: fraction ?? 0 })
    })

    await view.init({ lastLocation: estado.ubicacion || null, showTextStart: !estado.ubicacion })
    $('aviso').remove()
}

// Controles
$('btn-indice').onclick = () => $('indice').classList.contains('abierto') ? cerrarIndice() : abrirIndice()
$('velo').onclick = cerrarIndice
$('menos').onclick = () => { prefs.letra = Math.max(70, prefs.letra - 10); aplicar() }
$('mas').onclick = () => { prefs.letra = Math.min(200, prefs.letra + 10); aplicar() }
for (const b of document.querySelectorAll('.tema')) b.onclick = () => { prefs.tema = b.dataset.tema; aplicar() }
document.querySelector('.zona.izq').onclick = () => view?.goLeft()
document.querySelector('.zona.der').onclick = () => view?.goRight()
$('avance').oninput = e => view?.goToFraction(parseFloat(e.target.value))

function teclas(e) {
    if (e.metaKey && (e.key === '+' || e.key === '=')) { e.preventDefault(); $('mas').click(); return }
    if (e.metaKey && e.key === '-') { e.preventDefault(); $('menos').click(); return }
    if (e.key === 'ArrowLeft' || e.key === 'PageUp') view?.goLeft()
    else if (e.key === 'ArrowRight' || e.key === 'PageDown' || e.key === ' ') { e.preventDefault(); view?.goRight() }
    else if (e.key === 'i' || e.key === 'I') $('btn-indice').click()
    else if (e.key === 'Escape') cerrarIndice()
}
document.addEventListener('keydown', teclas)

// Deslizar con dos dedos en el trackpad pasa página (un gesto, una página).
let deslizando = false
document.addEventListener('wheel', e => {
    if (Math.abs(e.deltaX) < Math.abs(e.deltaY) || Math.abs(e.deltaX) < 25 || deslizando) return
    deslizando = true
    e.deltaX > 0 ? view?.goRight() : view?.goLeft()
    setTimeout(() => { deslizando = false }, 450)
}, { passive: true })

// Las barras se esconden tras unos segundos sin mover el mouse.
let reposo
const despertar = () => {
    document.body.classList.remove('quieto')
    clearTimeout(reposo)
    reposo = setTimeout(() => document.body.classList.add('quieto'), 2500)
}
document.addEventListener('mousemove', despertar)
despertar()

main().catch(e => {
    console.error(e)
    $('aviso').textContent = 'No pude abrir este libro: ' + (e?.message ?? e)
    post({ tipo: 'error', mensaje: String(e?.message ?? e) })
})
