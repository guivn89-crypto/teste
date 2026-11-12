#!/usr/bin/env bash
# build.sh - gera o bundle do NexusHub (dist/nexus_bundle.lua).
#
# Os 4 modulos de src/ sao concatenados (pela ordem abaixo) num unico
# ficheiro, e o resultado e ofuscado (LZ77 -> cifra -> base64), para
# que o executor o carregue sem ler nada do codigo original.
#
# A ordem de concatenacao e o que define as dependencias:
#   1. src/ui.lua       - a camada de base (tema, widgets, janela)
#   2. src/visuals.lua  - os visuais (ESP, Fullbright, ...)
#   3. src/combat.lua   - o combate (aimbot, silent aim, FOV Circle)
#   4. src/main.lua     - o nucleo (proteccao, Settings, features, boot)
#
# Uso: bash build.sh [--out ficheiro]

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$ROOT/dist/nexus_bundle.lua"
SOURCES="$ROOT/dist/nexus_sources.lua"
CONCAT="$ROOT/dist/nexus_concat.lua"
PAYLOAD="$ROOT/dist/nexus_payload.lua"

# A ordem importa: main.lua arranca o menu e depende de todos os outros.
MODULES=(
	src/ui.lua
	src/visuals.lua
	src/combat.lua
	src/main.lua
)

while [[ $# -gt 0 ]]; do
	case "$1" in
		--out) OUT="$2"; shift 2 ;;
		*) echo "opcao desconhecida: $1" >&2; exit 2 ;;
	esac
done

for module in "${MODULES[@]}"; do
	if [[ ! -f "$ROOT/$module" ]]; then
		echo "modulo em falta: $module" >&2
		exit 1
	fi
done

mkdir -p "$(dirname "$OUT")" "$(dirname "$SOURCES")"

# ------------------------------------------------------- fonte concatenada
# O ficheiro final e esta fonte, ofuscado. Guarda-se tambem a fonte em
# claro (para os testes headless correrem exactamente os mesmos bytes).
#
# Sao dois ficheiros com o mesmo conteudo:
#   - nexus_concat.lua  o codigo cru (e o que vai para o ofuscador)
#   - nexus_sources.lua o mesmo codigo como modulo Luau (para os testes)
{
	for module in "${MODULES[@]}"; do
		printf '\n-- ==== %s ====\n' "$module"
		cat "$ROOT/$module"
	done
} > "$CONCAT"

{
	printf -- '--[[ gerado por build.sh -- nao editar a mao ]]\n'
	printf 'return [====[\n'
	cat "$CONCAT"
	printf ']====]\n'
} > "$SOURCES"

# ------------------------------------------------------------- bundle
# O ofuscador trata dist/nexus_bundle.lua como ficheiro unico: nao ha
# tabela de modulos nem fabrica, so o codigo e o loader.
python3 "$ROOT/tools/obfuscate.py" \
	--single "$CONCAT" \
	--out "$OUT" \
	--meta "$PAYLOAD"

# o bundle como string: permite correr exactamente os mesmos bytes nos testes
{
	printf -- '--[[ gerado por build.sh -- nao editar a mao ]]\n'
	printf 'return [====[\n'
	cat "$OUT"
	printf ']====]\n'
} > "$OUT.source.lua"

# checksum FNV-1a do bundle: o teste (que nao pode ler ficheiros)
# compara-o com o do manifesto
BUNDLE_FNV="$(python3 -c 'import sys
h = 0
data = open(sys.argv[1], "rb").read()
for b in data:
    h = (h * 31 + b) % 1000000007
print(h)' "$OUT")"

# manifest (JSON, para pessoas) e manifesto (Lua, para os testes)
{
	printf '{\n'
	printf '  "artifact": "nexus_bundle",\n'
	printf '  "obfuscated": true,\n'
	printf '  "bundle_size": %s,\n' "$(wc -c < "$OUT")"
	printf '  "bundle_fnv": %s,\n' "$BUNDLE_FNV"
	printf '  "modules": {\n'
	first=1
	for module in "${MODULES[@]}"; do
		if [[ $first -eq 0 ]]; then printf ',\n'; fi
		first=0
		printf '    "%s": "%s"' "$module" "$(sha256sum "$ROOT/$module" | cut -d' ' -f1)"
	done
	printf '\n  },\n'
	printf '  "bundle_sha256": "%s"\n' "$(sha256sum "$OUT" | cut -d' ' -f1)"
	printf '}\n'
} > "$OUT.map.json"

{
	printf -- '--[[ gerado por build.sh -- nao editar a mao ]]\n'
	printf 'return {\n'
	printf '  artifact = "nexus_bundle",\n'
	printf '  bundle_size = %s,\n' "$(wc -c < "$OUT")"
	printf '  bundle_fnv = %s,\n' "$BUNDLE_FNV"
	printf '  modules = {\n'
	first=1
	for module in "${MODULES[@]}"; do
		if [[ $first -eq 0 ]]; then printf ',\n'; fi
		first=0
		printf '    ["%s"] = "%s"' "$module" "$(sha256sum "$ROOT/$module" | cut -d' ' -f1)"
	done
	printf '\n  },\n'
	printf '  bundle_sha256 = "%s",\n' "$(sha256sum "$OUT" | cut -d' ' -f1)"
	printf '}\n'
} > "$ROOT/dist/nexus_bundle.manifest.lua"

echo "bundle:  $OUT"
echo "tamanho: $(wc -c < "$OUT") bytes"
echo "modulos: ${#MODULES[@]}"
