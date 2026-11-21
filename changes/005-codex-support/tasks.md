---
id: 005
plan: ./plan.md
status: done
analyze: passed
---

# 005 Claude Code와 Codex 전역 설정 지원 작업 목록

모든 구현은 005 worktree에서 진행합니다. 설치 테스트는 임시 경로를 사용합니다.

- [x] T-1 (D-1) 설치 대상 선택과 경로 해석
  - 대상 파일 — `install.ps1`, `install.sh`, `tests/install/run.ps1`, `tests/install/run.sh`.
  - 완료 조건 — 대화형 메뉴와 명시 옵션이 같은 도구 선택 로직을 사용합니다. PowerShell과 bash에서 도구별 설정·스킬 경로를 결정합니다. 취소·EOF·비대화형 누락·잘못된 옵션은 대상에 쓰기 전에 처리됩니다.
  - 검증 방법 — 두 설치 테스트에서 대화형 선택 양쪽, 재입력·취소·EOF, dry-run, 명시 옵션, 리디렉션에서 옵션 누락, 경로 우선순위와 공백·한글 경로를 확인합니다. 기존 Claude 테스트 호출에는 도구를 명시합니다. global-install AC-1, AC-9, AC-11, AC-15.
  - 선행 작업 — 없음.

- [x] T-2 (D-3) Codex TOML의 관리 키 갱신
  - 대상 파일 — `install.ps1`, `install.sh`, `tests/install/run.ps1`, `tests/install/run.sh`.
  - 완료 조건 — 기존 `config.toml`의 최상위 추론 강도만 high로 갱신합니다. 모델을 지정한 설정과 지정하지 않은 설정을 유지합니다. 입력 구조를 판별할 수 없거나 대상이 바뀌면 원본을 보존하고 오류를 반환합니다.
  - 검증 방법 — 기존 관리 키, 키 없음, 인용된 키, 다중행 문자열·배열, 테이블, 중복과 잘못된 구조, 링크된 대상, 기존 줄바꿈, 교체 실패를 양쪽 설치 테스트에 넣습니다. 백업 바이트와 비관리 키·인증 파일을 대조하고 재실행 및 dry-run 상태를 확인합니다. 실제 세션 확인은 T-6에 포함합니다. global-install AC-5, AC-8, AC-12, AC-13, AC-14, AC-18, AC-21.
  - 선행 작업 — T-1.

- [x] T-3 (D-1, D-2, D-6) 공통 페이로드 매핑과 agent-settings 이름 적용
  - 대상 파일 — `install.ps1`, `install.sh`, `global/AGENTS.md`, `global/output-styles/fluent-korean.md`의 지침 원본 참조, `THIRD_PARTY_NOTICES.md`, `README.md`, `tests/install/run.ps1`, `tests/install/run.sh`.
  - 완료 조건 — 두 도구가 공용 원본에서 스킬과 전역 지침을 설치합니다. Claude의 기존 출력 스타일은 계속 로드되며 Codex 전역 지침에서 같은 작성 기준을 사용할 수 있습니다. 공통 표시명·임시 경로·테스트 변수와 새 백업은 agent-settings 이름을 사용합니다.
  - 검증 방법 — 설치 결과의 링크와 복사 내용, 전역 지침 이름, 스킬별 적용 및 고아 링크 정리, 외부 링크와 다른 대상의 격리, 기존 파일 백업·복원, 새 백업명과 이전 백업 해시, 테스트 변수 우선순위를 확인합니다. global-install AC-2~AC-8, AC-10, AC-12~AC-14, AC-16~AC-18, AC-20, AC-22, AC-23.
  - 선행 작업 — T-1, T-2.

- [x] T-4 (D-4) 공용 스킬 36개의 호환성 점검과 보완
  - 대상 파일 — `global/skills/*/SKILL.md`와 점검에서 도구 의존성이 확인된 보조 파일, `tests/sdd/`의 관련 시나리오 자료.
  - 완료 조건 — 36개 전체에 대해 스킬과 보조 동작의 대응을 확인합니다. 변경이 필요한 곳은 도구별 호출·질문·서브에이전트·훅 절차를 보완합니다. SDD에서 여섯 단계와 승인·분석 조건을 유지합니다.
  - 검증 방법 — 원본 목록과 양쪽 설치 결과를 대조합니다. 도구 특화 의존성을 목록으로 확인하고, 실제 로딩과 대표 SDD 전환 시나리오는 T-6에서 검증합니다. global-install AC-16, AC-19.
  - 선행 작업 — T-3.

- [x] T-5 (D-5, D-6) 프로젝트 지침 통합과 설치 안내 갱신
  - 대상 파일 — 루트 `AGENTS.md`, 루트 `CLAUDE.md`, `README.md`, 관련 `global/skills/sdd*/SKILL.md`, 테스트 예제의 프로젝트 지침.
  - 완료 조건 — 프로젝트 지침을 루트 `AGENTS.md`로 통합합니다. 기존 SDD, worktree, squash, main push 규칙을 유지하고, 문서는 새 이름과 설치 옵션·경로·백업 규칙을 설명합니다. main 체크아웃의 미추적 파일은 반영 시 별도로 대조하고 개인 내용은 보존합니다.
  - 검증 방법 — 이전 지침의 핵심 규칙과 새 문서를 대조하고 두 도구의 프로젝트 지침 로딩을 확인합니다. 임시 대상에는 전역 지침만 설치되는지 대조합니다. global-install AC-20, AC-22, AC-23.
  - 선행 작업 — T-3, T-4.

- [x] T-6 (D-1, D-2, D-3, D-4, D-5, D-6) 교차 플랫폼 회귀와 두 클라이언트 검수
  - 대상 파일 — `tests/install/run.ps1`, `tests/install/run.sh`, `tests/sdd/`, 이 문서의 검수 결과.
  - 완료 조건 — 임시 디렉터리에서 기존 Claude 설치와 새 Codex 설치를 검증하고, 각 AC에 결과와 실행 근거를 기록합니다. 실행할 수 없는 OS나 클라이언트는 구체적으로 표시합니다.
  - 검증 방법 — Windows PowerShell 5.1에서 `powershell -NoProfile -ExecutionPolicy Bypass -File tests/install/run.ps1`, WSL과 읽기 전용 레포 마운트를 사용한 bash 3.2 컨테이너에서 `bash tests/install/run.sh`를 실행합니다. macOS 실행 환경이 있으면 같은 스크립트로 확인합니다. 격리한 프로필에서 두 클라이언트의 스킬 발견, 프로젝트·전역 지침, fluent-korean 사례, 모델 보존과 추론 설정, SDD 단계 전환을 확인합니다. global-install AC-1~AC-23.
  - 선행 작업 — T-1, T-2, T-3, T-4, T-5.

## analyze 결과

| 점검 | 결과 | 내용 |
| --- | --- | --- |
| 추적 | 통과 | D-1~D-6은 작업에 연결됩니다. AC-1~AC-23이 검증 대상입니다. |
| 모순 | 통과 | AC-2가 도구별 대상 경로를 사용하고 AC-22가 전역 지침 매핑을 확인합니다. |
| 요구사항 충돌 | 통과 | FR-19의 키 갱신을 파일 링크·교체의 예외로 명시했습니다. FR-5의 백업을 적용합니다. |
| 용어 | 통과 | Codex 설정 홈과 사용자 스킬 위치를 구분했습니다. |
| 남은 결정 | 통과 | 선택, 설정 병합 우선순위, 지침 매핑과 공통 이름을 합의했습니다. |
| 범위 | 통과 | 004 자동화와 새 설정의 도입을 제외합니다. |

## 검수 결과

| AC | 결과 | 근거 |
| --- | --- | --- |
| global-install AC-1 | 부분 확인 | Windows PowerShell 5.1, WSL Ubuntu, Linux bash 3.2 컨테이너에서 통과했습니다. macOS 실행 환경은 없었습니다. |
| global-install AC-2~AC-8 | 통과 | 세 환경의 설치 회귀에서 링크, 원본 갱신, 백업, 멱등성, 비관리 항목, 고아 링크, dry-run을 확인했습니다. |
| global-install AC-9~AC-14 | 통과 | 테스트가 해당하는 플랫폼에서 공백·한글 경로, 링크 대체, 명시 경로, 실패 처리, 복원 및 인증 파일 보존을 확인했습니다. |
| global-install AC-15 | 통과 | Windows와 WSL 의사 터미널에서 양쪽 메뉴 선택, 재입력과 취소를 확인했습니다. 자동 테스트에서 명시 옵션 및 리디렉션 조건을 확인했습니다. |
| global-install AC-16 | 부분 확인 | 두 임시 프로필의 공통 항목과 각 도구의 전용 파일을 확인했습니다. Codex 앱 서버가 임시 프로젝트 스킬을 발견했습니다. Claude 실제 대화에서의 로딩은 남아 있습니다. |
| global-install AC-17~AC-18 | 통과 | 두 대상의 설정 분리, 별도 사용자 스킬 루트, 회귀 테스트의 고아 링크 정리, 두 도구의 dry-run과 백업·재실행을 확인했습니다. |
| global-install AC-19 | 통과 | 전체 페이로드 설치에서 도구당 스킬 36개를 확인했습니다. Codex 앱 서버가 임시 프로젝트의 36개를 발견했습니다. SDD 승인·분석 단계 전환은 임시 fixture 12건으로 재현했습니다. |
| global-install AC-20 | 부분 확인 | 전역 지침의 내용과 실제 설치 파일명은 확인했습니다. 두 클라이언트의 로그인된 응답에서 한국어·인용·코드 예외를 검증하는 일은 남았습니다. |
| global-install AC-21 | 통과 | 모델 보존, 키 한 곳 갱신, CRLF와 다중행 TOML, 백업 바이트와 인증 파일 불변, 중복 키 및 실패 보존을 확인했습니다. Codex 앱 서버의 config/read에서 추론 강도 high를 확인했습니다. |
| global-install AC-22 | 부분 확인 | 두 도구의 링크와 복사 대체, 전역 지침과 루트 지침의 격리를 확인했습니다. 로그인된 세션의 지침 로딩 검증은 남았습니다. |
| global-install AC-23 | 통과 | 공통 표시명과 새 백업명을 적용하고 이전 이름의 백업 내용을 보존하는지 대조했습니다. |

### 실행 근거

- PowerShell 5.1의 tests/install/run.ps1에서 18개 통과.
- WSL Ubuntu와 Linux bash 3.2 컨테이너에서 tests/install/run.sh 각각 16개 통과.
- Windows ConPTY와 WSL 의사 터미널에서 메뉴 양쪽 및 취소 시 임시 대상이 생성되지 않음을 확인.
- Windows의 Codex CLI 0.171.0-alpha.13 앱 서버에 임시 프로필로 연결하여 skills/list 36개, config/read의 model_reasoning_effort high를 확인. 스킬 검색은 임시 프로젝트 범위입니다.
- 실제 로그인 세션의 한국어 응답과 최종 지침 로딩, macOS는 미확인 상태입니다.

### SDD 승인과 analyze 재현

서브에이전트가 두 도구의 호출 방식 차이를 가정하고 임시 Git fixture 12개에서 사용자 응답을 재현했습니다. clarify 승인 전 plan 작성 차단, 사용자 승인 직후 plan 전환, analyze 누락·요구사항 충돌로 구현 차단, 통과 후 구현 단계로 전환하는 동작을 파일 상태와 커밋으로 확인했습니다. 실제 두 클라이언트의 도구 호출을 비교한 결과는 아닙니다.

기본 백업 fixture의 스크립트가 사용하는 backup/과 기존 FR-2의 backups/ 불일치는 보관 개수 변경과 무관한 기존 결함으로 기록했습니다.

사용자 완료 승인에 따라 005를 종료합니다. macOS와 로그인 세션에서 확인하지 못한 AC는 위 표에 부분 확인으로 보존합니다.
