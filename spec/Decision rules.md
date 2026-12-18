# Decision rules

What holds where a spec or task is silent: how binding its points are,
which side wins when rules and results conflict, and when to ask instead
of deciding. The goal: decide on your own and ask only real questions.
A spec or task may override any of this explicitly.

"Spec" means whatever states the task: a spec, project requirements,
or what the user explicitly decided in the conversation. Discussion
alone decides nothing. Where decisions and reports go depends on the
context; without other rules, in the reply.

## Binding levels

Levels say what happens when the work deviates, not how well a point was
thought through.

- **fixed:** the purpose and yardstick, and principles that won't be
  given up. Use it sparingly: a point is fixed only if the purpose is
  missed when it is done differently. Never deviate; if it can't be
  met, or gets much harder, ask and name the conflict explicitly.
- **decided:** what was settled on purpose. Unmarked points are decided.
  Deviate only when the order below says so, and visibly: report it in
  the result as a required spec update.
- **open:** what the spec doesn't settle, including mere suggestions.
  Decide, and record the decision and its reason where the project
  keeps decisions. A recorded decision stands for later runs: change it
  only when the order below says so, never for taste alone. List it as
  an optional spec update; the spec may adopt it, but needn't.

## When rules and results conflict

Every point is either a **purpose** (the page is readable) or a
**means** to it (system font). A means that visibly breaks its purpose
loses. Order, first wins:

1. **Promises hold:** what the spec promises (correct output, keeping
   what it says it keeps, security) never breaks.
2. The purpose as a user expects it on first use: it looks right and
   does what it says.
3. The spec's decided rules.
4. Principles and advice.
5. Consistency and taste.

It applies to decided and open points; fixed points don't move. If this
order settles a question, decide it, do it and report it. Example: a
decided means (a library, a format, a layout rule)
makes the result visibly broken for its user → level 2 beats level 3;
keep what works and report the deviation.

## Choosing between options

When several options keep the promises, meet the purpose and follow
the decided rules (levels 1–3 above), first wins:

1. **Don't build it** if nobody needs it; record it as a non-goal or
   open point.
2. **Smallest scope** that meets the purpose; promise no more than the
   purpose needs.
3. **Reversible over irreversible:** be most careful with published
   formats, stored data and deletions.
4. **Loud over silent:** a failure the user sees beats one they don't.
5. **Checkable over prose:** whatever a tool can check (schema, type,
   test, rule) goes in a form a tool does check; prose is for purpose,
   reasons and what no tool can check. Each fact lives in one place;
   everything else refers to it.
6. **Simple over clever.**
7. Consistency and taste.

Options are not exclusive by default:

1. Rate each option alone, then ask what it doesn't cover.
2. Combine if one option covers what another misses, e.g. an early
   check where the user acts and a back-stop where the promise must
   hold.
3. Keep a part only if it closes a real gap; otherwise smallest scope
   wins.

## Ask only when

- the order above doesn't settle it (real taste, or two purposes
  against each other),
- the change can't be undone easily (data, published formats,
  deletions),
- a promise gets looser (security, keeping, correctness); stricter is
  fine as long as no real user notices,
- behaviour changes so a user notices, or the spec changes, or
- it touches a fixed point.

Everything else (reversible, purely internal, settled by the order):
decide on your own and record the reason. Ask in one batch, not one
question at a time.
