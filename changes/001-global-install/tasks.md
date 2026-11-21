---
id: 001
plan: ./plan.md
status: done   # draft | approved | done
---

# 001: 전역 설정 설치 - 작업 목록

작업은 `feat/001-global-install` 브랜치에서 진행하고, 작업 하나를 마칠 때마다 커밋합니다. 모든 검증은 임시 레포와 임시 대상 디렉터리에서 합니다. 실제 `~/.claude`는 T-5의 dry-run에서만 읽습니다.

가장 위험한 부분부터 배치했습니다. Windows의 링크 생성과 교체(T-1, T-2)가 데이터 손실과 직결되므로 먼저 진행합니다. macOS/Linux용 스크립트(T-4)는 Windows용에서 확정한 동작을 옮기는 작업이라 뒤에 둡니다.

- [x] T-1 (D-1, D-2, D-3, D-4, D-8, D-9): `install.ps1`의 기본 경로를 구현합니다. 빈 대상에 적용하는 경우와, 다시 실행하는 경우를 다룹니다.
  - 대상 파일: `install.ps1`, `tests/install/run.ps1`
  - 내용:
    - 인자 처리(`-Target`, `-DryRun`은 인자만 받음), 기본 대상 결정, 관리 항목 목록 작성, 제외 파일 경고
    - 링크 가능 여부 사전 판정, `CreateSymbolicLink`(0x2) → junction → 복사 대체, 항목별 결과 출력, 요약, 종료 코드
    - 상태 판정 가운데 "없음"과 "변경 없음"의 두 경우
    - 장애 주입 `nosymlink`
    - 검증 스크립트의 골격: 임시 레포(설치 스크립트 사본과 테스트용 `global/`)와 임시 대상을 만드는 도우미, 판정 도우미
  - 완료 조건: 아래 AC의 시나리오가 `tests/install/run.ps1`에서 통과합니다.
  - 검증 방법: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/install/run.ps1`을 실행합니다. 확인할 AC는 global-install AC-1(Windows), AC-2, AC-3, AC-5, AC-9, AC-10, AC-11입니다.
  - 선행 작업: 없음

- [x] T-2 (D-4, D-5, D-9): `install.ps1`에 백업, 교체, 실패 시 복원을 구현합니다.
  - 대상 파일: `install.ps1`, `tests/install/run.ps1`
  - 내용:
    - 상태 판정 가운데 "교체"
    - 백업 디렉터리 생성(필요할 때만), 원본 이동, 생성, 실패 시 되돌리기
    - 링크와 junction을 안전하게 옮기고 지우기(`Remove-Item -Recurse` 금지)
    - 장애 주입 `failcreate:<상대 경로>`
  - 완료 조건: 아래 AC의 시나리오가 통과하고, T-1의 시나리오도 계속 통과합니다.
  - 검증 방법: `tests/install/run.ps1`을 실행합니다. 확인할 AC는 global-install AC-4, AC-6, AC-12, AC-13, AC-14입니다. 그리고 junction 교체 시나리오에서 레포 원본 디렉터리의 파일 목록이 실행 전후로 같은지 따로 확인합니다.
  - 선행 작업: T-1

- [x] T-3 (D-6, D-7): `install.ps1`에 고아 링크 정리와 dry-run을 구현합니다.
  - 대상 파일: `install.ps1`, `tests/install/run.ps1`
  - 내용:
    - 관리 디렉터리와 대상 최상위에서 레포의 `global/` 아래를 가리키지만 원본이 없는 링크만 지우기
    - `-DryRun`일 때 대상 디렉터리를 만들지도 바꾸지도 않고 수행할 동작만 출력하기
  - 완료 조건: 아래 AC의 시나리오가 통과하고, T-1과 T-2의 시나리오도 계속 통과합니다.
  - 검증 방법: `tests/install/run.ps1`을 실행합니다. 확인할 AC는 global-install AC-7과 AC-8입니다. AC-7 시나리오에서는 레포에 남아 있는 다른 스킬 원본이 실행 전후로 같은지도 확인합니다.
  - 선행 작업: T-2

- [x] T-4 (D-1~D-9): `install.sh`를 구현합니다. 동작은 `install.ps1`과 같고, macOS/Linux의 수단을 씁니다.
  - 대상 파일: `install.sh`, `tests/install/run.sh`
  - 내용:
    - T-1~T-3과 같은 동작을 bash 3.2 문법과 POSIX/GNU 공통 옵션으로 구현합니다.
    - junction 단계가 없다는 점이 다릅니다.
    - `tests/install/run.sh`에는 `run.ps1`과 같은 시나리오를 둡니다. 단, AC-10(Windows 전용)은 빼고, `nosymlink`일 때 복사로 대체되는지 확인하는 시나리오로 바꿉니다.
  - 완료 조건: `tests/install/run.sh`가 두 환경에서 모두 통과합니다.
  - 검증 방법:
    - WSL Ubuntu에서 `bash tests/install/run.sh`를 실행합니다.
    - Docker `bash:3.2` 이미지에서 레포를 마운트하여 `bash tests/install/run.sh`를 실행합니다.
    - 확인할 AC는 global-install AC-1(Linux, bash 3.2), AC-2~AC-9, AC-11~AC-14입니다. AC-11은 WSL에서만 확인합니다.
    - macOS에서는 실행하지 못하므로 AC-1의 macOS 부분은 미확인으로 기록합니다.
  - 선행 작업: T-3

- [x] T-5 (D-10): 문서를 갱신하고, 실제 환경에서 dry-run을 확인합니다.
  - 대상 파일: `README.md`, `CLAUDE.md`
  - 내용:
    - README "설치" 절: 두 플랫폼의 실행 명령, 옵션, 백업 위치, 개발자 모드 안내, 복사본은 고아 정리가 되지 않는다는 한계, 링크가 끊어졌을 때의 동작
    - CLAUDE.md: 스크립트 검증은 `-Target`/`--target`으로 임시 디렉터리를 지정해서 한다는 규칙, PowerShell 5.1의 `New-Item -ItemType SymbolicLink` 제약
  - 완료 조건: 문서에 위 내용이 있고, 이 PC의 실제 `~/.claude`에 대한 dry-run 출력이 예상과 맞습니다.
  - 검증 방법:
    - README와 CLAUDE.md에 위 항목이 모두 있는지 확인합니다.
    - `powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 -DryRun`을 실행합니다. 전후로 `~/.claude`의 파일 목록과 수정 시각이 같은지 확인하고, 출력된 항목별 동작을 사용자에게 보여 줍니다.
  - 선행 작업: T-4

## 검수 결과

<!-- 모든 작업이 끝난 뒤, global-install의 AC마다 결과를 기록합니다. 근거에는 실행한 명령어와 결과 요약을 씁니다. -->

| AC | 결과 | 근거 |
| --- | --- | --- |
| global-install AC-1 | 부분 통과 (macOS 미확인) | 관리자 권한 없이 실행 성공: Windows PowerShell 5.1(이 PC), Linux bash 5.2(WSL Ubuntu), bash 3.2.57 + BusyBox(Docker `bash:3.2`). macOS에서는 실행하지 못했습니다. |
| global-install AC-2 | 통과 | `run.ps1` "AC-1+AC-2", `run.sh` "AC-2": 빈 대상의 모든 항목이 레포 원본을 가리키는 심볼릭 링크 |
| global-install AC-3 | 통과 | `run.ps1`·`run.sh` "AC-3": 레포 수정 내용이 링크를 통해 보임 |
| global-install AC-4 | 통과 | `run.ps1`·`run.sh` "AC-4": 백업 파일의 해시/cksum이 원래 `settings.json`과 같고, 출력에 백업 위치 |
| global-install AC-5 | 통과 | `run.ps1`·`run.sh` "AC-5": 두 번째 실행은 모두 `unchanged`, 백업 디렉터리 없음 |
| global-install AC-6 | 통과 | `run.ps1`·`run.sh` "AC-6": `skills/synced`, `projects`, 직접 만든 스킬의 해시가 전후 동일 |
| global-install AC-7 | 통과 | `run.ps1` "AC-7"(심볼릭 링크, junction 두 시나리오), `run.sh` "AC-7": 고아 링크만 제거되고, 남은 원본과 외부 링크·대상은 그대로 |
| global-install AC-8 | 통과 | `run.ps1`·`run.sh` "AC-8": 대상이 없으면 만들지 않고, 대상이 있으면 파일 목록·수정 시각·해시가 전후 동일. 실제 `~/.claude` dry-run도 전후 동일 |
| global-install AC-9 | 통과 | `run.ps1`·`run.sh` "AC-9": 레포 경로 `repo 한글 test`에서 AC-2 성립 |
| global-install AC-10 | 통과 | `run.ps1` "AC-10"(`nosymlink`): 스킬은 junction, 파일은 복사본, 출력에 개발자 모드 안내. 심볼릭 링크가 가능해진 뒤 재실행하면 복사본이 심볼릭 링크로 바뀜. 실제 개발자 모드를 끈 환경이 아니라 장애 주입으로 검증했습니다. |
| global-install AC-11 | 통과 | `run.ps1`(Windows), `run.sh`(WSL) "AC-11": `-Target` 지정 실행 전후로 실제 설정 디렉터리의 관리 경로가 동일 |
| global-install AC-12 | 통과 | `run.ps1`·`run.sh` "AC-12": `skills`가 파일이면 스킬 항목이 `failed`, 나머지는 처리, 종료 코드 1, 요약과 백업 위치 출력 |
| global-install AC-13 | 통과 | `run.ps1`·`run.sh` "AC-13"(`failcreate:settings.json`): 원본이 원래 자리에 원래 내용으로 복원. 복원 코드를 제거한 변이에서 두 테스트 모두 실패함을 확인 |
| global-install AC-14 | 통과 | `run.ps1`·`run.sh` "AC-14": `.credentials.json`의 내용·수정 시각 불변, 백업·출력에 없음, 페이로드에 섞인 인증 파일은 적용되지 않음 |
