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

## 적용하는 설정

- 공통 스킬과 한국어 작성 지침은 `global/`에서 관리합니다. 루트 `AGENTS.md`는 이 레포의 개발 지침입니다.
- Claude Code는 기존 `settings.json`과 `fluent-korean` 출력 스타일을 사용합니다.
- Codex는 공통 전역 지침에서 한국어 작성 기준을 읽습니다. 설정의 최상위 `model_reasoning_effort`만 `high`로 맞추고 기기의 모델 선택과 다른 키를 보존합니다. 기존 `AGENTS.override.md`가 있으면 Codex가 먼저 읽을 수 있습니다. 모델이나 프로필에 따라 추론 강도 적용 여부가 달라질 수 있습니다.
- 적용된 링크의 내용은 레포 갱신으로 반영됩니다. 자동 갱신이 꺼져 있다면 항목 추가·삭제, 복사본 갱신, Codex 관리 설정 변경을 반영할 때 설치 스크립트를 다시 실행합니다.
- 기존 항목의 새 백업은 설정 홈의 `agent-settings-backups/<시각>/`에 남습니다. Codex 스킬 백업은 그 아래 `skills/`에서 복원할 수 있습니다. 과거 백업은 생성 당시의 `agent-config-backups/` 또는 `claude-settings-backups/`에 남아 있습니다.

외부 설정의 출처와 라이선스는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)에 있습니다.

## 개발 방식

이 레포는 `spec → clarify → plan → tasks → analyze → implement` 순서로 작업합니다. 기능마다 `specs/<기능>/spec.md`에 현재 요구사항을 두고, 변경마다 `changes/NNN-<slug>/`에 변경 기록을 남깁니다. 절차는 이 레포에 포함된 [sdd 스킬](global/skills/sdd/SKILL.md)에 정의되어 있고, 레포 고유의 규칙은 [AGENTS.md](AGENTS.md)에 있습니다.
