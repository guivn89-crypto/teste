# Menu-hyzerlx

Menu de executor para Roblox em Luau. Visual **verde neon** sobre preto profundo, glassmorphism construido com primitivas nativas do Roblox, intro com loading e abas com transicao animada.

Corre em executores de **PC** (Synapse X, Fluxus, Script-Ware, AWP, Codex) e de **mobile** (Delta, Arceus, Hydrogen, Solara) sem adaptations.

---

## AirflowUI (`airflowui/`)

Menu construido com a **AirFlowLibrary** (buscada na internet com
`game:HttpGet`, a partir da RAW do GitHub),
com o layout do **BBC Hub**: cada aba tem duas colunas lado a lado, cada
secao tem o seu cabecalho e a logica pesada fica em marcadores.

### Link RAW (o artefacto)

```
https://raw.githubusercontent.com/guivn56/teste/main/dist/airflowui.lua
```

Um ficheiro, sem `require`, sem a pasta `tabs/` no telemóvel: as 6 abas
vao embutidas. A biblioteca é buscada na RAW do GitHub, por isso já não
precisa do ficheiro local no telemóvel:

```lua
local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/guivn56/Flow/main/AirFlowLibrary.luau"))()
```

### Abas

| Aba | Coluna esquerda | Coluna direita |
|---|---|---|
| **COMBAT** | AIM | GUN · TRIGGERBOT · KILL AURA |
| **PLAYERS** | PLAYERS ESP | ITEMS ESP · RADAR |
| **VISUALS** | WORLD | PLAYER · CROSSHAIR |
| **MISC** | MISC · SOUNDS | DETECT · VAULT SORT · INVENTORY VIEWER |
| **UTILITY** | LOOT · LOOT RANGE | MOVEMENT · FREECAM · BOSS CHECKER |
| **SETTINGS** | UI | KEYBINDS · CONFIG |

### Como uma aba e feita

Cada ficheiro em `airflowui/tabs/` devolve `function(ctx)` e recebe
`ctx = {Library, window, Settings, plainColumn}`. O `Settings` e
partilhado por todas as abas; a logica entra em marcadores
(`-- [LOGICA ... AQUI]`).

### Build

```
python3 airflowui/build.py
```

Escreve `dist/airflowui.lua` (o bundle), `dist/airflowui.lua.map.json`
(sha256 por modulo e do bundle) e `dist/airflowui.lua.source.lua` (a
fonte em claro, para os testes correrem os mesmos bytes). O build e
determinista.

---

## NexusHub (`src/`)

O NexusHub vive em `src/`, partido em 4 modulos (`ui`, `visuals`, `combat`,
`main`). O `build.sh` junta-os num unico ficheiro ofuscado
(`dist/nexus_bundle.lua`): sem `require`, sem filesystem, sem HTTP - cola-se
e executa-se.

### Camadas de evasão

| # | Camada | Como e feita |
|---|---|---|
| 1 | **Hooking stealth** | Hook **manual**: `setreadonly(mt,false)` -> `rawset(mt,"__namecall",...)` -> `setreadonly(mt,true)`. O `hookmetamethod` fica so como fallback. O handler e envolvido em **`newcclosure`**: um closure C nao tem upvalues e o `debug.info` nao revela o codigo que o criou |
| 2 | **Spoofing de retorno** | As funcoes de **validacao** (`IsValid`, `IsAlive`, `IsConnected`, ...) devolvem sempre `true`, tanto como metodo de instance (interceptado no `__namecall`) como global do executor. O **WalkSpeed/JumpPower/JumpHeight** sao escritos no Humanoid, mas o anti-cheat le o valor **ORIGINAL** (hook do `__index`) |
| 3 | **Sanitizacao do ambiente** | O `getfenv` e reescrito: o jogo recebe sempre um ambiente limpo. No **nivel 2** (e acima) o ambiente e ainda mais fechado - nao delega no ambiente real, para que uma enumeracao de globals nao revele nada. As APIs do executor (`gethui`, `hookfunction`, `newcclosure`, `cloneref`, ...) devolvem `nil` ao jogo |
| 4 | **Bloqueio de remotes** | `FireServer` / `InvokeServer` em remotes cujo nome corresponde a report, log, ban, kick, flag, violacao, **detect**, `AC_Report`, ... devolvem `nil` |
| 5 | **Desconexao de conexoes** | `getconnections()` + `debug.info`: as ligacoes cujo chunk e um script de anti-cheat sao desligadas. As ligacoes do proprio menu nunca sao tocadas |
| 6 | **Anti-kick** | `hookfunction` sobre o `Kick` do `LocalPlayer` **e** interceptacao no `__namecall` |

### UI / UX

| Item | Como foi resolvido |
|---|---|
| Tema | **verde neon** (`#22C55E` / `#4ADE80`) sobre preto profundo, com aurora animada e glassmorphism |
| Janela arrastavel | `UserInputService` com `InputBegan` / `InputChanged` / `InputEnded`; funciona com `MouseButton1` (PC) e `Touch` (mobile). O clamp tem em conta o `AnchorPoint` |
| Botao flutuante arrastavel | o mesmo helper, com **threshold de 8 px**: abaixo disso e um toque (abre/fecha o menu), acima e um arrasto |
| Categorias organizadas | `UIListLayout` (`SortOrder.LayoutOrder`) + `UIPadding` na sidebar e no conteudo de cada aba |
| Conteudo responsivo | cada aba e um `ScrollingFrame` com `AutomaticCanvasSize`, `UIListLayout` e `UIPadding`; a altura e medida a mao como fallback |
| Escala | `UIScale` dinamica: `viewport.X / 1500` (limitado a `[0.62, 1]`), `x0.78` em mobile, multiplicada pela escala do utilizador |

### O `newcclosure` e o estado global

Um `newcclosure` **nao tem upvalues**. Por isso o corpo do hook nao pode
usar nenhuma local: le tudo de `__NX_HOOK_STATE`, um global do ambiente
do script (que o jogo nao alcanca, porque cada script tem o seu
ambiente).

Ha um **teste de lint** que garante esta regra: se alguem meter uma local
no corpo do hook, o teste falha (`tools/test_nexus.lua`, seccao 17).

### Interface definitiva (Project Delta)

O menu foi refeito do zero para o Project Delta. As regras:

- **Limpeza total** - nenhum resquicio do Fust Survival (FustAcLab, sd, ...).
  O nucleo de proteccao que fica e o **anti-kick** e o **bloqueio de
  remotes**.
- **Cada aba tem um `ScrollingFrame`** - e obrigatorio: no ecra do
  telemóvel os botoes tem de rolar.
- **Sem logica pesada** - os toggles e os sliders escrevem na tabela
  `Settings`; a matematica fica nos marcadores `-- [LOGICA ... AQUI]`.
- **Por plataforma** - no telemóvel ha um **FOV Circle fixo no centro**;
  no PC aparece a aba **Keys**.

| Aba | Seccoes |
|---|---|
| **Combat** | Aimbot (Smooth, Smoothness, FOV, Team Check, Target Selection, Prediction, Auto Shoot, Sticky Aim) - Silent Aim (Toggle, FOV, Cor do FOV) - Gun Mods (No Recoil, No Spread, No Bullet Drop, No Drag, Instant ADS, Zoom) |
| **Visuals** | Player ESP (Box, Name, Distance, Health, Skeleton, Chams, Tracer, Viewline, Weapon ESP) - NPC ESP - Object ESP (Loot, Crate, Extraction) - Environment (Fullbright, No Fog, Time Changer, No Grass) - Custom Crosshair |
| **World** | Player (WalkSpeed, JumpPower, Anti-AFK) - Utility (Cheater/Mod Detector, Boss Info, Off-screen Arrows) - Config (Save, Load, Unload, UI Scale) - Protection (Anti-Kick, Block Report) |
| **Keys** (so PC) | Aimbot Key, ESP Key, Silent Aim Key, Menu Key |

O **watermark** (`NexusHub | Project Delta`) fica no canto superior
esquerdo, pequeno e semitransparente, para identificar o script sem
tapar a visao.

A tabela `Settings` tem todas as preferencias (as variaveis ficam num
global do ambiente do script, que o jogo nao alcanca):

```lua
Settings.aimbot_smooth = true
Settings.aimbot_smoothness = 8
Settings.aimbot_fov = 120
Settings.aimbot_target = "Nearest"  -- "Nearest" | "Lowest Health"
Settings.silent_aim_color = Color3.fromRGB(34, 197, 94)
Settings.zoom = 1
Settings.walk_speed = 16
-- ...
```

### Notas de implementacao

- **Nunca `rawget` sobre Instances.** No Delta rebenta o cliente
  (`rawget table expected, got instance`). Todas as propriedades sao lidas
  com `pcall`.
- **Caminho quente sem alocacoes.** O hook de `__namecall` corre em todas
  as chamadas de metodo do jogo: so os metodos interessam (`FireServer`,
  `InvokeServer`, `Kick`, `FindFirstChild`, `GetChildren`, ...) e a tabela de
  argumentos so e construida nos metodos que um handler pode reescrever
  (`Raycast`, `FindPartOnRayWithIgnoreList`).
- **Nomes filtrados com cuidado.** So e escondido o namespace do menu
  (`Nexus*`, `Nx*`). Esconder nomes genericos (`Menu`, `ESP`) partia o
  proprio jogo, que deixava de ver o seu botao de menu.
- **Evasion cliente-a-cliente nunca e "indetectavel".** O servidor ve sempre
  o estado real (WalkSpeed, posicao, remotes). Isto protege apenas contra
  anti-cheats que correm no cliente; qualquer validacao no servidor ganha.

### Testes

```bash
bash tools/build.sh
luau tools/test_nexus.lua   # 114 checks: interface definitiva (abas, seccoes,
                            # ScrollingFrame, Settings, dropdown/cor/keybind, FOV
                            # Circle, watermark, mobile vs PC), hook manual +
                            # newcclosure, scans, report, anti-kick, spoof, getfenv
                            # nivel 2, limpeza do Fust, tema verde, arraste,
                            # regressoes e lint do newcclosure
```

O teste corre o ficheiro real contra o mock da API Roblox
(`tools/mock/roblox.lua`) e valida o comportamento, nao a existencia dos
objectos: o remote de report nao chega a disparar, o scan nao encontra a UI,
o anti-cheat le o `WalkSpeed` original, e o arraste mexe mesmo na posicao.

### Bugs corrigidos na auditoria

| # | Bug | Sintoma | Correccao |
|---|---|---|---|
| 1 | A flag que impede o botao de fechar iniciar o arraste nunca voltava a `false` (so o `MouseButton1Click` a repunha) | ao carregar no fechar e largar fora dele, a janela ficava **sem poder ser arrastada** | a flag e reposta em `task.defer` (fim do frame), seja qual for a forma como o clique termina |
| 2 | `Stealth.offNameCall` usava `table.remove` | remover um handler deslocava os ids dos restantes, que passavam a apontar para o handler errado | os ids ficam estaveis: remover marca o slot como `nil` e o hook salta os buracos |
| 3 | `syn` nao era capturado no arranque | `syn.protect_gui` dependia do `checkcaller` existir (depois de proteger os globais, o nome `syn` devolvia o guard) | `syn` passa a ser capturado em `API`, como as outras APIs do executor |

O `mock` tambem foi corrigido: o `InputBegan`/`InputEnded` **propagam para os
ancestrais**, como no motor. Sem essa propagacao, a proteccao do arraste
nunca era exercida nos testes (e o bug 1 passava despercebido).

### O bundle ofuscado do NexusHub

`dist/nexus_bundle.lua` e o `src/` concatenado e ofuscado (mesmo decoder do
bundle com modulos: LZ77 -> complemento byte-a-byte -> base64). O ficheiro
e auto-contido: cola-se e executa-se.

```bash
luau tools/test_nexus_bundle.lua   # 54 checks
```

O teste carrega os bytes exactos do bundle, confirma que nao expoe nenhuma
string do codigo original (nomes de features, APIs de executor, nomes de
executor), descodifica o payload e compara as assinaturas com a fonte, e
s corre o bundle de facto: a UI e construida, o hook e instalado
manualmente, o report e bloqueado, o scan nao encontra a UI, o `Kick` e
engolido, o anti-cheat ve o `WalkSpeed` original e a janela arrasta.

Corre tambem num ambiente de executor (APIs fora de `_G`), que e o cenario
real do Delta/Synapse.

---

## Como executar

### Mobile (Delta, Arceus, Hydrogen)

1. Abre o executor e cola o conteudo do link abaixo.
2. Executa. A intro toca e o menu aparece com o botao flutuante no canto inferior direito.

O ficheiro e auto-contido: nao precisa de filesystem, HTTP ou assets externos. Cola e executa.

### Link directo (o bundle ofuscado)

NexusHub (o bundle dos 4 modulos de `src/`):

```
https://raw.githubusercontent.com/guivn56/teste/main/dist/nexus_bundle.lua
```

Menu-hyzerlx (bundle com os 17 modulos):

```
https://raw.githubusercontent.com/guivn56/teste/main/dist/menu-hyzerlx.lua
```

### PC (Synapse X, Fluxus, Script-Ware, AWP, Codex)

Mesma coisa: cola o conteudo do link no executor e executa.

Alternativa com os ficheiros soltos: copia `main.lua` e a pasta `src/` para a mesma pasta do executor e executa `main.lua`. O loader resolve os modulos por `readfile`, depois por HTTP (`raw.githubusercontent`), depois por `require` nativo.

### Roblox Studio (testes)

1. Cria um `Script` em `ServerScriptService` (ou `StarterPlayerScripts`).
2. Cola o conteudo do bundle.
3. Corre em Play.

Em Studio o `gethui()` nao existe, por isso o menu cai automaticamente para `CoreGui` e depois `PlayerGui`.

---

## Estrutura do repositorio

```
Menu-hyzerlx/
├── build.sh                      junta src/ num unico ficheiro (dist/nexus_bundle.lua)
├── main.lua                      entry point do menu-hyzerlx (legado)
├── src/                          o NexusHub, partido em 4 modulos
│   ├── ui.lua                    tema verde neon, widgets, janela, abas, arrastar
│   ├── visuals.lua               ESP (jogador, NPC, loot, crate), Fullbright
│   ├── combat.lua                aimbot, FOV Circle, silent aim
│   └── main.lua                  proteccao, Settings, features, arranque
├── README.md
├── opencode.json                 config do opencode (agentes)
├── .gitignore
├── design/
│   ├── mockup.html               prancha de conceito (browser)
│   └── tokens.md                 tokens do design (cor, tipografia, movimento)
├── src/
│   ├── init.lua                  bootstrap: ScreenGui, intro, abas
│   ├── ui/
│   │   ├── theme.lua             paleta (verde neon), metricas, tipografia
│   │   ├── compat.lua            ambiente de execucao, hud parent, clipboard
│   │   ├── icons.lua             icones vetoriais (Frame + UICorner + UIStroke)
│   │   ├── widgets.lua           toggle, slider, botao, tile, seccao
│   │   ├── window.lua            janela, sidebar, transicoes, drag, UIScale
│   │   ├── intro.lua             sequencia de loading
│   │   ├── notify.lua            toasts
│   │   └── tabs.lua              construcao do conteudo por aba
│   ├── features/
│   │   ├── registry.lua          registo de features por aba/seccao
│   │   ├── visuals.lua           ESP (Drawing), Fullbright, No Fog, FOV
│   │   ├── combat.lua            silent aim, aimbot, hitbox expander
│   │   ├── protect.lua           hook __namecall, bloqueio de scans, anti-kick
│   │   ├── settings.lua          escala, opacidade, animacoes, FPS
│   │   └── misc.lua              Discord, JobId, Reconnect, Session Info
│   └── util/
│       ├── anim.lua              TweenService + easings
│       └── state.lua             estado dos toggles + listeners
├── tools/
│   ├── build.sh                  gera dist/menu-hyzerlx.lua (menu legado)
│   ├── deps.py                   mapa das dependencias entre os modulos de src/
│   ├── obfuscate.py              ofuscador (LZ77 + cifra + base64)
│   ├── modules.txt               manifesto dos 17 modulos
│   ├── mock/roblox.lua           mock da API Roblox para testes headless
│   ├── enum_check.lua            verifica os membros de Enum contra o Roblox
│   ├── test.lua                  teste dos modulos (183 checks)
│   ├── test_bundle.lua           teste do bundle (50 checks)
│   ├── test_nexus.lua            teste do bundle de src/ (114 checks)
│   └── test_nexus_bundle.lua     teste do bundle do nexus (42 checks)
└── dist/
    ├── menu-hyzerlx.lua          bundle ofuscado do menu legado
    ├── nexus_bundle.lua          NexusHub ofuscado, pronto a colar
    ├── sources.lua               mapa path -> codigo (usado nos testes)
    └── menu-hyzerlx.lua.map.json sha256 por modulo
```

### O NexusHub em 4 modulos

O `src/` e o codigo do NexusHub, partido por responsabilidade. O
`build.sh` concatena-os (pela ordem abaixo) num unico ficheiro e
ofusca-o: o Delta recebe sempre um script so, mas o codigo continua
editavel no GitHub.

| Ficheiro | O que tem |
|---|---|
| `src/ui.lua` | tema verde neon, animacoes, icones, toasts, widgets (toggle, slider, dropdown, cor, keybind), compatibilidade de HUD e a janela (abas, arrastar, UIScale) |
| `src/visuals.lua` | ESP de jogador, NPC, loot, crate, extraccao, Fullbright, No Fog, mira customizada |
| `src/combat.lua` | aimbot (smooth, FOV, team check, target selection, prediction, auto shoot, sticky aim), silent aim, gun mods e o FOV Circle |
| `src/main.lua` | camada de proteccao (anti-kick, remotes), tabela `Settings`, registo de features e o arranque |

Duas regras para nao partir nada quando se edita:

1. **A ordem de concatenacao e a ordem de execucao.** O `build.sh` junta
   `ui` -> `visuals` -> `combat` -> `main`.
2. **O que e partilhado vive na camada de base.** `Runtime`, `camera()`,
   `Theme`, `Anim`, `Widgets` e os servicos estao em `src/ui.lua`; o
   `Stealth` e o `Features` sao globais (partilhados com a interface).
   `tools/deps.py` mapeia as dependencias entre os modulos.

O `src/combat.lua` tem o marcador do silent aim:

```lua
-- [LOGICA SILENT AIM AQUI]
```

---

## Build

```bash
bash build.sh          # o NexusHub (src/ -> dist/nexus_bundle.lua)
bash tools/build.sh    # o menu-hyzerlx legado (legacy/ -> dist/menu-hyzerlx.lua)
```

O `build.sh` da raiz:

- junta `src/ui.lua`, `src/visuals.lua`, `src/combat.lua` e `src/main.lua`
- ofusca o resultado (o mesmo `tools/obfuscate.py` do outro bundle)
- gera `dist/nexus_bundle.lua` (o artefacto para colar no Delta),
  `dist/nexus_bundle.lua.source.lua` (os bytes exactos, para os testes) e
  `dist/nexus_bundle.lua.map.json` (sha256 de cada modulo)

O `tools/build.sh` gera o bundle do menu legado: `dist/menu-hyzerlx.lua`,
`dist/sources.lua` e `dist/menu-hyzerlx.lua.map.json`. O
`tools/modules.txt` e a fonte unica de verdade da lista de modulos do
legado: e consumido tanto pelo `build.sh` como pelo `obfuscate.py`.

### Ofuscacao

O bundle publicado **nao** contem o codigo em texto claro. `tools/obfuscate.py` faz:

1. **minificacao** — remove comentarios e colapsa espacos
2. **compressao LZ77** — o payload vira sequencias de (literal | referencia)
3. **cifra** — complemento byte-a-byte (equivalente a XOR `0xFF`)
4. **base64** — o resultado e seguro para transporte

O ficheiro final e um **loader** que descodifica o payload em memoria e o executa. Nenhuma string do codigo original (nomes de features, APIs de executor, nomes de executor) fica legivel no ficheiro — os testes verificam isso explicitamente.

> Nota: esta ofuscacao e de ofuscacao, nao de virtualizacao. Luraph converte o codigo numa maquina virtual interpretada, o que e mais caro de reverter mas tambem mais lento em runtime. Aqui a prioridade e um ficheiro pequeno e um boot rapido.

O XOR e escrito com subtraccoes (`k - byte`) em vez do operador bitwise `~`, porque nem todas as versoes do Luau aceitam `~` e o bundle tem de correr em qualquer executor.

---

## Testes

Os testes correm em Luau CLI contra um mock da API Roblox (`tools/mock/roblox.lua`), com um event loop de tempo virtual.

```bash
bash tools/build.sh
luau tools/test.lua          # 183 checks: enums, modulos, boot, abas, features, bypass, regressoes
luau tools/test_bundle.lua   # 50 checks: bundle ofuscado corre e nao expoe strings
luau tools/test_nexus.lua    # 114 checks: NexusHub (src/ concatenado) headless
luau tools/test_nexus_bundle.lua # 54 checks: bundle do NexusHub ofuscado
```

O mock simula `Instance`, sinais, `TweenService` (execucao instantanea), `Lighting`, `UserInputService` e `task` com tempo virtual, para que o boot completo corra headless.

### O mock tem de ser fiel ao motor

Um mock que aceita mais do que o motor esconde bugs. As regras que o mock impoe hoje:

| Regra | O que acontecia sem ela |
|---|---|
| `rawget(instance, ...)` lanca `rawget table expected, got instance` | o hook de `__namecall` rebentava a cada chamada de metodo do jogo |
| `type(instance)` devolve `userdata`, `type(Vector3)` devolve `vector` | `type(v) == "table"` passava nos testes e falhava no executor (silent aim desligado) |
| `GroupTransparency` so existe no `CanvasGroup` | o toast rebentava a cada `Notify.show` |
| `ScreenGui` so pode ser parentizado dentro de `CoreGui`/`PlayerGui`/`StarterGui` | o menu ficava invisivel no Delta |
| Atribuicao de propriedade invalida lanca `X is not a valid member of Frame` | erros de propriedade passavam despercebidos |
| `InputBegan` entrega so o `InputObject` (nao a instancia) | o drag e os sliders nao podiam ser testados |

O mock tambem valida as propriedades por classe: escrever `GroupTransparency` num `Frame` lanca, tal como no motor.

O `enum_check.lua` compara os membros de `Enum` usados em `src/` com um catalogo explicito do Roblox, e verifica tambem que o mock nao tem membros a mais; cada modulo e carregado isoladamente (seccao `[1b]` no `test.lua`), porque um erro no topo de um modulo so aparece quando esse modulo e o primeiro a ser carregado.

### O mock simula o hook de verdade

O mock **nao** ignora o bypass: implementa a metatable partilhada das instances (como no Roblox), o `__namecall`, `getnamecallmethod()`, `checkcaller()` e `hookmetamethod`. Por isso os testes conseguem verificar que:

- o scan do jogo pela UI devolve `nil`
- o resto do container continua visivel (sem falsos positivos)
- o proprio menu se ve (o executor nao se bloqueia a si proprio)
- o `getfenv` devolve um ambiente limpo ao jogo e o ambiente real ao executor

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

---

## Abas

| Aba | Seccao | Conteudo |
|---|---|---|
| **Main** | Combat | Silent Aim, Aimbot, Hitbox Expander, Aim FOV, Aim Smooth, Aim Jitter, Hit Chance, Hitbox Scale |
| **Visuals** | Overlay | ESP, ESP Box, ESP Names, ESP Health |
| **Visuals** | Lighting | Fullbright, No Fog, Field of View, Brightness |
| **Settings** | Interface | UI Scale, Background Opacity, Animations |
| **Settings** | Performance | FPS Counter, Animation Speed |
| **Misc** | Protection | Block Scans, Block Report, Anti-Kick, Clean getfenv |
| **Misc** | Utilities | Copy Discord, Copy Server ID |
| **Misc** | Session | Reconnect, Session Info |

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

A janela tem `AnchorPoint` no centro, por isso o clamp tem em conta metade do tamanho (senao a janela saia meio ecra e deixava de ser arrastavel para esse lado). O botao de fechar nao inicia o drag.

### Transicao de abas

A aba actual desliza para a esquerda com fade (`GroupTransparency` -> 1). A nova entra pela direita com `Enum.EasingStyle.Back`. O indicador da sidebar desliza com o mesmo easing.

### Combate (PvP)

`src/features/combat.lua` tem tres modos, todos com o mesmo objectivo: acertar onde o outro jogador nao ve.

**Silent Aim** — reescreve o raycast do jogo (`Raycast` e `FindPartOnRayWithIgnoreList`) para apontar ao `Head` do inimigo. O tiro sai da camara, mas vai ao alvo: o movimento do jogador nao desfaz a mira.

**Aimbot** — interpola a camara (`CFrame:Lerp`) na direccao do alvo. Controlado por:

| Slider | Efeito |
|---|---|
| `Aim FOV` | raio (graus) a partir do qual o inimigo e considerado |
| `Aim Smooth` | velocidade da interpolacao (mais alto = mais lento = mais humano) |
| `Aim Jitter` | desvio aleatorio da mira |
| `Hit Chance` | probabilidade de o tiro acertar |

O `Hit Chance` e o que torna a mira humana: nem todos os tiros acertam, como um jogador real. Combinado com o jitter e o smooth, o comportamento nao e mecanico.

O alvo e re-seleccionado de 3 em 3 frames e o jitter e actualizado de 7 em 7 — o loop de render nao aloca nada por frame.

**Hitbox Expander** — aumenta as partes do corpo (`HumanoidRootPart`, `Head`, `UpperTorso`, `Torso`) por um factor configuravel, com:

- `CanCollide` desligado nas partes expandidas (sem isso a fisica atirava o alvo para o ar)
- trava da velocidade (`AssemblyLinearVelocity` / `AssemblyAngularVelocity`)
- destaque vermelho (`Highlight`) a indicar onde esta a hitbox grande

### Bypass / proteccao

`src/features/protect.lua` e a camada anti-cheat. Tudo o que vem a seguir e opcional e pode ser ligado/desligado na aba **Misc**.

**Hook manual de `__namecall`** — o `__namecall` vive na metatable partilhada por todas as instances do Roblox. Em vez de `hookmetamethod` (que os anti-cheats detectam procurando metatables modificadas), o codigo faz:

```
setreadonly(mt, false) -> rawset(mt, "__namecall", ...) -> setreadonly(mt, true)
```

Se a metatable nao for acessivel, cai para `hookmetamethod` como fallback. O metodo usado fica registado em `Protect.hookMethod` (`"manual"`, `"hookmetamethod"` ou `"none"`).

O hook tem duas fases:

1. **antes** da chamada — os handlers das features (silent aim) podem reescrever os **argumentos**; a chamada original e feita uma unica vez, com os argumentos finais;
2. **depois** da chamada — os resultados podem ser substituidos (filtrar um scan, bloquear um report, anular um `Kick`).

O hook corre em **todas** as chamadas de metodo do jogo, por isso e mantido sem alocacoes por chamada: a classificacao de cada instancia (`CoreGui`? `PlayerGui`? container nosso?) e cacheada por instancia, as APIs do executor sao memorizadas, e o ambiente limpo do `getfenv` e um proxy (nao uma copia do ambiente inteiro).

**Bloqueio de scans** — quando o jogo procura a UI, o resultado e `nil`. O filtro so se aplica quando:

- o receiver e um container onde a UI pode estar (os nossos containers, `CoreGui`, `PlayerGui`), e
- a chamada vem do jogo (`checkcaller()` devolve `false` — a documentacao do Synapse diz que `checkcaller()` e `true` quando a thread foi criada pelo executor)

Por isso o proprio menu continua a ver-se a si mesmo. Nomes filtrados: `ESP`, `Silent`, `Menu`, `Hitbox`, `Aimbot`, e o prefixo do menu.

**Bloqueio de report** — `FireServer` / `InvokeServer` em remotes de report ou ban devolvem `nil`.

**Anti-Kick** — `hookfunction` sobre `Kick` do `LocalPlayer`, para o cliente nao ser expulso.

**`getfenv` limpo** — quando o jogo inspecciona o ambiente, recebe uma tabela que delega no ambiente real mas esconde os nomes das APIs do executor (`gethui`, `hookmetamethod`, `cloneref`, ...). As nossas chamadas veem o ambiente real, senao os modulos deixavam de encontrar as APIs.

### Ambiente de execucao

O erro classico em Roblox: `rawget(_G, "hookfunction")` devolve `nil`, porque a tabela global partilhada esta praticamente vazia — as APIs do executor sao injectadas no **ambiente do script**.

Por isso `src/ui/compat.lua` expoe `Compat.execGlobal(nome)`, que procura em varios sitios, por ordem:

1. o ambiente de execucao capturado no carregamento
2. `getgenv()` (Synapse/Fluxus/Codex)
3. `getfenv(0)` e `getfenv(1)`
4. `_G`

Todos os modulos usam `Compat.execGlobal` em vez de aceder a `_G` directamente.

### Onde a UI e desenhada

Ordem do container da HUD (`Compat.createScreenGui`):

1. `gethui()` (Synapse, Fluxus, Codex) — container protegido do executor.
   Se o executor devolver um `ScreenGui` em vez de um container, esse
   `ScreenGui` e usado directamente (nao se pode parentar um `ScreenGui`
   dentro de outro `ScreenGui`).
2. `CoreGui`, com `syn.protect_gui` / `protectgui` quando existem.
3. `PlayerGui` (Studio, ou executor sem `CoreGui`).

Um `ScreenGui` criado em runtime **so e desenhado** dentro de `CoreGui`,
`PlayerGui` ou `StarterGui` (ou de um descendente). Por isso a antiga
pasta dentro de `workspace.CurrentCamera` foi removida: no Delta o menu
ficava invisivel, porque um `ScreenGui` fora de um container valido nao e
renderizado.

`PlayerGui` e `CoreGui` sao os containers que o anti-cheat procura, por
isso o container final e sempre registado em `Protect.protectContainer`
e a UI e marcada com `Protect.hide`.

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

## Cache do CDN

O `raw.githubusercontent.com` tem `max-age=300`. Depois de um push, o link pode
servir a versao anterior durante cerca de 5 minutos. Se o menu nao actualizar,
espera 5 minutos e volta a colar o link.

---

## Licenca

Uso interno. Nao redistribuir sem autorizacao.
