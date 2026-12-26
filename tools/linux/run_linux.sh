#!/bin/bash
# Compiles the demo for Linux on the Windows PC (no Linux GameMaker needed) and runs its autotest in the Ubuntu machine's
# desktop with its `lxrun` helper. Build libGMSfxr.so first (tools/linux/build_so.sh) and copy it into the extension.
#     bash tools/linux/run_linux.sh [output folder]
cd "$(dirname "$0")/../.." || exit 1
OUT="${1:-_work/linux}"; rm -rf "$OUT"; mkdir -p "$OUT"; W='C:\gmx\gmsfxr\lin'
ssh windowspc "(if exist $W rmdir /s /q $W) & mkdir $W\\src $W\\tools" >/dev/null 2>&1
tar cf - -C source --exclude=out --exclude=third_party --exclude=src --exclude=code_gen --exclude='*.zip' --exclude='*.dll' --exclude='*.dylib' GMSfxr_gml \
  | ssh windowspc "cd /d $W\\src && tar xmf -" 2>/dev/null
# the runtime's Linux runner, from this machine's runtime when the PC's has no Linux module
LR=$(ls /c/ProgramData/GameMakerStudio2/Cache/runtimes/runtime-2024.14.4.268/linux/runner.zip 2>/dev/null)
[ -n "$LR" ] && scp -q "$LR" "windowspc:C:/gmx/gmsfxr/linux_runner.zip" 2>/dev/null
scp -q tools/linux/compile_on_pc.sh "windowspc:C:/gmx/gmsfxr/lin/tools/" 2>/dev/null
ssh windowspc '"C:\Program Files\Git\bin\bash.exe" /c/gmx/gmsfxr/lin/tools/compile_on_pc.sh' 2>/dev/null
ssh windowspc "type $W\\lx.tar" 2>/dev/null | ssh ubuntuvm 'rm -rf ~/run/gmsfxr; mkdir -p ~/run/gmsfxr && tar xf - -C ~/run/gmsfxr && chmod +x ~/run/gmsfxr/GMSfxr && echo GMSfxr > ~/run/gmsfxr/.program' 2>/dev/null
ssh ubuntuvm 'LXRUN_TIMEOUT=600 lxrun gmsfxr GMSFXR_AUTOTEST=1 </dev/null' > "$OUT/linux.txt" 2>/dev/null
# the test writes its lines to the runner's output too: lxrun keeps that in ~/run/<name>.runner.log
ssh ubuntuvm 'cat ~/run/gmsfxr.runner.log' > "$OUT/runner.log" 2>/dev/null
grep -h "SUM\|HASH\|SPEED\|FAIL\|RESULT" "$OUT/runner.log" | sed 's/^\[gmsfxr\] //'
ssh ubuntuvm 'rm -rf ~/run/gmsfxr ~/run/gmsfxr.runner.log ~/.config/GMSfxr' 2>/dev/null; ssh windowspc "rmdir /s /q $W" >/dev/null 2>&1
