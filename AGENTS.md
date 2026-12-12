# Working on Kata

## Readability

- Follow Dart conventions and the surrounding package. Use descriptive names
  for domain concepts, including test fixtures.
- Keep each interaction easy to trace from the public method to the state
  change. Separate event delivery from the rules for choosing the next state.
- Use named parameters where positional arguments could be confused. Prefer
  explicit control flow over side effects inside conditions.
- Use braces and blank lines to separate logical steps. Extract a helper when
  a nested block has a clear responsibility of its own.
- Document public behavior and the reasons for surprising decisions. Keep
  comments close to the rule they explain.
- Give tests a specific behavior to describe. Separate setup, action and
  assertions when it helps a reader see what failed.

## Before opening or updating a pull request

1. Format the changed Dart files with `dart format`.
2. Read the formatted diff. Check names, indentation, nesting, comments and
   test clarity. Simplify anything that still takes multiple reads.
3. Run `git diff --check` and `bash tool/check.sh` from the repository root.
   The script checks formatting and analysis, runs all tests and builds the lab.

## Framework boundaries

- Keep the core pure Dart. Flutter, browser and Jaspr imports belong outside it.
- Bindings own focus, input, semantic mapping and lifecycle. Keep selection,
  filtering and commitment rules in Dart.
- Reuse behavior fixtures across bindings. Test platform-specific details
  such as IME composition and hydration in their respective hosts.
