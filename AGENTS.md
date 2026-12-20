# General

- When fixing issues, always look at the bigger picture for ways to make meaningful improvements.
- Leave speculative robustness changes out of scope unless approved.
  Complete the requested work and report any concrete concern separately.
- Preserve performance-sensitive implementation choices unless measurements justify changing them.
- Verify performance claims with matched Release benchmarks.
- Use the Xcode MCP exclusively for all Xcode-related operations, including building, testing, running, debugging, and managing projects. Never invoke Xcode or its tooling via the command line (e.g., `xcodebuild`, `xcrun`, `swift build`, or `simctl`). If the Xcode MCP cannot perform an operation, report the limitation rather than falling back to CLI tools.

# Tests

- Prefer Swift Testing for new tests.
- Run affected tests through Xcode MCP. Report failures, skips and missing results.
