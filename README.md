# agent-settings

Claude Code와 Codex의 전역 설정을 관리합니다. Windows에서는 PowerShell 5.1, macOS와 Linux에서는 bash로 설치합니다.

## 설치

도구 옵션을 생략하면 대화형 터미널에서 Claude Code 또는 Codex를 선택할 수 있습니다.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1
```

```bash
bash install.sh
```

자동화에서는 PowerShell의 `-Tool Claude` 또는 `-Tool Codex`, bash의 `--tool claude` 또는 `--tool codex`를 지정합니다. 적용 전에 `-DryRun` 또는 `--dry-run`으로 대상과 작업을 확인할 수 있습니다.

| 도구 | 설정 홈 기본값 | 사용자 스킬 | 전역 지침 |
| --- | --- | --- | --- |
| Claude Code | `CLAUDE_CONFIG_DIR` 또는 `~/.claude` | 설정 홈의 `skills/` | `CLAUDE.md` |
| Codex | `CODEX_HOME` 또는 `~/.codex` | `~/.agents/skills` | `AGENTS.md` |

`-Target` 또는 `--target`으로 설정 홈을 지정할 수 있습니다. Codex에 명시 대상을 주면 스킬도 그 아래 `skills/`에 적용합니다. Codex 스킬 위치를 따로 지정할 때는 `-SkillsTarget` 또는 `--skills-target`을 사용합니다.

## 설치 자동 갱신

메인 체크아웃의 `main`에서 자동 갱신을 켜면, 설치 관련 변경이 pull 또는 로컬 merge로 반영될 때 등록한 도구의 설치가 다시 실행됩니다. squash merge는 후속 커밋이 끝난 뒤에 적용됩니다. 등록 이후에는 `main`에 반영된 설치 스크립트가 사용자 권한으로 실행됩니다.

첫 설치와 함께 등록하려면 다음 옵션을 사용합니다. Claude Code를 등록하려면 도구 이름을 각각 `Claude` 또는 `claude`로 바꿉니다. 두 도구를 등록하려면 도구별로 한 번씩 실행합니다.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 -Tool Codex -EnableAutoSync
```

```bash
bash install.sh --tool codex --enable-auto-sync
```

이미 설치한 환경에서는 아래의 `enable` 명령으로 자동 갱신만 등록할 수 있습니다. 기존 설치에 사용자 지정 경로를 썼다면 등록에도 같은 대상 경로 옵션을 지정합니다.

| 동작 | Windows PowerShell | macOS 및 Linux |
| --- | --- | --- |
| 등록 | `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/auto-sync.ps1 Enable -Tool Codex` | `bash scripts/auto-sync.sh enable --tool codex` |
| 등록과 마지막 실행 결과 조회 | `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/auto-sync.ps1 Status` | `bash scripts/auto-sync.sh status` |
| 등록 해제 | `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/auto-sync.ps1 Disable -Tool Codex` | `bash scripts/auto-sync.sh disable codex` |

로컬 커밋이 모두 생략되는 rebase처럼 Git에서 완료 훅을 호출하지 않는 경우에는 새 파일이 레포에 들어와도 전역 설정에 자동으로 추가되지 않을 수 있습니다. **이 경우에는 위 설치 명령에서 자동 갱신 옵션을 빼고 한 번 더 실행합니다.** 설치에 실패했다는 메시지가 나온 경우에도 등록 조회에 표시된 설정 홈과 스킬 경로로 같은 설치 명령을 실행합니다.

필요한 Git 훅을 이미 사용하거나 사용자 지정 Git 훅 경로가 설정된 경우 기존 훅을 유지하고 등록을 중단합니다. 사용자 훅과 충돌을 해소한 뒤 다시 등록할 수 있습니다. 레포에서 자동 갱신 훅 자체가 바뀌었다는 안내를 받으면 등록한 도구를 모두 해제한 뒤 원하는 도구를 다시 등록합니다.

설치가 중단되어 경로에 `.agent-settings-auto-sync.lock` 디렉터리가 남아 있다면, 다른 자동 설치가 실행 중인지 확인한 뒤 남은 빈 잠금 디렉터리만 제거하고 수동 설치를 실행합니다. 레포에 대한 잠금이 남았다는 메시지가 계속 표시되면 Git 관리 디렉터리의 `agent-settings-auto-sync/busy`에도 같은 절차를 적용합니다.

## 전역 하네스 훅

Claude Code와 Codex에 `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Stop`의 사용자 명령 훅을 추가할 수 있습니다. Codex에는 `SubagentStart`와 `SubagentStop`도 추가할 수 있습니다. `Stop`은 세션을 닫는 시점이 아니라 현재 응답을 끝내려는 시점입니다.

- `global/harness/`에 도구와 운영체제에 맞는 선언 파일을 둡니다. 이름은 `claude.windows.json`, `claude.unix.json`, `codex.windows.json`, `codex.unix.json`입니다.
- 선언은 대상 도구의 `hooks` JSON 형식을 사용합니다. 명령의 `command`에는 `global/harness/scripts/` 바로 아래에 있는 실행 파일 이름을 적습니다. macOS와 Linux는 `.sh`를 사용하고, Windows는 `.ps1`이나 `.sh`를 사용합니다. Windows의 `.sh`는 Git for Windows의 bash로 실행합니다. 설치기는 `git --exec-path`에서 Git for Windows의 위치를 찾아, 그 아래 `bin\bash.exe`의 절대 경로를 명령에 넣습니다. Git Bash를 찾지 못하면 그 훅을 등록하지 않고 사유를 표시하며, WSL의 `bash.exe`는 사용하지 않습니다. 스크립트의 입력과 출력 형식은 각 도구의 훅 계약을 따릅니다. [Claude Code 훅](https://code.claude.com/docs/en/hooks) · [Codex 훅](https://learn.chatgpt.com/docs/hooks)

```json
{
  "hooks": {
    "SessionStart": [
      { "hooks": [{ "type": "command", "command": "session-start.sh" }] }
    ]
  }
}
```

설치기는 Claude Code의 사용자 `settings.json` 또는 Codex의 사용자 `hooks.json`에 선언을 적용합니다. 기존 훅과 개인 설정을 보존하며, 기존 Claude Code 설정 링크가 있다면 훅을 설치할 때 개인 설정 파일로 전환합니다. Codex의 `config.toml`에도 같은 이벤트의 인라인 훅이 있어 둘을 안전하게 구분할 수 없으면 사유를 표시합니다. 서로 다른 이벤트가 두 형식에 선언된 경우 Codex가 시작할 때 두 형식이 함께 로드된다는 경고를 표시할 수 있습니다.

Codex에서 신규·변경 훅을 실행하려면 CLI의 `/hooks` 또는 데스크톱 앱의 훅 검토 화면에서 신뢰를 승인합니다. 아직 승인되지 않은 훅은 검사나 차단을 수행하지 않습니다. 링크된 스크립트가 먼저 바뀌어 예전에 승인한 명령의 해시와 다르면 그 스크립트는 실행하지 않으며, 이미 승인된 `PreToolUse` 명령은 해당 도구 호출을 막고 재설치와 재검토를 안내합니다.

Codex의 `PreToolUse`는 도구 실행 전에 검증 결과를 받아야 하므로 동기 명령 훅만 등록합니다.

관리 선언을 제거할 때도 개인 훅이 같은 스크립트를 참조하면 실행 파일을 남깁니다. Codex 인라인 훅이 있으면 해당 선언의 실행 파일 의존성을 확인하기 어려우므로 설치된 스크립트를 보존합니다.

수동 설치와 자동 갱신이 같은 설정 홈을 사용하면 한 번에 하나만 쓸 수 있습니다. 설치가 중단됐으면 같은 대상으로 다시 실행해 작업 기록을 복구합니다. 비정상 종료로 `.agent-settings-install.lock`이 남아 실행이 막힐 때는 해당 설정 홈에 설치가 진행 중인지 확인하고 빈 잠금 디렉터리만 제거한 다음 다시 실행합니다. 설정 충돌이 표시되면 해당 개인 훅과 레포 선언을 확인한 뒤 재실행합니다.

## 에이전트 하네스

`global/harness/scripts/agent-harness.sh`는 에이전트의 지침 준수에 의존하지 않고 두 가지 관문을 적용하는 훅입니다. 설치기는 이 스크립트를 설정 홈의 `hooks/agent-settings/`에 두고 `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `Stop`에 등록합니다. Codex에는 `SubagentStart`와 `SubagentStop`도 등록합니다. 세션별 기록은 설정 홈의 `agent-settings/harness-state/`에 남으며, 에이전트가 지원하는 도구로 이 디렉터리를 고치려고 하면 차단됩니다. 두 관문은 에이전트의 실수를 막는 장치이고, 의도적인 우회를 막는 보안 경계는 아닙니다.

### 승인 관문

다음 작업은 사용자가 승인해야 실행됩니다.

- 원격 Git 변경: push, 강제 push, 원격 브랜치 삭제와 이름 변경. 이름을 바꾸는 브랜치에 열린 PR이 있으면 그 영향도 함께 표시합니다.
- GitHub 쓰기: `gh`의 PR 생성·병합·닫기, 이슈와 코멘트, 릴리스, 저장소 설정 변경과 GitHub MCP의 쓰기 도구.
- 로컬 작업을 잃는 Git 작업과 재귀 삭제: 커밋하지 않은 변경, 추적하지 않는 파일, stash, 병합하지 않은 브랜치를 잃게 되는 명령. 모두 커밋된 디렉터리를 지우거나 단일 파일을 지우는 일반 작업은 그대로 실행됩니다.
- 의존성 변경: 패키지 관리자의 추가·업데이트 명령, 매니페스트의 의존성 항목 편집, CI 액션·컨테이너 이미지·Helm 차트·런타임 버전 파일의 변경.

승인이 없으면 하네스가 호출을 막고 `R-`로 시작하는 승인 요청을 만듭니다. 에이전트는 요청 ID와 작업, 대상, 예상 결과를 사용자에게 전달하면서, 그 작업이 어떤 작업의 어느 단계이고 왜 지금 필요한지도 함께 알려야 합니다. 사용자가 앞선 대화를 다시 읽지 않고도 요청만 보고 판단할 수 있게 하기 위해서입니다. 응답을 끝낼 때 하네스는 분류 모델로 최종 메시지에 이유가 들어 있는지 확인합니다. 요청 ID나 이유가 없으면 응답 종료를 한 번 막고, 그 뒤에도 없으면 그 요청을 전달되지 않은 것으로 처리합니다. 전달되지 않은 요청은 사용자가 승인해도 실행되지 않고, 에이전트가 다시 시도하면 새 요청이 만들어집니다. 사용자가 대화 메시지로 요청을 승인하면, 에이전트가 같은 작업을 다시 시도할 때 실행됩니다.

- **사전 지시**: "A에 커밋한 뒤 B를 force-with-lease로 push해"처럼 작업 종류와 대상을 특정한 지시는 승인으로 인정합니다. 지시에 실행 시점이나 방식이 있으면 그 조건을 지킨 실행만 인정하고, 반복을 명시하지 않았다면 한 번만 인정합니다.
- **같은 작업**: 승인 요청과 승인은 보호 대상 작업의 종류, 대상, 예상 결과에 적용됩니다. 명령의 표기가 다르거나 보호 대상이 아닌 명령을 함께 실행하는 재시도도 같은 승인으로 한 번 실행됩니다.
- **요청 정리**: 같은 작업에 아직 승인되지 않은 요청이 있으면 새 요청을 만들지 않고 그 요청을 다시 제시하며, 에이전트는 그 응답에서 요청과 이유를 다시 전달해야 합니다. 같은 작업의 예상 결과가 바뀌어 새 요청이 만들어지면 이전 요청은 더 이상 승인할 수 없습니다. 이미 실행된 작업의 요청과 새 요청으로 대체된 요청은 전달하라고 요구하지 않습니다.
- **재승인**: 지시나 승인 이후 원격 상태가 바뀌었거나, 지시와 무관한 파일이 커밋에 섞였거나, 삭제 대상이 늘었으면 다시 승인을 요청합니다.
- **인정하지 않는 승인**: 에이전트가 쓴 문장, 구현이나 로컬 커밋·병합에 대한 승인, 다른 작업에 대한 승인 요청은 승인으로 인정하지 않습니다.
- **의존성 요청**: 요청에는 대상, 현재 버전과 바꿀 버전, 대상 파일, 공개 레지스트리에서 조회한 최신 안정 버전이 들어갑니다. GitHub Actions와 컨테이너 이미지는 태그와 커밋 SHA·다이제스트를 함께 보여 주고, 어느 형식으로 고정할지 묻습니다. 고른 버전이 최신 안정 버전보다 낮으면 에이전트가 이유를 함께 보고해야 합니다. "최신으로 올려"라는 지시는 같은 메이저 버전 안의 업데이트에만 적용하므로, 메이저 버전을 바꾸려면 그 버전을 명시해야 합니다.
- **서브에이전트**: 서브에이전트가 실행되는 동안에는 보호 대상 작업을 보류합니다. 그 작업은 서브에이전트가 모두 끝난 뒤 메인 세션에서 실행합니다.

### 문서 검토 관문

응답을 끝내거나 커밋하려고 하면, 하네스가 이번 작업에서 바뀐 문서와 코드 주석의 추가된 줄을 `writing-rules` 스킬의 규칙으로 검토합니다. PR 본문과 GitHub 이슈·코멘트는 게시하기 전에 검토하며, 게시에 승인이 필요하면 검토를 통과한 뒤에 승인 요청이 나타납니다.

- **지적과 예외 승인**: 위반은 `W-`로 시작하는 ID와 파일, 위치, 규칙, 수정할 내용으로 표시되고, 고칠 때까지 응답 종료와 커밋이 막힙니다. 지적을 받아들이지 않으려면 사용자가 그 ID를 적어 예외로 승인하는 메시지를 보냅니다. 에이전트가 쓴 예외 문구로는 해제되지 않습니다.
- **질문하는 응답**: 사용자에게 질문하거나 승인을 요청하는 응답은 막지 않고, 미해결 지적을 함께 표시합니다. 작업을 마쳤다고 보고하는 응답은 막힙니다. 한 응답에서 8번 막힌 뒤에는 응답이 끝나지만, 커밋은 계속 막힙니다.
- **미해결 지적의 이월**: 해결하지 않은 지적은 다음 응답으로 이어집니다. 그동안에는 응답 사이에 사용자가 직접 고친 문서도 검토 대상이 될 수 있으며, 응답 도중에 사용자가 고친 문서도 마찬가지입니다.
- **커밋 메시지의 AI 작성 표시**: 커밋 메시지에 다음 줄이 있으면 커밋을 막고 그 줄을 지우라고 안내합니다. 대상은 AI 도구를 공동 작성자로 적는 트레일러, `Generated with Claude Code`처럼 생성 도구를 밝히는 줄, 에이전트 세션의 링크입니다. 이 확인은 검토자를 호출하지 않으므로 검토자가 실패해도 적용되고, 예외 승인은 없습니다. 편집기나 표준 입력으로 메시지를 쓰는 커밋처럼 메시지를 미리 읽을 수 없는 커밋은 막지 않고, 확인하지 못했다고 알립니다.
- **검토 범위**: Git 저장소 안의 변경만 검토합니다. 작업 위치가 Git 저장소가 아니면 문서 검토는 작동하지 않습니다. 잠금 파일, 바이너리 파일, 1 MiB를 넘는 파일은 검토하지 않고 그 사실을 표시합니다. 에이전트가 셸 명령만으로 다른 저장소의 문서를 고치면 응답을 끝낼 때는 검토하지 않고, 그 저장소에서 커밋할 때 HEAD와 비교하여 검토합니다.

### 검토자

판정은 작업 에이전트와 분리된 검토자가 맡습니다. Claude Code에서는 `claude -p`, Codex에서는 `codex exec`를 실행하며, 검토자는 작업 대화를 받지 않습니다. 검토자를 실행할 수 없거나 결과를 해석할 수 없으면, 하네스는 해당 작업을 통과시키지 않고 보류합니다.

| 판정 | Claude Code | Codex |
| --- | --- | --- |
| 승인 판정 | `opus` | `gpt-6.2-sol` |
| 작성 규칙 검토 | `sonnet` | `gpt-6.2-sol` |
| 응답 종류 분류, 승인 요청의 이유 확인 | `haiku` | `gpt-6-luna` |

Claude Code의 모델은 별칭으로 지정하므로 새 모델을 따라갑니다. Codex의 모델 이름은 스크립트의 `CODEX_APPROVAL_MODEL`, `CODEX_WRITING_MODEL`, `CODEX_CLASSIFY_MODEL`에 있으며, Codex에서 이 이름을 더 쓸 수 없게 되면 이 값을 고쳐야 합니다. Codex 검토자는 Codex CLI가 항상 읽는 전역 지침 파일(`AGENTS.md`)을 함께 읽습니다. 구독 로그인으로 사용하면 검토자 호출도 같은 사용량 한도에서 차감됩니다.

### 상태 확인

Claude Code는 세션을 시작할 때 두 관문의 상태를 표시하고, 에이전트에게도 같은 내용을 알립니다. Codex는 에이전트에게만 알립니다. 검토자나 `writing-rules` 스킬을 찾지 못하거나 작업 위치가 Git 저장소가 아니면, 작동하지 않는 관문과 그 이유가 함께 표시됩니다.

설치 상태는 설치된 스크립트로 직접 확인할 수 있습니다. Windows에서는 Git Bash로 실행합니다.

```bash
bash ~/.claude/hooks/agent-settings/agent-harness.sh status            # Claude Code와 Codex
bash ~/.claude/hooks/agent-settings/agent-harness.sh probe-reviewer claude  # 검토자 모델별 호출 확인
```

`status`는 훅의 등록 여부, 스크립트, 검토자와 모델, 작성 규칙 스킬, 현재 위치가 Git 저장소인지를 보여 줍니다. `probe-reviewer`는 실제 검토자를 모델마다 한 번씩 호출합니다.

Codex에서는 설치하거나 갱신한 뒤 `/hooks`에서 신뢰를 승인하기 전까지 훅이 실행되지 않습니다. 그동안에는 두 관문이 모두 작동하지 않고, 세션 시작 안내도 나타나지 않습니다. `status`는 `config.toml`에 훅 신뢰 기록이 있는지만 보여 주므로, 실제 신뢰 상태는 `/hooks`에서 확인합니다.

다음 경로는 하네스가 가로챌 수 없습니다. 같은 작업은 에이전트가 `git`, `gh`, 패키지 관리자를 직접 실행하도록 하면 관문을 거칩니다.

- 사용자가 직접 실행하는 명령
- 스크립트나 다른 프로그램 안에서 실행되는 `git`과 `gh`
- GitHub 이외 서비스의 MCP 쓰기 도구

## 적용하는 설정

공통 스킬과 전역 지침(`global/AGENTS.md`)은 `global/`에서 관리합니다. 루트 `AGENTS.md`는 이 레포의 개발 지침이므로 설치하지 않습니다. 설치기는 두 도구에 다음 기본 설정을 적용합니다.

- **한국어 작성 지침**: 두 도구가 같은 기준으로 한국어 응답을 쓰게 합니다. 인용, 코드, 코드 주석에는 적용하지 않습니다.
  - Claude Code: `fluent-korean` 출력 스타일과 전역 지침(`CLAUDE.md`)을 읽습니다.
  - Codex: 전역 지침(`AGENTS.md`)을 읽습니다. 설정 홈에 `AGENTS.override.md`가 있으면 Codex가 그 파일을 먼저 읽으므로, 이 지침이 적용되지 않을 수 있습니다.
- **추론 강도**: 두 도구가 high로 작업하게 합니다.
  - Claude Code: `settings.json`의 `modelSettings`에서 `claude-opus-5-5`의 `effortLevel`을 `high`로 둡니다. 다른 모델에는 적용되지 않습니다.
  - Codex: `config.toml`의 최상위 `model_reasoning_effort`를 `high`로 둡니다. 프로필이나 모델에 따라 적용되지 않을 수 있습니다.
- **모델 선택**: 기기마다 고른 모델을 유지합니다. 두 도구 모두 모델을 지정하지 않으며, Codex `config.toml`의 기존 `model` 값과 다른 키를 보존합니다.
- **AI 작성 표시**: 에이전트가 만든 커밋과 PR이 사용자가 작성한 것으로 읽히게 합니다. 전역 지침에는 커밋 메시지와 PR 본문에 AI 작성 표시를 넣지 말라는 지시가 있습니다.
  - Claude Code: `settings.json`의 `attribution`으로 커밋 트레일러, PR 문구, 세션 링크를 끕니다. `attribution: false` 형식은 Claude Code v2.1.281 이상에서만 읽히므로 객체 형식을 씁니다.
  - Codex: 커밋에 `Co-authored-by: Codex <noreply@openai.com>`을 붙이라는 내장 지시가 있고, Codex 0.172.0에는 이를 끄는 설정이 없습니다. 전역 지침의 지시와 하네스의 커밋 차단(문서 검토 관문)으로 대응합니다. 하네스 훅은 `/hooks`에서 신뢰를 승인해야 실행됩니다.
  - 하네스가 확인하지 못하는 커밋: 스크립트 안에서 실행되는 커밋, cherry-pick과 revert가 옮겨 오는 기존 커밋의 메시지, 편집기나 표준 입력으로 쓰는 메시지. 이런 커밋에 표시가 남으면 push하기 전에 `git commit --amend`로 메시지를 고칩니다.
  - PR 본문과 GitHub 이슈·코멘트는 문서 검토 관문이 게시하기 전에 검토합니다.

레포의 `global/settings.json`에 있는 최상위 키는 `hooks`를 빼고 모두 설치기가 관리합니다. 하네스 훅 때문에 Claude Code의 `settings.json`이 링크가 아닌 파일로 바뀐 기기에서도, 설치할 때마다 이 키들을 레포 값으로 갱신하고 바뀌기 전 파일을 백업합니다. 기기에서 이 키를 다른 값으로 쓰면 다음 설치 때 레포 값으로 돌아갑니다.

- 적용된 링크의 내용은 레포 갱신으로 반영됩니다. 자동 갱신이 꺼져 있다면 항목 추가·삭제, 복사본 갱신, Codex 관리 설정 변경을 반영할 때 설치 스크립트를 다시 실행합니다.
- 기존 항목의 새 백업은 설정 홈의 `agent-settings-backups/<시각>/`에 남습니다. Codex 스킬 백업은 그 아래 `skills/`에서 복원할 수 있습니다. 과거 백업은 생성 당시의 `agent-config-backups/` 또는 `claude-settings-backups/`에 남아 있습니다.

외부 설정의 출처와 라이선스는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)에 있습니다.

## 개발 방식

이 레포는 `spec → clarify → plan → tasks → analyze → implement` 순서로 작업합니다. 기능마다 `specs/<기능>/spec.md`에 현재 요구사항을 두고, 변경마다 `changes/NNN-<slug>/`에 변경 기록을 남깁니다. 절차는 이 레포에 포함된 [sdd 스킬](global/skills/sdd/SKILL.md)에 정의되어 있고, 레포 고유의 규칙은 [AGENTS.md](AGENTS.md)에 있습니다.
