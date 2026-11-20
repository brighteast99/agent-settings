# claude-settings

개인용 Claude Code 전역 설정(스킬, 출력 스타일, 하네스 설정, 작업 지침)을 보관하고, 어느 OS에서든 레포를 clone한 뒤 스크립트 하나로 `~/.claude`에 동일하게 적용하기 위한 레포입니다.

## 디렉터리 구조

```text
global/             ~/.claude 에 적용되는 페이로드 (구조를 ~/.claude 와 동일하게 유지)
  settings.json
  output-styles/
  skills/<skill>/
  (CLAUDE.md, agents/, commands/, hooks/ 는 필요해지면 추가)
specs/              SDD 산출물
  _templates/       spec.md / plan.md / tasks.md 템플릿
  NNN-<slug>/       기능 단위 디렉터리
third_party/<출처>/  외부 저작물의 LICENSE 전문
THIRD_PARTY_NOTICES.md  외부 저작물의 출처, 커밋, 라이선스, 수정 여부
```

레포 루트의 이 `CLAUDE.md`는 **이 레포에서 작업할 때의 지침**입니다. 전역에 적용할 작업 지침은 `global/CLAUDE.md`에 둡니다. 두 파일을 혼동하지 마세요.

## SDD 워크플로

모든 기능 작업은 다음 순서를 따릅니다. 앞 단계 문서의 `status`가 `approved`가 되기 전에는 다음 단계로 넘어가지 않습니다.

1. **spec.md**: 무엇을, 왜 만드는지 기술합니다. 구현 방법(언어, 명령어, 파일 배치)은 쓰지 않습니다. 요구사항마다 ID(FR-n)를 붙이고, 검증 가능한 수용 기준을 적습니다. 결정되지 않은 사항은 "미결 사항"에 남기고 임의로 확정하지 않습니다.
2. **plan.md**: spec을 어떻게 구현할지 기술합니다. 기술 선택과 그 이유, 플랫폼별 차이, 검증 방법을 적고, 각 설계 항목이 어느 FR을 충족하는지 표시합니다.
3. **tasks.md**: plan을 독립적으로 검증할 수 있는 작은 작업으로 나눕니다. 각 작업에는 완료 조건이 있어야 합니다.
4. **구현**: tasks.md의 순서대로 진행하고, 완료한 작업은 체크합니다.

규칙:

- 새 기능은 `specs/_templates/`를 복사하여 `specs/NNN-<slug>/`로 시작합니다. 번호는 기존 최댓값에 1을 더합니다.
- 구현 중에 spec과 다르게 동작해야 할 이유가 생기면, 코드를 먼저 바꾸지 말고 spec을 수정한 뒤 사용자에게 확인을 받습니다.
- 문서 상태는 각 파일 front matter의 `status`(`draft` → `approved` → `done`)로 관리합니다. `approved`로 바꾸는 것은 사용자만 할 수 있습니다.

## 제약

- **비밀 정보 금지**: `.credentials.json`, `settings.local.json`, 토큰, 개인 경로를 `global/`에 넣지 않습니다.
- **추가 런타임 금지**: 설치 스크립트는 Windows에서는 Windows PowerShell 5.1만, macOS/Linux에서는 bash만으로 동작해야 합니다. node·python 설치를 전제하지 않습니다. (macOS 기본 bash는 3.2입니다.)
- **PowerShell 5.1 인코딩**: 비ASCII 문자가 들어간 `.ps1` 파일은 UTF-8 with BOM으로 저장해야 PowerShell 5.1이 올바르게 읽습니다.
- **비관리 항목 보호**: `~/.claude` 안에서 이 레포가 관리하지 않는 항목(`skills/synced`, `.credentials.json`, `projects/`, 사용자가 직접 추가한 스킬 등)은 수정하거나 삭제하지 않습니다.
- **실제 환경에서 테스트 금지**: 스크립트를 검증할 때는 실제 `~/.claude`가 아니라 임시 디렉터리를 대상으로 지정하여 실행합니다.

## 스킬 갱신

`global/skills/`의 스킬을 추가하거나 수정할 때는 스킬 디렉터리 단위로 다룹니다. `~/.claude/skills/synced/`는 claude.ai가 동기화하는 영역이므로 레포로 가져오지 않습니다.

## 외부 저작물

`global/`에 외부에서 가져온 파일을 추가하거나, 원본을 새 버전으로 갱신하거나, 가져온 파일을 수정할 때는 같은 변경 안에서 다음을 함께 처리합니다.

- 원본 LICENSE 전문을 `third_party/<출처>/LICENSE`에 둡니다. LICENSE 파일을 `global/` 안에 두지 않습니다. `global/` 안의 모든 항목은 `~/.claude`에 적용되기 때문입니다.
- `THIRD_PARTY_NOTICES.md`에 원본 URL, 가져온 커밋 SHA, 라이선스, 포함된 파일, 수정 여부를 기록합니다.
- 라이선스가 없거나 재배포를 허용하지 않는 저작물은 가져오지 않고, 사용자에게 먼저 알립니다.
