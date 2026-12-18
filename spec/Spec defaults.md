# Spec defaults

Applies to every spec handed over to Autoforge; each snapshot (`spec/`)
carries this file and Decision rules, so a build sees the versions
it was built with. A spec may override any of it
explicitly.

## Where things go

Decision rules say when to decide and what to report; here is where:

- **Result:** the report's `# Result`.
- **Required spec update** (deviation from a decided point): in the
  result *and* under the report's *Spec proposals*, marked as required.
- **Decisions on open points:** in the project README under
  *Entscheidungen*.
- **Optional spec update:** in the README under *Entscheidungen*,
  marked "could adopt", and in the result.

## Binding levels in Allium

In Allium, fixed points are listed by name in a `-- Fixed:` block in the
file header, beside Purpose and Yardstick (which are fixed anyway).
Allium doesn't accept custom annotations such as `@fixed`. `@guidance`
stays what the language defines, non-normative advice, so it counts as
open; anything decided goes into the rule itself (`ensures` where it can
be expressed, otherwise a comment in the rule body before `@guidance`).
Allium's own tools read it that way: `propagate` generates no tests from
`@guidance`, `weed` doesn't check it against the code.

## Defaults

- **Strict input.** Input that agents write is checked strictly: a fixed list of
  fields, anything unknown or out of place is an **error** with location and,
  where possible, a suggestion ("`acent`: did you mean `accent`?"), not a
  warning. Agents often skip warnings, never an abort; a loud rule can be
  relaxed later, a silent one hardly tightened. Exception: a published format
  that others write (a protocol, a file format, device reports) stays open for
  extension; unknown fields are ignored and kept unless the format says
  otherwise.
- **Invalid stays invalid.** Whatever must not occur is reported as
  broken and not processed further.
- **No half results.** On an error, write nothing rather than a partial
  output.
- **Offline first.** Output works without network unless the spec says
  otherwise.
- **How it's used decides the technique.** If the spec says how the
  result is used and delivered (command, library, Nix package), choose
  the technique after that, not before.
- **The spec sets the version.** The concept session writes the target
  version (SemVer) into the spec together with the change that justifies
  it; the builder sets exactly that version and never raises it itself.
  Work in progress and experiments keep the spec's version with the
  build's hash suffix, so a discarded experiment makes no version.
  Correction runs after the review build the same version again; it
  counts as released once the review accepts it. A spec without a
  version leaves the project's version unchanged. The
  version stands in the spec's main `.allium` file as a comment right
  below the language marker, `-- version: 0.4.0`: Allium has no field
  for it (checked 2026-11-01, `allium check` accepts the line).


