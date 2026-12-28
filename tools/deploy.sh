#!/usr/bin/env bash
# 혜원포털 화면 배포 — 이 파일 하나로 끝낸다. (Windows 는 Git Bash 에서 실행)
#
#   bash tools/deploy.sh --check   점검만 한다. 아무것도 올리지 않는다.
#   bash tools/deploy.sh           점검 → 올리기 → 두 번째 주소에 복사 → 두 주소 확인
#
# 규칙
#   - 선생님이 «배포해»라고 한 뒤에만 --check 없이 실행한다.
#   - 실행 전에 바꾼 것을 main 에 커밋해 둔다. 이 스크립트는 코드를 고치지 않는다.
#   - 서버(hyewon-portal-gas)를 바꿨으면 서버를 먼저 올리고 «Deploy Apps Script» 가 끝난 뒤 실행한다.
#   - 중간에 «실패»가 나오면 고치려 하지 말고 그 줄을 그대로 선생님께 알린다.
#
# 폴더: 기본은 이 저장소 옆의 arete929-pages, hyewon-portal-gas.
#       다르면 PAGES_DIR, GAS_DIR 환경 변수로 알려 준다.
set -euo pipefail

CHECK=0
for a in "$@"; do
  case "$a" in
    --check) CHECK=1 ;;
    *) echo "모르는 옵션: $a (쓸 수 있는 것: --check)"; exit 2 ;;
  esac
done

PORTAL="$(cd "$(dirname "$0")/.." && pwd)"
PAGES="${PAGES_DIR:-$PORTAL/../arete929-pages}"
GAS="${GAS_DIR:-$PORTAL/../hyewon-portal-gas}"
SUB="hyewon"                                   # arete929-pages 안의 폴더
KEEP="README.md"                               # arete929-pages/hyewon 에만 있는 파일 (지우지 않는다)
URLS="${VERIFY_URLS:-https://arete929.github.io/hyewon-portal https://hyewon.arete929.kr}"
WAIT="${VERIFY_WAIT:-300}"                     # 새 화면이 뜰 때까지 기다리는 최대 초

step() { echo; echo "[$1] $2"; }
ok()   { echo "  확인: $*"; }
warn() { echo "  주의: $*"; }
fail() { echo; echo "실패: $*"; echo "배포를 멈췄어요."; exit 1; }
push() {                                       # push <폴더> : 네트워크 오류면 4번까지 다시
  local n=0
  until git -C "$1" push origin main; do
    n=$((n+1)); [ "$n" -ge 4 ] && return 1
    echo "  다시 시도 ($n)…"; sleep $((n*5))
  done
}
title_ver() { grep -o '<title>혜원포털 v[0-9.]*' "$1" | head -1 | sed 's/.*v//'; }

cd "$PORTAL"
git config core.quotepath false

# ---------------------------------------------------------------- 1. 점검
step 1 "저장소 상태"
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || fail "hyewon-portal 이 main 브랜치가 아니에요."
[ -z "$(git status --porcelain)" ] || fail "커밋하지 않은 변경이 있어요. 먼저 커밋하세요."
git fetch -q origin main
[ -z "$(git rev-list HEAD..origin/main)" ] || fail "GitHub 의 main 이 더 새로워요. 먼저 받아서 합치세요."
AHEAD="$(git rev-list origin/main..HEAD | wc -l | tr -d ' ')"
ok "main, 깨끗함, 올릴 커밋 ${AHEAD}개"

[ -d "$PAGES/.git" ] || fail "arete929-pages 폴더가 없어요: $PAGES"
[ "$(git -C "$PAGES" rev-parse --abbrev-ref HEAD)" = "main" ] || fail "arete929-pages 가 main 브랜치가 아니에요."
[ -z "$(git -C "$PAGES" status --porcelain -- "$SUB")" ] || fail "arete929-pages/$SUB 에 커밋하지 않은 변경이 있어요."
git -C "$PAGES" config core.quotepath false
git -C "$PAGES" fetch -q origin main
[ -z "$(git -C "$PAGES" rev-list origin/main..HEAD)" ] || fail "arete929-pages 에 올리지 않은 커밋이 있어요."
ok "arete929-pages 준비됨"

step 2 "버전 번호"
VA="$(title_ver admin/index.html)"; VR="$(title_ver report/index.html)"
[ -n "$VA" ] && [ "$VA" = "$VR" ] || fail "탭 제목 버전이 달라요 (관리자 v$VA, 학생 v$VR)."
EXP="$(grep -o 'const WEB_EXPECTS_SERVER = [0-9]*' admin/index.html | grep -o '[0-9]*$' || true)"
[ "${VA%%.*}" = "$EXP" ] || fail "화면 버전 v$VA 의 앞 숫자와 WEB_EXPECTS_SERVER($EXP)가 달라요."
ok "화면 v$VA, 서버 v$EXP 를 기대"
if [ -d "$GAS/.git" ]; then
  git -C "$GAS" fetch -q origin main || true
  SV="$(git -C "$GAS" show origin/main:gas/Code.gs | grep -o '^var SERVER_VERSION = [0-9]*' | grep -o '[0-9]*$' || true)"
  [ -n "$SV" ] && [ "$SV" -ge "$EXP" ] || fail "GitHub 의 서버 코드는 v$SV 인데 화면은 v$EXP 를 기대해요. 서버를 먼저 올리세요."
  [ -z "$(git -C "$GAS" rev-list origin/main..HEAD 2>/dev/null)" ] || warn "hyewon-portal-gas 에 올리지 않은 커밋이 있어요."
  ok "GitHub 의 서버 코드 v$SV"
else
  warn "hyewon-portal-gas 폴더가 없어 서버 버전은 확인하지 못했어요."
fi
LIVE_V="$(curl -fsS -m 20 "${URLS%% *}/report/index.html?nc=$RANDOM$RANDOM" 2>/dev/null | grep -o '<title>혜원포털 v[0-9.]*' | head -1 | sed 's/.*v//' || true)"
if [ "$LIVE_V" = "$VA" ] && ! git diff --quiet origin/main HEAD -- admin report note import index.html; then
  fail "화면을 고쳤는데 버전이 지금 사이트와 같은 v$VA 예요. 탭 제목 버전을 올리세요."
fi
ok "지금 사이트 v${LIVE_V:-확인 못 함} → 올릴 것 v$VA"

step 3 "화면 코드 문법"
if command -v node >/dev/null 2>&1; then
  node - <<'EOF' || fail "화면 코드에 문법 오류가 있어요. 위 줄을 보세요."
const fs = require('fs'), vm = require('vm');
let bad = 0, n = 0;
for (const f of ['index.html', 'admin/index.html', 'report/index.html', 'note/index.html', 'import/index.html']) {
  if (!fs.existsSync(f)) continue;
  const html = fs.readFileSync(f, 'utf8');
  const re = /<script([^>]*)>([\s\S]*?)<\/script>/g;
  let m;
  while ((m = re.exec(html))) {
    if (/\bsrc=/.test(m[1])) continue;
    if (/type=["']?(?!text\/javascript|module)[^"'\s>]+/.test(m[1])) continue;   // JSON 등
    if (/type=["']?module/.test(m[1])) continue;
    n++;
    try { new vm.Script(m[2], { filename: f }); }
    catch (e) { bad++; console.log('  ' + f + ' (' + html.slice(0, m.index).split('\n').length + '번째 줄부터): ' + e.message); }
  }
}
console.log('  확인: 스크립트 ' + n + '개');
process.exit(bad ? 1 : 0);
EOF
else
  warn "node 가 없어 문법 검사를 건너뛰었어요."
fi

if [ "$CHECK" = 1 ]; then
  echo; echo "점검 통과 (v$VA). 아무것도 올리지 않았어요."
  exit 0
fi

# ---------------------------------------------------------------- 2. 올리기
SHA="$(git rev-parse --short HEAD)"
SUBJECT="$(git log -1 --format=%s)"

step 4 "hyewon-portal 올리기"
if [ "$AHEAD" -gt 0 ]; then push "$PORTAL" || fail "hyewon-portal 을 올리지 못했어요."; ok "올림 ($SHA)"
else ok "이미 올라가 있어요 ($SHA)"; fi

step 5 "arete929-pages/$SUB 에 복사"
git -C "$PAGES" merge -q --ff-only origin/main || fail "arete929-pages 를 최신으로 맞추지 못했어요."
mkdir -p "$PAGES/$SUB"
git ls-files -z | while IFS= read -r -d '' f; do
  mkdir -p "$PAGES/$SUB/$(dirname "$f")"
  cp "$f" "$PAGES/$SUB/$f"
done
git -C "$PAGES" ls-files -z -- "$SUB" | while IFS= read -r -d '' f; do    # 포털에서 지운 파일은 여기서도 지운다
  case " $KEEP " in *" ${f#$SUB/} "*) continue ;; esac                     # 여기에만 있는 파일은 남긴다
  [ -e "$PORTAL/${f#$SUB/}" ] || git -C "$PAGES" rm -q -- "$f"
done
git -C "$PAGES" rm -r -q --cached -- "$SUB"      # 크기가 같은 변경도 놓치지 않게 전부 다시 읽는다
git -C "$PAGES" add -A -- "$SUB"
if git -C "$PAGES" diff --cached --quiet; then
  ok "복사할 차이가 없어요"
else
  git -C "$PAGES" commit -q -m "hyewon: $SUBJECT (hyewon-portal $SHA)"
  ok "커밋함"
fi
git ls-files -z | while IFS= read -r -d '' f; do                           # 커밋된 내용끼리 비교한다
  [ "$(git rev-parse "HEAD:$f")" = "$(git -C "$PAGES" rev-parse "HEAD:$SUB/$f" 2>/dev/null)" ] || { echo "  다름: $f"; exit 1; }
done || fail "arete929-pages 에 커밋된 파일이 원본과 달라요."
if [ -n "$(git -C "$PAGES" rev-list origin/main..HEAD)" ]; then
  push "$PAGES" || fail "arete929-pages 를 올리지 못했어요. hyewon-portal 은 이미 올라갔으니 이 스크립트를 다시 실행하세요."
  ok "올림"
fi

# ---------------------------------------------------------------- 3. 사이트 확인
step 6 "두 주소에 새 화면이 떴는지 확인 (최대 ${WAIT}초)"
FILES="index.html admin/index.html report/index.html note/index.html import/index.html routes.json"
T0=$(date +%s); LEFT=""
while :; do
  LEFT=""
  for u in $URLS; do
    for f in $FILES; do
      [ -f "$f" ] || continue
      curl -fsS -m 20 "$u/$f?nc=$RANDOM$RANDOM" 2>/dev/null | cmp -s - "$f" || LEFT="$LEFT $u/$f"
    done
  done
  [ -z "$LEFT" ] && break
  [ $(( $(date +%s) - T0 )) -ge "$WAIT" ] && break
  sleep 10
done
if [ -n "$LEFT" ]; then
  echo; echo "실패: 아래 주소가 아직 새 화면이 아니에요."
  for x in $LEFT; do echo "  $x"; done
  echo "몇 분 뒤 이 스크립트를 다시 실행하면 확인만 다시 해요."
  echo "되돌리려면: git revert $SHA 로 되돌린 커밋을 만든 뒤 이 스크립트를 다시 실행하세요."
  exit 1
fi
for u in $URLS; do ok "$u"; done
echo; echo "배포 완료: 혜원포털 v$VA ($SHA) — 두 주소 모두 새 화면이에요."
