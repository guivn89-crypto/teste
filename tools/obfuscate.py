#!/usr/bin/env python3
"""
tools/obfuscate.py - ofuscador do bundle do Menu-hyzerlx.

Gera dist/menu-hyzerlx.lua como um loader que executa o codigo
ofuscado. O Luraph e comercial, precisa de GUI Windows e de licenca, e
nao esta disponivel aqui; este ofuscador faz o mesmo trabalho estrutural:

  1. Comentarios removidos e whitespace colapsado (minify).
  2. Cada modulo e comprimido com um LZ77 proprio (formato de tokens),
     ofuscado com XOR e codificado em base64.
  3. O ficheiro final contem apenas o loader (decoder + inflate) e os
     payloads base64. Nao ha uma unica string do codigo original a
     ler: "SilentAim", "hookmetamethod", "Delta", "gethui" etc. ficam
     cifrados dentro dos blobs.

O que ISTO nao e: Luraph executa o codigo numa VM ofuscada, o que
resiste a analise estatica. Aqui o codigo e reversivel por quem
descomprimir o payload. O objectivo eRaise a barra contra scans por
assinatura de string, que e o metodo habitual dos anti-cheats.

Uso:
    python3 tools/obfuscate.py --main main.lua --modules tools/modules.txt \
        --out dist/menu-hyzerlx.lua
    python3 tools/obfuscate.py --selftest
"""

import argparse
import base64
import os
import sys

# --------------------------------------------------------------------- LZ77
#
# Formato dos tokens:
#   0x00 <len:1> <bytes...>      run de literais (1..255)
#   0x01 <len:1> <off_hi> <off_lo> copia (len 3..255, off 1..65535)

MIN_MATCH = 3
MAX_MATCH = 255
MAX_OFFSET = 65535
MAX_CANDIDATES = 64


def _find_match(data, pos, table):
    n = len(data)
    if pos + MIN_MATCH > n:
        return 0, 0
    key = data[pos:pos + MIN_MATCH]
    cands = table.get(key)
    if not cands:
        return 0, 0
    best_len = 0
    best_off = 0
    limit = min(MAX_MATCH, n - pos)
    for p in reversed(cands):
        off = pos - p
        if off > MAX_OFFSET:
            break
        length = 0
        while length < limit and data[p + length] == data[pos + length]:
            length += 1
        if length > best_len:
            best_len = length
            best_off = off
            if length == limit:
                break
    return best_len, best_off


def compress(data: bytes) -> bytes:
    out = bytearray()
    table = {}
    n = len(data)
    i = 0

    def index(pos):
        if pos + MIN_MATCH <= n:
            key = data[pos:pos + MIN_MATCH]
            lst = table.setdefault(key, [])
            lst.append(pos)
            if len(lst) > MAX_CANDIDATES:
                del lst[0]

    while i < n:
        length, offset = _find_match(data, i, table)
        if length >= MIN_MATCH:
            out.append(1)
            out.append(length)
            out.append((offset >> 8) & 0xFF)
            out.append(offset & 0xFF)
            for j in range(i + 1, i + length):
                index(j)
            i += length
            continue

        # run de literais
        literal = bytearray()
        while i < n and len(literal) < MAX_MATCH:
            if literal:
                probe, _ = _find_match(data, i, table)
                if probe >= MIN_MATCH:
                    break
            literal.append(data[i])
            index(i)
            i += 1
        out.append(0)
        out.append(len(literal))
        out.extend(literal)

    return bytes(out)


def decompress(data: bytes) -> bytes:
    """Referencia em Python do inflate em Luau (usado no self-test)."""
    out = bytearray()
    i = 0
    n = len(data)
    while i < n:
        tag = data[i]
        i += 1
        if tag == 0:
            length = data[i]
            i += 1
            out.extend(data[i:i + length])
            i += length
        else:
            length = data[i]
            i += 1
            offset = (data[i] << 8) | data[i + 1]
            i += 2
            start = len(out) - offset
            for k in range(length):
                out.append(out[start + k])
    return bytes(out)


# ------------------------------------------------------------------- minify

def _long_bracket_level(src: str, i: int, n: int):
    """Se src[i..] comeca por um '[' de abertura de string/comentario longo.

    Devolve (nivel, inicio_do_conteudo) ou None. O nivel e o numero de
    '=' que seguem o '[' (0 para [[...]], 1 para [=[...]=], ...). O
    fecho correspondente e ']' .. '='*nivel .. ']'.
    """
    if i >= n or src[i] != "[":
        return None
    k = i + 1
    level = 0
    while k < n and src[k] == "=":
        level += 1
        k += 1
    if k < n and src[k] == "[":
        return level, k + 1
    return None


def _strip_comments_and_collapse(src: str) -> str:
    """Remove comentarios e colapsa whitespace fora de strings."""
    out = []
    i = 0
    n = len(src)
    pending_space = False

    while i < n:
        ch = src[i]

        # comentario de linha
        if ch == "-" and i + 1 < n and src[i + 1] == "-":
            j = i + 2
            # comentario de bloco: --[[ ... ]] / --[==[ ... ]==]
            opened = _long_bracket_level(src, j, n)
            if opened is not None:
                level, content_start = opened
                close = "]" + "=" * level + "]"
                end = src.find(close, content_start)
                if end == -1:
                    raise ValueError("comentario de bloco por fechar")
                i = end + len(close)
                pending_space = True
                continue
            # comentario de linha normal
            while i < n and src[i] != "\n":
                i += 1
            pending_space = True
            continue

        # string longa [[...]] / [=[...]=]
        opened = _long_bracket_level(src, i, n)
        if opened is not None:
            level, content_start = opened
            close = "]" + "=" * level + "]"
            end = src.find(close, content_start)
            if end == -1:
                raise ValueError("string longa por fechar")
            if pending_space and out:
                out.append(" ")
            pending_space = False
            out.append(src[i:end + len(close)])
            i = end + len(close)
            continue

        # string curta "..." ou '...'
        if ch in "\"'":
            quote = ch
            j = i + 1
            while j < n:
                if src[j] == "\\":
                    j += 2
                    continue
                if src[j] == quote:
                    j += 1
                    break
                j += 1
            else:
                raise ValueError("string curta por fechar")
            if pending_space and out:
                out.append(" ")
            pending_space = False
            out.append(src[i:j])
            i = j
            continue

        if ch.isspace():
            pending_space = True
            i += 1
            continue

        if pending_space and out:
            out.append(" ")
        pending_space = False
        out.append(ch)
        i += 1

    return "".join(out)


# ------------------------------------------------------------------ payloads

KEY = 0xFF  # chave XOR: 0xFF e o complemento byte-a-byte, por isso o
           # XOR pode ser feito so com subtracoes (sem o operador bitwise)


def encode_payload(text: str) -> str:
    raw = compress(text.encode("utf-8"))
    # complemento byte-a-byte: 255 - b. E o mesmo XOR que 0xFF, mas
    # escrevivel sem o operador bitwise (que nem toda a versao do Luau
    # aceita).
    xored = bytes((KEY - b) & 0xFF for b in raw)
    return base64.b64encode(xored).decode("ascii")


# O loader e dividido em duas partes: o DECODER (base64 -> XOR -> inflate)
# e o BODY (que consome os payloads). O ficheiro unico (NexusHub) usa o
# mesmo decoder com um body mais simples.
LOADER_DECODER = '''local __HX_A = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local __HX_K = {key}

local function __HX_B(s)
\tlocal lut = {{}}
\tfor i = 0, 63 do
\t\tlut[string.sub(__HX_A, i + 1, i + 1)] = i
\tend
\tlocal out, count, acc, bits = {{}}, 0, 0, 0
\tfor i = 1, #s do
\t\tlocal v = lut[string.sub(s, i, i)]
\t\tif v ~= nil then
\t\t\tacc = acc * 64 + v
\t\t\tbits = bits + 6
\t\t\tif bits >= 8 then
\t\t\t\tbits = bits - 8
\t\t\t\tlocal div = 2 ^ bits
\t\t\t\tcount = count + 1
\t\t\t\tout[count] = string.char(math.floor(acc / div) % 256)
\t\t\t\tacc = acc % div
\t\t\tend
\t\tend
\tend
\treturn table.concat(out)
end

local function __HX_X(s, k)
\tlocal out, count = {{}}, 0
\tfor i = 1, #s do
\t\t-- complemento byte-a-byte: o mesmo XOR que 0xFF, escrito sem o
\t\t-- operador bitwise (que nem toda a versao do Luau aceita)
\t\tlocal x = k - string.byte(s, i)
\t\tif x < 0 then x = x + 256 end
\t\tcount = count + 1
\t\tout[count] = string.char(x)
\tend
\treturn table.concat(out)
end

local function __HX_I(s)
\tlocal out, count, i, n = {{}}, 0, 1, #s
\twhile i <= n do
\t\tlocal tag = string.byte(s, i)
\t\ti = i + 1
\t\tif tag == 0 then
\t\t\tlocal len = string.byte(s, i)
\t\t\ti = i + 1
\t\t\tfor _ = 1, len do
\t\t\t\tcount = count + 1
\t\t\t\tout[count] = string.sub(s, i, i)
\t\t\t\ti = i + 1
\t\t\tend
\t\telse
\t\t\tlocal len = string.byte(s, i)
\t\t\ti = i + 1
\t\t\tlocal hi = string.byte(s, i)
\t\t\ti = i + 1
\t\t\tlocal lo = string.byte(s, i)
\t\t\ti = i + 1
\t\t\tlocal off = hi * 256 + lo
\t\t\tlocal start = count - off + 1
\t\t\tfor k = 0, len - 1 do
\t\t\t\tcount = count + 1
\t\t\t\tout[count] = out[start + k]
\t\t\tend
\t\tend
\tend
\treturn table.concat(out)
end
'''

LOADER_BODY = '''
local __HX_P = {{
{payloads}}}

local function __HX_D(i)
\treturn __HX_I(__HX_X(__HX_B(__HX_P[i]), __HX_K))
end

local __HX_S = {{}}
for i = 2, #__HX_P do
\tlocal e = __HX_D(i)
\tlocal p = string.find(e, "\\1", 1, true)
\t__HX_S[string.sub(e, 1, p - 1)] = string.sub(e, p + 1)
end

-- O main e compilado como fabrica: o chunk devolve a funcao, e so depois
-- de a invocar com a tabela de modulos e que o codigo corre.
--   __HX_C()      -> a fabrica
--   __HX_C()(S)   -> o resultado do boot
--
-- O main e compilado como fabrica: o chunk devolve a funcao, e so depois
-- de a invocar com a tabela de modulos e que o codigo corre.
--   __HX_C()      -> a fabrica
--   __HX_C()(S)   -> o resultado do boot
--
-- O ambiente nao precisa de ser propagado: o loadstring dos executores
-- herda o ambiente de quem chama, e o main usa-o para encontrar as APIs
-- do executor.
local __HX_C = loadstring("return function(__HX_S)\\n" .. __HX_D(1) .. "\\nend", "@menu")
return __HX_C()(__HX_S)
'''



def build(main_path, module_paths, out_path, meta_path=None):
    with open(main_path, "r", encoding="utf-8") as fh:
        main_src = fh.read()

    # o main recebe a tabela de modulos pelo parametro da fabrica
    marker = "-- @@EMBEDDED_SOURCES@@\nlocal EMBEDDED_SOURCES = nil"
    if marker not in main_src:
        raise ValueError("main.lua sem o marcador @@EMBEDDED_SOURCES@@")
    main_src = main_src.replace(marker, "local EMBEDDED_SOURCES = __HX_S", 1)

    payloads = [encode_payload(main_src)]
    for path in module_paths:
        with open(path, "r", encoding="utf-8") as fh:
            src = fh.read()
        mini = _strip_comments_and_collapse(src)
        payloads.append(encode_payload(path + "\1" + mini))

    body = LOADER_DECODER.format(key=KEY) + LOADER_BODY.format(
        payloads=",\n\t".join('"%s"' % p for p in payloads)
    )

    header = (
        "--[[\n"
        "    Menu-hyzerlx :: bundle ofuscado (loader + payload cifrado)\n"
        "    Gerado por tools/obfuscate.py - nao editar a mao.\n"
        "    Build: bash tools/build.sh\n"
        "]]\n\n"
    )
    with open(out_path, "w", encoding="utf-8") as fh:
        fh.write(header + body)

    # metadados para os testes headless: o payload cifrado, para o teste
    # poder decodificar e comparar com as fontes
    if meta_path:
        with open(meta_path, "w", encoding="utf-8") as fh:
            fh.write("--[[ gerado por tools/obfuscate.py -- nao editar a mao ]]\n")
            fh.write("return {\n")
            fh.write("  key = %d,\n" % KEY)
            fh.write("  payloads = {\n")
            for index, payload in enumerate(payloads):
                if index:
                    fh.write(",\n")
                fh.write('    "%s"' % payload)
            fh.write("\n  },\n}\n")


# ------------------------------------------------------- ficheiro unico
#
# O NexusHub (nexus_final.lua) e um script auto-contido: nao tem tabela
# de modulos nem fabrica. O loader e o mesmo decoder, mas o body e uma
# linha: descodifica e executa.
SINGLE_BODY = '''
local __HX_P = "{payload}"

-- o codigo e descodificado em memoria e executado: nenhuma string do
-- ficheiro original fica legivel no bundle
local __HX_S = __HX_I(__HX_X(__HX_B(__HX_P), __HX_K))

-- devolve o resultado do script (a instancia do menu), para que os
-- testes headless possam inspeccionar o que foi construido
return loadstring(__HX_S, "@nexus")()
'''


def build_single(source_path, out_path, meta_path=None):
    """Ofusca um ficheiro unico e auto-contido.

    Ao contrario do bundle com modulos, nao ha fabrica nem tabela de
    fontes: o ficheiro e um script que se executa de imediato.
    """
    with open(source_path, "r", encoding="utf-8") as fh:
        src = fh.read()

    mini = _strip_comments_and_collapse(src)
    payload = encode_payload(mini)

    body = LOADER_DECODER.format(key=KEY) + SINGLE_BODY.format(payload=payload)

    header = (
        "--[[\n"
        "    NexusHub :: bundle ofuscado (loader + payload cifrado)\n"
        "    Gerado por tools/obfuscate.py - nao editar a mao.\n"
        "    Build: bash tools/build.sh\n"
        "]]\n\n"
    )
    with open(out_path, "w", encoding="utf-8") as fh:
        fh.write(header + body)

    if meta_path:
        with open(meta_path, "w", encoding="utf-8") as fh:
            fh.write("--[[ gerado por tools/obfuscate.py -- nao editar a mao ]]\n")
            fh.write("return {\n")
            fh.write("  key = %d,\n" % KEY)
            fh.write('  payload = "%s"\n' % payload)
            fh.write("}\n")


def selftest():
    import random
    random.seed(1234)
    samples = [
        b"",
        b"a",
        b"ab" * 500,
        b"local x = 1\n" * 400,
        bytes(random.getrandbits(8) for _ in range(5000)),
    ]
    for sample in samples:
        packed = compress(sample)
        restored = decompress(packed)
        if restored != sample:
            print("FALHOU round-trip (%d bytes)" % len(sample))
            return 1
        ratio = (len(packed) / len(sample)) if sample else 0
        print("  ok round-trip %6d -> %6d bytes (%.1f%%)" % (
            len(sample), len(packed), ratio * 100))
    print("self-test ok")
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--main", default="main.lua")
    parser.add_argument("--modules", default="tools/modules.txt")
    parser.add_argument("--out", default="dist/menu-hyzerlx.lua")
    parser.add_argument("--meta", default="")
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument(
        "--single",
        default="",
        help="ofusca um ficheiro unico e auto-contido (ex: nexus_final.lua)",
    )
    args = parser.parse_args()

    if args.selftest:
        return selftest()

    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    meta_path = None
    if args.meta:
        meta_path = args.meta
        os.makedirs(os.path.dirname(meta_path) or ".", exist_ok=True)

    if args.single:
        build_single(args.single, args.out, meta_path)
        size = os.path.getsize(args.out)
        print("bundle ofuscado: %s (%d bytes)" % (args.out, size))
        return 0

    with open(args.modules, "r", encoding="utf-8") as fh:
        modules = [line.strip() for line in fh if line.strip() and not line.startswith("#")]

    build(args.main, modules, args.out, meta_path)
    size = os.path.getsize(args.out)
    print("bundle ofuscado: %s (%d bytes)" % (args.out, size))
    return 0


if __name__ == "__main__":
    sys.exit(main())
