## UPDATE

Pull all the latest code for DiGi repositories

## FITERING

is:issue state:open assignee:@me (org:DiGi-Organization OR org:DigiProject-Organization) -label:"status: parked" sort:updated-desc

## START

Investigate issue XXX and create implementation plan. Make sure plan is aligned with guidelines "GitHub\DiGi\DiGi.Maintenance\documentation\AI Guidelines\README.md"

Investigate issue XXX. Create implementation plan if still valid. Make sure plan is aligned with guidelines "GitHub\DiGi\DiGi.Maintenance\documentation\AI Guidelines\README.md"

Investigate issue XXX. Write a thorough, step-by-step implementation plan formatted as a Markdown comment to be posted directly on the GitHub issue.

Review the implementation plan proposed in issue XXX to ensure it strictly aligns with the project guidelines in "GitHub\DiGi\DiGi.Maintenance\documentation\AI Guidelines\README.md". Prepare for implementation

## ADDITIONAL TOOLS

Use model server "GitHub\DiGi\DiGi.Maintenance\documentation\AI Guidelines\Maintenance - Local Model Server.md" and agentic approach where feasible

## CHECK

Double check for potential issues and bugs

## FINISH

Commit and push the changes. Add final comments and implementation summary then close the issue if applicable.

Commit and push the changes. Add final comments and implementation summary then close the issue if applicable. Review rest of the related GitHub issues.

## Execution Strategy (Agentic + Local Model Offloading)

Use an agentic, iterative workflow and **offload smaller, repetitive, or high-volume parsing, extraction, and formatting tasks** to the local **LM Studio Model Server**:
- **Endpoint and model:** `LMS_BASE` / `LMS_MODEL` from `DiGi.Maintenance/user files/LocalModelServer.conf` (default `http://localhost:1234`, `qwen/qwen4-35b-a3b`). Run `LocalModelServer.ps1 preflight` first and send work with `LocalModelServer.ps1 chat` (bounded output); rules in `Maintenance - Local Model Server.md`.
- **Use `qwen/qwen4-35b-a3b` for:**
  - Inspecting, chunking, and parsing large or raw input files, logs, configs, or datasets into structured intermediate records.
  - Filtering, deduplicating, grouping, and normalizing lists or items before synthesis.
  - Drafting initial boilerplate, formatting tables, or condensing long texts/fetched sources into clean working notes prior to final review and consolidation.
- **Keep with Claude Sonnet 5.6 for:**
  - High-level architectural and design decisions, verifying domain accuracy and edge cases, resolving ambiguities in source data, and ensuring overall quality and consistency across final outputs.
  - *(Note: If the LM Studio endpoint is unreachable or times out during execution, report it clearly and fall back gracefully rather than stalling.)*