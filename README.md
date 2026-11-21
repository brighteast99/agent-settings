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

## 적용하는 설정

- 공통 스킬과 한국어 작성 지침은 `global/`에서 관리합니다. 루트 `AGENTS.md`는 이 레포의 개발 지침입니다.
- Claude Code는 기존 `settings.json`과 `fluent-korean` 출력 스타일을 사용합니다.
- Codex는 공통 전역 지침에서 한국어 작성 기준을 읽습니다. 설정의 최상위 `model_reasoning_effort`만 `high`로 맞추고 기기의 모델 선택과 다른 키를 보존합니다. 기존 `AGENTS.override.md`가 있으면 Codex가 먼저 읽을 수 있습니다. 모델이나 프로필에 따라 추론 강도 적용 여부가 달라질 수 있습니다.
- 적용된 링크의 내용은 레포 갱신으로 반영됩니다. 항목이 추가·삭제되거나 복사된 항목이 갱신되면 설치 스크립트를 다시 실행합니다. Codex 관리 설정의 갱신에도 재설치가 필요합니다.
- 기존 항목의 새 백업은 설정 홈의 `agent-settings-backups/<시각>/`에 남습니다. Codex 스킬 백업은 그 아래 `skills/`에서 복원할 수 있습니다. 과거 백업은 생성 당시의 `agent-config-backups/` 또는 `claude-settings-backups/`에 남아 있습니다.

외부 설정의 출처와 라이선스는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)에 있습니다.

## 개발 방식

이 레포는 `spec → clarify → plan → tasks → analyze → implement` 순서로 작업합니다. 기능마다 `specs/<기능>/spec.md`에 현재 요구사항을 두고, 변경마다 `changes/NNN-<slug>/`에 변경 기록을 남깁니다. 절차는 이 레포에 포함된 [sdd 스킬](global/skills/sdd/SKILL.md)에 정의되어 있고, 레포 고유의 규칙은 [AGENTS.md](AGENTS.md)에 있습니다.
