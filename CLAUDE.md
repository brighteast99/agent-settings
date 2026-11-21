# claude-settings

개인용 Claude Code 전역 설정(스킬, 출력 스타일, 하네스 설정, 작업 지침)을 보관하고, 어느 OS에서든 레포를 clone한 뒤 스크립트 하나로 `~/.claude`에 동일하게 적용하기 위한 레포입니다.

## 디렉터리 구조

```text
global/             ~/.claude 에 적용되는 페이로드 (구조를 ~/.claude 와 동일하게 유지)
  settings.json
  output-styles/
  skills/<skill>/
  (CLAUDE.md, agents/, commands/, hooks/ 는 필요해지면 추가)
specs/<기능>/spec.md  기능 spec (기능마다 하나, 현재 요구사항만)
changes/NNN-<slug>/  변경 기록 (change.md / plan.md / tasks.md)
tests/sdd/          sdd 스킬 검증용 예제 프로젝트와 make-fixture.sh
third_party/<출처>/  외부 저작물의 LICENSE 전문
THIRD_PARTY_NOTICES.md  외부 저작물의 출처, 커밋, 라이선스, 수정 여부
```

레포 루트의 이 `CLAUDE.md`는 **이 레포에서 작업할 때의 지침**입니다. 전역에 적용할 작업 지침은 `global/CLAUDE.md`에 둡니다. 두 파일을 혼동하지 마세요.

## SDD

이 레포의 기능 작업은 `sdd` 스킬의 절차(spec → clarify → plan → tasks → analyze → implement)를 따릅니다. 문서 위치는 기능 spec이 `specs/<기능>/spec.md`, 변경 기록이 `changes/NNN-<slug>/`이며, 스킬의 기본값과 같습니다. 변경은 `<type>/NNN-<slug>` 브랜치에서 진행하고 squash merge로 main에 반영합니다.

- **반영과 push**: 이 레포에서는 PR을 쓰지 않습니다. 변경이 끝나면 로컬에서 main에 squash merge하고, main만 push합니다. 변경 브랜치는 push하지 않습니다.

`sdd` 스킬은 이 레포의 `global/skills/sdd*/`에 있습니다. 설치 스크립트가 완성되기 전에는 이 스킬들이 `~/.claude`에 설치되어 있지 않을 수 있습니다. 스킬을 호출할 수 없으면 `global/skills/sdd/SKILL.md`와 해당 단계의 `global/skills/sdd-<단계>/SKILL.md`를 직접 읽고 따릅니다.

### 스킬을 수정할 때

`global/skills/`의 스킬(`sdd` 스킬 포함)도 SDD로 개발합니다.

- **SDD로 진행하는 변경**: 스킬의 절차, 규칙, 판단 기준, 산출물 형식이 바뀌는 변경입니다.
- **바로 수정하는 변경**: 의미가 바뀌지 않는 문구 수정, 오타 수정, 서식 정리입니다. 애매하면 SDD로 진행합니다.
- **worktree에서 작업**: `sdd` 스킬을 수정하는 변경은 `.claude/worktrees/NNN-<slug>`의 git worktree에서 진행하고, 메인 체크아웃은 항상 main에 둡니다. 설치된 스킬은 메인 체크아웃을 가리키는 링크이므로, 이렇게 해야 다른 세션이 고치는 중인 스킬을 읽지 않습니다.
- **규칙 버전 고정**: `sdd` 스킬을 수정하는 변경은 처음부터 끝까지 **main에 있는 `sdd` 스킬**의 규칙으로 진행합니다. worktree의 스킬 파일이 아니라 `/sdd`나 `git show main:global/skills/sdd/SKILL.md`로 읽은 내용을 따릅니다. 하위 스킬과 템플릿도 같습니다. 새 규칙은 그 변경이 main에 반영된 뒤부터 적용합니다.
- **worktree의 설치 스크립트**: worktree에서는 실제 `~/.claude`를 대상으로 설치 스크립트를 실행하지 않습니다. 링크가 worktree를 가리키게 되어, worktree를 지우면 모두 끊어집니다. 실제 설치는 메인 체크아웃에서만 합니다.
- **반영과 정리**: 메인 체크아웃에서 squash merge하고 main을 push한 뒤, `git worktree remove`로 worktree를 지우고 변경 브랜치를 삭제합니다. 스킬이 추가되거나 삭제되었으면 메인 체크아웃에서 설치 스크립트를 다시 실행해야 합니다.
- **수용 기준 검증**: 스킬의 AC는 "어떤 상황에서 Claude가 어떻게 행동해야 하는가"의 형태로 씁니다. 검증할 때는 변경된 스킬(worktree의 파일)만 읽은 서브에이전트에게 그 상황을 주고, 실제 행동이 AC와 일치하는지 확인합니다. `sdd` 스킬의 예제 프로젝트는 `tests/sdd/make-fixture.sh`로 만듭니다.

## 제약

- **비밀 정보 금지**: `.credentials.json`, `settings.local.json`, 토큰, 개인 경로를 `global/`에 넣지 않습니다.
- **추가 런타임 금지**: 설치 스크립트는 Windows에서는 Windows PowerShell 5.1만, macOS/Linux에서는 bash만으로 동작해야 합니다. node·python 설치를 전제하지 않습니다. (macOS 기본 bash는 3.2입니다.)
- **PowerShell 5.1 인코딩**: 비ASCII 문자가 들어간 `.ps1` 파일은 UTF-8 with BOM으로 저장해야 PowerShell 5.1이 올바르게 읽습니다. `install.ps1`과 `tests/install/run.ps1`은 ASCII로만 씁니다. 한글이 필요하면 `[char]0xD55C`처럼 문자 코드로 만듭니다.
- **PowerShell 5.1의 심볼릭 링크**: `New-Item -ItemType SymbolicLink`는 개발자 모드가 켜져 있어도 관리자 권한을 요구하며 실패합니다. 심볼릭 링크는 `CreateSymbolicLink` API에 `SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE`(0x2)를 넘겨 만듭니다. junction이나 디렉터리 링크에는 `Remove-Item -Recurse`를 쓰지 않습니다. 링크가 가리키는 디렉터리의 내용까지 지워질 수 있습니다.
- **비관리 항목 보호**: `~/.claude` 안에서 이 레포가 관리하지 않는 항목(`skills/synced`, `.credentials.json`, `projects/`, 사용자가 직접 추가한 스킬 등)은 수정하거나 삭제하지 않습니다.
- **실제 환경에서 테스트 금지**: 스크립트를 검증할 때는 실제 `~/.claude`가 아니라 임시 디렉터리를 대상으로 지정하여 실행합니다(`-Target` / `--target`). 실제 `~/.claude`에는 `-DryRun` / `--dry-run`만 실행합니다. 설치 스크립트를 고치면 다음 검증을 모두 통과시킵니다.
  - Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/install/run.ps1`
  - Linux: WSL에서 `bash tests/install/run.sh`
  - bash 3.2: Docker `bash:3.2` 이미지에서 `bash tests/install/run.sh` (레포를 읽기 전용으로 마운트)

## 스킬 갱신

`global/skills/`의 스킬을 추가하거나 수정할 때는 스킬 디렉터리 단위로 다룹니다. `~/.claude/skills/synced/`는 claude.ai가 동기화하는 영역이므로 레포로 가져오지 않습니다.

## 외부 저작물

`global/`에 외부에서 가져온 파일을 추가하거나, 원본을 새 버전으로 갱신하거나, 가져온 파일을 수정할 때는 같은 변경 안에서 다음을 함께 처리합니다.

- 원본 LICENSE 전문을 `third_party/<출처>/LICENSE`에 둡니다. LICENSE 파일을 `global/` 안에 두지 않습니다. `global/` 안의 모든 항목은 `~/.claude`에 적용되기 때문입니다.
- `THIRD_PARTY_NOTICES.md`에 원본 URL, 가져온 커밋 SHA, 라이선스, 포함된 파일, 수정 여부를 기록합니다.
- 라이선스가 없거나 재배포를 허용하지 않는 저작물은 가져오지 않고, 사용자에게 먼저 알립니다.
