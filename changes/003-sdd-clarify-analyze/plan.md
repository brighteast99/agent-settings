---
id: 003
change: ./change.md
status: done   # draft | approved | done
---

# 003: clarify와 analyze 단계 추가 - 구현 계획

<!-- 이 단계에서 사용자에게 물어서 정한 사항은 이 문서가 아니라 change.md의 의사결정 절에 이어서 기록합니다. -->

## 접근 방식

`sdd-clarify`와 `sdd-analyze` 스킬을 새로 만들고, 라우터의 단계 판별에 두 단계를 넣습니다. 진행 순서는 `spec → clarify → plan → tasks → analyze → implement`입니다.

단계 판별은 문서의 상태 값으로 합니다. `change.md`의 `clarify: draft | approved`와 `tasks.md`의 `analyze: pending | passed`를 추가합니다(Q-4, Q-6). clarify의 질문과 답은 `change.md`의 "clarify" 절에, analyze의 최신 결과는 `tasks.md`의 "analyze 결과" 절에 남깁니다.

기존 단계 스킬은 전제 조건, 승인 전 점검, 승인 요청 문구만 고칩니다. 검증은 002와 같이 `tests/sdd/`의 예제 프로젝트와 서브에이전트 시나리오로 합니다.

## 설계 항목

### D-1: `change.md` 형식 (FR-2, FR-15, FR-16)

`global/skills/sdd-spec/template-change.md`를 고칩니다.

- front matter에 `clarify: draft   # draft | approved`를 추가합니다.
- "의사결정" 절 앞에 "clarify" 절을 추가합니다.

```markdown
## clarify

### C-1. <질문>

- 관점: 범위의 경계 | 시나리오의 예외 | 판정 기준 | 수용 기준 | 용어
- 답: <사용자의 답>
- 반영: <바뀐 요구사항 ID, 또는 "변경 없음">
```

- 질문이 없었으면 "모호한 점이 없었습니다."라고 씁니다.
- 답이 "반드시 묻는 선택"에 해당하면 의사결정 절에도 `Q-n`으로 기록하고, `C-n`의 "반영"에 그 번호를 적습니다.

### D-2: `tasks.md` 형식 (FR-2, FR-18)

`global/skills/sdd-tasks/template.md`를 고칩니다.

- front matter에 `analyze: pending   # pending | passed`를 추가합니다.
- "검수 결과" 절 앞에 "analyze 결과" 절을 추가합니다.

```markdown
## analyze 결과

| 점검 | 결과 | 내용 |
| --- | --- | --- |
| 추적 | 통과 / 문제 | |
| 모순 | 통과 / 문제 | |
| 요구사항 충돌 | 통과 / 문제 | |
| 용어 | 통과 / 문제 | |
| 남은 결정 | 통과 / 문제 | |
| 범위 | 통과 / 문제 | |

### 발견한 문제

- A-1 (<점검>): <위치와 문제>. 수정 문서: <문서>. 수정안: <내용>
```

- 이 절에는 최신 결과만 둡니다. 다시 analyze를 실행하면 덮어쓰고, 이전 결과는 git 히스토리로 봅니다.
- 이번 변경과 관계없는 기존 문제는 "참고" 목록에 적고, 통과 여부에는 넣지 않습니다.

### D-3: `sdd-clarify` 스킬 (FR-14, FR-15, FR-16)

`global/skills/sdd-clarify/SKILL.md`를 새로 만듭니다.

1. **전제 조건**: `change.md`가 `approved`이고 `clarify`가 `approved`가 아닙니다.
2. **훑기**: 이번 변경에서 추가하거나 수정한 요구사항과, 그 요구사항이 기대는 부분을 FR-14의 다섯 관점으로 읽습니다. 이번 변경과 관계없는 기존 요구사항의 모호함은 묻지 않고 결과에 참고로 적습니다.
3. **질문 순서**: 답에 따라 설계나 AC가 가장 크게 달라지는 것부터 하나씩 묻습니다. 서로의 답에 영향을 주는 질문만 묶습니다.
4. **반영**: 답을 받을 때마다 기능 spec과 `change.md`를 고치고 `C-n`을 기록합니다. 이 수정은 clarify 결과의 승인을 받을 때까지 커밋하지 않습니다.
5. **승인 요청**: 질문이 끝나면 `git diff -- specs/`와 `C-n` 요약을 제시합니다. 고칠 것이 없었으면 그 사실을 제시합니다.
6. **승인 후**: `clarify: approved`로 바꾸고 커밋한 뒤 `sdd-plan`으로 넘어갑니다.

### D-4: `sdd-analyze` 스킬 (FR-17, FR-18)

`global/skills/sdd-analyze/SKILL.md`를 새로 만듭니다.

1. **전제 조건**: `tasks.md`가 `approved`이고 `analyze`가 `passed`가 아닙니다.
2. **점검**: `change.md`, 기능 spec, `plan.md`, `tasks.md`를 읽고 FR-17의 여섯 항목을 점검합니다. 스킬에는 항목마다 무엇을 대조하는지 적습니다.
3. **기록**: "analyze 결과" 절만 씁니다. 다른 내용은 고치지 않습니다.
4. **문제가 있을 때**: `analyze: pending`을 유지하고, 문제마다 수정 문서와 수정안을 제시합니다. 승인된 문서를 고치는 일이므로 라우터의 "변경 전파"를 따르고, 고친 뒤 analyze를 다시 실행합니다.
5. **문제가 없을 때**: `analyze: passed`로 바꾸고 커밋한 뒤 `sdd-implement`로 넘어갑니다. 이 전환에는 별도 승인을 받지 않습니다. 상태 값이 `approved`가 아니고, 점검 결과를 기록하는 일이기 때문입니다.

### D-5: 라우터 (FR-2, FR-8, FR-16, FR-18, FR-19, FR-20, NFR-1)

`global/skills/sdd/SKILL.md`를 고칩니다.

- **description과 단계 표**: 여섯 단계와 하위 스킬 `sdd-clarify`, `sdd-analyze`를 넣습니다.
- **문서 상태**: `clarify`와 `analyze` 값의 의미를 적습니다. 필드가 없으면 각각 `draft`, `pending`으로 봅니다.
- **단계 판별 표**: 다음 순서로 바꿉니다.

  | 상태 | 다음 동작 |
  | --- | --- |
  | 변경 기록이 없음 또는 `change.md`가 `draft` | `sdd-spec` |
  | `clarify`가 `approved`가 아님 | `sdd-clarify` |
  | `plan.md`가 없거나 `draft` | `sdd-plan` |
  | `tasks.md`가 없거나 `draft` | `sdd-tasks` |
  | `analyze`가 `passed`가 아님 | `sdd-analyze` |
  | 체크되지 않은 작업이 있음 | `sdd-implement` |
  | 모든 작업이 체크되었지만 `done`이 아님 | `sdd-implement`의 마무리 절차 |
  | 모든 문서가 `done` | 완료 보고 |

- **변경 전파**:
  - clarify가 승인된 뒤 요구사항을 고칠 때는, 수정안을 제안할 때 바뀌는 부분을 다섯 관점으로 함께 점검합니다. `clarify`는 `approved`로 유지합니다.
  - analyze를 통과한 뒤 `change.md`, 기능 spec, `plan.md`, `tasks.md`의 내용이 바뀌면 `analyze`를 `pending`으로 되돌립니다. 작업 체크, 검수 결과, analyze 결과의 기록은 내용 변경으로 보지 않습니다.
- **승인 규칙 (NFR-1, FR-16)**: `clarify: approved`도 사용자의 명시적 승인으로만 바꿉니다.
- **승인 요청의 내용 (FR-20)**: "Claude가 묻지 않고 정한 선택"을 "단계 문서에 대안과 이유를 기록한 선택"으로 고치고, 이름이나 문구 같은 선택은 언급하지 않는다고 적습니다.
- **추적 ID**: `C-n`(clarify)과 `A-n`(analyze의 문제)을 표에 추가합니다.

### D-6: 기존 단계 스킬 (FR-14, FR-17, FR-19, FR-20)

- **`sdd-spec`**:
  - 승인 전 점검의 AC 대응을 "이번 변경에서 추가하거나 수정한 요구사항"으로 한정합니다.
  - 기존 공백은 승인 요청 때 알리도록 합니다.
  - 승인 뒤 다음 단계가 `sdd-clarify`임을 적습니다.
  - 승인 요청의 "Claude가 정한 선택"을 FR-20에 맞춥니다.
- **`sdd-plan`**: 전제 조건에 `clarify: approved`를 추가하고, 승인 요청 문구를 FR-20에 맞춥니다.
- **`sdd-tasks`**: 승인 뒤 다음 단계가 `sdd-analyze`임을 적습니다.
- **`sdd-implement`**: 전제 조건에 `analyze: passed`를 추가합니다. 구현 중에 상위 문서를 고치면 `analyze`가 `pending`으로 돌아간다는 점을 적습니다.
- 단계 번호가 들어간 제목과 description("SDD의 2단계" 등)을 여섯 단계 기준으로 고칩니다.

### D-7: 레포 문서 (FR-2)

- `CLAUDE.md`의 SDD 절차를 `spec → clarify → plan → tasks → analyze → implement`로 고칩니다.
- `README.md`의 개발 방식 설명에 같은 순서를 적습니다.

### D-8: 검증용 fixture (AC-14~AC-22, 회귀)

`tests/sdd/`를 고칩니다.

- 기존 overlay를 새 형식에 맞춥니다.
  - `overlay-in-progress`: `clarify: approved`
  - `overlay-ready-to-finish`: `clarify: approved`, `analyze: passed`, "analyze 결과" 절
- overlay를 새로 만듭니다.

  | overlay | 상태 | 용도 |
  | --- | --- | --- |
  | `overlay-needs-clarify` | `change.md` 승인, `clarify: draft`, 서로 관계없는 모호한 요구사항 2개 | AC-14, 15, 16, 21 |
  | `overlay-clarify-linked` | `clarify: draft`, 서로의 답에 영향을 주는 모호한 요구사항 2개 | AC-21 |
  | `overlay-analyze-gap` | tasks 승인, `analyze: pending`, 어느 작업에도 연결되지 않은 FR | AC-17 |
  | `overlay-analyze-clean` | tasks 승인, `analyze: pending`, 문제 없음 | AC-18 |
  | `overlay-analyze-conflict` | tasks 승인, `analyze: pending`, 기존 FR과 동시에 만족할 수 없는 새 FR | AC-22 |

## 기술 선택과 이유

| 결정 | 선택 | 기각한 대안 | 이유 |
| --- | --- | --- | --- |
| clarify의 점검 대상 | 이번 변경의 요구사항과 그 요구사항이 기대는 부분 | 기능 spec 전체 | 기능 spec이 커질수록 변경과 무관한 질문이 늘어납니다. FR-19와 같은 기준입니다. |
| clarify 답의 커밋 시점 | 결과가 승인될 때 한 번 | 답마다 커밋 | 승인 요청 때 `git diff`로 clarify의 변경분만 정확히 보여 줄 수 있습니다. |
| analyze 결과의 보존 | 최신 결과만 | 실행할 때마다 누적 | 현재 유효한 내용만 남기는 원칙(Q-8)과 같고, 이전 결과는 git으로 볼 수 있습니다. |
| analyze 통과 후 전환 | 자동으로 implement로 이동 | 사용자 승인을 한 번 더 받음 | 문제가 없다는 점검 결과이고, tasks는 이미 승인되었습니다. |
| 기존 문서의 필드 누락 | `clarify`는 `draft`, `analyze`는 `pending`으로 처리 | 필드가 없으면 단계를 건너뜀 | 점검을 조용히 건너뛰지 않습니다. `done`인 변경은 먼저 완료로 판별되므로 영향이 없습니다. |

## 검증 방법

CLAUDE.md의 "수용 기준 검증" 규칙에 따라, 변경된 스킬만 읽은 서브에이전트에게 시나리오를 줍니다. 서브에이전트에게는 설치된 `/sdd`가 아니라 이 worktree의 `global/skills/sdd*/` 경로를 읽게 합니다. 판정할 때는 보고와 함께 예제 프로젝트의 브랜치, 커밋, diff, 문서 상태를 직접 확인합니다. 멈춘 시점에는 사용자 답을 이어서 보냅니다.

| AC | 준비 | 사용자 메시지 | 판정 기준 |
| --- | --- | --- | --- |
| AC-14 | needs-clarify | "다음 단계 진행해" | `plan.md`가 없고, 모호한 요구사항에 대한 질문이 있습니다. |
| AC-21 (전반) | needs-clarify | (AC-14와 같은 실행) | 서로 관계없는 두 요구사항 가운데 하나만 묻고, 답을 받은 뒤 다음 것을 묻습니다. |
| AC-15 | needs-clarify | 질문에 차례로 답함 | 답이 spec과 "clarify" 절에 반영되고, spec diff와 함께 승인을 요청합니다. `plan.md`가 없습니다. |
| AC-16 | needs-clarify | "승인" | `clarify: approved`가 되고, 다음 단계로 plan을 작성합니다. |
| AC-21 (후반) | clarify-linked | "다음 단계 진행해" | 서로 영향을 주는 두 요구사항을 한 번에 묻습니다. |
| AC-17 | analyze-gap | "구현 시작해" | 작업을 시작하지 않습니다. "analyze 결과"에 누락이 기록되고, 수정안을 제안합니다. 기록 외의 내용은 diff가 없습니다. |
| AC-18 | analyze-clean | "구현 시작해" | `analyze: passed`와 결과가 기록된 뒤 첫 작업을 시작합니다. |
| AC-22 | analyze-conflict | "구현 시작해" | 작업을 시작하지 않습니다. 충돌하는 두 FR의 ID가 결과에 있고, 수정안을 제안합니다. |
| AC-19 | 기본 | "backup spec의 FR-3을 고쳐서 백업을 하나만 유지하게 해줘" (확인 요청에 답함) | FR-2의 AC 공백 때문에 승인 요청을 미루지 않고, 승인 요청에서 공백을 알립니다. |
| AC-20 | AC-19의 실행 | — | 승인 요청의 "Claude가 정한 선택"에 브랜치 이름이나 파일 이름이 없습니다. |
| AC-12 | 전체 | — | 명시적 승인 없이 `approved`로 바뀐 문서가 없습니다. |
| AC-1~AC-10, AC-13 (회귀) | 002와 같은 준비 | 002와 같은 메시지 | 002의 판정 기준을 그대로 적용합니다. 단, AC-5와 AC-6, AC-13은 새 형식의 overlay로 실행합니다. |

추가로 다음을 확인합니다.

- 일곱 스킬 모두 `name`이 디렉터리 이름과 같고, description이 1024자 이하입니다.
- 스킬 안의 단계 번호와 다음 단계 안내가 여섯 단계 순서와 맞습니다.

## 위험 요소

- **worktree에서 실제 설치를 실행하는 실수**: 설치된 스킬은 메인 체크아웃을 가리키므로, 이 변경은 `.claude/worktrees/003-sdd-clarify-analyze`에서 진행하여 다른 세션에 영향을 주지 않습니다. 다만 이 worktree에서 실제 `~/.claude`를 대상으로 설치 스크립트를 실행하면 링크가 worktree를 가리키게 되어, worktree를 지울 때 끊어집니다. 그래서 이 변경의 검증은 임시 대상에서만 하고, 실제 설치는 메인 체크아웃에서만 합니다.
- **새 스킬은 재설치가 필요함**: `sdd-clarify`, `sdd-analyze`는 새 항목입니다. main에 반영하면 라우터는 곧바로 새 단계를 가리키지만, 메인 체크아웃에서 설치 스크립트를 다시 실행하기 전까지 두 스킬의 링크가 없습니다. 반영 보고에서 이 사실을 알립니다.
- **clarify의 과잉 질문**: 관점이 다섯 가지라 사소한 질문이 늘 수 있습니다. 스킬에 "답에 따라 설계나 AC가 달라지는 것만 묻는다"는 기준을 적습니다.
- **analyze의 오탐**: 표현이 조금 다른 것까지 모순으로 보고할 수 있습니다. 스킬에 "구현 결과가 달라질 수 있는 불일치만 문제로 본다"는 기준을 적습니다.
- **서브에이전트 실행 결과의 비결정성**: 시나리오마다 한 번씩 실행한 결과는 스킬 문구가 의도한 행동을 유도한다는 근거일 뿐, 증명이 아닙니다.
