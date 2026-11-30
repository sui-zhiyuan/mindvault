#!/usr/bin/env bash
# render_docx.sh — render a .docx with the real Word engine on the Windows host:
#   PDF + one PNG per page + plain text, all read-only w.r.t. the source.
#
#   render_docx.sh "docs/某文档.docx"
#   render_docx.sh "docs/某文档.docx" --dpi 150 --out .dsh.local/out
#   render_docx.sh --check
#
# Exits: 2 usage/missing file, 3 Word cannot see the source, 4 PowerShell/Word failed or timed out,
#        5 rasterizing failed.
set -uo pipefail

SELF=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SELF/../../../.." && pwd)
SCRATCH="$REPO_ROOT/.dsh.local/docx-render"
PYLIB="$REPO_ROOT/.dsh.local/py312"
PYBIN=${DOCX_PYTHON:-python3}

DPI=${DOCX_DPI:-110}
TIMEOUT=${DOCX_TIMEOUT:-180}
DST=""
SRC=""

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }

find_ps() {
  local c
  for c in "${DOCX_POWERSHELL:-}" powershell.exe /mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe; do
    [ -n "$c" ] || continue
    if [ -x "$c" ] && "$c" -NoProfile -NonInteractive -Command 'exit 0' >/dev/null 2>&1; then
      printf '%s\n' "$c"; return 0
    fi
  done
  return 1
}

check() {
  local ps
  ps=$(find_ps) || { echo "powershell=NONE"; echo "ERROR: powershell.exe not reachable (interop enabled?)"; exit 4; }
  echo "distro=$(sed -n 's/^NAME="\{0,1\}\([^"]*\).*/\1/p' /etc/os-release | head -1)"
  echo "powershell=$ps"
  echo "python=$($PYBIN -c 'import sys;print(sys.version.split()[0])' 2>&1)"
  if [ -d "$PYLIB/pypdfium2" ]; then
    echo "pypdfium2=$($PYBIN -c "import sys;sys.path.insert(0,'$PYLIB');import pypdfium2;print(pypdfium2.PYPDFIUM_INFO)" 2>&1)"
  else
    echo "pypdfium2=MISSING ($PYLIB)"
  fi
  "$ps" -NoProfile -NonInteractive -Command '
    $w=@("C:\Program Files\Microsoft Office\root\Office16\WINWORD.EXE","C:\Program Files (x86)\Microsoft Office\root\Office16\WINWORD.EXE") | Where-Object { Test-Path $_ } | Select-Object -First 1
    "word_exe=" + [string]$w
    "cscript=" + (Get-Command cscript -ErrorAction SilentlyContinue).Source
    "winword_running=" + @(Get-Process WINWORD -ErrorAction SilentlyContinue).Count
  ' 2>&1 | tr -d '\r'
  exit 0
}

while [ $# -gt 0 ]; do
  case "$1" in
    --check) check ;;
    --dpi) DPI=$2; shift 2 ;;
    --timeout) TIMEOUT=$2; shift 2 ;;
    --out) DST=$2; shift 2 ;;
    -h|--help) usage ;;
    -*) die_unknown=1; echo "ERROR: unknown option $1" >&2; usage ;;
    *) SRC=$1; shift ;;
  esac
done

[ -n "$SRC" ] || usage
[ -f "$SRC" ] || { echo "ERROR: no such file: $SRC" >&2; exit 2; }
[ -d "$PYLIB/pypdfium2" ] || { echo "ERROR: rasterizer missing at $PYLIB (see README)" >&2; exit 5; }

PS=$(find_ps) || { echo "ERROR: powershell.exe not reachable" >&2; exit 4; }

WINPATH=$(wslpath -w "$(realpath "$SRC")")
SLUG=$(printf '%s' "$WINPATH" | sha1sum | cut -c1-10)
SRCB64=$(printf '%s' "$WINPATH" | base64 -w0)
PSFILE=$(wslpath -w "$SELF/render_docx.ps1")

LOG=$(timeout "$TIMEOUT" "$PS" -NoProfile -NonInteractive -ExecutionPolicy Bypass \
        -File "$PSFILE" -SrcB64 "$SRCB64" -Slug "$SLUG" 2>&1)
RC=$?
printf '%s\n' "$LOG" | tr -d '\r'

if [ $RC -ne 0 ] || printf '%s' "$LOG" | grep -q '^STATUS=FAILED'; then
  if printf '%s' "$LOG" | grep -q 'ERROR=NO_SOURCE'; then
    echo "ERROR: Word cannot see $WINPATH" >&2; exit 3
  fi
  [ $RC -eq 124 ] && echo "ERROR: timed out after ${TIMEOUT}s" >&2
  exit 4
fi

WINWORK=$(printf '%s\n' "$LOG" | sed -n 's/^WORK=//p' | head -1 | tr -d '\r')
[ -n "$WINWORK" ] || { echo "ERROR: no WORK= in output" >&2; exit 4; }
WSLWORK=$(wslpath -u "$WINWORK")

WORK="$SCRATCH/$SLUG"
rm -rf "$WORK"
mkdir -p "$WORK/png"
cp "$WSLWORK/doc-$SLUG.pdf" "$WORK/doc.pdf" || { echo "ERROR: pdf copy failed" >&2; exit 4; }
# Word's text dump is UTF-16LE with BOM (FSO cannot write UTF-8); normalise it here.
iconv -f UTF-16 -t UTF-8 "$WSLWORK/text.utf16.txt" > "$WORK/text.md" 2>/dev/null \
  || { echo "ERROR: text conversion failed" >&2; exit 4; }
sed -i 's/\r$//' "$WORK/text.md"

$PYBIN "$SELF/rasterize_pdf.py" "$PYLIB" "$WORK/doc.pdf" "$WORK/png" "$DPI" > "$WORK/raster.log" 2>&1
RC=$?
if [ $RC -ne 0 ]; then
  cat "$WORK/raster.log" >&2
  echo "ERROR: rasterizing failed" >&2; exit 5
fi

if [ -n "$DST" ]; then
  mkdir -p "$DST/png"
  cp "$WORK/text.md" "$DST/text.md"
  cp "$WORK"/png/*.png "$DST/png/"
  WORK_VIEW=$DST
else
  WORK_VIEW=$WORK
fi

echo "---"
echo "text : $WORK_VIEW/text.md"
echo "png  : $WORK_VIEW/png"
echo "pdf  : $WORK/doc.pdf"
echo "work : $WORK"
