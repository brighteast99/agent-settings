---
id: 016
plan: ./plan.md
status: done   # draft | approved | done
analyze: passed   # pending | passed
---

# 016: 실행된 호출에만 승인 사용 기록 - 작업 목록

- [x] T-1 (D-1, D-2): 승인 사용을 대기 기록으로 남기고, 실행 뒤 이벤트에서 확정하거나 버립니다.
  - 대상 파일: `global/harness/scripts/agent-harness.sh`(`decide_approval`, `on_user_prompt`, 새 함수 `call_id`·`record_pending_use`·`on_post_tool_use`, 훅 입력 필드에 `tool_use_id` 추가, 이벤트 분기)
  - 완료 조건: 통과시킨 호출의 사용 기록이 `$session/pending/<호출 ID>`에 남고, PostToolUse에서 `grants.jsonl`로 옮겨지며, PostToolUseFailure에서는 `single=1`이면 버려지고 아니면 옮겨집니다. `post-seen` 표시가 없는 세션에서는 대기 기록도 사용으로 셉니다. 다음 사용자 메시지에서 `pending`이 지워집니다.
  - 검증 방법: T-3의 사례.
  - 선행 작업: 없음
- [x] T-2 (D-3): 훅 선언과 설치기의 이벤트 목록에 실행 뒤 이벤트를 추가합니다.
  - 대상 파일: `global/harness/claude.*.json`, `global/harness/codex.*.json`, `global/harness/lib/merge.awk`, `global/harness/lib/merge.ps1`, `agent-harness.sh`의 `status_tool`, `README.md`
  - 완료 조건: Claude Code 선언에 PostToolUse와 PostToolUseFailure가, Codex 선언에 PostToolUse가 PreToolUse와 같은 matcher로 있고, 설치기가 PostToolUseFailure를 지원 이벤트로 받습니다.
  - 검증 방법: `bash tests/install/run.sh`와 `bash tests/install/harness.sh`가 통과합니다. Windows의 `tests/install/run.ps1`은 이 환경에서 실행하지 못했습니다.
  - 선행 작업: 없음
- [x] T-3 (D-1, D-2): 시험을 추가하고 전체 시험을 실행합니다.
  - 대상 파일: `tests/harness/run.sh`
  - 완료 조건: 시험 도우미가 통과된 PreToolUse 뒤에 `POST_EVENT`(기본 PostToolUse, `none`이면 보내지 않음)를 보내고, AC-37의 사례와 `post-seen` 표시가 없는 세션의 사례가 통과합니다.
  - 검증 방법: `bash tests/harness/run.sh` 전체 통과(approval-harness AC-37).
  - 선행 작업: T-1

## analyze 결과

| 점검 | 결과 | 내용 |
| --- | --- | --- |
| 추적 | 통과 | FR-7의 "실행의 기준"은 D-1·D-2와 T-1, 훅 등록은 D-3과 T-2, AC-37은 T-3으로 이어집니다. |
| 모순 | 통과 | spec, README, plan이 "단일 push·GitHub 쓰기의 실패만 승인을 남기고 Codex는 실패를 구분하지 않는다"로 같게 정합니다. |
| 요구사항 충돌 | 통과 | FR-15의 "판정의 유지"와 AC-31의 "같은 push를 한 번 더 시도하면 보류"는 실행된 호출에 대해 그대로 성립합니다. |
| 남은 결정 | 통과 | Q-1은 결정 상태입니다. |

## 검수 결과

| AC | 결과 | 근거 |
| --- | --- | --- |
| approval-harness AC-37 | 통과 | 대체 검토자: `bash tests/harness/run.sh`의 사례(실행되지 않은 호출과 실패한 단일 PR 생성의 재실행, 성공 뒤와 실패한 묶은 호출의 재시도 보류, 다음 메시지에서 대기 기록 삭제, `post-seen` 없는 세션의 보류)가 통과했습니다. 실제 검토자와 실제 Claude Code 세션의 PostToolUseFailure 동작은 확인하지 못했습니다. |
| 기존 AC | 통과 | `bash tests/harness/run.sh`, `bash tests/install/run.sh` 전체 통과. 클라우드 체크아웃에서는 `tests/harness/*.sh`에 실행 권한을 준 뒤 실행했습니다. |
