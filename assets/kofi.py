"""Ko-fi banner for the README, in the same look as M-powerplay-FX. Text is drawn as outlines,
so it looks the same everywhere. Makes an English and a Czech version.

usage: python3 assets/kofi.py folder_with_saira_woff2
needs: fonttools brotli segno (the font is @fontsource-variable/saira from npm)
writes: assets/kofi.svg and assets/kofi-cs.svg"""
import sys, os, glob, segno
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen

URL = 'https://ko-fi.com/martinfilip'
F = {}


def fonts(w):
    """Saira at weight w: the latin part first, then latin-ext for Czech letters."""
    if w not in F:
        F[w] = [instantiateVariableFont(TTFont(glob.glob(sys.argv[1] + '/saira-%s-wght-normal.woff2' % part)[0]), {'wght': w})
                for part in ('latin', 'latin-ext')]
    return F[w]


def glyphs(s, w):
    out = []
    for c in s:
        for f in fonts(w):
            m = f.getBestCmap()
            if ord(c) in m:
                out.append((f, m[ord(c)]))
                break
        else:
            raise SystemExit('missing letter: %r' % c)
    return out


def width(s, size, w):
    return sum(f.getGlyphSet()[g].width * size / f['head'].unitsPerEm for f, g in glyphs(s, w))


def text(s, x, y, size, col, w=600, right=False, limit=None):
    if limit and width(s, size, w) > limit:
        raise SystemExit('too long (%.0f > %d): %s' % (width(s, size, w), limit, s))
    if right:
        x -= width(s, size, w)
    cmds = []
    for f, g in glyphs(s, w):
        gs = f.getGlyphSet(); k = size / f['head'].unitsPerEm
        p = SVGPathPen(gs, ntos=lambda v: '%.1f' % v)
        gs[g].draw(TransformPen(p, (k, 0, 0, -k, x, y)))
        cmds.append(p.getCommands()); x += gs[g].width * k
    return '<path fill="%s" d="%s"/>' % (col, ''.join(cmds))


def cup(x, y, s, col):
    return ('<g transform="translate(%g %g) scale(%g)" fill="none" stroke="%s" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
            '<rect x="4" y="9.500" width="12" height="10" rx="3" fill="%s" stroke="none"/><path d="M16 11.500h1.500a2.700 2.700 0 0 1 0 5.400H16"/>'
            '<path stroke-width="1.600" d="M8 3c-1.200 1.500 1.200 2.300 0 4M12 3c-1.200 1.500 1.200 2.300 0 4"/></g>' % (x, y, s, col, col))


def banner(title, sub, button, label):
    q = [list(r) for r in segno.make(URL, error='l', micro=False).matrix]; N = len(q); P = 4.6; X, Y = 611, 26
    return '\n'.join([
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 760 167" width="760" height="167" role="img" aria-label="%s"><rect width="760" height="167" rx="14" fill="#161b26"/>' % label,
        text(title, 28, 48, 27, '#ffb21e', 700, limit=560), text(sub, 28, 76, 17, '#c5d2e0', 500, limit=560),
        '<rect x="22" y="98" width="548" height="46" rx="8" fill="#ffb21e"/>', cup(32, 107, 1.2, '#101318'),
        text(button, 70, 129, 21, '#101318', 700, limit=250), text('ko-fi.com/martinfilip', 534, 129, 19, '#101318', 600, True),
        '<path d="M546 113l8 8-8 8" fill="none" stroke="#101318" stroke-width="3"/>',
        '<rect x="%g" y="%g" width="%g" height="%g" rx="8" fill="#fff"/>' % (X - 12, Y - 12, N * P + 24, N * P + 24),
        '<path fill="#000" shape-rendering="crispEdges" d="%s"/>' % ''.join(
            'M%.1f %.1fh%.1fv%.1fh-%.1fz' % (X + i * P, Y + j * P, P, P, P) for j in range(N) for i in range(N) if q[j][i]),
        '</svg>'])


here = os.path.dirname(os.path.abspath(__file__))
for name, args in {
    'kofi.svg': ('This project runs on coffee', 'Free for everyone. If it freed up space on your Mac, buy me one.',
                 'Support Me', 'Support this project on Ko-fi, ko-fi.com/martinfilip'),
    'kofi-cs.svg': ('Tenhle projekt běží na kávě', 'Je zdarma pro všechny. Jestli ti uvolnil místo na Macu, kup mi jednu.',
                    'Podpoř mě', 'Podpoř projekt na Ko-fi, ko-fi.com/martinfilip'),
}.items():
    s = banner(*args)
    open(os.path.join(here, name), 'w').write(s)
    print(name, len(s) >> 10, 'KB')
