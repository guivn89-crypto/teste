# Tokens do design — Menu-hyzerlx

Fonte unica: `src/ui/theme.lua`. Este documento e a referencia de leitura.

## Cor

| Token | Valor | Uso |
|---|---|---|
| `bg` | `#06040A` | fundo profundo |
| `bgDeep` | `#030206` | barra superior, rodape da sidebar |
| `panel` | `#110C1C` | corpo da janela |
| `glass` | `#181128` | cards e paineis internos |
| `glassLight` | `#261C3C` | hover, tiles, track de toggle |
| `glassStroke` | `#7856BE` | bordas de vidro (transparencia 0.35) |
| `violet` | `#A855F7` | acento primario |
| `violetBright` | `#C084FC` | acento em texto e borda activa |
| `violetDeep` | `#581C87` | gradiente do aurora, tiles primarios |
| `pink` | `#EC4899` | acento secundario |
| `pinkBright` | `#F472B6` | labels de distancia, gradiente |
| `cyan` | `#38BDF8` | reservado |
| `text` | `#EDEAF5` | texto principal |
| `textDim` | `#9F97B4` | texto secundario |
| `textFaint` | `#6E6880` | legendas, teclas |
| `ok` | `#34D399` | estado ligado |
| `warn` | `#FBBF24` | avisos |
| `danger` | `#F43F5E` | acoes destrutivas |

Gradientes:

- `Theme.accentBar()` — violeta -> rosa, usado em barras de acento, thumbs e fills
- `Theme.aurora()` — violeta profundo -> violeta -> rosa -> violeta, fundo animado

## Tipografia

Familia: `rbxasset://fonts/families/Inter.json` via `Font`/`FontFace`.

A resolucao e feita em runtime porque o nome da enum de peso mudou entre
versoes do Roblox e os executors mobile nao expoem sempre a mesma:

| Ambiente | Enum de peso | Construtor |
|---|---|---|
| Roblox actual (2025+) | `Enum.FontWeight` | `Font.new(family, weight)` |
| Roblox anterior | `Enum.FontFaceWeight` | `FontFace.new(family, weight)` |
| Delta (engine antigo) | nenhuma | - |

O tema tenta `FontWeight` -> `FontFaceWeight` -> `Enum.Font` e nunca lanca:
qualquer erro na construcao da fonte e apanhado e cai no `Enum.Font`
correspondente (`Gotham`, `GothamMedium`, `SourceSansSemibold`, `GothamBold`).

| Peso | Token | Uso |
|---|---|---|
| Regular | `Theme.getFont("regular")` | legendas, descricoes |
| Medium | `Theme.getFont("medium")` | labels de tabs, body |
| SemiBold | `Theme.getFont("semibold")` | titulos, botoes |
| Bold | `Theme.getFont("bold")` | titulo da intro |

Tamanhos: 9.5 (micro), 10.5 (seccao), 11.5 (descricao), 13 (label), 13.5 (label destacado), 34 (titulo da intro).

Letter-spacing: 0.16 a 0.24 em caixa alta (seccoes, pills, marca). 0.01 a 0.02 em texto corrente.

## Metricas

| Token | Valor |
|---|---|
| `windowW` / `windowH` | 980 x 600 |
| `chromeH` | 46 |
| `sidebarW` | 212 |
| `contentPad` | 22 |
| `rowH` | 42 |
| `controlH` | 44 |
| `radiusLg` | 16 (janela) |
| `radiusMd` | 12 (cards, botoes) |
| `radiusSm` | 8 (tabs) |

Spacing: `xs 4`, `sm 8`, `md 14`, `lg 22`, `xl 34`.

## Movimento

Easing: `Back` na entrada (overshoot), `Sine` na saida e nos fades.

| Duracao | Uso |
|---|---|
| 0.16 s | hover |
| 0.22 s | estado de tab, toggle, slider |
| 0.28 s | fade de aba, abertura |
| 0.34 s | slide de aba (Back) |
| 0.5 s | abertura da janela |

Velocidade global em `Settings -> Animation Speed` (0.5x a 2x). `Settings -> Animations` desliga tudo (vira snap).

## Camadas

De baixo para cima:

1. `Window` — `Frame` translucido, `UICorner` 16, `UIStroke` violeta + `UIStroke` largo para o halo
2. `Aurora` — `Frame` com `UIGradient` a rodar devagar
3. `TopGlow` — gradiente violeta -> rosa no topo, 90 px
4. `Chrome` — barra de 46 px com borda inferior em gradiente
5. `Sidebar` — painel mais escuro com separador de 1 px
6. `Content` — area das abas, `ClipsDescendants` para o slide
7. `CanvasGroup` por aba — fade via `GroupTransparency`
8. `Fab` — botao flutuante, `ZIndex 10`, pulso continuo

## Icones

`src/ui/icons.lua`, 18x18, desenhados com `Frame` + `UICorner` + `UIStroke`.

| Nome | Uso |
|---|---|
| `grid` | Main |
| `eye` | Visuals |
| `gear` | Settings |
| `spark` | Misc |
| `bolt` | marca e Silent Aim |
| `skull` | Hitbox Expander |
| `crosshair` / `target` | ESP e Silent Aim |
| `sun` | luz |
| `power` | unload |
| `link` | Discord |
| `copy` | clipboard |
| `refresh` | reconnect |
| `users` | jogadores |
| `close` | fechar janela |
| `chevron` |Indicador da sidebar |

## Responsividade

| Contexto | Escala |
|---|---|
| PC 1920px | 1.0 |
| PC 1366px | 0.91 |
| Tablet 1024px | 0.68 |
| Mobile retrato 720px | 0.55 |

Base: `viewport.X / 1500`, clamp `[0.62, 1]`. Multiplicador mobile: `0.78`. Multiplicador do utilizador (Settings): `[0.45, 1.15]`.
