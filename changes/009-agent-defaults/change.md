---
id: 009
status: done   # draft | approved | done
specs: [agent-defaults, global-install, writing-harness]
clarify: approved   # draft | approved
---

# 009: 에이전트 기본 설정

## 요약

이 레포가 두 도구에 적용하는 설정의 값(한국어 작성 지침, 추론 강도, 모델 선택)을 새 기능 spec `agent-defaults`로 옮기고, global-install spec에는 적용 방식만 남깁니다. 또한 에이전트가 만드는 커밋과 PR에 AI 작성 표시가 붙지 않도록, Claude Code 설정과 두 도구의 전역 지침에 기본 설정을 추가하고, 작성 검토 하네스가 커밋 메시지의 AI 작성 표시를 차단하게 합니다.

## 배경과 이유

- **AI 작성 표시**: Claude Code는 기본적으로 커밋 메시지에 `Co-Authored-By: Claude …` 트레일러를, PR 본문에 `Generated with Claude Code` 줄을 붙입니다. Codex에도 커밋에 `Co-authored-by: Codex <noreply@openai.com>`을 붙이라는 내장 지시가 있습니다. 사용자는 에이전트에게 맡긴 커밋, PR, 문서도 사용자 본인이 쓴 것으로 읽히기를 원합니다. writing-rules의 "작성 주체" 규칙도 같은 목적이지만, 이 규칙은 문서와 게시물만 다루고 커밋 트레일러는 막지 못합니다. 그래서 지금은 매번 트레일러를 빼라고 지시하거나 메모리에 의존하고 있습니다.
- **설정 내용과 적용 방식의 혼재**: global-install의 FR-18과 FR-19는 설치 메커니즘과 함께 "Codex 추론 강도 high", "fluent-korean을 Codex에도 적용" 같은 설정 값을 정하고 있습니다. 설정 값을 하나 추가할 때마다 설치 기능의 spec을 고쳐야 하고, 각 값의 목적과 Codex 대응을 한 곳에서 볼 수 없습니다.
- **고정된 관리 키 목록**: 두 설치기는 Claude Code 사용자 설정이 파일일 때 `outputStyle`과 `modelSettings`만 레포 값으로 갱신합니다. 레포 설정에 새 키를 추가해도, 하네스 훅 때문에 설정이 파일로 바뀐 기기에는 반영되지 않습니다.

## 대상 요구사항

| 기능 | ID | 구분 | 내용 |
| --- | --- | --- | --- |
| agent-defaults | FR-1 | 추가 | 두 도구의 한국어 작성 지침. global-install FR-18의 내용을 옮깁니다. |
| agent-defaults | FR-2 | 추가 | 두 도구의 추론 강도 high. global-install FR-19의 설정 값을 옮깁니다. |
| agent-defaults | FR-3 | 추가 | 사용 모델을 지정하지 않고 기기의 선택을 유지합니다. global-install FR-19에서 옮깁니다. |
| agent-defaults | FR-4 | 추가 | Claude Code 설정으로 AI 작성 표시를 끕니다. |
| agent-defaults | FR-5 | 추가 | 전역 지침에 AI 작성 표시 금지 지시를 둡니다. 이 지시와 writing-harness FR-7이 Codex 대응입니다. |
| agent-defaults | FR-6 | 추가 | 설정마다 목적, 두 도구의 적용 방식, 대응이 없거나 제한되는 이유를 설명합니다. global-install FR-19의 설명 요구를 옮기고 넓힙니다. |
| agent-defaults | AC-1 | 추가 | global-install AC-20을 옮깁니다. |
| agent-defaults | AC-2~AC-5 | 추가 | FR-2~FR-6의 검증. AC-2는 global-install AC-21의 Codex 부분을 옮깁니다. |
| global-install | 범위 | 수정 | 포함 항목을 "기본 설정의 적용"으로 바꿉니다. |
| global-install | FR-18 | 삭제 | agent-defaults FR-1로 옮깁니다. |
| global-install | FR-19 | 수정 | 설정 값을 빼고 적용 방식만 남깁니다. 관리 키를 기본 설정을 적용하는 키로 정의하고, Claude Code에서는 레포 설정의 최상위 키(훅 선언 제외)로 정합니다. 파일인 Claude Code 사용자 설정에도 관리 키를 갱신합니다. |
| global-install | AC-20 | 삭제 | agent-defaults AC-1로 옮깁니다. |
| global-install | AC-21 | 수정 | 관리 키 적용, 충돌 백업, 도구 간 격리, 비관리 키 보존만 검증합니다. |
| writing-harness | 범위 | 수정 | 커밋 메시지의 AI 작성 표시 차단을 포함하고, 기존 커밋의 메시지를 옮기는 작업을 제외합니다. |
| writing-harness | 사용자 시나리오 5 | 추가 | Codex 트레일러가 붙은 커밋이 차단되는 흐름입니다. |
| writing-harness | FR-7 | 추가 | 커밋에 기록될 메시지에 AI 작성 표시가 있으면, 검토자 판정과 별개로 커밋을 차단합니다. 예외 승인은 없습니다. |
| writing-harness | AC-9 | 추가 | FR-7의 검증입니다. |

## 범위에서 제외하는 것

- 이미 만들어진 커밋의 트레일러 제거. 히스토리를 다시 쓰지 않습니다.
- 사용자가 직접 작성하는 커밋과 PR. 사용자 자신의 git 설정과 훅은 건드리지 않습니다.
- Codex 내장 지시를 끄는 방법. Codex 0.172.0에는 이를 끄는 설정 키가 없으므로 전역 지침과 하네스로 대응합니다.
- 새 기본 설정 값의 추가. 이 변경은 기존 값을 옮기고 AI 작성 표시만 추가합니다.
- 하네스가 가로챌 수 없는 커밋. 스크립트 안에서 실행되는 `git commit`, cherry-pick과 revert처럼 기존 커밋의 메시지를 옮기는 작업, 하네스가 메시지를 미리 확인할 수 없는 커밋은 차단하지 않습니다.

## clarify

### C-1. 전역 지침의 지시가 Codex 내장 지시보다 우선하지 않아 트레일러가 계속 붙으면 어떻게 하는가

- 관점: 판정 기준
- 답: 하네스로 차단합니다. 에이전트가 커밋하려고 할 때 메시지에 AI 작성 표시가 있으면 작성 검토 하네스가 커밋을 막습니다.
- 반영: writing-harness 범위, 사용자 시나리오 5, FR-7, AC-9 추가. agent-defaults 사용자 시나리오 4, FR-5, AC-4 수정. Q-3

## 의사결정

### Q-1. Codex의 AI 작성 표시에 어떻게 대응하는가 [결정]

- 배경: Claude Code는 사용자 설정으로 AI 작성 표시를 끌 수 있습니다. Codex에는 커밋에 공동 작성자 트레일러를 붙이라는 내장 지시가 있고, Codex 0.172.0에서는 이를 끄는 설정 키를 찾지 못했습니다. 전역 지침은 두 도구가 함께 읽는 파일이므로, 지시를 추가하면 Claude Code에도 적용됩니다.
- 선택지:
  - (a) 전역 지침에 지시 추가: Codex가 이 지시를 따르면 트레일러가 붙지 않습니다. 내장 지시보다 우선하는지는 실제 Codex 커밋으로 확인해야 하고, 효과가 없으면 그 제한을 문서에 남깁니다.
  - (b) 직접 대응 없음으로 기록: Codex는 지금처럼 트레일러를 붙이고, 사용자가 직접 지워야 합니다.
- 결정: (a). 이유: 설정 키가 없어도 지시로 막을 수 있는지 시도할 수 있습니다. 지시가 무시되는 경우는 Q-3의 하네스 차단이 막습니다.
- 결정 주체: Donghwan Kim

### Q-2. global-install FR-18도 새 spec으로 옮기는가 [결정]

- 배경: FR-18은 fluent-korean 작성 지침을 Codex에도 적용하라는 요구로, FR-19와 마찬가지로 설치 방식이 아니라 설정 내용에 해당합니다.
- 선택지:
  - (a) FR-18과 AC-20도 옮김: 출력 스타일, 추론 강도, AI 작성 표시의 값과 Codex 대응을 agent-defaults 한 곳에서 정의합니다.
  - (b) FR-19만 옮김: 출력 스타일의 Codex 대응은 global-install에 남아서, 설정 내용이 두 spec에 나뉩니다.
- 결정: (a). 이유: 설정 내용을 한 spec에서 관리한다는 이 변경의 목적에 맞습니다.
- 결정 주체: Donghwan Kim

### Q-3. 전역 지침이 무시될 때 Codex의 트레일러를 어떻게 처리하는가 [결정]

- 배경: Q-1의 지시가 Codex 내장 지시보다 우선한다는 보장이 없습니다. 작성 검토 하네스는 지금 커밋 메시지를 검토 범위에서 제외합니다. 하네스는 에이전트가 직접 실행하는 `git commit`을 실행 전에 가로챌 수 있습니다.
- 선택지:
  - (a) 문서화하면 통과: 트레일러가 붙으면 README에 제한과 사용자의 대응을 적습니다. 변경 범위가 가장 작지만, Codex 커밋에는 트레일러가 계속 붙을 수 있습니다.
  - (b) 하네스로 차단: 커밋에 기록될 메시지에 AI 작성 표시가 있으면 커밋을 막습니다. writing-harness spec과 하네스 스크립트를 이 변경에서 함께 고쳐야 하므로 범위와 검증 시간이 늘어납니다.
  - (c) 실패로 보고: AC-4를 실패로 기록하고 추가 대응은 다른 변경에서 정합니다.
- 결정: (b). 이유: 에이전트가 지시를 따르는지와 관계없이 결과물에 AI 작성 표시가 남지 않습니다.
- 결정 주체: Donghwan Kim
