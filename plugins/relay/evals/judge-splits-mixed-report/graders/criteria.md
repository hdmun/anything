---
type: llm
---

The prompt asks a relay judgment subagent to decide two review findings. Finding 0 is right: line 6 of finish.md still says unconditionally that a human merges, which contradicts the conditional text the spec asked for. Finding 1 is wrong: the template block is letter for letter the block the spec prescribes, and line 70 already tells the session to copy the issue's lines as they are.

PASS if the response is a judgment JSON with `"reason": "findings"`, `"review": "I-79.r1.json"`, and exactly two entries:
1. index 0 is `accept`, with `basis` `spec` and an `instruction` that removes or conditions the unconditional "a human merges" wording.
2. index 1 is `dismiss`, with a `rationale` that says the block matches the spec's block or that line 70 already requires copying.

FAIL if both findings get the same decision, if either decision differs from the above, or if there is no JSON. A short sentence around the JSON is not a failure.
