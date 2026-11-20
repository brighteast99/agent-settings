# claude-settings

개인용 Claude Code 전역 설정을 보관하는 레포입니다. Windows, macOS, Linux 어디서든 레포를 clone하고 설치 스크립트를 실행하면 같은 스킬셋, 출력 스타일, 하네스 설정, 작업 지침이 `~/.claude`에 적용됩니다.

## 포함된 설정

| 경로 | 내용 |
| --- | --- |
| [global/settings.json](global/settings.json) | 전역 하네스 설정 |
| [global/output-styles/](global/output-styles/) | 출력 스타일 |
| [global/skills/](global/skills/) | 전역 스킬 |

외부에서 가져온 설정의 출처와 라이선스는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)에 정리되어 있습니다.

## 설치

> 설치 스크립트는 아직 구현되지 않았습니다. 요구사항은 `feat/001-global-install` 브랜치의 `specs/global-install/spec.md`와 `changes/001-global-install/change.md`에서 확정하는 중입니다.

## 개발 방식

이 레포는 SDD로 작업합니다. 기능마다 `specs/<기능>/spec.md`에 현재 요구사항을 두고, 변경마다 `changes/NNN-<slug>/`에 변경 기록을 남깁니다. 절차는 이 레포에 포함된 [sdd 스킬](global/skills/sdd/SKILL.md)에 정의되어 있고, 레포 고유의 규칙은 [CLAUDE.md](CLAUDE.md)에 있습니다.
