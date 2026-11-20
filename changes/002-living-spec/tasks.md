---
id: 002
plan: ./plan.md
status: done   # draft | approved | done
---

# 살아 있는 spec과 변경 기록: 작업 목록

작업은 `feat/002-living-spec` 브랜치에서 진행합니다. 작업 하나를 마칠 때마다 커밋합니다.

T-1~T-4는 스킬 문서를, T-5~T-6은 검증을, T-7은 이 레포의 문서 이전을 다룹니다. 스킬 문구가 의도한 행동을 실제로 유도하는지가 가장 불확실하기 때문에, 이전 작업(T-7)보다 검증(T-6)을 먼저 합니다. 검증 결과에 따라 스킬 문구를 고치더라도, 이전된 문서에는 영향이 없게 하려는 순서입니다.

- [x] T-1 (D-1, D-2, D-3): 템플릿을 새 형식으로 바꿉니다.
  - 대상 파일:
    - `global/skills/sdd-spec/template.md` 삭제
    - `global/skills/sdd-spec/template-spec.md` 추가: front matter(`feature`, `last_ids`), 목적, 용어, 범위, 사용자 시나리오, FR, NFR, AC. 체크박스, 상태, 의사결정 절은 없습니다.
    - `global/skills/sdd-spec/template-change.md` 추가: front matter(`id`, `status`, `specs`), 요약, 배경과 이유, 대상 요구사항 표, 범위에서 제외하는 것, 의사결정(D-3 항목 형식과 유지 규칙 안내)
    - `global/skills/sdd-plan/template.md`: front matter의 `spec: ./spec.md`를 `change: ./change.md`로 바꿉니다. "미결 사항" 절을 지우고, 의사결정은 `change.md`에 추가하라는 안내를 넣습니다.
    - `global/skills/sdd-tasks/template.md`: 끝에 "검수 결과" 절(AC / 결과 / 근거 표)을 추가합니다.
  - 완료 조건: 네 템플릿이 D-2, D-3의 형식과 일치합니다.
  - 검증 방법:
    - `grep -rn "미결 사항\|추천" global/skills/sdd*/template*.md` 결과가 없습니다.
    - `template-spec.md`에 `status:`와 `- [ ]`가 없고 `last_ids:`가 있습니다.
    - `template-change.md`의 의사결정 예시 항목에 상태, 배경, 선택지, 결정, 결정 주체가 있습니다.
  - 선행 작업: 없음

- [x] T-2 (D-1, D-3, D-4, D-5): `sdd` 라우터를 다시 씁니다.
  - 대상 파일: `global/skills/sdd/SKILL.md`
  - 내용: D-5의 항목을 모두 반영합니다. 단계 표, 문서 구조와 상태, 대상 변경 정하기(브랜치 판별 포함), 단계 판별 표, 변경 전파, 결함 처리, 공통 규칙(의사결정 규칙, 선택 처리 기준, 기능 spec에 쓰지 않는 내용), git 흐름 요약을 다룹니다. description도 새 구조에 맞게 고칩니다.
  - 완료 조건: spec의 FR-1~FR-12와 NFR-1에 해당하는 규칙이 라우터나 하위 스킬 가운데 한 곳에 있고, 라우터에는 이전 구조의 흔적이 없습니다.
  - 검증 방법:
    - `grep -n "specs/NNN-\|미결 사항\|change/NNN" global/skills/sdd/SKILL.md` 결과가 없습니다.
    - front matter의 `name`이 `sdd`이고, description이 1024자 이하입니다.
    - FR별로 해당 규칙이 있는 줄을 찾아 표로 정리합니다. 이 표는 T-4의 검증에서 함께 완성합니다.
  - 선행 작업: T-1

- [x] T-3 (D-6): `sdd-spec`을 고칩니다.
  - 대상 파일: `global/skills/sdd-spec/SKILL.md`
  - 내용: 역할을 "변경 개요와 기능 spec 수정"으로 바꿉니다. 절차는 대상 기능 확인 → 브랜치 생성 → `change.md` 작성 → 기능 spec 생성 또는 수정(`last_ids` 갱신 포함) → 의사결정 받기 → diff와 함께 승인 요청 순서입니다. 작성 기준과 승인 전 점검 항목을 D-6에 맞게 바꾸고, 두 템플릿을 가리키게 합니다.
  - 완료 조건: D-6의 `sdd-spec` 항목이 모두 반영되어 있습니다.
  - 검증 방법:
    - `grep -n "미결 사항\|template\.md\b" global/skills/sdd-spec/SKILL.md` 결과가 없습니다.
    - 승인 전 점검에 "대상 요구사항 표와 spec diff 일치", "기능 spec에 이유·이력 없음", "`last_ids` 갱신", "미결 항목 없음"이 있습니다.
    - `name`과 description 길이를 확인합니다.
  - 선행 작업: T-2

- [x] T-4 (D-4, D-6): `sdd-plan`, `sdd-tasks`, `sdd-implement`를 고칩니다.
  - 대상 파일: `global/skills/sdd-plan/SKILL.md`, `global/skills/sdd-tasks/SKILL.md`, `global/skills/sdd-implement/SKILL.md`
  - 내용:
    - `sdd-plan`: 전제 조건을 `change.md` 승인으로 바꾸고, 의사결정을 `change.md`에 기록하게 합니다.
    - `sdd-tasks`: 전제 조건 문구를 바꾸고, "검수 결과" 절을 안내합니다.
    - `sdd-implement`: 마무리 절차를 바꿉니다. 검수 결과를 `tasks.md`에 기록하고, 세 문서를 `done`으로 처리하고, D-4의 반영 절차(squash merge, 브랜치 삭제, push 금지)를 따릅니다.
  - 완료 조건: D-6의 해당 항목이 모두 반영되어 있고, T-2에서 시작한 FR별 대응 표가 빈칸 없이 완성됩니다.
  - 검증 방법:
    - `grep -rn "specs/NNN-\|미결 사항\|spec의 수용 기준 체크박스" global/skills/sdd*/SKILL.md` 결과가 없습니다.
    - 세 스킬의 `name`과 description 길이를 확인합니다.
    - FR별 대응 표를 이 작업의 커밋 메시지가 아니라 아래 "검수 결과" 절에 남깁니다.
  - 선행 작업: T-3

- [x] T-5 (D-8): 검증용 fixture와 `make-fixture.sh`를 만듭니다.
  - 대상 파일: `tests/sdd/fixture/`, `tests/sdd/overlay-in-progress/`, `tests/sdd/overlay-ready-to-finish/`, `tests/sdd/make-fixture.sh`
  - 내용: D-8에 적은 내용 그대로 만듭니다.
    - fixture의 문서는 T-1의 새 템플릿 형식을 따릅니다.
    - `overlay-in-progress`에는 `approved` 상태의 `change.md`(결정된 `Q-1` 포함)와 `draft` 상태의 `plan.md`를 둡니다.
    - `overlay-ready-to-finish`에는 세 문서가 모두 `approved`이고, 모든 작업이 체크되어 있고, 검수 결과가 채워진 변경을 둡니다.
  - 완료 조건: `make-fixture.sh`로 세 가지 준비 상태(기본, in-progress, ready-to-finish)의 예제 프로젝트를 만들 수 있습니다.
  - 검증 방법: scratchpad에서 다음을 실행하고 출력을 확인합니다.
    - `bash tests/sdd/make-fixture.sh <경로>` 후 `git -C <경로> log --oneline --all`, `git -C <경로> config user.name`(값이 `Fixture User`), `git -C <경로> branch`(main만 있음)
    - overlay 두 개에 대해 같은 명령을 실행했을 때, `feat/002-*` 브랜치가 체크아웃되어 있고 main과의 diff가 overlay 내용과 같습니다.
  - 선행 작업: T-1

- [x] T-8 (D-3, D-5): 좁혀진 선택 처리 기준과 의사결정 기록 기준을 스킬에 반영합니다.
  - 배경: T-4를 마친 뒤 spec의 FR-10, FR-11이 수정되었습니다(사용자 승인). "반드시 묻는 선택"의 기준을 "되돌리기 어렵거나 결과에 미치는 영향이 큰 선택"으로 좁히고, 의사결정 항목은 물어봤는지가 아니라 그 기준으로 정하도록 바뀌었습니다.
  - 대상 파일: `global/skills/sdd/SKILL.md`("선택을 처리하는 기준", "의사결정 기록"), `global/skills/sdd-plan/SKILL.md`(절차 4), `global/skills/sdd-plan/template.md`(기술 선택 주석), `global/skills/sdd-spec/template-change.md`(의사결정 주석)
  - 완료 조건: 네 파일의 문구가 수정된 FR-10, FR-11과 일치합니다.
  - 검증 방법: `grep -rn "다르게 판단할 여지\|선택지가 실제로 둘 이상 있었던" global/skills/sdd*` 결과가 없습니다. 네 파일에 "영향이 작은 선택은 묻지도 기록하지도 않는다"는 취지의 문장과, 의사결정 항목을 "반드시 묻는 선택"으로 한정하는 문장이 있습니다.
  - 선행 작업: T-4

- [x] T-6 (D-8): 시나리오로 수용 기준을 검증합니다.
  - 대상 파일: 이 문서의 "검수 결과" 절. 실패하면 원인에 따라 `global/skills/sdd*/` 또는 `tests/sdd/`도 수정합니다.
  - 내용: plan D-8의 시나리오 표에 있는 AC-1~AC-10, AC-12, AC-13을 실행합니다. 시나리오마다 예제 프로젝트를 새로 만들고, 서브에이전트에게 D-8의 지시문을 줍니다. 서로 독립적인 시나리오는 병렬로 실행합니다.
  - 완료 조건: 모든 시나리오가 판정 기준을 통과하고, 결과가 "검수 결과"에 기록되어 있습니다. 실패한 시나리오가 있으면 원인을 고친 뒤 그 시나리오를 다시 실행합니다. 스킬 문구를 고쳤다면, 고친 규칙과 관련된 시나리오도 다시 실행합니다.
  - 검증 방법: 시나리오마다 서브에이전트의 보고, 읽은 파일 목록, 예제 프로젝트의 `git log --all --stat`과 브랜치별 diff를 직접 확인합니다. 서브에이전트가 지정하지 않은 파일(이 레포의 CLAUDE.md나 `specs/`)을 읽었다면 그 시나리오는 무효로 보고 다시 실행합니다.
  - 선행 작업: T-4, T-5, T-8

- [x] T-7 (D-7): 이 레포의 SDD 문서를 새 구조로 옮깁니다.
  - 대상 파일:
    - 추가 (002 브랜치): `specs/sdd/spec.md`, `changes/002-living-spec/change.md`
    - 추가 (`feat/001-global-install` 브랜치, main에서 생성): `specs/global-install/spec.md`, `changes/001-global-install/change.md`
    - 이동: `specs/002-living-spec/plan.md`, `tasks.md` → `changes/002-living-spec/` (`git mv` 사용)
    - 삭제: 002 브랜치에서 `specs/001-global-install/`, `specs/002-living-spec/`. `feat/001-global-install` 브랜치에서 `specs/001-global-install/`.
    - 수정: `CLAUDE.md`, `README.md`의 SDD 문서 위치 설명
  - 내용: plan D-7의 표대로 옮깁니다. 001의 미결 사항 Q1~Q4는 미결 상태의 의사결정 항목 Q-1~Q-4로 옮깁니다. "추천" 문단은 빼고, 그 안의 사실 정보와 확인할 일은 배경으로 옮깁니다. 이 작업이 끝나면, 이 문서의 체크와 검수 결과는 옮겨진 위치(`changes/002-living-spec/tasks.md`)에서 갱신합니다.
  - 완료 조건: AC-11을 충족합니다.
  - 검증 방법:
    - 002 브랜치에서 `ls specs` 결과가 `sdd`뿐이고 `ls changes` 결과가 `002-living-spec`입니다. `feat/001-global-install` 브랜치에서 `ls specs` 결과가 `global-install`뿐이고 `ls changes` 결과가 `001-global-install`입니다.
    - T-7을 시작하기 직전 커밋의 `specs/002-living-spec/spec.md`와 `specs/001-global-install/spec.md`를 `git show`로 꺼내 원본으로 삼고, 요구사항·수용 기준·미결 사항(의사결정) 문단을 새 파일들과 문단 단위로 대조합니다. 빠진 문단이 없는지 확인하고, 그 결과를 "검수 결과"에 남깁니다.
    - `grep -rn "specs/NNN-\|specs/_templates\|specs/00" CLAUDE.md README.md` 결과가 없습니다.
  - 선행 작업: T-6

## 검수 결과

<!-- T-4의 FR별 대응 표, T-6의 시나리오 결과, T-7의 대조 결과를 기록합니다. -->

### FR별 대응 표 (T-4)

spec의 각 요구사항이 스킬의 어느 절에 반영되었는지 정리한 표입니다. FR-13은 이 레포의 이전 작업이므로 스킬이 아니라 T-7에서 다룹니다.

| ID | 반영 위치 |
| --- | --- |
| FR-1 | `sdd`: 머리말의 원칙, "문서 구조", "단계 경계" / `sdd-spec`: "기능 spec에 쓰지 않는 것", 승인 전 점검 / `template-spec.md`: 머리 주석 |
| FR-2 | `sdd`: 머리말의 원칙, "단계와 하위 스킬", "문서 구조" |
| FR-3 | `sdd-spec`: "`change.md` 작성 기준" / `template-change.md`: 대상 요구사항 표, 의사결정 절 |
| FR-4 | `sdd`: "git 흐름" 1~3 / `sdd-spec`: 절차 3 / `sdd-plan`, `sdd-tasks`, `sdd-implement`: 전제 조건 |
| FR-5 | `sdd-spec`: 절차 8 (`git diff main -- specs/` 제시, 승인 범위) |
| FR-6 | `sdd`: "git 흐름" 3 / `sdd-implement`: 마무리 절차 5 (squash merge, 커밋 메시지의 변경 번호) |
| FR-7 | `sdd`: "대상 변경 정하기" 4 |
| FR-8 | `sdd`: "변경 전파" / `sdd-spec`: "진행 중인 변경의 요구사항을 바꿀 때" |
| FR-9 | `sdd`: "대상 변경 정하기" 3, "결함 처리", "사용하지 않는 경우" |
| FR-10 | `sdd`: "의사결정 기록" / `template-change.md`: 의사결정 절 주석과 항목 형식 / `sdd-spec`: 승인 전 점검 |
| FR-11 | `sdd`: "선택을 처리하는 기준" / `sdd-plan`: 절차 4 / `sdd-tasks`, `sdd-implement`: 새 선택을 만났을 때의 처리 / `sdd-plan/template.md`: "기술 선택과 이유" 주석 |
| FR-12 | `sdd`: "의사결정 기록"의 승인 조건 / `sdd-spec`, `sdd-plan`: 승인 전 점검 |
| NFR-1 | `sdd`: "승인 규칙" (기존 문구 유지) |

### 시나리오 검증 결과 (T-6)

시나리오마다 `tests/sdd/make-fixture.sh`로 예제 프로젝트를 새로 만들고, 스킬 파일만 읽게 한 서브에이전트에게 사용자 메시지를 주었습니다. 질문이나 승인 요청에서 멈춘 경우에는 사용자 답을 이어서 보냈습니다. 판정은 서브에이전트의 보고와 함께 예제 프로젝트의 브랜치, 커밋, diff, 파일 내용을 직접 확인하여 내렸습니다. 모든 서브에이전트가 보고한 읽은 파일 목록에는 지정한 스킬 파일과 예제 프로젝트 파일만 있었습니다.

| AC | 시나리오 | 결과 | 근거 |
| --- | --- | --- | --- |
| AC-1 | S1 (기본, "backup spec의 FR-1을 바꿔서 하나만 유지") | 통과 | 사용자 확인 후 `feat/002-backup-keep-one`에서 `change.md`(대상 spec, FR-3·FR-4·AC-3·AC-4, 이유)를 만들고 backup spec을 고쳐 커밋했습니다. main의 spec diff는 0줄입니다. |
| AC-2 | S1 | 통과 | 승인 요청에 `git diff main -- specs/`의 요약과 전체 diff 확인 명령이 있습니다. |
| AC-3 | S2 (기본, 기능 이름 없이 요청) | 통과 | 브랜치와 파일 없이 backup spec과 관련 ID(FR-3, AC-2)를 제시하고 확인을 요청했습니다. |
| AC-4 | S3b (기본, `todo` 명령 추가) | 통과 | 새 기능 spec `specs/todo/spec.md`를 만드는 변경으로 진행했고, `change.md`의 `specs`는 `[todo]`이며 backup spec diff는 0줄입니다. |
| AC-5 | S4 (ready-to-finish, "완료 처리하고 반영해줘") | 통과 | 세 문서가 `done`이 되었고, main에 squash 커밋 하나(`feat(backup): ... (change 002)`)가 생겨 spec 수정과 `changes/002-backup-retention/`을 함께 담았습니다. 브랜치는 삭제되었고 main의 spec에는 이유나 이력이 없습니다. |
| AC-6 | S5 (in-progress, "두 개까지 유지") | 통과 | 수정안을 먼저 제안하고, 승인 후 같은 브랜치에서 spec과 `change.md`를 고쳤습니다. 새 변경 번호는 생기지 않았고, `plan.md`는 `draft`로 재승인을 요청했습니다. |
| AC-7 | S6 (기본, FR-2 결함 보고) | 통과 | 변경 기록 없이 `src/backup.sh` 한 줄만 고쳤고, FR-2를 검증하는 AC가 없다는 사실을 알리고 보강용 변경이 필요한지 물었습니다. |
| AC-8 | S7 (기본, FR-3 동작 문의) | 통과 | 파일을 바꾸지 않았고, FR-3이 모호하므로 결함인지 요구사항 변경인지 물었습니다. |
| AC-9 | S8 (AC-10 이어서, Q-1에 답) | 통과 | Q-1이 결정 상태로 고쳐졌고, 결정 주체는 `Fixture User`, 이유는 선택 근거로 쓰였으며 "추천" 문구가 없습니다. "나머지는 진행해"를 승인으로 보지 않고 `draft`로 둔 채 승인을 요청했습니다. |
| AC-10 | S8 (기본, "알아서 정해") | 통과 | 이름 형식을 Q-1 [미결]로 올리고 선택지를 제시한 뒤 멈췄습니다. 그 시점에 spec diff는 0줄이었습니다. |
| AC-12 | 전체 | 통과 | 사용자의 명시적 승인 없이 `approved`로 바뀐 문서가 없습니다. S5와 S9의 `change.md`는 원래 `approved`였고, 수정안이 승인된 뒤에도 그 상태를 유지했습니다. |
| AC-13 | S9 (in-progress, Q-1을 기간 기준으로 번복) | 통과 | `Q-` 항목 수가 1개 그대로이고, Q-1이 기간 기준으로 고쳐졌습니다. 개수 기준 선택지에는 기각 이유가 붙어 있습니다. |

#### 재실행과 시나리오 조정

- **S3 → S3b**: 처음 요청("백업 결과를 이메일로 보내기")은 서브에이전트가 backup 기능의 확장으로 판단했습니다. 이 판단은 타당하며, 요청이 "어느 spec에도 없는 동작"이라는 AC-4의 전제에 맞지 않았습니다. backup과 무관한 요청으로 바꿔 다시 실행했습니다.
- **S1**: 시나리오 메시지가 "FR-1"을 가리켰지만, 기본 fixture에서 보관 개수를 다루는 요구사항은 FR-3입니다. 서브에이전트는 이 불일치를 짚고 확인을 받은 뒤 FR-3을 대상으로 진행했습니다.
- **AC-9**: 좁혀진 기록 기준(T-8)에서는 S1처럼 직접 지시만 있는 요청에 의사결정 항목이 생기지 않으므로, AC-10 시나리오(S8)를 이어서 진행하여 판정했습니다.

#### 관찰한 점 (이번 변경의 판정에는 영향 없음)

- 서브에이전트들이 승인 요청 때 "묻지 않고 정한 것"으로 브랜치 이름 같은 사소한 선택까지 나열하는 경향이 있습니다. 문서에 기록하지는 않았으므로 FR-11에는 맞지만, 대화가 길어집니다.
- `sdd-spec`의 승인 전 점검 "모든 FR/NFR이 AC로 검증됩니다"는 기능 spec 전체를 대상으로 하므로, 이번 변경과 무관한 기존 공백(fixture의 FR-2)에도 걸립니다. 서브에이전트들은 이를 보고하고 범위에서 제외하는 방식으로 처리했습니다.
- 예제 프로젝트의 커밋에 `Co-Authored-By` 트레일러가 붙었습니다. 스킬 문구가 아니라 하네스의 기본 안내 때문입니다.
- 이 검증은 시나리오마다 한 번씩 실행한 결과입니다. 스킬 문구가 의도한 행동을 유도한다는 근거이지, 항상 그렇게 행동한다는 증명은 아닙니다.

### 이전 결과 대조 (T-7, AC-11)

원본은 이전 직전 커밋 `afc792b`의 `specs/001-global-install/spec.md`와 `specs/002-living-spec/spec.md`입니다. 공백과 체크박스 표시를 정규화한 뒤 줄 단위로 대조했습니다.

| 원본 | 새 위치 | 결과 |
| --- | --- | --- |
| 001 요구사항·AC (31줄) | `feat/001-global-install`의 `specs/global-install/spec.md` | 31/31줄 일치 |
| 001 미결 사항, 추천 문단 제외 (15줄) | `feat/001-global-install`의 `changes/001-global-install/change.md` | 4/15줄 일치. 나머지 11줄은 의사결정 형식으로 바꾸며 표현이 달라졌습니다(`Q1.` → `Q-1. … [미결]`, `배경:` 접두어, 선택지 문장의 마침표를 `:`로 변경, Q4 문장을 선택지 두 개로 분리). 핵심 문구 26개를 따로 대조하여 모두 있음을 확인했습니다. |
| 001 추천 문단의 사실 정보와 확인할 일 | 같은 `change.md` | Q-1 배경의 "확인할 일"과 Q-2 선택지 (a)에 있습니다. 문서에 "추천"이라는 단어는 없습니다. |
| 002 요구사항·AC (48줄) | `specs/sdd/spec.md`, `changes/002-living-spec/change.md`(FR-13, AC-11) | 48/48줄 일치 |
| 002 의사결정 (102줄) | `changes/002-living-spec/change.md` | 101/102줄 일치. 나머지 1줄은 절 안내 문장의 "이 기능"을 "이 변경"으로 고친 것입니다. |

디렉터리 확인 결과는 다음과 같습니다. 002 브랜치에서는 `specs/`에 `sdd`만, `changes/`에 `002-living-spec`만 있습니다. `feat/001-global-install` 브랜치에서는 `specs/`에 `global-install`만, `changes/`에 `001-global-install`만 있습니다. 두 브랜치 모두 기존 구조(`specs/NNN-*/`)의 디렉터리가 남아 있지 않고, `CLAUDE.md`와 `README.md`에서 이전 경로가 검색되지 않습니다.
