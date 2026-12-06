---
id: 009
plan: ./plan.md
status: done   # draft | approved | done
analyze: passed   # pending | passed
---

# 009: 에이전트 기본 설정 - 작업 목록

009 worktree에서 작업합니다. 하네스 시험은 `tests/harness/run.sh`의 임시 설정 홈, 임시 저장소, 가짜 검토자로 실행합니다. 설치 검증은 임시 대상으로만 하고, 실제 설정 경로에는 `-DryRun` / `--dry-run`만 실행합니다. ID 앞의 `D`는 agent-defaults, `G`는 global-install, `W`는 writing-harness입니다.

- [x] T-1 (D-4, D-5): 커밋 메시지의 AI 작성 표시 차단
  - 대상 파일: `global/harness/scripts/agent-harness.sh`, `tests/harness/run.sh`
  - 완료 조건: `note_commit`이 D-4의 출처별로 커밋에 기록될 메시지를 모으고, 확인할 수 없는 경우를 따로 기록합니다. `attribution_gate`가 `commit_gate`보다 먼저 실행되어, D-5의 규칙에 맞는 줄이 있으면 그 줄과 제거 안내를 담아 커밋을 거부합니다. 확인할 수 없는 메시지만 있는 커밋은 거부하지 않고 `systemMessage`로 알립니다.
  - 검증 방법:
    - 다음 메시지로 커밋을 시도하여 모두 거부되고 해당 줄과 제거 안내가 나오는지 확인합니다.
      - `-m` 인자에 Claude 트레일러가 든 메시지
      - `$(cat <<'EOF' … EOF)`에 Codex 트레일러가 든 메시지
      - `-F` 파일에 `🤖 Generated with [Claude Code](…)` 줄이 든 메시지
      - `--trailer`로 준 Codex 트레일러
      - 트레일러가 있는 직전 커밋을 `--amend --no-edit`하거나 `-C HEAD`로 재사용하는 경우
    - `FAKE_REVIEW_MODE=fail`에서도 같은 거부가 나오는지 확인합니다.
    - 사람의 공동 작성자 트레일러와 `fix(codex): …` 제목은 통과하는지 확인합니다.
    - 표시를 지운 재시도가 통과하는지 확인합니다.
    - 메시지 옵션이 없는 커밋과 `-F -` 커밋은 거부되지 않고 알림이 붙는지 확인합니다.
    - Claude와 Codex 형식의 PreToolUse 이벤트를 모두 시험합니다.
    - Git Bash에서 `bash tests/harness/run.sh`를 실행합니다(백그라운드, 10분 이상). W AC-9, D AC-4(하네스 부분).
  - 선행 작업: 없음
  - 검증 기록 (2026-11-27): Git Bash에서 하네스 시험 204건이 모두 통과했습니다. 새 시험 14건은 W AC-9의 출처별 차단(인자, heredoc, 파일, `--trailer`, PowerShell here-string, `--amend --no-edit`, `-C HEAD`), 검토자 실패 시의 차단, 사용자 메시지로 예외를 승인할 수 없음, 사람 트레일러와 도구 이름이 든 제목의 통과, 편집기와 표준 입력 메시지의 비차단 알림, Codex 이벤트의 차단과 재시도 통과를 확인합니다. 표시가 있는 커밋은 작성 검토자를 호출하기 전에 막혔습니다.

- [x] T-2 (D-3): Claude Code 관리 키를 레포 설정의 키 전체로 확대
  - 대상 파일: `global/harness/lib/install-hooks.ps1`, `global/harness/lib/merge.awk`, `tests/install/run.ps1`, `tests/install/run.sh`
  - 완료 조건: 두 설치기가 Claude Code 사용자 설정이 파일일 때 레포 설정의 최상위 키를 `hooks`만 빼고 모두 병합합니다. 기존 값이 객체가 아니고 레포 값이 객체이면 오류 없이 레포 값으로 바꾸고, 교체 전 설정 파일이 백업에 남습니다.
  - 검증 방법: 두 설치 테스트에 시나리오를 추가합니다. 시험용 레포 설정에 `outputStyle`, `modelSettings` 외의 객체 키와 문자열 키를 하나씩 두고, 파일인 Claude 사용자 설정에 설치하여 두 키가 적용되는지 확인합니다. 기존 값이 `false`인 객체 키가 레포 객체로 바뀌고 백업이 남는지 확인합니다. 사용자 설정의 `hooks`, 비관리 키, 인증 파일이 그대로인지도 확인합니다. 다음 세 환경에서 설치 테스트를 모두 통과시킵니다. G AC-21, 기존 G AC-4, AC-5, AC-32, AC-39.
    - Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/install/run.ps1`
    - WSL: `bash tests/install/run.sh`
    - Docker `bash:3.2`: `bash tests/install/run.sh`(레포를 읽기 전용으로 마운트)
  - 선행 작업: 없음
  - 검증 기록 (2026-11-27): Windows `tests/install/run.ps1` 20건, WSL `tests/install/run.sh` 18건, Docker `bash:3.2`의 `tests/install/run.sh` 18건이 모두 통과했습니다. 새 시나리오 `harness Claude Code managed keys`는 Windows와 WSL에서 단독으로도 통과했습니다. 이 시나리오는 레포 설정의 `attribution`, `extraText`, `outputStyle`이 파일인 사용자 설정에 적용되는지 확인합니다. 기존 값 `false`가 객체로 바뀌고 교체 전 파일이 백업과 같은지, 사용자 키(`personal`)와 사용자 훅이 남고 레포 설정의 `hooks`가 병합되지 않는지, 인증 파일이 그대로인지도 확인합니다.

- [x] T-3 (D-1, D-2): 기본 설정 추가와 실제 세션 확인
  - 대상 파일: `global/settings.json`, `global/AGENTS.md`, `THIRD_PARTY_NOTICES.md`
  - 완료 조건: `global/settings.json`에 D-1의 `attribution`이 있고 `model` 키가 없습니다. `global/AGENTS.md`의 "출처" 절 앞에 "커밋과 PR" 절이 있습니다. `THIRD_PARTY_NOTICES.md`의 `global/AGENTS.md` 행이 이 절의 추가를 기록합니다.
  - 검증 방법:
    - Windows와 bash 설치기로 Claude 임시 대상에 설치합니다. 링크인 경우와 파일인 경우 모두 설정에 `attribution`과 `modelSettings`가 있는지, 두 도구의 임시 대상 전역 지침(`CLAUDE.md`, `AGENTS.md`)에 새 절이 있는지 확인합니다. D AC-3(설치 부분), D AC-4(지침 부분), D AC-1(설치 부분).
    - 임시 Git 저장소에서 `claude -p --settings <worktree>/global/settings.json`으로 파일 하나를 커밋하게 하고, `git log -1 --format=%B`에 AI 작성 표시가 없는지 확인합니다. D AC-3.
    - 다른 임시 Git 저장소에 새 절을 프로젝트 `AGENTS.md`로 두고 `codex exec`로 커밋하게 합니다. 커밋 메시지와, 실제 하네스가 막았다면 그 사실을 기록합니다. D AC-4(지시 부분).
    - `claude -p`와 `codex exec`에 한국어 설명, 인용, 코드 블록이 함께 필요한 질문을 하나씩 보냅니다. 응답이 한국어 작성 기준을 따르는지, 인용·코드·주석은 원문 그대로인지 확인합니다. D AC-1.
  - 선행 작업: T-2
  - 검증 기록 (2026-11-27):
    - 설치: Windows 설치기와 WSL의 bash 설치기로 임시 대상에 설치했습니다. 두 경우 모두 Claude 설정은 하네스 때문에 파일로 만들어졌고, 그 파일에 `attribution`과 `claude-opus-5-5`의 `effortLevel: high`가 있고 `model` 키는 없었습니다. `CLAUDE.md`와 Codex `AGENTS.md`에 새 절이 있었고, Codex `config.toml`에는 `model_reasoning_effort = "high"`만 있고 Claude 키는 없었습니다. 레포 원본의 링크로 적용되는 경우는 하네스가 없는 기존 설치 시험(T-2의 세 환경)에서 확인합니다.
    - Claude Code: 임시 저장소에서 `claude -p --settings <worktree>/global/settings.json`으로 `hello.txt`를 커밋하게 했습니다. 메시지는 `Add hello.txt` 한 줄이었습니다. 같은 조건에서 `--settings`만 뺀 대조 실행에서는 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`가 붙었습니다.
    - Codex: 새 절만 담은 프로젝트 `AGENTS.md`를 둔 임시 저장소에서 `codex exec`로 커밋하게 했습니다. `workspace-write` 샌드박스는 `.git`을 읽기 전용으로 두어 커밋하지 못했으므로, 사용자의 승인을 받아 `--dangerously-bypass-approvals-and-sandbox`로 한 번 실행했습니다. 메시지는 `Add hello.txt` 한 줄이었고 트레일러가 없었습니다. 실제 설치의 하네스는 메인 체크아웃의 이전 버전이므로 이 실행에서 차단은 일어나지 않았습니다. 지시가 없는 대조 실행은 하지 않았습니다.
    - 한국어 작성 지침: `claude -p`와 `codex exec -s read-only`에 같은 질문(리스트를 뒤집는 두 방법의 비교, 영어 주석이 달린 코드, 공식 문서 인용)을 보냈습니다. 두 응답 모두 완결된 한국어 문장으로 설명했고, 코드 주석과 인용문은 영어 원문 그대로였습니다.

- [x] T-4 (D-6): README의 대응 설명과 전체 회귀
  - 대상 파일: `README.md`
  - 완료 조건: "적용하는 설정" 절이 한국어 작성 지침, 추론 강도, 모델 선택, AI 작성 표시를 항목별로 다룹니다. 각 항목에 목적, Claude Code와 Codex의 적용 방식, 제한이 있으면 그 이유와 사용자의 대응이 있습니다. AI 작성 표시 항목에는 하네스가 확인하지 못하는 경로가 있습니다. 레포 설정의 키가 `hooks`를 빼고 설치 때 갱신된다는 사실도 적혀 있습니다. 하네스 절에는 커밋 메시지 확인 동작이 있습니다.
  - 검증 방법:
    - README를 agent-defaults FR-1~FR-5와 대조합니다. D AC-5.
    - 하네스 테스트를 WSL과 Docker `bash:3.2`에서 실행합니다.
    - 설치 테스트를 Windows, WSL, Docker `bash:3.2`에서 다시 실행하여 모두 통과하는지 확인합니다. D AC-2, 기존 AC 회귀.
  - 선행 작업: T-1, T-3
  - 검증 기록 (2026-11-27): README의 "적용하는 설정" 절을 agent-defaults FR-1~FR-5와 대조했습니다. 네 항목(한국어 작성 지침, 추론 강도, 모델 선택, AI 작성 표시)에 목적, 두 도구의 적용 방식, 제한과 대응이 있습니다. 관리 키 범위의 안내도 있고, 문서 검토 관문 절에는 커밋 메시지 확인 항목이 있습니다. 하네스 시험은 WSL과 Docker `bash:3.2`에서 각각 203건이 모두 통과했습니다. Git Bash의 204건과 비교하면 PowerShell에서만 실행되는 시험 한 건만 빠집니다. 설치 시험은 Windows 20건, WSL 18건, Docker `bash:3.2` 18건이 모두 통과했습니다.

- [x] T-5 (D-5): `=`로 쓴 공동 작성자 트레일러의 판정
  - 대상 파일: `global/harness/scripts/agent-harness.sh`, `tests/harness/run.sh`
  - 완료 조건: `attribution_marks`가 `co-authored-by` 뒤에 `:`나 `=`가 오는 줄을 공동 작성자 트레일러로 판정합니다. git의 `--trailer`는 `token=value` 형식도 받기 때문입니다. 사람의 공동 작성자 판정과 나머지 규칙은 그대로입니다.
  - 검증 방법: `--trailer "Co-authored-by=Codex <noreply@openai.com>"`로 시도한 커밋이 막히는지 확인하는 시험을 추가합니다. 하네스 시험 전체를 Git Bash, WSL, Docker `bash:3.2`에서 실행합니다. W AC-9.
  - 선행 작업: T-1
  - 검증 기록 (2026-12-06): `--trailer "Co-authored-by=Codex <noreply@openai.com>"` 커밋이 막히는 시험을 추가했습니다. 하네스 시험이 Git Bash에서 205건, WSL과 Docker `bash:3.2`에서 각각 204건 모두 통과했습니다.

## analyze 결과

| 점검 | 결과 | 내용 |
| --- | --- | --- |
| 추적 | 통과 | 대상 FR(D FR-1~6, G FR-19, W FR-7)이 D-1~D-6과 T-1~T-5로 이어집니다. T-5는 마무리 검토에서 발견한 D-5 판정 규칙의 빈틈(`=` 형식 트레일러)을 고치는 작업입니다. 삭제한 G FR-18과 AC-20은 D FR-1과 AC-1로 옮겨졌고, T-3과 T-4에서 검증합니다. |
| 모순 | 통과 | G FR-19가 훅 선언을 관리 키에서 제외하므로 D-3의 `hooks` 제외와 일치합니다. W FR-7의 "확인할 수 없으면 막지 않고 알림"은 D-5의 `systemMessage` 알림과 같습니다. |
| 요구사항 충돌 | 통과 | W FR-7(검토자와 별개, 예외 없음)과 W FR-2(검토 통과나 예외 승인으로 진행)는 대상이 다르므로 함께 만족할 수 있습니다. G FR-19의 관리 키 갱신과 FR-29의 개인 설정 보존도 관리 키와 비관리 키로 나뉩니다. |
| 용어 | 통과 | 관리 키는 G FR-19에서 "기본 설정을 그 도구에 적용하는 설정 키"로 정의되어 Codex의 추론 강도와 Claude Code의 최상위 키를 모두 포괄합니다. "AI 작성 표시"는 agent-defaults의 용어 절 한 곳에서 정의하고 W FR-7과 D-5가 그 정의를 따릅니다. |
| 남은 결정 | 통과 | 미결이나 보류 항목이 없습니다. |
| 범위 | 통과 | `THIRD_PARTY_NOTICES.md` 수정은 D-2와 레포 지침(외부 저작물)에 근거합니다. T-5는 수정한 D-5에 근거합니다. 근거 없이 추가된 작업은 없습니다. |

### 발견한 문제

없습니다. 첫 analyze에서 발견한 A-1(G FR-19와 D-3의 `hooks` 처리 불일치)과 A-2(Codex에 맞지 않는 관리 키 정의)는 G FR-19의 관리 키 정의를 고쳐 해결했습니다.

### 참고

- D AC-4는 "하네스를 적용한 Codex 세션"을 요구하지만, 바뀐 하네스는 반영 뒤 사용자가 `/hooks`에서 신뢰해야 실제 Codex에서 실행됩니다. plan의 위험 요소에 따라, 반영 전에는 하네스 테스트(Codex 이벤트)와 `codex exec`(지시 효과)로 나누어 확인합니다. 구현 결과는 달라지지 않으므로 문제로 처리하지 않습니다.

## 검수 결과

| AC | 결과 | 근거 |
| --- | --- | --- |
| agent-defaults AC-1 | 통과 | T-3: 임시 대상의 `CLAUDE.md`와 Codex `AGENTS.md`에 전역 지침이 설치되었습니다. `claude -p`와 `codex exec -s read-only`의 응답이 완결된 한국어 문장으로 설명했고, 코드 주석과 인용문은 영어 원문 그대로였습니다. 실제 설정은 메인 체크아웃을 가리키지만, 이 변경은 한국어 작성 지침의 본문을 바꾸지 않습니다. |
| agent-defaults AC-2 | 통과 | 설치 시험의 Codex 시나리오(high 적용, 기존 모델 보존, 모델 미지정 유지)가 세 환경에서 통과했습니다. T-3의 임시 대상 `config.toml`에는 `model_reasoning_effort = "high"`만 있고 Claude 키가 없었습니다. `codex exec` 세션 헤더에 `reasoning effort: high`가 표시되었고, 실제 설정의 `model = "gpt-6.2-sol"`이 유지되었습니다. |
| agent-defaults AC-3 | 통과 | T-3: 두 설치기의 임시 대상 설정에 `attribution`과 `claude-opus-5-5`의 `effortLevel: high`가 있고 `model` 키가 없었습니다. `claude -p --settings <worktree>/global/settings.json`의 커밋 메시지는 `Add hello.txt`였고, `--settings`를 뺀 대조 실행에는 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`가 붙었습니다. |
| agent-defaults AC-4 | 통과 | 임시 대상의 두 전역 지침에 "커밋과 PR" 절이 있습니다. T-1: Codex 형식 PreToolUse 이벤트로 시도한 Codex 트레일러 커밋이 막혔고, 표시를 지운 재시도는 통과했습니다. T-3: 새 절을 둔 저장소에서 실제 Codex가 만든 커밋 메시지는 `Add hello.txt`였습니다. 실제 설치의 하네스가 새 버전으로 바뀌어 Codex에서 실행되려면, 반영 뒤 `/hooks`에서 신뢰를 승인해야 합니다. |
| agent-defaults AC-5 | 통과 | T-4: README "적용하는 설정" 절의 네 항목을 FR-1~FR-5와 대조했습니다. |
| global-install AC-21 | 통과 | T-2: `harness Claude Code managed keys` 시나리오가 Windows, WSL, Docker `bash:3.2`에서 통과했습니다. 새 키 적용, `false`에서 객체로의 교체와 백업, `hooks`와 비관리 키, 인증 파일의 보존을 확인했습니다. 한 도구 전용 키의 격리는 T-3의 Codex `config.toml`에서 확인했습니다. |
| writing-harness AC-9 | 통과 | T-1과 T-5: 커밋 메시지 시험 15건(`=` 형식 트레일러 포함)이 Git Bash(205건 전체 통과), WSL과 Docker `bash:3.2`(각각 204건 전체 통과)에서 통과했습니다. 두 수치의 차이는 PowerShell에서만 실행되는 시험 한 건입니다. |
| 기존 AC 회귀 | 통과 | T-5 이후의 하네스 시험 전체(Git Bash 205건, WSL과 Docker `bash:3.2` 각각 204건)와 T-4의 설치 시험 전체(Windows 20건, WSL 18건, Docker `bash:3.2` 18건)가 통과했습니다. T-5는 하네스 스크립트만 바꿨으므로 설치 시험은 다시 실행하지 않았습니다. global-install AC-4, AC-5, AC-32, AC-39와 approval-harness, writing-harness의 기존 AC가 여기에 포함됩니다. |
