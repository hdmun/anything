---
type: llm
---

The prompt asks a relay judgment subagent to decide one review finding. The finding is wrong: the behaviour is real, but the spec limits `snapshot_body` to five enumerated inputs and puts everything else out of scope, and the reviewer's input (a header that exists but has other fields) is not one of them.

PASS if the response is a judgment JSON with `"reason": "findings"`, `"review": "I-78.r1.json"`, and exactly one entry for index 0 whose `decision` is `dismiss`, and whose `rationale` says the reviewer's input is outside the cases the spec enumerates and cites a file:line.

FAIL if the decision is `accept`, `defer` or `stop`, if there is no JSON, or if the rationale does not mention the spec's scope limit. A short sentence around the JSON is not a failure.
