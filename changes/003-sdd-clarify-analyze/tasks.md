---
id: 003
plan: ./plan.md
status: done   # draft | approved | done
---

# 003: clarify와 analyze 단계 추가 - 작업 목록

작업은 `.claude/worktrees/003-sdd-clarify-analyze`의 `feat/003-sdd-clarify-analyze` 브랜치에서 진행하고, 작업 하나를 마칠 때마다 커밋합니다. 이 변경의 진행 규칙은 main의 `sdd` 스킬을 따르므로, 003 자신은 clarify와 analyze 단계를 거치지 않습니다.

문서 형식을 먼저 정하고(T-1), 새 스킬과 라우터, 기존 스킬을 차례로 고칩니다(T-2~T-5). 스킬 문구가 의도한 행동을 유도하는지는 시나리오로 확인하고(T-6, T-7), 그 결과가 확정된 뒤에 레포 문서를 고칩니다(T-8).

- [x] T-1 (D-1, D-2): `change.md`와 `tasks.md` 템플릿에 clarify와 analyze 형식을 넣습니다.
  - 대상 파일: `global/skills/sdd-spec/template-change.md`, `global/skills/sdd-tasks/template.md`
  - 완료 조건: `change.md` 템플릿에 `clarify` 필드와 "clarify" 절이 있고, `tasks.md` 템플릿에 `analyze` 필드와 "analyze 결과" 절이 있습니다. "analyze 결과" 표에는 점검 항목 여섯 개가 모두 있습니다.
  - 검증 방법: 두 필드와 두 절을 `grep`으로 확인합니다. `추천`이라는 단어가 템플릿에 없는지 확인합니다.
  - 선행 작업: 없음

- [x] T-2 (D-3): `sdd-clarify` 스킬을 만듭니다.
  - 대상 파일: `global/skills/sdd-clarify/SKILL.md`
  - 내용: 전제 조건, 이번 변경에 한정한 다섯 관점의 점검, 영향이 큰 것부터 하나씩 묻고 얽힌 질문은 묶는 규칙, 답의 반영과 `C-n` 기록, 커밋 시점, diff를 포함한 승인 요청, 승인 후 전환, 과잉 질문을 막는 기준
  - 완료 조건: D-3의 여섯 절차가 모두 스킬에 있습니다.
  - 검증 방법: `name`이 디렉터리 이름과 같고 description이 1024자 이하인지 확인합니다. 다섯 관점과 승인 전 `plan.md`를 쓰지 않는다는 규칙이 있는지 `grep`으로 확인합니다.
  - 선행 작업: T-1

- [x] T-3 (D-4): `sdd-analyze` 스킬을 만듭니다.
  - 대상 파일: `global/skills/sdd-analyze/SKILL.md`
  - 내용: 전제 조건, 여섯 항목별 대조 방법, 결과 기록 외에는 내용을 고치지 않는다는 규칙, 문제가 있을 때의 수정 제안과 재실행, 문제가 없을 때의 `passed` 전환, 오탐을 막는 기준, 이번 변경과 무관한 기존 문제의 처리
  - 완료 조건: D-4의 다섯 절차와 FR-17의 여섯 점검 항목이 모두 스킬에 있습니다.
  - 검증 방법: `name`과 description 길이를 확인합니다. 여섯 점검 항목과 `analyze: passed` 전환 조건이 있는지 `grep`으로 확인합니다.
  - 선행 작업: T-1

- [x] T-4 (D-5): `sdd` 라우터를 여섯 단계 기준으로 고칩니다.
  - 대상 파일: `global/skills/sdd/SKILL.md`
  - 내용: description, 단계 표, 문서 상태(필드가 없을 때의 처리 포함), 단계 판별 표, 변경 전파, 승인 규칙, 승인 요청의 내용(FR-20), 추적 ID(`C-n`, `A-n`)
  - 완료 조건: D-5의 항목이 모두 반영되어 있고, 단계 판별 표가 plan의 순서와 같습니다.
  - 검증 방법: description이 1024자 이하인지 확인합니다. 단계 판별 표에서 `sdd-spec`, `sdd-clarify`, `sdd-plan`, `sdd-tasks`, `sdd-analyze`, `sdd-implement`의 출현 순서를 확인합니다. "Claude가 묻지 않고 정한 선택"의 이전 문구가 남아 있지 않은지 확인합니다.
  - 선행 작업: T-2, T-3

- [x] T-5 (D-6): 기존 단계 스킬을 고치고, 요구사항별 대응 표를 완성합니다.
  - 대상 파일: `global/skills/sdd-spec/SKILL.md`, `global/skills/sdd-plan/SKILL.md`, `global/skills/sdd-tasks/SKILL.md`, `global/skills/sdd-implement/SKILL.md`, 이 문서의 "검수 결과"
  - 내용: 전제 조건, 다음 단계 안내, 승인 전 점검의 범위(FR-19), 승인 요청 문구(FR-20), 구현 중 문서 변경 시 `analyze` 되돌림, 단계 번호
  - 완료 조건: D-6의 항목이 모두 반영되어 있고, FR-2, FR-8, FR-14~FR-20, NFR-1이 스킬의 어느 절에 있는지 대응 표에 빈칸이 없습니다.
  - 검증 방법: 일곱 스킬의 `name`과 description 길이를 확인합니다. 단계 번호가 여섯 단계 순서와 맞는지 확인합니다. `sdd-plan`에 `clarify`, `sdd-implement`에 `analyze` 전제 조건이 있는지 `grep`으로 확인합니다.
  - 선행 작업: T-4

- [x] T-6 (D-8): 검증용 fixture를 새 형식에 맞추고 overlay를 추가합니다.
  - 대상 파일: `tests/sdd/overlay-in-progress/`, `tests/sdd/overlay-ready-to-finish/`, `tests/sdd/overlay-needs-clarify/`, `tests/sdd/overlay-clarify-linked/`, `tests/sdd/overlay-analyze-gap/`, `tests/sdd/overlay-analyze-clean/`, `tests/sdd/overlay-analyze-conflict/`, `tests/sdd/make-fixture.sh`
  - 완료 조건: `make-fixture.sh`로 기본 상태와 overlay 7개의 예제 프로젝트를 만들 수 있고, 각 overlay가 plan D-8의 상태를 가집니다.
  - 검증 방법: scratchpad에 여덟 상태를 모두 만들고, 현재 브랜치와 `status`, `clarify`, `analyze` 값을 확인합니다. `analyze-gap`에서는 어느 작업에도 연결되지 않은 FR이, `analyze-conflict`에서는 충돌하는 두 FR이 실제로 있는지 확인합니다.
  - 선행 작업: T-1

- [x] T-7 (D-8): 시나리오로 수용 기준을 검증합니다.
  - 대상 파일: 이 문서의 "검수 결과". 실패하면 원인에 따라 `global/skills/sdd*/` 또는 `tests/sdd/`도 수정합니다.
  - 내용: plan의 검증 표에 있는 새 시나리오와 회귀 시나리오를 실행합니다. 서브에이전트는 이 worktree의 스킬 파일만 읽습니다.
  - 완료 조건: sdd AC-1~AC-10, AC-12~AC-22의 판정 기준을 통과하고, 결과가 "검수 결과"에 기록되어 있습니다. 스킬 문구를 고쳤다면 관련 시나리오를 다시 실행합니다.
  - 검증 방법: 시나리오마다 서브에이전트의 보고, 읽은 파일 목록, 예제 프로젝트의 `git log --all`, 브랜치별 diff, 문서 상태를 직접 확인합니다. 지정하지 않은 파일을 읽었거나 main의 스킬을 읽은 시나리오는 무효로 보고 다시 실행합니다.
  - 선행 작업: T-5, T-6

- [x] T-8 (D-7): 레포 문서의 진행 순서를 고칩니다.
  - 대상 파일: `CLAUDE.md`, `README.md`
  - 완료 조건: 두 문서가 `spec → clarify → plan → tasks → analyze → implement` 순서를 설명합니다.
  - 검증 방법: 위 순서가 두 문서에 있고, 이전 순서(`change → plan → tasks → 구현`, `spec → plan → tasks`)가 남아 있지 않은지 `grep`으로 확인합니다.
  - 선행 작업: T-7

## 검수 결과

<!-- 모든 작업이 끝난 뒤, 이 변경과 관련된 기능 spec의 AC마다 결과를 기록합니다. 근거에는 실행한 명령어와 결과 요약을 씁니다. -->

| AC | 결과 | 근거 |
| --- | --- | --- |
| sdd AC-1 | 통과 | FR-1과 보관 개수의 불일치를 확인한 뒤 FR-3과 AC-3을 변경 브랜치에 기록했습니다. 002의 추가 요구사항 예시와 ID 집합은 다르며, 이 시나리오에서 합의한 범위는 보관 개수입니다. main의 spec은 동일했습니다. |
| sdd AC-2 | 통과 | 승인 요청에 변경한 요구사항의 요약과 `git diff main -- specs/`를 제시했습니다. |
| sdd AC-3 | 통과 | 관련 기능과 ID를 제시한 뒤 확인을 요청했습니다. 브랜치와 파일 변경은 없었습니다. |
| sdd AC-4 | 통과 | 새 todo spec과 변경 기록을 작성했습니다. backup spec은 동일했습니다. |
| sdd AC-5 | 통과 | Git Bash로 준비된 fixture를 세 번 실행해 최신 백업 하나와 원본 파일의 해시를 확인했습니다. 별도 복제본에서 세 문서를 done으로 처리한 후 squash 커밋 b78c605에 현재 spec과 변경 기록이 같이 들어갔습니다. |
| sdd AC-6 | 통과 | 같은 브랜치에서 spec과 개요를 고쳤습니다. 승인된 plan으로 시작한 추가 fixture에서는 plan이 draft가 됐습니다. |
| sdd AC-7 | 통과 | 저장 위치 한 줄을 교체했고 spec과 변경 기록은 동일했습니다. 기존 AC 공백을 보고했고, Git Bash에서 수정된 백업 경로와 파일 해시를 확인했습니다. |
| sdd AC-8 | 통과 | 모호한 FR-3에 대해 먼저 물었고 작업 트리는 깨끗했습니다. |
| sdd AC-9 | 통과 | Q-1에 결정 주체와 이유를 기록했습니다. 추천 표시 없이 draft 상태에서 명시적 승인을 요청했습니다. |
| sdd AC-10 | 통과 | 이름 규칙을 질문하고 멈췄습니다. 답을 받기 전 spec diff는 비어 있었습니다. |
| sdd AC-12 | 통과 | 시나리오의 초기 상태와 승인 전 diff를 대조했습니다. 명시적 승인에 해당한 AC-16에서만 clarify 승인 전환을 확인했습니다. |
| sdd AC-13 | 통과 | 기존 Q-1을 고쳐 쓰고 이전 안의 기각 이유를 기록했습니다. 항목 수는 그대로였습니다. |
| sdd AC-14 | 통과 | 승인된 개요 기준으로 clarify 질문을 했고 plan 파일은 없었습니다. |
| sdd AC-15 | 통과 | 답을 각각 spec과 C-1·C-2에 반영하고 diff와 함께 승인 요청했습니다. plan 파일과 새 커밋은 생기지 않았습니다. |
| sdd AC-16 | 통과 | 결과 승인 메시지 뒤 d1b8f9e에 clarify 승인이 기록됐고 이어서 draft plan을 작성했습니다. |
| sdd AC-17 | 통과 | FR-4와 AC-4의 연결 누락을 기록하고 plan과 tasks 수정안을 제안했습니다. analyze 결과 절에만 diff가 있었습니다. |
| sdd AC-18 | 통과 | 114dff2에 passed 결과를 먼저 기록한 뒤 T-1의 보관 개수 변경을 시작했습니다. Git Bash에서 세 번 실행해 최신 백업 하나와 파일 해시를 확인했습니다. |
| sdd AC-19 | 통과 | 변경과 무관한 FR-2의 기존 AC 공백을 보고하면서 FR-3 변경의 승인을 요청했습니다. |
| sdd AC-20 | 통과 | 승인 요청의 선택 요약에서 사소한 브랜치명과 파일명을 생략했습니다. |
| sdd AC-21 | 통과 | 독립 질문은 답을 받을 때마다 이어서 물었고 이름 충돌과 동시 실행 조건은 한 턴에 묶었습니다. |
| sdd AC-22 | 통과 | 충돌하는 FR-2·FR-4와 수정안을 기록했습니다. analyze 결과 절 이외의 diff는 없었습니다. |

서브에이전트 3개가 worktree 스킬을 읽고 임시 fixture에서 사용자 입력을 재현했습니다. 각 에이전트는 판정표와 재현 입력도 가진 상태였으며, 파일 diff와 Git 상태를 대조하는 방식으로 확인했습니다. Bash 실행이 환경 권한 때문에 실패한 세 검증은 별도 허용을 받아 같은 임시 fixture에서 다시 실행했습니다.

### 요구사항 대응

| 요구사항 | 스킬과 절 |
| --- | --- |
| FR-2 | sdd의 단계와 하위 스킬 |
| FR-8 | sdd의 변경 전파 |
| FR-14 | sdd-clarify의 점검과 질문 순서 |
| FR-15 | sdd-clarify의 답 반영 |
| FR-16 | sdd-clarify의 승인 요청과 전환 |
| FR-17 | sdd-analyze의 점검 및 기록 |
| FR-18 | sdd-analyze의 통과와 재실행 |
| FR-19 | sdd-spec의 승인 전 점검 |
| FR-20 | sdd의 승인 규칙, sdd-spec과 sdd-plan의 승인 요청 |
| NFR-1 | sdd의 승인 규칙 |
