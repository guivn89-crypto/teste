#!/usr/bin/env bash
# tools/build.sh - gera o bundle do Menu-hyzerlx.
#
# Artefactos:
#   dist/menu-hyzerlx.lua          bundle ofuscado (loader + payload cifrado)
#   dist/sources.lua               mapa path -> codigo Luau (usado nos testes)
#   dist/menu-hyzerlx.lua.map.json manifest com sha256 por modulo
#
# O bundle e ofuscado por tools/obfuscate.py: cada modulo e comprimido
# (LZ77), cifrado (XOR) e codificado em base64. O ficheiro final e um
# loader que executa o payload - nenhuma string do codigo original fica
# legivel.
#
# Uso: bash tools/build.sh [--out ficheiro]

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/dist/menu-hyzerlx.lua"
SOURCES="$ROOT/dist/sources.lua"
MODULES_FILE="$ROOT/tools/modules.txt"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    *) echo "opcao desconhecida: $1" >&2; exit 2 ;;
  esac
done

if [[ ! -f "$MODULES_FILE" ]]; then
  echo "tools/modules.txt em falta" >&2
  exit 1
fi

MODULES=()
while IFS= read -r line; do
  [[ -z "$line" || "$line" == \#* ]] && continue
  MODULES+=("$line")
done < "$MODULES_FILE"

for module in "${MODULES[@]}"; do
  if [[ ! -f "$ROOT/$module" ]]; then
    echo "modulo em falta: $module" >&2
    exit 1
  fi
done

if [[ ! -f "$ROOT/main.lua" ]]; then
  echo "main.lua em falta" >&2
  exit 1
fi

mkdir -p "$(dirname "$OUT")" "$(dirname "$SOURCES")"

# ---------------------------------------------------------------- sources.lua
# Mapa path -> codigo, usado pelos testes headless (nao e o artefacto
# que se cola no executor).
{
  printf -- '--[[ gerado por tools/build.sh -- nao editar a mao ]]\n'
  printf 'return {\n'
  first=1
  for module in "${MODULES[@]}"; do
    if [[ $first -eq 0 ]]; then printf ',\n'; fi
    first=0
    printf '  ["%s"] = [==[\n' "$module"
    cat "$ROOT/$module"
    printf ']==]'
  done
  printf '\n}\n'
} > "$SOURCES"

# --------------------------------------------------- nexus_sources.lua
# O ficheiro unico nexus_final.lua, como string, para os testes headless
# poderem correr exactamente os mesmos bytes.
if [[ -f "$ROOT/nexus_final.lua" ]]; then
  {
    printf -- '--[[ gerado por tools/build.sh -- nao editar a mao ]]\n'
    printf 'return [====[\n'
    cat "$ROOT/nexus_final.lua"
    printf ']====]\n'
  } > "$ROOT/dist/nexus_sources.lua"
fi

# ------------------------------------------------------------ bundle ofuscado
# o meta guarda o payload cifrado para os testes headless poderem
# descodificar e comparar com as fontes
META="$ROOT/dist/payload.lua"

python3 "$ROOT/tools/obfuscate.py" \
  --main "$ROOT/main.lua" \
  --modules "$MODULES_FILE" \
  --out "$OUT" \
  --meta "$META"

# o bundle como string: permite correr exactamente os mesmos bytes nos testes
{
  printf -- '--[[ gerado por tools/build.sh -- nao editar a mao ]]\n'
  printf 'return [====[\n'
  cat "$OUT"
  printf ']====]\n'
} > "$OUT.source.lua"

# manifest
{
  printf '{\n'
  printf '  "bundle_version": "2.0.0",\n'
  printf '  "obfuscated": true,\n'
  printf '  "modules": {\n'
  first=1
  for module in "${MODULES[@]}"; do
    hash="$(sha256sum "$ROOT/$module" | cut -d' ' -f1)"
    if [[ $first -eq 0 ]]; then printf ',\n'; fi
    first=0
    printf '    "%s": "%s"' "$module" "$hash"
  done
  printf '\n  }\n}\n'
} > "$OUT.map.json"

echo "bundle:   $OUT"
echo "sources:  $SOURCES"
echo "tamanho:  $(wc -c < "$OUT") bytes"
echo "modulos:  ${#MODULES[@]}"
