# Writes docs/API.md from the /// comments of the library's scripts. Run it after changing them:
#   python tools/make_api_docs.py
import os, re

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
S = os.path.join(ROOT, "source", "GMSfxr_gml", "scripts")
FILES = ["GMSfxr_main"]

out = ["# GMSfxr API", "",
       "Written by `tools/make_api_docs.py` from the comments in the scripts; edit those, not this file.", "",
       "Parameters in [brackets] can be left out. `params` is a struct of the 26 sfxr parameters (from `sfxr_preset`, "
       "`sfxr_params_create`, `sfxr_from_text` ...); `wave` is a rendered wave from `sfxr_render`; `sound` is a GameMaker "
       "sound made by `sfxr_sound_create` or `sfxr_sound_cached`.", "",
       "Wave shapes: `SFXR_SQUARE` (0), `SFXR_SAWTOOTH` (1), `SFXR_SINE` (2), `SFXR_NOISE` (3).", ""]
count = 0
for name in FILES:
    lines = open(os.path.join(S, name, name + ".gml"), encoding="utf-8").read().splitlines()
    doc = []
    for line in lines:
        t = line.strip()
        sec = re.match(r"// ---- (.+?) -+$", t)
        if sec:
            out += ["## " + sec.group(1)[0].upper() + sec.group(1)[1:], ""]
            continue
        if t.startswith("///"):
            doc.append(t[3:].strip())
            continue
        if t.startswith("function ") and doc and doc[0].startswith("@func"):
            call = doc[0][5:].strip()
            desc, ret = [], ""
            for d in doc[1:]:
                if d.startswith("@desc"):
                    desc.append(d[5:].strip())
                elif d.startswith("@returns"):
                    m = re.match(r"@returns \{(.+?)\}\s*(.*)", d)
                    if m:
                        ret = ("`" + m.group(1) + "` " + m.group(2)).strip()
                else:
                    desc.append(d)
            out += ["### " + call.split("(")[0], "", "`" + call + "`", ""]
            if desc:
                out += [" ".join(desc), ""]
            if ret:
                out += ["Returns " + ret, ""]
            count += 1
        doc = []
text = re.sub(r"## [^\n]*\n\n(?=## )", "", "\n".join(out))
open(os.path.join(ROOT, "docs", "API.md"), "w", encoding="utf-8", newline="\n").write(text.rstrip() + "\n")
print("docs/API.md:", count, "functions")
