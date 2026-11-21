---
id: 004
plan: ./plan.md
status: done
analyze: passed
---

# 004 설치 자동 갱신 작업 목록

구현은 004 worktree에서 진행합니다. 검증에는 임시 Git 저장소와 임시 설치 대상을 사용합니다.

- [x] T-1 (D-2) Git 갱신 감지와 실행 위치 검사
  - 대상 파일 — `scripts/auto-sync-hook.sh`, `scripts/auto-sync.ps1`, `scripts/auto-sync.sh`, `tests/install/auto-sync.ps1`, `tests/install/auto-sync.sh`.
  - 완료 조건 — `post-merge`, `post-commit`, `post-rewrite`로 명세에서 지원하는 완료 시점을 검증한 뒤 실행 지점을 구현합니다. 메인 체크아웃의 `main`에서 이번 갱신의 전후 커밋을 확인할 수 있어야 합니다. 연결된 worktree, 다른 브랜치, detached HEAD, squash 스테이징 및 커밋되지 않은 설치 입력은 걸러냅니다.
  - 검증 방법 — 설치기를 연결하기 전에 임시 Git 원격과 clone에서 세 가지 pull 방식, 로컬 fast-forward merge, merge 커밋, squash 후속 커밋의 훅 이름·인자와 이전·이후 커밋을 확인합니다. fast-forward rebase pull과 로컬 커밋을 모두 생략하는 rebase pull을 별도로 검증합니다. 변경 없는 pull, `reset --hard`, 그리고 reset 이후 문서 커밋을 대조군으로 둡니다. 스테이징된 수정, 추적되지 않거나 무시되는 설치 입력, 로컬 실행 파일 변경은 훅이 레포 스크립트를 호출하기 전에 차단되는지 확인합니다. 실제 설치 호출 횟수와 수동 복구는 T-3에서 확인합니다. global-install AC-25, AC-26, AC-27, AC-28.
  - 선행 작업 — 없음.

- [x] T-2 (D-1, D-3) 도구별 등록·조회·해제와 기존 훅 보존
  - 대상 파일 — `scripts/auto-sync.ps1`, `scripts/auto-sync.sh`, `scripts/auto-sync-hook.sh`, `install.ps1`, `install.sh`, `tests/install/auto-sync.ps1`, `tests/install/auto-sync.sh`.
  - 완료 조건 — 설치기와 같은 경로 규칙으로 Claude Code와 Codex의 대상을 등록하고 조회하며 도구별로 해제합니다. 등록 시 이후 `main`의 설치 스크립트가 사용자 권한으로 실행된다는 점을 안내합니다. 등록은 파일 설치를 수행하지 않습니다. 관리 훅을 추가할 수 없는 경우 기존 설정과 등록을 보존하고, 활성화가 중간에 실패하면 이번에 만든 파일을 정리합니다.
  - 검증 방법 — 등록 전후 임시 설치 대상과 Git 설정을 비교하고, 등록 안내에서 자동 실행 범위를 확인합니다. 기본 경로, 별도 Codex 스킬 경로, 공백·한글 경로, 두 도구 등록 후 한쪽 해제, 마지막 등록 해제, 기존 훅과 사용자 지정 훅 경로, 훅 생성 실패를 확인합니다. global-install AC-24, AC-30, AC-31.
  - 선행 작업 — T-1.

- [x] T-3 (D-2, D-3) 실제 재설치, 중복 억제 및 실패 처리
  - 대상 파일 — `scripts/auto-sync.ps1`, `scripts/auto-sync.sh`, `scripts/auto-sync-hook.sh`, `tests/install/auto-sync.ps1`, `tests/install/auto-sync.sh`.
  - 완료 조건 — 이번 Git 작업의 설치 입력 변경과 도구별 마지막 시도·성공 상태를 별도로 판정합니다. 클론이 달라도 같은 설정 홈 또는 스킬 경로를 공유하는 설치는 동시에 쓰지 않습니다. 등록된 경로로 기존 설치기를 비대화형 호출하고, 한쪽이 실패해도 다른 도구를 시도하며 복구 방법을 출력합니다.
  - 검증 방법 — T-1의 Git 동작을 실제 설치로 재실행하고, 설치가 없는 대조군과 도구별 1회 실행을 확인합니다. 완료 훅이 없는 rebase에서는 설치가 0회이며, 문서에 안내한 수동 설치를 다시 실행하면 새 항목이 반영되는지 확인합니다. 스킬 추가·고아 링크 정리, 복사본과 Codex 관리 키 갱신, 비관리 파일과 인증 파일 보존을 확인합니다. 설치 실패 뒤 같은 신호가 재통지되거나 문서만 변경되면 설치가 0회이고, 다음 관련 변경에서는 재시도하는지 확인합니다. 두 임시 클론에서 별칭을 포함한 같은 설정 홈 또는 같은 Codex 스킬 경로를 등록해 쓰기가 겹치지 않는지 확인합니다. 서로 다른 대상에는 불필요한 공유 잠금이 생기지 않는지 확인합니다. global-install AC-24~AC-29.
  - 선행 작업 — T-1, T-2.

- [x] T-4 (D-1, D-3) 수동 설치와 자동 갱신 동시 활성화
  - 대상 파일 — `install.ps1`, `install.sh`, `scripts/auto-sync.ps1`, `scripts/auto-sync.sh`, `README.md`, `tests/install/auto-sync.ps1`, `tests/install/auto-sync.sh`.
  - 완료 조건 — `-EnableAutoSync`와 `--enable-auto-sync`를 지정하면 성공한 설치의 대상 경로를 같은 등록 절차로 저장합니다. 설치와 등록의 결과를 구분해 표시합니다. README에 단독 활성화, 설치와 동시 활성화, `main` 스크립트의 자동 실행 범위, 조회·해제, 실패 시 복구 방법 및 완료 훅이 없는 rebase에서의 수동 재실행 방법을 설명합니다.
  - 검증 방법 — 양쪽 도구를 임시 대상에 설치하며 등록하고, 단독 등록과 같은 실행 범위 안내가 나오며 다음 관련 커밋에서 같은 경로가 갱신되는지 확인합니다. 옵션 생략, dry-run, 설치 실패, 설치 성공 후 등록 실패에서도 실제 설치 및 등록 상태를 각각 비교합니다. global-install AC-24, AC-30, AC-31.
  - 선행 작업 — T-2, T-3.

- [x] T-5 (D-1, D-2, D-3) 플랫폼별 설치 회귀 검증
  - 대상 파일 — `tests/install/run.ps1`, `tests/install/run.sh`, `tests/install/auto-sync.ps1`, `tests/install/auto-sync.sh`, 이 문서의 검수 결과.
  - 완료 조건 — 기존 설치와 자동 갱신 검증을 동일한 플랫폼별 설치 테스트 진입점에서 실행할 수 있습니다. 각 수용 기준의 결과와 근거를 기록합니다.
  - 검증 방법 — Windows PowerShell 5.1에서 `powershell -NoProfile -ExecutionPolicy Bypass -File tests/install/run.ps1`을 실행합니다. WSL Linux와 레포를 읽기 전용으로 마운트한 Docker bash 3.2에서 `bash tests/install/run.sh`를 실행합니다. 실행 가능한 macOS 환경에서도 같은 스크립트로 확인합니다. 기존 설치의 도구 선택, 경로 격리, 링크·복사, 백업, 미리 보기와 멱등성 및 global-install AC-24~AC-31을 확인합니다.
  - 선행 작업 — T-1, T-2, T-3, T-4.

## analyze 결과

| 점검 | 결과 | 내용 |
| --- | --- | --- |
| 추적 | 통과 | FR-22~FR-28이 D-1~D-3과 T-1~T-5에 연결됩니다. AC-24~AC-31의 검증과 기존 설치 회귀 검증도 배정했습니다. |
| 모순 | 통과 | FR-24, AC-26, D-2와 T-1·T-3·T-4 모두 완료 알림이 없는 rebase는 수동 설치로 처리합니다. |
| 요구사항 충돌 | 통과 | 설치 실패 후 문서 변경 차단, 대상 경로별 동시 쓰기 방지, 기존 훅 보존 및 비대화형 설치는 함께 적용할 수 있습니다. |
| 용어 | 통과 | 설치 설정 홈, 스킬 경로, 메인 체크아웃을 구분합니다. |
| 남은 결정 | 통과 | 완료 알림이 없는 rebase에는 수동 설치를 적용하기로 했으며 수정한 plan과 tasks가 승인됐습니다. |
| 범위 | 통과 | 등록, 완료 후 설치, 복구 안내와 임시 대상 검증이 004 명세에 연결됩니다. |

### 발견한 문제

- **A-1 (수정안 반영)** — Windows Git 2.56.0에서 로컬 커밋을 모두 생략하는 rebase pull이 `main`에 설치 입력을 반영했으나 완료 훅을 호출하지 않았습니다. FR-24, AC-26, D-2와 T-1·T-3·T-4에 해당 경로의 예외, 수동 재실행 안내 및 검증을 반영했습니다.

## 검수 결과

| AC | 결과 | 근거 |
| --- | --- | --- |
| global-install AC-24 | 통과 | 단독 등록으로 설치 대상이 생성되지 않았습니다. 이후 실제 pull로 등록한 두 도구에 적용됐고, 도구별 해제 및 마지막 해제 시의 관리 훅 정리를 확인했습니다. |
| global-install AC-25 | 통과 | 메인 체크아웃의 변경 브랜치, 연결된 worktree와 rebase 중 detached HEAD에서는 설치가 실행되지 않았습니다. |
| global-install AC-26 | 통과 | 임시 원격을 사용한 fast-forward, merge, rebase pull에서 대상별 한 번 설치했습니다. 변경 없는 pull과 문서 변경은 건너뛰었습니다. Windows에서 로컬 커밋을 모두 생략하는 rebase 이후 수동 재실행으로 새 스킬을 적용했습니다. |
| global-install AC-27 | 통과 | Windows의 임시 Git 실험에서 로컬 fast-forward 및 merge 커밋의 완료 훅을 관찰했습니다. 실제 설치 테스트에서는 squash 준비 단계에 설치가 없고 후속 커밋에서 도구별 한 번 설치되는 것을 확인했습니다. |
| global-install AC-28 | 통과 | 스킬 추가와 고아 링크 정리, Claude Code 설정 복사본 갱신, Codex 관리 키 및 별도 스킬 경로 적용을 확인했습니다. 로컬 설치기 수정은 실행을 차단했고, 비관리 항목과 인증 파일 보존은 기존 회귀 검증에서 확인했습니다. |
| global-install AC-29 | 통과 | Codex 설치만 실패하도록 설정했을 때 Claude Code 설치와 Git 커밋이 유지됐습니다. 같은 완료 훅을 다시 실행하거나 이후 문서만 변경해도 재설치하지 않았습니다. 두 클론 중 먼저 시작한 설치가 공유 스킬 경로를 잠근 동안, 두 번째 클론의 설치가 차단됐습니다. |
| global-install AC-30 | 통과 | 사용자 지정 `core.hooksPath`와 이름이 겹치는 기존 훅을 보존했고, 관리 훅만 제거되는 것을 확인했습니다. |
| global-install AC-31 | 통과 | 첫 설치 옵션으로 Codex 설정 홈과 별도 스킬 경로를 등록했습니다. 단독 활성화, 옵션을 생략한 수동 재설치, 등록 이후 미리 보기, 설치와 등록 실패의 구분도 확인했습니다. |

Windows PowerShell 5.1의 `tests/install/run.ps1`은 19개, WSL의 `tests/install/run.sh`와 읽기 전용 레포 마운트를 쓴 Docker Bash 3.2에서는 각각 17개가 통과했습니다. 컨테이너의 임시 파일 시스템에 Git을 추가했습니다. 모든 설치 검증은 임시 대상을 사용했습니다.

### 미확인 항목

- 실제 macOS에서 설치 스크립트와 Git 완료 훅을 실행하는 검증은 남아 있습니다. Linux의 Bash 3.2에서 실행한 결과를 macOS 검증으로 계산하지 않았으며, 이 상태로 004 완료를 승인받았습니다.
