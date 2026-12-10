"""Generate src/YJFONT.ASM and src/YJGLYPH.INC from the WenQuanYi 15-pixel bitmap font.

Every glyph is stored as 16 rows of 16 bits (32 bytes), with its ink centred in the cell.
The font ships with DOSBox-X: tools/dosbox-x/wqy_11pt.bdf
(WenQuanYi Bitmap Song, GPL v2 with font embedding exception).
"""
import argparse
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]

# (ASCII name, character); order defines the glyph numbers.
GLYPHS = [
    ('G_SHUAI', '帅'), ('G_JIANG', '将'), ('G_SHI_R', '仕'), ('G_SHI_B', '士'),
    ('G_XIANG_R', '相'), ('G_XIANG_B', '象'), ('G_MA', '马'), ('G_CHE', '车'),
    ('G_PAO', '炮'), ('G_BING', '兵'), ('G_ZU', '卒'),
    ('G_CHU', '楚'), ('G_HE', '河'), ('G_HAN', '汉'), ('G_JIE', '界'),
    ('G_YI', '弈'), ('G_JIAN', '间'), ('G_QI', '棋'),
    ('G_HONG', '红'), ('G_HEI', '黑'), ('G_FANG', '方'), ('G_ZOU', '走'),
    ('G_JUN', '军'), ('G_JUE', '绝'), ('G_SHA', '杀'), ('G_KUN', '困'), ('G_BI', '毙'),
    ('G_SHENG', '胜'),
    ('G_N1', '一'), ('G_N2', '二'), ('G_N3', '三'), ('G_N4', '四'), ('G_N5', '五'),
    ('G_N6', '六'), ('G_N7', '七'), ('G_N8', '八'), ('G_N9', '九'),
    ('G_JIN', '进'), ('G_TUI', '退'), ('G_PING', '平'), ('G_QIAN', '前'), ('G_HOU', '后'),
    ('G_ZHONG', '中'),
    ('G_HUI', '悔'), ('G_XIN', '新'), ('G_JU', '局'), ('G_SHOU', '收'), ('G_QI2', '起'),
    ('G_QU', '取'), ('G_XIAO', '消'), ('G_AN', '按'), ('G_ZAI', '再'), ('G_CI', '次'),
    # main menu, mode list and help page (YJMENU.ASM)
    ('G_ZHU', '驻'), ('G_LIU', '留'), ('G_SHI', '式'), ('G_GUO', '国'),
    ('G_JI_C', '继'), ('G_XU', '续'), ('G_DUI', '对'), ('G_DE', '的'),
    ('G_CAO', '操'), ('G_ZUO_W', '作'), ('G_SHUO', '说'), ('G_MING', '明'),
    ('G_XUAN', '选'), ('G_ZE', '择'), ('G_MO', '模'),
    ('G_SHUANG', '双'), ('G_REN', '人'), ('G_JI_M', '机'),
    ('G_PU', '谱'), ('G_FU', '复'), ('G_PAN', '盘'),
    ('G_CAN', '残'), ('G_CHUANG', '闯'), ('G_GUAN', '关'),
    ('G_TUI_P', '推'), ('G_YAN', '演'), ('G_SHA_S', '沙'),
    ('G_FAN', '返'), ('G_HUI_B', '回'), ('G_DAI', '待'), ('G_KAI', '开'), ('G_FANG_F', '放'),
    ('G_YI_D', '已'), ('G_BU', '步'), ('G_CAI', '菜'), ('G_DAN', '单'),
    ('G_JIAN_K', '键'), ('G_YI_M', '移'), ('G_DONG', '动'), ('G_GUANG', '光'), ('G_BIAO', '标'),
    ('G_ZI', '子'), ('G_LUO', '落'), ('G_LIANG', '两'), ('G_SHU', '鼠'),
    ('G_YOU', '右'), ('G_ZUO_L', '左'), ('G_QUE', '确'), ('G_DING', '定'),
    # sandbox (推演沙盘)
    ('G_SHI_T', '试'), ('G_CHU_O', '出'), ('G_DAO', '到'), ('G_DIAN', '点'),
    # against the computer (人机对弈)
    ('G_CHU_B', '初'), ('G_JI_J', '级'), ('G_ZHI', '执'), ('G_XIAN', '先'),
    ('G_DIAN_D', '电'), ('G_NAO', '脑'), ('G_SI', '思'), ('G_KAO', '考'),
    ('G_GAO', '高'), ('G_NAN', '难'), ('G_DU', '度'), ('G_SHI_K', '始'),
    ('G_CHANG', '长'), ('G_FU_L', '负'),
    ('G_BAO', '保'), ('G_CUN', '存'), ('G_SHAN_D', '删'), ('G_CHU_D', '除'),
    ('G_ZI_D', '自'), ('G_KONG', '空'),
    # endgame challenges (残局闯关).  Glyphs from 128 on are written GLYPH_X, n.
    ('G_DI', '第'), ('G_CHENG', '成'), ('G_GONG', '功'), ('G_SHI_L', '失'),
    ('G_BAI', '败'), ('G_TONG', '通'), ('G_GUO_P', '过'),
    # names of the endgame levels (tests/xqpuzzle.py)
    ('G_GU', '孤'), ('G_KOU', '叩'), ('G_QUE_G', '阙'), ('G_TIAN', '天'), ('G_XING', '行'),
    ('G_QIAN_T', '千'), ('G_LI', '里'), ('G_JING', '惊'), ('G_LEI', '雷'), ('G_QING', '请'),
    ('G_JUN_K', '君'), ('G_RU', '入'), ('G_WENG', '瓮'), ('G_YI_Y', '易'), ('G_SHUI', '水'),
    ('G_XIAO_X', '萧'), ('G_HONG_R', '虹'), ('G_GUAN_C', '贯'), ('G_RI', '日'),
]


# The DOSBox-X copy of the font has no U+4E00; draw it as one 13-pixel stroke.
MANUAL = {'一': [[1] * 13]}


def load_bdf(path, wanted):
    glyphs, code, bbx = {}, None, None
    lines = Path(path).read_text(encoding='latin-1').splitlines()
    i = 0
    while i < len(lines):
        ln = lines[i]
        if ln.startswith('ENCODING '):
            code = int(ln.split()[1])
        elif ln.startswith('BBX '):
            bbx = tuple(int(v) for v in ln.split()[1:])
        elif ln == 'BITMAP' and code in wanted:
            rows = []
            i += 1
            while lines[i] != 'ENDCHAR':
                rows.append(lines[i])
                i += 1
            w = bbx[0]
            glyphs[code] = [[int(c) for c in bin(int(r, 16))[2:].zfill(len(r) * 4)[:w]] for r in rows]
        i += 1
    return glyphs


def centred(bitmap):
    """Place the ink of `bitmap` in the middle of a 16x16 cell."""
    pts = [(x, y) for y, row in enumerate(bitmap) for x, v in enumerate(row) if v]
    x0, x1 = min(p[0] for p in pts), max(p[0] for p in pts)
    y0, y1 = min(p[1] for p in pts), max(p[1] for p in pts)
    if x1 - x0 > 15 or y1 - y0 > 15:
        raise ValueError('glyph wider than 16 pixels')
    dx = (16 - (x1 - x0 + 1)) // 2 - x0
    dy = (16 - (y1 - y0 + 1)) // 2 - y0
    cell = [[0] * 16 for _ in range(16)]
    for x, y in pts:
        cell[y + dy][x + dx] = 1
    return cell


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--bdf', type=Path, default=HERE.parents[1] / 'tools/dosbox-x/wqy_11pt.bdf')
    args = ap.parse_args()
    font = load_bdf(args.bdf, {ord(c) for _, c in GLYPHS})
    asm = ['; YJFONT.ASM - 16x16 glyphs for the board, pieces and the side panel.',
           '; Generated by tests/make_font.py from WenQuanYi Bitmap Song 15px',
           '; (GPL v2 with font embedding exception), shipped with DOSBox-X.',
           '; Each glyph: 16 rows, 2 bytes per row, bit 7 of the first byte = left pixel.',
           'RESSEG SEGMENT PARA PUBLIC \'RES\'',
           '    PUBLIC GLYPHS',
           'GLYPHS LABEL BYTE']
    inc = ['; YJGLYPH.INC - glyph numbers for YJFONT.ASM (generated by tests/make_font.py)',
           'GLYPH_COUNT EQU %d' % len(GLYPHS)]
    for n, (name, ch) in enumerate(GLYPHS):
        cell = centred(MANUAL[ch] if ch in MANUAL else font[ord(ch)])
        data = []
        for row in cell:
            v = int(''.join(map(str, row)), 2)
            data += ['%03XH' % (v >> 8), '%03XH' % (v & 255)]
        asm.append('; %d %s U+%04X' % (n, name, ord(ch)))
        asm.append('    DB ' + ','.join(data[:16]))
        asm.append('    DB ' + ','.join(data[16:]))
        inc.append('%-10s EQU %d' % (name, n))
    asm += ['RESSEG ENDS', '    END', '']
    (HERE / 'src/YJFONT.ASM').write_bytes('\r\n'.join(asm).encode('ascii'))
    (HERE / 'src/YJGLYPH.INC').write_bytes(('\r\n'.join(inc) + '\r\n').encode('ascii'))
    print('glyphs:', len(GLYPHS))


if __name__ == '__main__':
    main()
