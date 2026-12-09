---
name: rename-session
description: Analyze session conversation history and rename the current session in Codex, or recommend title candidates in Antigravity, formatted as "(YYYY.MM.DD) 핵심 주제". Use when the user asks to recommend, name, or rename the chat/session (e.g. "세션 제목 추천해줘", "방 제목 지어줘", "rename session", "suggest session title").
---

# Rename Session

Analyze the current session's conversation history. In Codex, choose and apply one title directly; only in Antigravity, recommend 3–4 title candidates. Format titles strictly as `(YYYY.MM.DD) 핵심 주제`.

## Format Rule

- **Strict Prefix**: `(YYYY.MM.DD) ` (Opening parenthesis, current date formatted as 4-digit year, 2-digit month, 2-digit day, closing parenthesis, space).
- **Core Subject**: 3–7 words summarizing the main achievement or task.

## Workflow

1. **Extract Session Core**:
   - Primary goal or user request.
   - Key technologies, files, or tools touched.
   - Outcome achieved (e.g. feature implemented, bug resolved, skill created).

2. **Apply in Codex**:
   - Choose one title using the format above, with subject text under 30 characters and no vague terms like "코드 수정" or "작업 진행". Do not present candidates or ask the user to choose.
   - Check the available tools for `mcp__codex_tui__set_thread_title`. Call it with `{"title":"(YYYY.MM.DD) 핵심 주제"}`, replacing the placeholder with the chosen title. Omit `threadId` to target the calling session.
   - Report the applied title only after the tool confirms success. If the tool is unavailable, fails, or gives an ambiguous result, state that the rename was not confirmed and report the reason. Do not claim success, edit session storage directly, or use Claude's `rename.py`.

3. **Generate Candidates in Antigravity Only**:
   - **핵심 요약형**: `(YYYY.MM.DD) 핵심 작업 요약` (예: `(2026.10.17) rename-session 스킬 구현`)
   - **태그형**: `(YYYY.MM.DD) [태그] 작업 내용` (예: `(2026.10.17) [Skill] 세션 제목 추천 스킬 추가`)
   - **액션 중심형**: `(YYYY.MM.DD) 동사 기반 완료 내용` (예: `(2026.10.17) 세션 날짜 및 주제 자동 명명 기능 구축`)
   - **영문/기술 중심형**: `(YYYY.MM.DD) 기술 및 모듈명` (예: `(2026.10.17) Antigravity rename-session Skill`)

4. **Antigravity Output Constraints**:
   - Limit to at most 4 candidates.
   - Subject text must be under 30 characters.
   - Do not use vague terms like "코드 수정", "작업 진행".
   - Mark one recommended choice with `(추천)`.
