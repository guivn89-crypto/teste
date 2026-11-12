import io
import re

MODULES = ["src/ui.lua", "src/visuals.lua", "src/combat.lua", "src/main.lua"]

STOP = set("""bar base name value list item data text color size width height x y row col
key type id ok err self name true false nil and or not then end local function
return if else elseif for while do repeat until break continue table string number
math pairs ipairs select type rawget rawset setmetatable getmetatable pcall error
assert tostring tonumber unpack print next setmetatable pcall coroutine task
active apply anchor attached angle api absolute api""".split())


def strip_comments(src):
    out = []
    for line in src.split("\n"):
        st = line.strip()
        if st.startswith("--"):
            continue
        # remove as strings (aproximado)
        out.append(re.sub(r'"[^"]*"', '""', line))
    return "\n".join(out)


def defines(src):
    names = set()
    for mm in re.finditer(r'^\s*local function ([A-Za-z_][\w]*)', src, re.M):
        names.add(mm.group(1))
    for mm in re.finditer(r'^\s*local ([A-Za-z_][\w]*)\s*(?:=|,\s*\{|\[)', src, re.M):
        names.add(mm.group(1))
    for mm in re.finditer(r'^\s*([A-Za-z_][\w]*)\s*=\s*\{', src, re.M):
        names.add(mm.group(1))
    for mm in re.finditer(r'^\s*function ([A-Za-z_][\w]*)[.:]', src, re.M):
        names.add(mm.group(1))
    for mm in re.finditer(r'^\s*local ([A-Za-z_][\w]*)\s*$', src, re.M):
        names.add(mm.group(1))
    return names


srcs = {m: strip_comments(io.open(m, encoding='utf-8').read()) for m in MODULES}
defs = {m: defines(srcs[m]) for m in MODULES}

print("=== dependencias reais entre modulos ===")
seen = set()
for m in MODULES:
    for name in sorted(defs[m]):
        if len(name) < 4 or name in STOP or name in seen:
            continue
        seen.add(name)
        users = []
        for other in MODULES:
            if other == m:
                continue
            if name in defs[other]:
                continue
            # usa?
            if re.search(r'(?<![\w.])' + re.escape(name) + r'(?![\w])', srcs[other]):
                users.append(other)
        if users:
            print("  %-22s definido em %-18s usado em %s" % (name, m, ", ".join(users)))
