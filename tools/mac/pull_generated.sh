#!/bin/bash
# Copies what extgen generated on the Mac (and the Mac/iOS binaries) back into this repo.
# MAC_SSH: extra ssh options for the Mac (for example -o HostName=<its address> when its .local name fails).
# Run it after every extgen run, before the next sync_to_mac.sh / sync_to_windowspc.sh: those send this repo's
# GMSfxr.yy, which must be the one extgen patched.
set -e
cd "$(dirname "$0")/../../.."
E=GMSfxr/source/GMSfxr_gml/extensions/GMSfxr
ssh $MAC_SSH macmini "cd ~/Github && tar cf - GMSfxr/source/GMSfxr_gml/scripts/GMSfxr_API GMSfxr/source/GMSfxr_gml/scripts/ExtensionCore_api \
  $E/GMSfxr.yy $E/injections $E/AndroidSource/Java $E/source/code_gen $E/source/cmake $E/source/CMakeLists.txt \
  $E/source/CMakePresets.json $E/source/extgen.schema.json \
  \$(ls -d $E/libGMSfxr.dylib $E/iOSSourceFromMac 2>/dev/null)" | tar xf -
