# CLAUDE.md

## Project Overview

Fountain Pen Companion (FPC) is a web application for managing fountain pen ink and pen collections. It aggregates user data to provide value to the community (e.g., brand/ink listings, clustering). Built with Ruby on Rails (server-rendered views + JSON API) and React (for the inks/pens UI), bundled with Webpack.

## Architecture

- **Backend**: Ruby on Rails with PostgreSQL (pgvector) and Redis
- **Frontend**: React components in `app/javascript/src/`, bundled by Webpack into `app/assets/builds/`
- **Background jobs**: Sidekiq with sidekiq-scheduler
- **API**: JSON API spec (`/api/v1/`) for collected inks, pens, currently inked
- **Auth**: Devise (with passwordless support)
- **DB schema format**: `structure.sql` (not `schema.rb`)
- **Deployment**: Fly.io via CI (master branch auto-deploys)
- **Database roles**: with `WEB_DATABASE_URL` / `WORKER_DATABASE_URL` set, Puma connects as `fpc_web` (15 s statement timeout) and Sidekiq as `fpc_worker`, each through its own PgBouncer pool; migrations and the console stay on `doadmin`. Setup SQL, verification and rollout: [docs/database-roles.md](docs/database-roles.md)

## Development Environment

The app runs via Docker (OrbStack recommended). All commands should be run through `docker-compose exec app`.

### Starting the App

```
docker-compose up
```

This starts: app (Puma), webpack (dev server), sidekiq (workers), postgres, redis, and spaces (SeaweedFS, a
local S3 server in place of the DigitalOcean Spaces bucket; see docs/year-in-review.md, Image storage).

The `sidekiq` container runs `config/sidekiq_schedule.yml` like production, so scheduled jobs fetch real
feeds and agents can make paid LLM calls. It loads the bundle at boot: restart it
(`docker-compose restart sidekiq app`) after adding or updating a gem, or jobs fail with `NameError`.

On first setup:

```
docker-compose exec app bundle exec rails db:setup
```

Access the app at the URL OrbStack assigns to the `app` container (e.g., `app.fountainpencompanion.orb.local`).

### Emails in Development

Accessible at `/letter_opener`.

## Running Tests

When making changes always run the tests to ensure they still pass. Run ALL tests as the final step before considering
a task done.

### Backend (RSpec)

Important: When running the tests, check the output to ensure that no new warnings were introduced.

All backend tests, in parallel (one process per CPU, each with its own test database):

```
docker-compose exec -T app bundle exec parallel_rspec
```

The first time, and after adding a migration, create and load the extra test databases with
`docker-compose exec -T app bin/rails parallel:create parallel:prepare`. Each run records file runtimes in
`tmp/parallel_runtime_rspec.log` and uses them to balance the next run. CI splits the suite into two jobs by
the committed `spec/parallel_runtime_rspec.log`; when the jobs drift apart, refresh it with
`docker-compose exec -T app cp tmp/parallel_runtime_rspec.log spec/parallel_runtime_rspec.log`.

Each test database starts its id sequences fresh, so record ids are small. Don't check that an id is
missing from generated text by searching for the number; a small id matches digits of other numbers in
the text. Compare with the text generated for a second set of records with the same content
instead.

All backend tests in one process (slower; useful when a failure depends on test order):

```
docker-compose exec -T app bundle exec rspec
```

Single file:

```
docker-compose exec -T app bundle exec rspec spec/models/user_spec.rb
```

Single test by line number:

```
docker-compose exec -T app bundle exec rspec spec/models/user_spec.rb:3
```

Filter by example name:

```
docker-compose exec -T app bundle exec rspec -e "example name"
```

### Frontend (Vitest)

All frontend tests:

```
docker-compose exec -T app pnpm test
```

Single file:

```
docker-compose exec -T app pnpm test app/javascript/src/color-sorting.spec.js
```

Filter by path pattern:

```
docker-compose exec -T app pnpm test color-sorting
```

Filter by test name:

```
docker-compose exec -T app pnpm test -t "test name"
```

Production bundle smoke test (builds the minified bundle into `tmp/bundle-test/` and checks in jsdom that it
mounts a React component; the dev build isn't minified, so minifier bugs only show here):

```
docker-compose exec -T app pnpm test:bundle
```

## Linting & Formatting

Run all linters (Prettier + ESLint):

```
docker-compose exec -T app pnpm lint
```

Auto-fix formatting:

```
docker-compose exec -T app pnpm prettier-fix
```

Auto-fix ESLint issues:

```
docker-compose exec -T app pnpm eslint --fix
```

### Security Checks

CI's `security` job runs both of these; run them before opening a PR:

```
docker-compose exec -T app bundle exec brakeman --no-pager -q
docker-compose exec -T app bundle exec bundler-audit check --update
```

Prefer Arel over interpolating SQL fragments into strings: Brakeman flags interpolated constants it can
resolve to a method call, e.g. `where("#{NORMALIZED_HOST} = ?")` inside `InkReview`, where
`NORMALIZED_HOST = Arel.sql(...)`; use `NORMALIZED_HOST.eq(value)` instead. A new advisory for a gem on `master` fails the `security` job on
every PR. Fix it in its own PR from `master` with the smallest bump that clears it
(`bundle update <gem> --patch --conservative`), then rebase the PRs you are working on
(`gh pr update-branch <PR> --rebase`).

### Style Rules

- **Prettier**: 100 char width, semicolons, double quotes, no trailing commas, `arrowParens: always`
- **ESLint**: react + react-hooks plugins; hooks rules enforced; no unused vars
- **Ruby**: formatted via Prettier Ruby plugin; follows standard Rails conventions
- **CSS**: outside development, Sprockets compresses the webpack-built CSS with libsass (`sassc-rails` sets `css_compressor = :sass`). libsass evaluates `min()` and `max()` itself and fails on mixed units (`min(260px, 100%)`), so such CSS works in the browser but fails every request spec and the Docker build's `assets:precompile`.

## Project Structure

```
app/
  agents/          # AI agents
  controllers/     # Rails controllers + API (api/v1/)
  javascript/
    src/           # React components and hooks
    stylesheets/   # SCSS styles
    images/        # Frontend images
  jobs/            # ActiveJob jobs
  models/          # ActiveRecord models
  operations/      # Operation/service objects
  serializable/    # JSONAPI::Rails serializers
  serializers/     # jsonapi-serializer serializers
  views/           # Slim templates
  workers/         # Sidekiq workers
config/
db/
  migrate/         # Database migrations
  structure.sql    # Database schema (SQL format)
  views/           # Scenic database views
spec/
  controllers/     # Controller specs
  javascript/      # Vitest tests (mirrors app/javascript/src/)
  models/          # Model specs
  operations/      # Operation specs
  requests/        # Request specs
  workers/         # Worker specs
  factories/       # FactoryBot factories
```

## Key Conventions

- **Larger changes**: For work spanning several PRs or requiring several design decisions, follow [the orchestration workflow](docs/orchestration.md): plan, delegate, review, and report. Claude Code in the owner conversation is the orchestrator.
- **New code should be well-structured and thoroughly tested.** Existing code quality varies; don't model new additions after poorly-tested older code.
- **Tests document behaviour, not comments.** Don't add explanatory comments that describe why a check or branch exists; write a test that pins the behaviour instead. Comments are for the rare non-obvious implementation detail a test can't express.
- **Thin controllers**: a controller action finds the records, calls one operation and picks the response. Saving that comes with side effects (emails, jobs, status changes on other records) lives in an operation in `app/operations/`, following `SaveCollectedInk` / `SaveCollectedPen`: the constructor takes the record and the params, `perform` returns whether it saved, and the spec lives in `spec/operations/`.
- **Ruby**: snake_case for methods/variables, CamelCase for classes/modules. Rescue specific errors only. Prefer `attr_accessor` with `self.x =` in constructors over bare `@x` instance variables.
- **JavaScript/JSX**: PascalCase for components, camelCase for variables/functions. Tests use `*.spec.js(x)` extension.
- **Migrations**: `add_reference ... foreign_key: { validate: false }` cannot be rolled back from `change` once a later migration validates the key (`remove_reference` then finds no foreign key matching `validate: false`); write explicit `up` and `down` methods.
- **Commits**: there is no pre-commit hook. Run `pnpm prettier-fix` and `pnpm eslint --fix` before committing; CI's `pnpm lint` fails on unformatted or lint-failing files.

## AI Agents (RubyLLM)

AI agents live in `app/agents/` and use the `RubyLlmAgent` concern (`app/agents/concerns/ruby_llm_agent.rb`).

**PenAndInkSuggester**: read `docs/pen-and-ink-suggester.md` before changing the suggester, its constraint extractor, their prompts or models; nib rules live in `docs/nib-reference.md`. Run the suggester bench (`lib/bench/suggester`, section 13 of that doc) before changing a prompt, a model, the candidate selection or a normaliser, and compare with its reference numbers; after deploying such a change, run the online watch in section 11.

**InkClusterer and its checkers** (`app/agents/ink_clusterer.rb`, `app/agents/check_ink_clustering/`): `InkClusterer::SHARED_RULES` goes into the prompt of the clusterer and of every checker, so a change there changes all of them. Judge a prompt change with the clusterer bench (`lib/bench/clusterer`, tasks in `lib/tasks/bench.rake`), not by reading transcripts:

- `bin/rails bench:clusterer:export SOURCE_DATABASE_URL="$PRODUCTION_READONLY_DATABASE_URL" SINCE= BEFORE=` exports cases from production `agent_logs`, graded by the owner's corrections (the micro cluster's current macro cluster or ignored flag). It samples every kind and expected decision, keeps the cases where the checker disagreed with the owner (`disputed`) apart, and adds round-1 cases. Looser rules mostly break the negatives, so look at every group, not only the one you are fixing.
- `bin/rails bench:clusterer:run RUN=<name>` replays the cases on the development database, each inside a rolled-back transaction with Sidekiq faked per thread; `bin/rails bench:clusterer:report RUNS=master,<name>` compares runs (the first is the baseline) and lists the cases that changed. Run master from a `git worktree` under `tmp/` (visible in the container; `docker-compose exec -w /app/tmp/<worktree> -e BENCH_DIR=/app/tmp/bench/clusterer app bin/rails bench:clusterer:run RUN=master`) and remove the worktree afterwards, as `pnpm lint` checks it too. Use at least two runs per case: single runs of the same prompt flip on borderline inks.
- Never put an eval case into a prompt as an example. Examples must be invented or come from inks outside the eval set; otherwise the eval measures recall of the example, not the rule.
- Tune on one export, then report on a holdout you have not looked at: export it into another `BENCH_DIR` with `EXCLUDE_DIR=` set to the tuning export. Wording that was rewritten several times on the same cases is fitted to them.
- The dev DB is an older production copy, so cases whose target cluster is missing there are skipped. When replaying by hand, keep the bench's safeguards: a `return` inside `ensure` swallows `ActiveRecord::Rollback` and commits the transaction, and an existing micro cluster with the same simplified names must be unassigned inside the transaction, or the target cluster already contains the answer.

### Agent structure

An agent includes `RubyLlmAgent` and must implement four methods:

- `agent_log` (public) — returns or creates an `AgentLog` instance
- `model_id` (private) — e.g., `"gpt-4.1"` or `"gpt-4.1-mini"`; it must be in RubyLLM's bundled registry (`RubyLLM.models.find(id, provider: "openai")`), so a newer model needs a gem bump
- `system_directive` (private) — the system prompt string
- `tools` (private) — array of `RubyLLM::Tool` instances (can be empty)

Use `ask(prompt)` in `perform` to send a user message and get a completion; `ask!` forces a halting tool call and returns the halted message (`result.halted?`, `result.content`). The concern handles transcript saving, usage tracking, and transcript restoration automatically. Every chat uses OpenAI's Chat Completions protocol (`protocol: :chat_completions`), not RubyLLM 2's default Responses API.

Optional private overrides:

- `max_tool_calls` — individual tool calls allowed per chat (default 50), also the cap on tool rounds; exceeding either raises `RubyLlmAgent::ToolCallLimitExceeded`. Tool-call arguments that aren't JSON raise `JSON::ParserError` on the first response
- `tool_calls_mode` — passed to `with_tool_options(calls:)` (`:one` sends `parallel_tool_calls: false`); default `nil` leaves the provider default
- `temperature` — sent as is on every request when not `nil` (default `nil`)
- `reasoning_effort` — sent as `reasoning_effort` when not `nil` (e.g. `"none"` or `"minimal"` for reasoning models); default `nil` leaves the provider default

### Tool structure

Tools are defined as inner classes inheriting from `RubyLLM::Tool`:

```ruby
class MyTool < RubyLLM::Tool
  description "What this tool does"

  def name = "my_tool" # The name the model sees; keep it stable

  parameter :some_param, description: "Description" # string (default)
  parameter :other_param, type: "integer", description: "Description" # integer

  attr_accessor :some_dep, :other_dep

  def initialize(some_dep, other_dep)
    self.some_dep = some_dep
    self.other_dep = other_dep
  end

  def execute(some_param:, other_param:)
    # Do work...
    halt "result message" # Stops the conversation loop
    # Or return a string to let the LLM continue (e.g., for error/retry)
  end
end
```

Key points:

- Override `def name`. Without it, `config/initializers/ruby_llm.rb` derives the name from the demodulized class name (`InkClusterer::AssignToCluster` → `assign_to_cluster`, no module prefix; a trailing `Tool` is dropped), but the name is what the system prompt and saved transcripts refer to, so an explicit name keeps it stable when the class is renamed or moved. Anonymous tool classes (`Class.new(RubyLLM::Tool)` in specs) have no class name and must define it
- `halt "message"` stops the tool call loop; returning a plain string sends it back to the LLM
- Tools with no parameters: omit `parameter` declarations and define `execute` with no arguments
- Pass dependencies (owner objects, agent_log) via the constructor

### agent_log patterns

Top-level agents create their own log:

```ruby
def agent_log
  @agent_log ||= owner.agent_logs.create!(name: self.class.name, transcript: [])
end
```

Sub-agents (called by other agents) use `parent_agent_log:` and find-or-create for transcript restoration:

```ruby
def agent_log
  @agent_log ||= parent_agent_log.agent_logs.processing.where(name: self.class.name).first
  @agent_log ||= parent_agent_log.agent_logs.create!(name: self.class.name, transcript: [])
end
```

### Invocation

Agents are invoked from Sidekiq workers, typically via the generic `RunAgent` worker:

```ruby
RunAgent.perform_async("InkBrandClusterer", macro_cluster.id)
```

Which calls `InkBrandClusterer.new(macro_cluster.id).perform`.

### Testing

Agent specs use WebMock to stub `https://api.openai.com/v1/chat/completions`. Key test areas:

- **Tool unit tests**: instantiate tools directly, call `.call(**args)`, assert on `RubyLLM::Tool::Halt` return and side effects
- **Integration tests**: stub API responses with tool_calls, verify agent_log state and extra_data
- **Data formatting**: use WebMock request body assertions to verify prompt content
- **Transcript/usage**: verify `agent_log.transcript` and `agent_log.usage` are populated
- **Error handling**: `RubyLLM::ServerError` for 500s, `RubyLLM::Error` for a malformed response body, `RubyLLM::ConnectionError` for timeouts

See `spec/agents/spam_classifier_spec.rb` or `spec/agents/ink_brand_clusterer_spec.rb` for reference.

## CI

Runs on PRs and on push to master (`review` only on PRs). Required for merging: `rspec (1)`, `rspec (2)`, `jest`, `docker-build`, `security`, `codecov/patch` and `codecov/project`.

- **`.github/workflows/ci.yml`**:
  - **rspec (1)**, **rspec (2)**: the Rails test suite, split into two jobs by `spec/parallel_runtime_rspec.log`
  - **jest**: linting, the JS test suite (Vitest) and the production bundle smoke test
  - **docker-build**: verifies the production Docker image builds
  - **Deploy app**: deploys to Fly.io on master after rspec, jest and docker-build pass
- **`.github/workflows/security.yml`**: **security** runs bundler-audit and Brakeman (see [Security Checks](#security-checks)); also weekly on master
- **`.github/workflows/claude-code-review.yml`**: **review** posts inline review comments on PRs. Judge them by the [review rules](docs/orchestration.md#review-rules): fix blockers and important findings; style-only nits do not need another push.
- **Codecov**: `codecov/patch` and `codecov/project` report after all three coverage uploads (both rspec jobs and jest; `codecov.yml`).
