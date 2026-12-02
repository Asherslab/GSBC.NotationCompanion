#!/bin/zsh
# One carol through the OMR clean-up pipeline, into source/staging (not the app library):
#   OMR (.mxl, possibly split into --pN parts) -> MEI -> merge -> source/fixes/<Carol>.fix
#   -> source/lyrics/<Carol>.txt -> bar check -> proof renders -> comparison sheets vs the slides.
# usage: scripts/carol.sh <Carol-Folder-Name> [--install "Title"]
set -euo pipefail
cd "${0:A:h}/.."
C=$1; ID=${(L)C}; T=source/staging; TOOL=.build/debug/notation-tool
PY=${PYTHON:-python3}
[[ -x $TOOL ]] || swift build --product notation-tool >/dev/null
if [[ -f source/transcriptions/$C.txt ]]; then
  # hand transcription (OMR draft was too broken to patch)
  mkdir -p $T/$ID
  python3 -I tools/build_mei.py source/transcriptions/$C.txt $T/.built-$ID.mei
  $TOOL import $T/.built-$ID.mei --id $ID --title $C --library $T 2>&1 | grep -v '^\[' >/dev/null
  cp $T/$ID/score.mei $T/$ID/score.omr.mei
  parts=()
else
parts=( source/omr/$C.mxl(N) source/omr/$C--p*.mxl(Nn) )
[[ ${#parts} -gt 0 ]] || { echo "no OMR output or transcription for $C" >&2; exit 1; }
fi
mkdir -p $T/.parts
meis=()
for p in $parts; do
  pid=${(L)${p:t:r}}
  $TOOL import $p --id $pid --title $pid --library $T/.parts 2>&1 | grep -v '^\[' >/dev/null
  meis+=$T/.parts/$pid/score.mei
done
if [[ ${#parts} -gt 0 ]]; then
  $TOOL import ${meis[1]} --id $ID --title $C --library $T 2>&1 | grep -v '^\[' >/dev/null
  python3 -I tools/mei_merge.py $T/$ID/score.omr.mei $meis
fi
cp $T/$ID/score.omr.mei $T/$ID/score.mei
[[ -f source/fixes/$C.fix ]] && python3 -I tools/mei_fix.py $T/$ID/score.omr.mei source/fixes/$C.fix -o $T/$ID/score.mei
[[ -f source/lyrics/$C.txt ]] && { python3 -I tools/add_lyrics.py $T/$ID/score.mei source/lyrics/$C.txt || true; }
python3 -I tools/check_bars.py $T/$ID/score.mei | grep -E "CHECK|bars in"
perl -e 'alarm 180; exec @ARGV' $TOOL proof $ID --out $T/proof/$ID --style hymnal --library $T 2>&1 | grep -v '^\[' >/dev/null
for v in $T/proof/$ID/V*L1.png(N); do
  n=${${v:t}#V}; n=${n%%L*}
  $PY -I tools/compare_lines.py source/carol-lines/$C $T/proof/$ID $T/proof/$ID-compare-v$n.png $n >/dev/null
done
ls $T/proof/$ID-compare-v*.png 2>/dev/null || $PY -I tools/compare_lines.py source/carol-lines/$C $T/proof/$ID $T/proof/$ID-compare-v1.png 1
if [[ ${2:-} == --install ]]; then
  $TOOL import $T/$ID/score.mei --id $ID --title "$3" --source "DigitalSongsAndHymns slides via OMR, reviewed" 2>&1 | grep -v '^\['
fi
