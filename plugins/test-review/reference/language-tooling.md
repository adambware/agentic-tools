# Language Tooling & Seam Patterns

For each stack: how to create a seam with the *smallest* refactor, and what test / coverage / mutation tooling to assume. Read only the section(s) matching the stack in front of you; if none does, use "Any other stack" near the end.

A reminder on philosophy: prefer **fakes** (in-memory implementations, assert state) over **mocks** (assert interactions, couple to *how*). Mock only true boundaries you don't own.

---

## Go

**Seam patterns (smallest first):**
- **Accept an interface, return a struct.** If a function reaches a dependency directly, change the parameter (or struct field) to a small interface the caller satisfies. Define the interface in the *consumer* package, keep it tiny (1–3 methods).
- **Inject the clock.** Replace `time.Now()` calls with a `func() time.Time` field or a `Clock` interface. This is the single most common determinism fix.
- **Function-value seams.** For one collaborator, a `var doThing = realDoThing` package variable or a function-typed field is lighter than an interface.
- **`httptest`** for HTTP boundaries — real server, no mock framework needed.

**Tooling:**
- Test runner: standard `go test`; table-driven tests are idiomatic — one table row per equivalence class/boundary.
- Fakes over mocks: hand-written fakes are idiomatic Go; avoid `gomock` unless the interaction genuinely matters.
- Coverage: `go test -cover` / `-coverprofile`.
- Mutation testing: `go-mutesting` or `gremlins`.
- Property/fuzz: native `go test -fuzz`, and `testing/quick`.

---

## TypeScript (general)

**Seam patterns:**
- **Constructor / factory injection.** Pass collaborators in rather than importing-and-calling. A default argument keeps call sites unchanged: `function svc(deps = realDeps)`.
- **Module boundary** — keep side-effecting modules thin so the logic module can be imported and tested pure.
- **Injected clock / timers** — pass a now-provider, or use the test runner's fake timers.

**Tooling:**
- Test runner: whichever the repo has, Vitest or Jest. Both offer fake timers and module mocks (`vi.*` / `jest.*`).
- Fakes over mocks: prefer in-memory fake implementations; reserve `vi.mock` / `jest.mock` for true module boundaries.
- Coverage: `--coverage` in either runner.
- Mutation testing: StrykerJS.
- Property: fast-check.

---

## Vue

Read TypeScript (general) as well.

**Seam patterns:**
- Test *behavior through the rendered output and emitted events*, not internal component state or method calls.
- Extract non-trivial logic out of components into plain functions or composables — those are far easier to test than components.

**Tooling:**
- Test runner: Vitest is the usual choice for Vite projects.
- Component testing: Vue Testing Library (encourages behavior-focused queries) over shallow-mount-everything approaches.

---

## React

Read TypeScript (general) as well.

**Seam patterns:**
- **Extract logic out of components** into plain functions first, hooks second. A plain function needs no renderer.
- **Provider wrappers.** Context (router, theme, store, query client) is the seam: render through one small helper that supplies real providers with test values, instead of mocking the hooks that read them. Build a fresh store or query client per test.
- **Network boundary.** Intercept requests with MSW rather than mocking the project's own fetch wrapper or data hooks.

**Tooling:**
- Component testing: React Testing Library. Query the way a user finds things: `getByRole` with an accessible name first, then label or text; `getByTestId` last. Do not assert on component state, props passed to children, or class names.
- Interaction: `user-event` over `fireEvent`; it sends the full event sequence a browser would. Await each call.
- Async UI: `findBy…` or `waitFor` on the visible outcome, never a fixed sleep.
- Hooks: `renderHook` only for hooks shared by several components. Test a single-use hook through its component.
- Timers: with fake timers on, set up `user-event` with `advanceTimers`, or its internal delays hang. Restore real timers after each test.

---

## PHP / Laravel

**Seam patterns:**
- **Constructor injection via the service container.** Laravel's container is itself the seam — bind a fake implementation in the test. Type-hint interfaces, not concretes, on constructors.
- **Avoid facades and `new` inside logic** — they are seam-killers. If logic calls a facade directly, either inject the underlying service or use the facade's built-in fake (`Mail::fake()`, `Queue::fake()`, `Event::fake()`).
- **Inject the clock** — use `Carbon::setTestNow()` to freeze time deterministically.
- **Extract domain logic out of Eloquent models and controllers** into plain services — those test without a database.

**Tooling:**
- Test runner: PHPUnit or Pest (Pest's expressive syntax suits DAMP, behavior-named tests).
- Database: prefer in-memory SQLite or transactional rollback for integration tests; avoid hitting a shared DB.
- Fakes: Laravel's first-party fakes for framework boundaries; hand-rolled fakes for your own interfaces.
- Coverage: PHPUnit with Xdebug or PCOV.
- Mutation testing: Infection.

---

## Python

**Seam patterns:**
- **Parameter injection / default arguments.** Pass collaborators as arguments with real defaults: `def svc(repo=Repo())`. Smallest possible seam.
- **Dependency as a class attribute** so a subclass or instance can override it.
- **Inject a clock** — pass a `now` callable; avoid patching `datetime` globally.
- **`unittest.mock.patch`** exists but prefer real fakes — patching couples tests to import paths and breaks on refactor. Patch only true externals.
- Protocol classes (`typing.Protocol`) give structural interfaces without inheritance — good lightweight seams.

**Tooling:**
- Test runner: pytest (fixtures map cleanly onto Arrange; parametrize maps onto equivalence classes/boundaries).
- Fakes over mocks: hand-written fakes or lightweight stub objects; `unittest.mock` for externals only.
- Coverage: `coverage.py` / `pytest-cov`.
- Mutation testing: `mutmut` or `cosmic-ray`.
- Property: Hypothesis (excellent — first choice for any invariant-bearing target).

---

## Any other stack

For a language or framework with no section here:

1. **Find the test command** in the CI config, then the package manifest, then a Makefile or task runner. CI is the best source because it is known to run.
2. **Read the nearest existing tests** to the code in question and copy their framework, layout, naming and fixture style.
3. **Find the seam** with the language's own version of the patterns above: pass the dependency in, substitute at an interface, inject the clock.
4. **Never name a tool you have not confirmed in the repo.** If there is no coverage, mutation or property tool, describe the case in plain terms and say that no such tool is set up.

---

## Cross-cutting determinism checklist

Regardless of language, any test touching these must name its control mechanism:

| Non-determinism | Control |
|-----------------|---------|
| Current time / dates | Injected clock or framework time-freeze |
| Randomness / UUIDs | Seeded RNG, or inject an ID generator |
| Network / external API | Fake at the boundary; never hit the real service in unit/integration |
| Filesystem | Temp dir fixture, cleaned up |
| Concurrency / ordering | Deterministic scheduling, or assert on sets not sequences |
| Environment / locale / timezone | Pin explicitly in the test |
| Test ordering / shared state | Each test sets up and tears down its own state (atomicity) |
