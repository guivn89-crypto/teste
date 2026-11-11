# Menu-hyzerlx

Menu de executor para Roblox em Luau. Visual cyberpunk (roxo neon + rosa sobre preto profundo), glassmorphism construido com primitivas nativas do Roblox, intro com loading e abas com transicao animada.

Corre em executores de **PC** (Synapse X, Fluxus, Script-Ware, AWP, Codex) e de **mobile** (Delta, Arceus, Hydrogen, Solara) sem adaptations.

---

## Como executar

### Mobile (Delta, Arceus, Hydrogen)

1. Abre o executor e cola o conteudo de `dist/menu-hyzerlx.lua`.
2. Executa. A intro toca e o menu aparece com o botao flutuante no canto inferior direito.

O ficheiro e auto-contido: nao precisa de filesystem, HTTP ou assets externos. Cola e executa.

### PC (Synapse X, Fluxus, Script-Ware, AWP, Codex)

Mesma coisa: cola `dist/menu-hyzerlx.lua` no executor e executa.

Alternativa com os ficheiros soltos: copia `main.lua` e a pasta `src/` para a mesma pasta do executor e executa `main.lua`. O loader resolve os modulos por `readfile`, depois por HTTP (`raw.githubusercontent`), depois por `require` nativo.

### Roblox Studio (testes)

1. Cria um `Script` em `ServerScriptService` (ou `StarterPlayerScripts`).
2. Cola o conteudo de `dist/menu-hyzerlx.lua`.
3. Corre em Play.

Em Studio o `gethui()` nao existe, por isso o menu cai automaticamente para `CoreGui` e depois `PlayerGui`.

---

## Estrutura do repositorio

```
Menu-hyzerlx/
├── main.lua                      entry point + resolver de modulos
├── README.md
├── opencode.json                 config do opencode (agentes)
├── .gitignore
├── design/
│   ├── mockup.html               prancha de conceito (browser)
│   └── tokens.md                 tokens do design (cor, tipografia, movimento)
├── src/
│   ├── init.lua                  bootstrap: ScreenGui, intro, abas
│   ├── ui/
│   │   ├── theme.lua             paleta, metricas, tipografia
│   │   ├── compat.lua            deteccao de executor, hud parent, clipboard
│   │   ├── icons.lua             icones vetoriais (Frame + UICorner + UIStroke)
│   │   ├── widgets.lua           toggle, slider, botao, tile, seccao
│   │   ├── window.lua            janela, sidebar, transicoes, drag, UIScale
│   │   ├── intro.lua             sequencia de loading
│   │   ├── notify.lua            toasts
│   │   └── tabs.lua              construcao do conteudo por aba
│   ├── features/
│   │   ├── registry.lua          registo de features por aba
│   │   ├── visuals.lua           ESP, Fullbright, No Fog, Bloom, FOV
│   │   ├── combat.lua            Auto Farm, Kill All, Anti-Aim
│   │   ├── settings.lua          escala, opacidade, animacoes, FPS
│   │   └── misc.lua              Discord, JobId, Reconnect, Session Info
│   └── util/
│       ├── anim.lua              TweenService + easings
│       └── state.lua             estado dos toggles + listeners
├── tools/
│   ├── build.sh                  gera dist/menu-hyzerlx.lua
│   ├── bundle.luau               manifesto dos modulos
│   ├── mock/roblox.lua           mock da API Roblox para testes headless
│   ├── enum_check.lua            verifica os membros de Enum contra o Roblox
│   ├── test.lua                  teste dos modulos (144 checks)
│   └── test_bundle.lua           teste do bundle (28 checks)
└── dist/
    ├── menu-hyzerlx.lua          bundle pronto a colar
    ├── sources.lua               mapa path -> codigo (usado nos testes)
    └── menu-hyzerlx.lua.map.json sha256 por modulo
```

---

## Build

```bash
bash tools/build.sh
```

Gera:

- `dist/menu-hyzerlx.lua` — ficheiro unico, auto-contido, pronto a colar no executor
- `dist/sources.lua` — mapa `path -> codigo Luau`
- `dist/menu-hyzerlx.lua.map.json` — sha256 de cada modulo

O bundle embebe cada modulo como string. O `main.lua` compila cada modulo como fabrica (`return function(require) ... end`) e injeta o resolver local, por isso:

- nao toca em `_G.require`
- nao precisa de `setfenv` (Roblox puro nao tem)
- nao depende de rede nem de filesystem

---

## Testes

Os testes correm em Luau CLI contra um mock da API Roblox (`tools/mock/roblox.lua`), com um event loop de tempo virtual.

```bash
bash tools/build.sh
luau tools/test.lua          # 144 checks: enums, modulos, boot, abas, features, bypass
luau tools/test_bundle.lua   # 28 checks: o bundle corre como ficheiro unico
```

O mock simula `Instance`, sinais, `TweenService` (execucao instantanea), `Lighting`, `UserInputService` e `task` com tempo virtual, para que o boot completo corra headless.

### O mock tem de ser fiel ao motor

O mock da API lanca erro ao ler um membro inexistente de uma enum, tal como o Roblox:

```
X is not a valid member of Enum
```

E as enums do mock tem os **nomes e valores reais**. Isto importa: se o mock aceitar `Enum.EasingStyle.Expo` (que o Roblox nao tem), o codigo passa nos testes e rebenta no executor. Por isso:

- `tools/enum_check.lua` compara os membros de `Enum` usados em `src/` com um catalogo explicito do Roblox, e verifica tambem que o mock nao tem membros a mais;
- cada modulo e carregado isoladamente (seccao `[1b]` no `test.lua`), porque um erro no topo de um modulo so aparece quando esse modulo e o primeiro a ser carregado.

Os enums usados e onde:

| Enum | Onde |
|---|---|
| `Enum.EasingStyle` | `src/util/anim.lua` |
| `Enum.EasingDirection` | `src/util/anim.lua` |
| `Enum.Font` / `Enum.FontWeight` | `src/ui/theme.lua` |
| `Enum.HighlightDepthMode` | `src/features/visuals.lua`, `src/features/combat.lua` |
| `Enum.UserInputType` | `src/ui/widgets.lua`, `src/ui/window.lua` |
| `Enum.ApplyStrokeMode` | `src/ui/widgets.lua`, `src/ui/window.lua`, `src/ui/intro.lua`, `src/ui/notify.lua` |
| `Enum.TextXAlignment` / `Enum.TextYAlignment` / `Enum.TextTruncate` | `src/ui/widgets.lua`, `src/ui/window.lua`, `src/ui/intro.lua`, `src/ui/notify.lua` |
| `Enum.SortOrder` / `Enum.VerticalAlignment` / `Enum.HorizontalAlignment` | `src/ui/notify.lua`, `src/ui/window.lua` |
| `Enum.ZIndexBehavior` | `src/ui/compat.lua` |

---

## Abas

| Aba | Conteudo |
|---|---|
| **Main** | Auto Farm (toggle), Kill All, Anti-Aim |
| **Visuals** | ESP Box, ESP Names, Field of View, Fullbright, No Fog, Bloom, Brightness |
| **Settings** | UI Scale, Background Opacity, Animations, Animation Speed, FPS Counter |
| **Misc** | Copy Discord, Copy Server ID, Reconnect, Session Info |

---

## Notas de implementacao

### Glassmorphism sem CSS

Roblox nao tem `backdrop-filter`. O vidro e construido com o que existe:

- `Frame` translucido (`BackgroundTransparency`)
- `UICorner` para o raio
- `UIStroke` para o bordo
- `UIGradient` para o sheen no topo e para a aurora animada
- `CanvasGroup` + `GroupTransparency` para fade do conteudo inteiro

### Icones

`src/ui/icons.lua` desenha os icones com primitivas (`Frame` + `UICorner` + `UIStroke`). Sem SVG, sem PNG, sem `rbxassetid`, sem download. Funciona em qualquer executor.

### Responsividade

`UIScale` dinamico em `src/ui/window.lua`:

- escala base = `viewport.X / 1500`, limitado a `[0.62, 1]`
- mobile (touch sem mouse) multiplica por `0.78`
- o `UIScale` do utilizador (Settings) multiplica por cima
- recalculado quando o viewport muda (rotacao de ecra no mobile)

### Drag

`UserInputService` com `MouseButton1` e `Touch`. O drag comeca na barra superior e move a janela com clamp aos limites do ecra.

### Transicao de abas

A aba actual desliza para a esquerda com fade (`GroupTransparency` -> 1). A nova entra pela direita com `Enum.EasingStyle.Back`. O indicador da sidebar desliza com o mesmo easing.

### Compatibilidade

`src/ui/compat.lua` deteta o executor por `identifyexecutor()` e depois por probes (`syn`, `fluxus`, `delta`, `wrapy`, `krnl`, `codex`, `solara`, `hydrogen`, `arceus`). Cada probe e `pcall`-protegido.

Ordem do container da HUD: `gethui()` -> `CoreGui` -> `PlayerGui` -> `CoreScriptGui`.

Clipboard: `setclipboard()` quando existe, `GuiService:SetClipboard()` como fallback.

### Tipografia

`src/ui/theme.lua` resolve a fonte em runtime, porque o nome da enum de peso
mudou entre versoes do Roblox e o Delta tem um engine mais antigo:

| Ambiente | Enum de peso | Construtor |
|---|---|---|
| Roblox actual (2025+) | `Enum.FontWeight` | `Font.new(family, weight)` |
| Roblox anterior | `Enum.FontFaceWeight` | `FontFace.new(family, weight)` |
| Delta (engine antigo) | nenhuma | - |

Ordem de tentativa: `FontWeight` -> `FontFaceWeight` -> `Enum.Font`. Todo o
acesso a `Enum` dentro do tema e `pcall`-protegido, porque ler um membro
inexistente de uma enum lanca erro no motor (`X is not a valid member of
Enum`) e isso rebentava o carregamento do modulo inteiro antes de o fallback
poder ser alcancado. O `Enum.Font` e a ultima rede: `Gotham`,
`GothamMedium`, `SourceSansSemibold`, `GothamBold`.

---

## Licenca

Uso interno. Nao redistribuir sem autorizacao.
