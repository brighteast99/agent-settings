# claude-settings

개인용 Claude Code 전역 설정을 보관하는 레포입니다. Windows, macOS, Linux 어디서든 레포를 clone하고 설치 스크립트를 실행하면 같은 스킬셋, 출력 스타일, 하네스 설정, 작업 지침이 `~/.claude`에 적용됩니다.

## 포함된 설정

| 경로 | 내용 |
| --- | --- |
| [global/settings.json](global/settings.json) | 전역 하네스 설정 |
| [global/output-styles/](global/output-styles/) | 출력 스타일 |
| [global/skills/](global/skills/) | 전역 스킬 |
| [install.ps1](install.ps1), [install.sh](install.sh) | 설치 스크립트 (Windows / macOS·Linux) |

외부에서 가져온 설정의 출처와 라이선스는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)에 정리되어 있습니다.

## 설치

레포를 clone한 뒤, 레포 루트에서 다음 명령을 실행합니다. 관리자 권한은 필요하지 않습니다.

| OS | 명령 |
| --- | --- |
| Windows | `powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1` |
| macOS / Linux | `bash install.sh` |

Windows는 기본 실행 정책 때문에 `.ps1` 파일을 그냥 실행할 수 없습니다. 그래서 `-ExecutionPolicy Bypass`를 붙입니다. 이 옵션은 그 한 번의 실행에만 적용되고, 시스템 설정을 바꾸지 않습니다. Windows에서는 Git Bash로 `install.sh`를 실행하지 말고 `install.ps1`을 쓰세요. Git Bash의 `ln -s`는 링크 대신 복사본을 만들 수 있습니다.

### 옵션

| Windows | macOS / Linux | 설명 |
| --- | --- | --- |
| `-Target <dir>` | `--target <dir>` | 설정을 적용할 디렉터리입니다. 지정하지 않으면 `CLAUDE_CONFIG_DIR`, 그것도 없으면 `~/.claude`를 씁니다. |
| `-DryRun` | `--dry-run` | 아무것도 바꾸지 않고, 항목마다 수행할 동작만 출력합니다. |

### 동작

- `global/`의 각 항목을 대상 디렉터리의 같은 위치에 **링크**로 만듭니다. 대상이 되는 항목은 다음과 같습니다.
  - `CLAUDE.md`, `settings.json`
  - `skills/`, `agents/`, `commands/`, `output-styles/`, `hooks/` 안의 각 항목
- 레포가 관리하지 않는 항목은 건드리지 않습니다. 예를 들어 `skills/synced/`, `projects/`, 직접 만든 스킬, `.credentials.json`이 그렇습니다.
- 대상 위치에 이미 다른 파일이나 디렉터리가 있으면 `<대상>/claude-settings-backups/<시각>/`로 옮긴 뒤 링크를 만듭니다. 링크를 만들지 못하면 옮긴 원본을 되돌려 놓습니다.
- 실행이 끝나면 항목마다 결과(`linked`, `junction`, `copied`, `unchanged`, `replaced`, `removed`, `failed`)를 출력합니다. 실패한 항목이 있으면 종료 코드 1로 끝납니다.

### 갱신

- 이미 링크된 항목의 **내용**이 바뀐 경우에는 `git pull`만 하면 바로 반영됩니다.
- 레포에 항목이 **추가**되었거나 **삭제**되었으면 스크립트를 다시 실행하세요. 새 항목의 링크를 만들고, 원본이 사라진 링크를 지웁니다.
- 같은 스크립트를 여러 번 실행해도 됩니다. 바뀐 것이 없으면 모든 항목이 `unchanged`로 나옵니다.

### Windows에서 링크를 만들 수 없을 때

심볼릭 링크를 만들려면 Windows 개발자 모드가 켜져 있어야 합니다. 개발자 모드가 꺼져 있으면 다음과 같이 대체합니다.

- 스킬 같은 디렉터리 항목은 junction으로 연결합니다. junction은 관리자 권한 없이 만들 수 있는 디렉터리 전용 링크라서, `git pull`로 바로 반영됩니다.
- `settings.json` 같은 파일 항목은 복사합니다. 복사본은 `git pull`로 갱신되지 않으므로, 레포를 갱신할 때마다 스크립트를 다시 실행해야 합니다.

개발자 모드는 "설정 → 시스템 → 고급 → 개발자 모드"에서 켤 수 있습니다(최신 Windows 11 기준). 메뉴 위치가 다르면 설정에서 "개발자"로 검색하세요. 개발자 모드를 켠 뒤 스크립트를 다시 실행하면, 복사본이 링크로 바뀝니다.

### 알아 둘 점

- **기기에서 바꾼 설정은 레포에 바로 나타납니다.** `settings.json`은 레포를 가리키는 링크입니다. 그래서 `/config`나 `/model`, 플러그인 설치로 바꾼 값이 레포 작업 트리에 나타나므로, 커밋할지 되돌릴지 정하면 됩니다.
- **링크가 일반 파일로 바뀔 수 있습니다.** 어떤 도구가 링크를 일반 파일로 바꿔 버리면, 다음 실행 때 그 파일은 백업 디렉터리로 옮겨지고 다시 링크로 바뀝니다. 그 사이에 기기에서 바꾼 값은 백업에만 남습니다.
- **복사본은 자동으로 정리되지 않습니다.** 복사로 적용된 항목은 링크가 아니라서, 레포에서 지워도 대상 디렉터리에 그대로 남습니다.
- **제거 기능은 없습니다.** 설치를 되돌리려면 링크를 지우고 백업 디렉터리에서 원본을 복원하세요.

## 개발 방식

이 레포는 `spec → clarify → plan → tasks → analyze → implement` 순서로 작업합니다. 기능마다 `specs/<기능>/spec.md`에 현재 요구사항을 두고, 변경마다 `changes/NNN-<slug>/`에 변경 기록을 남깁니다. 절차는 이 레포에 포함된 [sdd 스킬](global/skills/sdd/SKILL.md)에 정의되어 있고, 레포 고유의 규칙은 [CLAUDE.md](CLAUDE.md)에 있습니다.
