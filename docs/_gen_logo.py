"""
Gera logo.png do Triton sobre logo_base.png.
Conceito: tridente cujas 3 pontas terminam em círculos (nós de pool/conexão),
unidos por arcos no topo — representando os 3 slots do pool.
"""
from PIL import Image, ImageDraw, ImageFilter
import math, os

HERE = os.path.dirname(os.path.abspath(__file__))
base  = Image.open(os.path.join(HERE, 'logo_base.png')).convert('RGBA')
W, H  = base.size   # 512 x 512
cx, cy = W // 2, H // 2

# ── overlay transparente ──────────────────────────────────────────────────────
ov   = Image.new('RGBA', (W, H), (0, 0, 0, 0))
draw = ImageDraw.Draw(ov)

INK   = (25, 0, 0, 190)    # vermelho-escuro quase preto
NODE  = (20, 0, 0, 200)
GLOW  = (180, 20, 20, 60)  # brilho interno dos nós

# ── parâmetros do tridente (calibrado para 1024×1024) ────────────────────────
# tridente deslocado para a esquerda para não colidir com a viseira do elmo
TX   = cx - 110    # centro horizontal do tridente
SW   = 24          # espessura do cabo
STAF_TOP    = cy - 80    # topo do cabo (encontra a base dos dentes)
STAF_BOTTOM = cy + 280   # fundo do cabo
GUARD_Y     = STAF_TOP + 50  # posição da guarda transversal

# dentes
PRONG_H   = 190   # altura do dente central
SIDE_H    = 150   # altura dos dentes laterais
SIDE_X    = 110   # afastamento horizontal dos dentes laterais
CURVE_X   = 32    # curvatura dos dentes laterais (deslocamento X na base)

# posições das pontas
tip_c = (TX,            STAF_TOP - PRONG_H)
tip_l = (TX - SIDE_X,  STAF_TOP - SIDE_H)
tip_r = (TX + SIDE_X,  STAF_TOP - SIDE_H)

# ── cabo ──────────────────────────────────────────────────────────────────────
draw.rectangle(
    [TX - SW//2, STAF_TOP, TX + SW//2, STAF_BOTTOM],
    fill=INK
)
# ponta do cabo (losango/ferrão)
fang_w = SW + 8
draw.polygon([
    (TX,            STAF_BOTTOM + 44),
    (TX - fang_w,   STAF_BOTTOM),
    (TX + fang_w,   STAF_BOTTOM),
], fill=INK)

# ── guarda transversal ────────────────────────────────────────────────────────
GW, GH = 100, 18
draw.rounded_rectangle(
    [TX - GW, GUARD_Y - GH//2, TX + GW, GUARD_Y + GH//2],
    radius=4, fill=INK
)
# ornamentos laterais da guarda
for sx in (-1, 1):
    ox = TX + sx * GW
    draw.ellipse([ox - 14, GUARD_Y - 14, ox + 14, GUARD_Y + 14], fill=INK)

# ── dente central (reto) ──────────────────────────────────────────────────────
draw.rectangle(
    [TX - SW//2, tip_c[1], TX + SW//2, STAF_TOP],
    fill=INK
)

# ── dentes laterais (levemente curvados — polígono trapezoidal) ───────────────
for sx in (-1, 1):
    bx = TX + sx * CURVE_X          # base do dente (ligada ao cabo)
    tx = TX + sx * SIDE_X           # topo do dente
    hw = SW // 2 - 1
    draw.polygon([
        (bx - sx*hw, STAF_TOP),
        (bx + sx*hw, STAF_TOP),
        (tx + sx*hw, STAF_TOP - SIDE_H),
        (tx - sx*hw, STAF_TOP - SIDE_H),
    ], fill=INK)

# ── nós de conexão nas pontas ─────────────────────────────────────────────────
NR = 34   # raio externo
NI = 20   # raio interno (anel)
for tip in (tip_c, tip_l, tip_r):
    x, y = tip
    # brilho
    draw.ellipse([x-NR-6, y-NR-6, x+NR+6, y+NR+6], fill=GLOW)
    # anel externo
    draw.ellipse([x-NR, y-NR, x+NR, y+NR], fill=INK)
    # buraco interno (cria efeito de anel)
    draw.ellipse([x-NI, y-NI, x+NI, y+NI], fill=(0, 0, 0, 0))

# ── arcos de conexão entre os nós ────────────────────────────────────────────
# linha l→c e c→r (arco sutil — desenhado como linha espessa arredondada)
LC = 10   # espessura das linhas de conexão
draw.line([tip_l, tip_c], fill=INK, width=LC)
draw.line([tip_c, tip_r], fill=INK, width=LC)
# linha l→r (base do triângulo de pool)
draw.line([tip_l, tip_r], fill=INK, width=LC)

# ── composição final ──────────────────────────────────────────────────────────
# suaviza levemente a camada para anti-alias
ov_blur = ov.filter(ImageFilter.GaussianBlur(radius=0.6))
ov_blend = Image.blend(ov, ov_blur, 0.3)

result = Image.alpha_composite(base, ov_blend)
out_path = os.path.join(HERE, 'logo.png')
result.save(out_path)
print(f"Salvo: {out_path}  ({W}x{H})")
