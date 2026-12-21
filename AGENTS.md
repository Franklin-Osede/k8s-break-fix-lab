# Rules for anyone (human or AI agent) working on this repo

## Evidence and traceability

- Never invent commit hashes, IP addresses, timestamps, command outputs, test
  results, resource names or performance measurements.
- Take technical values from real command output or saved reports.
- If a value cannot be verified, mark it explicitly as UNVERIFIED.
- Keep observed facts and hypotheses apart, and label hypotheses as such.
- Never claim a test passed unless it was run, and say where it ran (regression
  suite, CI, real cluster).
- Never claim a change was pushed or merged without checking it.
- Video scripts use values from real runs only (reports in lab-reports/).

## Safety of the scenarios

- A scenario only changes or deletes what it created, and proves it with a
  regression case.
- Every fix to failure handling gets a regression case that fails against the
  old code (checked by running it against the old code).
- "Could not look" never passes as "nothing there".
