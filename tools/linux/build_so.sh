#!/bin/bash
# Builds libGMSfxr.so on the Ubuntu VM, inside the 22.04 area (jammy), so it loads on 22.04 and newer.
cd ~/Github/GMSfxr/source/GMSfxr_gml/extensions/GMSfxr/source || exit 1
rm -rf out
jammy cmake --preset linux-clang-x64-release 2>&1 | tail -5
jammy cmake --build --preset linux-clang-x64-release > ~/gmsfxr_build.log 2>&1; echo "build exit $?"
grep -E "warning|error" ~/gmsfxr_build.log | sort | uniq -c | head -30
tail -2 ~/gmsfxr_build.log
ls -l ../*.so
ldd ../*.so
objdump -T ../*.so | grep -oE "(GLIBC|GLIBCXX|CXXABI)_[0-9.]+" | sort -Vu | tail -4
objdump -T ../*.so | grep -c "__EXT_NATIVE__"
