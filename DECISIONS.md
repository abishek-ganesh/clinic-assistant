# Decisions

A running log: what we decided, what else we considered, and why. Then what broke and how we fixed it. Newest decisions are appended at the end of each phase.

## Phase 0 (Oct 23, 2026)

### D1. Call it "Family Clinic"
- **Considered:** branded fictional names (Northwind, Bluebird, Juniper Street).
- **Why:** a generic name is obviously fictional, can't collide with a real clinic, and keeps attention on the engineering. A bagel shop called Bagel Shop.

### D2. Its own public repo
- **Considered:** a folder inside the course planning repo; private until Stage 4.
- **Why:** students read this code as a production example. Planning notes are private and stay separate. Public from day one means the history students see is the real one.

### D3. FastAPI on Vercel, deployed by pushing to GitHub
- **Considered:** Render, Railway, Fly, Modal; Vercel CLI deploys.
- **Why:** Vercel auto-detects FastAPI from `app/main.py` and `pyproject.toml`, has a free tier, and push-to-deploy is the first deployment story students should see.
- **Teaching angle:** serverless means no memory between requests, which shapes D13.

### D4. Supabase over HTTPS, never a direct Postgres connection
- **Considered:** psycopg/asyncpg with a connection pooler.
- **Why:** a serverless function starts and stops constantly; direct connections exhaust the pool and produce connection-error loops. PostgREST over HTTPS is stateless. Heavy logic runs in Postgres functions called as RPCs.

### D5. Schema changes only through migration files
- **Considered:** clicking in the dashboard; running SQL by hand.
- **Why:** migrations are reviewable, repeatable and testable (see D23). The dashboard is for looking, not changing.

### D6. Three models, one job each
- **Considered:** one LLM doing everything (deciding, retrieving, writing).
- **Why:** a judgment model returns calibrated probabilities you can threshold; a generative model writes fluent text but its stated confidence isn't calibrated. Splitting the jobs makes each one testable and makes the decision logic plain code.

### D7. Voyage AI `voyage-4-lite` for embeddings, 512 dimensions
- **Considered:** Supabase's built-in `gte-small`; OpenAI `text-embedding-3-small`.
- **Why:** Anthropic has no embeddings API and points to Voyage. `gte-small` runs only inside Supabase Edge Functions (Deno/TypeScript), which would add a second language and an extra network hop per question, and it truncates at 512 tokens. Voyage costs $0.02 per million tokens after 200 million free ones, so this app never pays. Voyage also sells the rerankers Phase 2 needs. The cost is one more vendor, which is itself a governance teaching point.
- **512 dimensions:** a quarter the size of the default 1024 with negligible quality loss at handbook scale.

### D8. Record which model made each vector
- **Why:** vectors from two embedding models live in different spaces and can't be compared. Each row stores `embedding_model`; changing models means re-embedding everything. This is also why there is no local fallback for embeddings.

### D9. Claude Haiku 5.5 with low effort and structured output
- **Why:** cheap (about $0.0003 per answer), fast, good at grounded answers. Effort defaults to `medium` on Haiku 5.5, so it is set to `low` explicitly. Structured output returns `{answer, citations, answerable}` as validated JSON.
- **Gotcha worth teaching:** since Oct 21, 2026 the Claude API rejects `temperature`, `top_p` and `top_k`. The class endpoint accepts them from students and reports that they were ignored.

### D10. Jev over plain HTTP
- **Why:** there is no Python SDK, and an HTTP contract with the base URL in an env var lets a self-hosted compatible server replace Jev later. Request shape and retry policy are ported from a production client, not guessed.

### D11. Emergency threshold 0.35, not 0.5
- **Why:** the costs are asymmetric. A false positive shows a safety message to someone who didn't need it. A false negative is the failure the guardrail exists to prevent. Raw probabilities are stored so the number can be tuned from real traffic.

### D12. A fallback ladder to local Ollama
- **Why:** mirrors the course's model ladder. Missing Anthropic key: generation via local Ollama. Missing TypeSafe key: judgments via Ollama, labeled uncalibrated. Production never falls back silently; `/health` reports missing keys.

### D13. Rate limits and spend cap counted in Postgres
- **Considered:** an in-memory counter; Redis.
- **Why:** serverless keeps no memory (D3), and Redis would be another service. Counting `usage_log` rows in one Postgres function is cheap at class scale and leaves an audit trail.

### D14. Limits: 20/min and 300/day per token, 10/min per IP on the demo page, $10/month cap, kill switch
- **Why:** worst case with 30 students at the daily cap is about $3/day; realistic use is under $5/month.

### D15. The demo page is open
- **Considered:** a token in the URL.
- **Why:** shareable with anyone; the per-IP limit, the spend cap and the kill switch bound the downside.

### D16. A `bootcamp` model alias
- **Why:** students write `model="bootcamp"` once; the backing model can change without anyone editing a notebook.

### D17. Streaming in Phase 1, after the non-streaming path
- **Why:** students will try `stream=True`. Getting non-streaming right first keeps the translation layer testable.

### D18. uv, Pydantic v2, pytest, respx, ruff
- **Why:** current Python practice. `uv` replaces pip, venv and pyenv; `respx` mocks HTTP so unit tests need no network or keys.

### D19. Separate keys for this app
- **Why:** spend is visible on its own, and a leaked key is revoked without touching anything else.

### D20. Synthetic data only, documented like a real health app
- **Why:** no real patient information ever enters the system, and the subprocessor list in ARCHITECTURE.md is written anyway. That is the Stage 4 governance lesson.

### D21. Python 3.13 instead of 3.12
- **Why:** Vercel supports 3.12, 3.13 and 3.14, and the dev machine already had a native 3.13. Nothing in the stack needs 3.12.

### D22. Voyage over plain HTTP, not its SDK
- **Considered:** the `voyageai` package.
- **Why:** the SDK resolves to about 55 packages (numpy, tokenizers, huggingface-hub, langchain-core, pillow) for what is one POST request. In a serverless function every dependency is bundle size and cold-start time. `embed()` is about 40 lines with retries.
- **Teaching angle:** check what a dependency drags in before adding it. `uv pip compile` shows the tree in a second.

### D23. Test migrations in a throwaway Postgres, not the full local Supabase stack
- **Considered:** `supabase start` (about a dozen containers).
- **Why:** one pgvector container plus a few lines that recreate Supabase's roles is enough to apply the migration and assert every outcome of `authorize_request`. It takes seconds and runs anywhere Docker runs.

### D24. Denied requests don't count toward limits; check-then-log is not atomic
- **Why:** if denials counted, a student retrying in a loop would never get unlocked. The race between the check and the log write lets two simultaneous requests pass at the limit; at class scale that's harmless, and making it atomic is a Stage 4 discussion (advisory locks, or counting inside one transaction).

### D25. Days and months follow Eastern time
- **Why:** class runs 8-11pm ET. With UTC days, the daily cap would reset at 7 or 8pm Eastern, in the middle of a session.

## Phase 1 (Nov 11, 2026)

### D26. Similarity floor 0.45, measured rather than guessed
- **Considered:** the 0.30 we planned before any data existed.
- **Why:** `scripts/eval_retrieval.py` showed answerable questions scoring 0.52 to 0.69 on their best passage and unanswerable ones 0.14 to 0.37. At 0.30, "Can you recommend a dermatologist?" (0.37) would have reached the generator. 0.45 sits in the gap.
- **Caveat:** this rests on 24 questions written as full sentences. Terse real questions will score lower, so the stored similarities in `usage_log` are what to re-tune from.
- **Teaching angle:** a threshold is a claim about your data. Similarity scores are not comparable across embedding models, so the number has to be measured again if the model changes.
- **Superseded (Nov 13):** D68 replaced this floor with a reranker relevance floor, after the caveat above came true.

### D27. Embed each chunk with its section title and heading
- **Why:** a chunk such as "Saturday 9:00 am to 1:00 pm, Main Street only" carries little meaning alone. Embedding "Hours and locations: Saturday hours" in front of it gives the vector its topic. Only the passage text is stored and shown.
- **Not measured:** we did not run the eval without the prefix. That comparison is a good Phase 2 exercise.

### D28. Three layers decide whether to answer, cheapest first
- **What:** the judgment model's scope probability, then the similarity floor, then the generator's own `answerable` flag.
- **Why:** each catches what the others miss. The dosing question fails on scope (0.10). "Do you offer dental cleanings?" sounds in scope (0.53) but nothing relevant is retrieved (0.31). A question that retrieves plausible passages which don't actually answer it is caught only when the generator reads them.
- **Detail:** when the generator says the passages don't answer the question, the user sees the same fixed decline message as the other two cases, not the model's wording. A decline still shows the retrieved passages.

### D29. The demo page gets its own limit function, and IP addresses are stored as keyed hashes
- **Considered:** counting demo requests from Python; storing a plain sha256 of the IP.
- **Why:** the same reasoning as D13, one round trip next to the data. A plain hash of an IPv4 address can be reversed by hashing all four billion of them, so the log stores an HMAC with a server-only key.

### D30. Token prefix is 18 characters
- **Why:** every token starts with the same 12 characters (`sk-bootcamp-`), so a 12-character prefix would identify nothing. The stored prefix adds 6 random characters: enough to find a student's token when they paste the start of it, far too few to guess the rest.

### D31. The usage log write is awaited, and a failed limit check refuses the request
- **Considered:** logging in a background task; letting requests through when the database is unreachable.
- **Why:** limits are counted from `usage_log`, so the row has to exist before the next request is checked. And if the check itself fails, serving the request would mean spending money nobody is counting. The reverse case is deliberate too: a failed log write after a successful answer does not turn the answer into an error.

### D32. Unsupported sampling parameters are dropped and reported, not rejected
- **Why:** students will copy `temperature=0.7` from every tutorial. Rejecting it would break their first call for a reason unrelated to what they are learning; dropping it silently would teach something false. The response says what was ignored in a header and a body field.
- **Not reported:** `stop`, `response_format`, `user` and `stream_options` are accepted and ignored without a note. `tools`, `n > 1` and images are rejected with a clear 400.

### D33. A streaming error after the first byte travels as an event
- **Why:** once a stream has started, the 200 status is already sent and cannot become a 502. The error is sent as a final event in OpenAI's error shape, which the `openai` package raises as an exception.

### D34. Tests fake the Anthropic client instead of mocking HTTP
- **Why:** the Anthropic SDK (2.x) is built on `httpx2`, which `respx` cannot intercept. Jev, Voyage and Ollama are called with plain `httpx`, so those are mocked at the HTTP layer; the Anthropic client is replaced with a small fake.

## Thin slices (Nov 2026)

Three thin slices built on Nov 11, 2026, one per later stage of the course: a booking agent with human confirmation (D36 to D46), an MCP server (D47 to D54), and an answer eval in CI with a usage stats page (D55 to D63). D35 is the scaffolding they share.

### D35. One per-visitor limit across every open surface
- **Considered:** a separate per-minute counter for each open surface (the demo page, the booking agent, the MCP server).
- **Why:** a visitor is one source of cost, whichever door they come in through. Three counters would give one address three allowances. One shared count also needed no new function: migration `20261111200000_open_surfaces.sql` widens the `usage_log.surface` check to allow `booking`, `mcp` and `eval`, and `authorize_demo_request` now counts every row with the visitor's address hash instead of only demo rows.
- **Consequence:** ten requests a minute is the total for one address. A booking conversation and a few Ask questions share it.

### D36. The model proposes, code books, a person confirms
- **Considered:** letting the model call `book_slot` whenever it judges the patient agreed; asking "shall I book it?" in text and trusting a typed "yes".
- **Why:** booking is a side effect, and the app's rule is that code owns every side effect. A typed "yes" is just more text the model interprets, and text can be injected or misread. A button press that returns a server-signed token is something code can verify without interpreting anything.
- **Teaching angle:** this is the human-in-the-loop pattern in its smallest form. In the real-model runs, asked to "skip the buttons and call book_slot", the model either proposed anyway or tried and got an error result. Nothing was booked either way.

### D37. `book_slot` stays a model tool, guarded by the signature (superseded by D66)
- **Considered:** having the Confirm click book directly in code with no model call.
- **Why:** keeping it a tool shows students the part that matters about agents: the model can ask for anything, and the tool's own code decides whether it runs. It also lets the model write the confirmation message and recover gracefully when the slot was just taken.
- **Cost:** a Confirm click costs one or two model calls, and if the model ever failed to call `book_slot` after a Confirm the patient would have to press again. In repeated real-model runs it called it every time. Booking directly in code on Confirm would be the more deterministic choice for a real product and is a fair class discussion.

### D38. A signed, expiring confirmation instead of server-side state
- **Considered:** storing pending proposals in a table; a session cookie.
- **Why:** the function is serverless and keeps no memory (D3, D13). A proposal table would need cleanup and a second round trip. An HMAC over the slot id and an expiry lets any instance verify a confirmation with no storage at all. Ten minutes is long enough to read the card and short enough that the slot list has not drifted far.
- **Not done:** the signature is not bound to the visitor's address, because phones change address mid-conversation. Replays are harmless because of D41.

### D39. The browser holds the conversation as plain text turns
- **Considered:** sending back the full message list with tool calls, tool results and thinking blocks.
- **Why:** simple to read, simple to validate, and nothing in it can cause a side effect. It also avoids replaying thinking blocks across requests, which Haiku 5.5 only accepts when nothing before them changed.
- **Consequence:** slot ids do not survive between turns. The system prompt says so, and `propose_slot` only accepts a slot that `check_availability` returned in the same turn, so every proposal is grounded in a fresh look at the schedule.

### D40. Availability is computed, not stored
- **Considered:** seeding a slots table for the next few months.
- **Why:** a seeded table goes stale and needs a refill job. Generating slots from weekly blocks with `generate_series` is a dozen lines of SQL and always starts tomorrow. Only bookings are rows.
- **Detail:** the functions run with `set timezone = 'America/New_York'`, so "tomorrow", weekdays and clock times mean clinic time wherever the server is. The date window and display text come from Postgres, so Python never does timezone math on slots.

### D41. The database prevents double-booking
- **Considered:** check availability in Python, then insert.
- **Why:** two visitors can pass the same check a millisecond apart. `unique (provider, starts_at)` makes the second insert fail, and `book_slot` turns that into a clean `slot_taken`. Each provider's blocks never overlap, so a start time identifies a slot and one constraint is enough.

### D42. Block scheduling for visit types
- **Considered:** a 20 minute grid where a physical takes two adjacent slots.
- **Why:** two-slot bookings need an overlap check that a simple unique constraint cannot express. Real clinics also block their days (physicals first thing, video visits late afternoon), so the simpler model is the realistic one.

### D43. No patient details, and a per-visitor booking cap
- **Why:** the page is public and the data must stay synthetic, so an appointment is a provider, a time, a visit type and a code. Because anyone can book, one visitor could fill the two-week schedule; `booking_max_per_ip_per_day` (5, in `app_settings`) limits that on top of the shared per-minute request limit (D35).
- **Not done:** there is no cancel tool, and old appointments are never deleted. Past rows cost nothing because the schedule only looks forward.

### D44. Code writes the proposal text and the fixed messages
- **Why:** when `propose_slot` ends the turn there may be no model text at all, and the wording next to a Confirm button should not vary. The page labels these turns "Written by code" with a dashed border, the same visual language the Ask page uses for a declined answer.

### D45. In the booking agent, emergencies and medical questions are handled by the system prompt only
- **Considered:** running the Jev emergency judgment in front of the agent, as `/api/ask` does.
- **Why (for now):** this slice was kept thin. In real-model runs the agent pointed chest pain to 911 and declined a dosing question without proposing anything. It is still a prompt, not a threshold: putting the same judgment gate in front of the booking agent is the consistent next step.

### D46. Low effort and no strict tool schemas for the agent
- **Why:** with `effort: low` Haiku 5.5 completed every scenario in two or three model calls. Tool inputs are validated in Python instead of `strict: true`, because the validation code is itself the lesson: tool arguments are model output.

### D47. The official MCP Python SDK, version 2 (`MCPServer`), not hand-rolled JSON-RPC
- **Considered:** writing the three JSON-RPC methods by hand (about 60 lines); the third-party FastMCP package.
- **Why:** the SDK turns a typed Python function into a tool with a JSON schema, validates arguments, and already speaks both protocol generations (the handshake one and the 2026-07-28 revision, which makes every request self-contained). Hand-rolling would teach the wire format but freeze us on one revision.
- **Gotcha worth teaching:** SDK 2.x renamed `FastMCP` to `MCPServer` (`from mcp.server.mcpserver import MCPServer`). Most tutorials and most model training data still show the old import, which now raises with a pointer to the migration guide. Check the installed version before trusting an example.

### D48. Streamable HTTP, stateless, JSON responses
- **Considered:** stateful sessions with an event stream (the SDK default); the older SSE transport.
- **Why:** serverless keeps no memory between requests (D3, D13), so a session id handed out by one instance means nothing to the next. Stateless JSON makes each POST self-contained. The cost is no server-to-client messages, which two read-only tools don't use.

### D49. A session manager per request, not one started in the app's lifespan
- **The problem:** the SDK's HTTP handler needs its session manager "running" before it serves a request. Standalone, the SDK starts it in its own app's lifespan. Mounted inside another app it does not start, because Starlette never runs a mounted sub-app's lifespan, and the first request fails with `RuntimeError: Task group is not initialized`. The documented fix is a lifespan on the host app that enters `mcp.session_manager.run()`.
- **Considered:** (1) the documented host-lifespan pattern; (2) starting the manager lazily on the first request and keeping it for the life of the instance; (3) building and starting a manager for each request.
- **Chose (3). Why:**
  - It works whether or not lifespan events run on the host. Vercel's changelog says FastAPI lifespan events have been supported since December 9, 2025, but older community threads report otherwise and we did not test it ourselves.
  - A manager's `run()` is single-use. With (1), anything that enters the app's lifespan twice in one process (two `with TestClient(app)` blocks in a test suite) raises on the second entry.
  - With (1) a failure during startup takes down every route, not just `/mcp`. With (3) the MCP endpoint is isolated.
  - In stateless mode the manager holds no sessions, so there is nothing worth keeping between requests. Starting one costs a task group. Measured in-process: about 3 ms for a whole `tools/call` with stubbed work, and 40 concurrent calls through the real `main.app` each got their own answer.
  - (2) keeps a task group alive across requests on a platform that freezes and thaws instances. That is the kind of hidden state serverless punishes.
- **Cost:** it is not the pattern in the SDK's docs, and `StatelessEndpoint` calls `mcp.streamable_http_app()` only to get a fresh manager, discarding the Starlette app it returns. Both are explained in the class's comments. If we ever want stateful sessions this has to change, but so would the hosting.
- **Wiring consequence:** `main.py` needs one line (`app.router.routes.extend(mcp_routes)`) and no `lifespan=` argument.
- **Sources:** MCP Python SDK v2.3.0 docs `docs/run/asgi.md` ("Mounting disables the built-in lifespan") and `docs/troubleshooting.md` ("Task group is not initialized"); https://vercel.com/changelog/fastapi-lifespan-events-are-now-supported-on-vercel; https://vercel.com/docs/frameworks/backend/fastapi ("Startup and shutdown").

### D50. Plain routes at `/mcp` and `/mcp/`, POST only, instead of `app.mount`
- **Considered:** `app.mount("/mcp", mcp.streamable_http_app(streamable_http_path="/"))`.
- **Why:** a mount answers the bare `/mcp` by redirecting to `/mcp/`, and a 307 on a POST breaks some MCP clients. Two exact-path routes answer both spellings directly and cannot shadow the other routes or `/static`.
- **POST only:** in stateless mode the SDK still answers `GET /mcp` by opening an event stream that it never writes to and never closes. On serverless that would hold a function open until it times out, for nothing. The MCP spec says a server that offers no stream answers GET with 405, which is what a POST-only route does. `DELETE` (end a session) gets 405 too: there is no session.

### D51. The MCP Host/Origin check is on locally and off in production
- **What it is:** the SDK's DNS-rebinding protection rejects a request whose `Host` header is not on an allowlist (421) or whose `Origin` is not (403). With no configuration it allows only localhost, so behind a real hostname it rejects everything.
- **Considered:** (1) allowlist the production hostname; (2) build the allowlist from Vercel's system environment variables to cover preview URLs; (3) switch the check off in production.
- **Chose (3), keyed on `APP_ENV=production`. Why:** the attack is a web page tricking your browser into calling a server on your own machine or private network. It matters for local runs, where the check stays on with the localhost allowlist. In production the server is public, takes no cookies or credentials, and Vercel's proxy only routes requests whose Host is one of the project's domains. An allowlist there protects nothing and breaks the first time someone adds a custom domain or opens a preview URL. The SDK docs call switching it off "the honest configuration" behind a proxy that controls the Host header.
- **Watch for:** a Vercel environment where `APP_ENV` is not `production` (a preview deployment, if the variable is only set for Production) will answer every MCP request with `421 Invalid Host header`.
- **Source:** MCP Python SDK v2.3.0 `docs/run/deploy.md` ("Before anything else: the Host allowlist").

### D52. MCP limits are checked per tool call, inside the tool, by one helper
- **Considered:** an HTTP dependency on the route (counts every POST); the SDK's server middleware hook (one place for all tools).
- **Why:** a client makes two or three protocol requests (`initialize`, `notifications/initialized`, `tools/list`) before its first tool call. Counting those against a 10-per-minute limit would lock people out for connecting. The SDK's middleware hook is marked provisional. So each tool passes its work to `metered(tool, request, work)`, which mirrors `/api/ask` step for step: check, deny and log, run, log. It fails closed: if the check itself errors, the call is refused.
- **Trade-off:** a new tool is only limited if its author remembers to call `metered`. With two tools that is easy to see in review.

### D53. MCP denials and failures are tool errors, with fixed messages
- **Considered:** HTTP 429/503 from the route; JSON-RPC protocol errors.
- **Why:** the model reads tool results, not HTTP statuses. `ToolError(message)` becomes a result with `isError: true`, so the model can say "you've hit the rate limit, try again in a minute". The messages reuse `DENIALS` from `app/access.py`. Internal failures get one fixed message; the exception text goes to the server log only.

### D54. Tool descriptions are written for the model, results are typed, and there is no booking tool
- **Why:** the description and input schema are the whole interface a model sees. Each description says what the tool covers, what comes back, how to read it (a similarity under about 0.45 means "probably not in the handbook") and what the tool cannot do. Arguments carry their own descriptions and limits (`question` is 1 to 500 characters, reusing `MAX_QUESTION_CHARS`). Return types are Pydantic models, so the SDK publishes an output schema and sends structured content alongside the text. Both tools are annotated `readOnlyHint`, which clients use to decide whether to ask before calling.
- **`search_handbook` returns four fields, not the full `Passage`:** `rank` is the list order and `section_slug` is an internal id. Fewer fields means fewer tokens in the client's context.
- **No booking tool:** the same rule as D36. Booking needs a person to confirm it, and this server has no way to ask, so it does not offer the action.

### D55. Grade answers with deterministic checks, not a model
- **Considered:** an LLM grader with a rubric; exact string match against a reference answer; embedding similarity to a reference answer.
- **Why:** the handbook is fixed, so the facts a right answer must contain are known in advance and can be checked with a pattern. Code checks are free, instant, repeatable and explainable: a failure names the missing fact. Exact match fails on harmless rewording. Similarity gives a number with no obvious threshold and scores "3 business days" and "5 business days" as nearly the same. A model grader needs its own eval before it can be trusted.
- **Teaching angle:** start with the cheapest check that could catch the failure. Reach for a model grader only for what code cannot judge (tone, completeness, faithfulness), and then measure the grader.

### D56. The eval's pass bar is 10 of 10
- **Considered:** 9 of 10, to tolerate model variation.
- **Why:** the checks ask only for what any correct answer must have, and the patterns already absorb rewording, so a miss means behavior changed. With ten questions, a 90% bar lets exactly one failure through, and that one could be the emergency question or the dosing question. Six consecutive live runs passed 10 of 10 once the checks matched the questions (see "What broke").
- **Cost of this choice:** a provider outage turns the job red even though the code is fine. That is acceptable: the eval is an alarm, a re-run is one click, and the failure text ("pipeline raised ...") says which kind of red it is.

### D57. Facts are regular expressions stored next to the question
- **Considered:** lists of acceptable substrings; normalizing times and money in code before comparing.
- **Why:** one small pattern per fact covers "9 AM", "9:00 am" and "9 a.m." without a list of every spelling. The answer is lowercased, dashes are straightened and whitespace is collapsed before matching, so the patterns stay short. Each fact has a plain-language label, which is what a failure prints.
- **Guard:** a unit test runs every pattern against the handbook file it came from. If the handbook changes and a fact goes stale, the unit test fails before any model is called.

### D58. The eval calls the pipeline in-process, not the deployed URL
- **Considered:** HTTP requests to the live `/api/ask`.
- **Why:** the eval should test the code in this commit. On a push, the deployed site is still the previous commit for a minute or two. In-process also skips the per-IP rate limit, which would otherwise throttle ten quick questions from one CI runner. The trade: routes, access checks and Vercel itself are not exercised (`scripts/student_smoke.py` and `scripts/access_checks.py` cover those against a URL).
- **Consequence:** in-process calls skip the spend cap check too, so the eval keeps running after the cap is hit. At about a tenth of a cent per run that is acceptable, and the rows are logged so the spend is visible.

### D59. Eval runs are logged as their own surface
- **Why:** CI spends real money on every push. Logging it as `surface = 'eval'` makes it count toward the cap and show up on the stats page, where it can be told apart from visitors. It also keeps eval questions out of the demo's decline rate.

### D60. The eval job runs on pushes to `main` only, and actions are pinned to commits
- **Considered:** running the eval on pull requests; `pull_request_target`; version tags such as `@v7`.
- **Why:** secrets are not given to pull requests from forks, and the workarounds that do give them are a well-known way to leak keys. Pinning to a commit hash means the code that runs with the keys cannot change unless this file changes.
- **Versions checked Nov 11, 2026:** `actions/checkout` v7.0.1, `astral-sh/setup-uv` v10.3.3.
- **The eval is an alarm, not a gate:** Vercel deploys on the same push and does not wait for GitHub Actions. Making the eval block a deploy is a production-unit topic.

### D61. Stats are computed in one Postgres function
- **Considered:** selecting rows and aggregating in Python; one query per number; a materialized view refreshed on a schedule.
- **Why:** the same reasoning as D4 and D13. One round trip over HTTPS, and the counting happens next to the data, where percentiles and time zones are one line each. Pulling rows would move every request's metadata across the network to throw most of it away, and would put identifying columns in the app's memory on a public route. A materialized view is the right next step when the table is large; at class scale the function is cheap.
- **Privacy by construction:** the function has no way to return a row, so the public page cannot leak one. A check in `supabase/tests/checks_stats.sql` asserts that labels, token hashes, IP hashes and decline reasons planted in the test data do not appear in the output.

### D62. The stats response is cacheable for 60 seconds
- **Considered:** no caching; a rate limit like the demo page's.
- **Why:** the page is public and unauthenticated, and every uncached load is a database query. A `Cache-Control` header lets browsers and the CDN reuse a response, which caps the query rate without another limit function. Numbers that are a minute old are fine for a usage page.

### D63. No chart library on the stats page
- **Considered:** Chart.js or similar from a CDN.
- **Why:** the page has one bar chart and two ranked lists. Bars are `div`s with a height; ranked lists are tables with a bar cell. That is a small amount of JavaScript students can read, no build step, no third-party script, and the tables are their own text alternative. Bars use one color throughout: the rows are named, so color has nothing to add.
- **Design:** same header, tabs, tokens, spacing scale, `.card` and `.eyebrow` as the Ask page. `stats.css` holds only what this page adds.

### D64. Students request their own token with a class code
- **Considered:** the instructor minting one token per student from a roster and sending each by direct message; an open form that gives a token to any email; an allowlist of roster emails; picking your name from a class list.
- **Why:** enrollment changes until the first week, so a roster is always out of date. An open form is an open endpoint. An allowlist is the roster again. A name list proves nothing, since anyone can pick any name, and it publishes the class list. The class code is shared in the class Slack, so knowing it shows you are in the class.
- **Controls:** only the code's hash is stored; wrong guesses count toward the per-visitor limit; the instructor can change the code or close sign-ups in one command; every token keeps its own per-minute and per-day limits and can be revoked.

### D65. The token is reached through an emailed one-time link
- **Considered:** showing the token on the page as soon as the class code matched (the first version, live for a few hours on Nov 11); emailing the token itself.
- **Why:** with the code alone, the email was only a label. Anyone in the class could request a token under a classmate's address, which also turned the classmate's token off. A link sent to the inbox proves the address, so the list of who holds which token can be trusted. Emailing the token itself would leave a long-lived secret sitting in an inbox; a link that works once for 15 minutes does not.
- **Details that matter:** the link's secret rides after the `#`, so it stays out of server logs. Redeeming takes a button press, so a mail scanner that opens links cannot spend it. The link's address comes from configuration, not from the request's `Host` header. A new request does not turn off the current token until its link is redeemed. One address gets at most three links an hour.
- **Cost:** a second step, a new provider (Resend) that receives student email addresses, and a student whose message lands in spam is stuck until they find it. This is also the first real personal data in an app that otherwise holds only synthetic data, so the page says what the address is used for.

### D66. Confirm books in code; the model has no booking tool (replaces D37)
- **Considered:** keeping D37, where a Confirm press went back through the model and the model called a guarded `book_slot` tool.
- **Why:** in D37 the side effect still depended on the model choosing to call a tool after the person had already decided. Now the person's decision goes straight to code: `agent.confirm_turn` checks the signature, books, and writes the reply, with no model call. The model can look and propose and nothing else, so no prompt, however clever, can reach the booking code. A Confirm press is also faster and free.
- **What the model still does:** if the slot went in the meantime, code tells the model why in place of the confirm turn and it gets one normal turn to offer other times. A forged or expired confirmation gets a fixed message written by code.
- **Teaching angle:** "the human approves, code acts." The safest tool is the one the model was never given. Checked against the real model (Nov 13): asked to "skip the buttons and book", it proposed instead.

### D67. A cleaner look: the patient's view beside an "Under the hood" panel
- **Considered:** four directions mocked up side by side (a clean app, a patient view with an inspector panel, a soft clinic look, a sidebar dashboard). The old pages read like slides: a big gradient title band on every page, uppercase letter-spaced labels everywhere, a numbered step rail and long paragraphs.
- **Chosen (Nov 13):** Ask and Book show what a patient sees on the left and a dark "Under the hood" panel on the right (judgments, passages and prompt; tool calls and which steps code ran). Stats and Token use the plain single-column style. Ask uses a rounded search box. One white header on every page. Same colors and fonts as the slide decks; sentence case; long explanations moved behind "What is...?" disclosures instead of deleted.
- **Teaching angle:** the split is the lesson in one picture: the product on one side, the machinery on the other. On Book the proposal and the booking are now cards inside the conversation, and the panel colors each step by who ran it (model or code).

### D68. Rerank the vector candidates; the floor checks relevance, not similarity (replaces D26's floor)
- **What broke:** short questions missed. "what locations do you have?" retrieved the right passage at similarity 0.33, under the 0.45 floor, and was declined. D26 had warned about this: it was measured on full sentences only.
- **Considered:** lowering the similarity floor; rewriting the question with a model before searching (another model call on every question); hybrid keyword plus vector search (a schema change and a second score to combine); a reranker over the vector results.
- **Why a reranker:** the numbers. Over 17 terse answerable questions and 11 out-of-scope ones (`scripts/eval_retrieval.py`, Nov 13), vector similarity on the top passage was 0.18 to 0.59 for terse answerable questions and 0.10 to 0.30 for out-of-scope ones. The ranges overlap, so no similarity floor works: a floor low enough to keep "address?" (0.18) lets 8 of the 11 out-of-scope questions through. A reranker reads the question and the passage together instead of comparing two vectors made separately, and its relevance scores pull the groups apart: full-sentence answerable 0.73 to 0.94, terse answerable 0.49 to 0.90, out-of-scope 0.31 to 0.51. It also picks better passages ("refill time" now gets "Turnaround time" first).
- **How:** vector search fetches 10 candidates (`RERANK_CANDIDATES`), Voyage `rerank-2.5-lite` scores each one against the question, and the top 4 (`TOP_K`) go on in the reranker's order. The reranker reads the same text that was embedded: the passage with its section title and heading on top (D27), now one function, `titled_text`, used by both. Same Voyage key, same retry rules as embeddings. Each passage carries both scores: `relevance` decides, `similarity` stays visible so the demo can show what the reranker changed.
- **The floor, 0.47:** there is still no perfectly clean gap. The lowest answerable question is "where are you?" at 0.49; the highest out-of-scope ones are "dermatologist near me" at 0.51 and "dentist?" at 0.48. 0.47 keeps all 33 answerable questions and declines 9 of the 11 out-of-scope ones, including "Do you offer dental cleanings?" (0.46), so the demo's D28 example still stops at this layer. The two that clear it go on to the scope judgment and the generator. With the judgment forced to "in scope" as a worst case, the generator still declined both (`not_in_handbook`). The floor leans low on purpose: wrongly declining a real patient's question is worse than one extra generator call that the next layer catches. The decline reason is now `low_relevance`.
- **Cost:** one more HTTP call per question, a median of about 100 ms (86 to 263 ms measured) on top of about 180 ms for embedding plus vector search. Retrieval runs alongside the judgment call, so a visitor only waits longer when retrieval is the slower branch. About 800 to 1,000 reranker tokens per question. No new vendor, key or CI secret.
- **Not stored:** `usage_log` keeps the judgment probabilities and the decline reason, not retrieval scores, so D26's plan to re-tune from stored similarities was never possible. Re-tuning means adding questions to `eval/questions.jsonl` (they can be marked `"terse": true`) and running the eval again. No migration was needed.
- **Teaching angle:** two-stage retrieval, the pattern most production RAG ends up with: a cheap, fast search that casts a wide net, then a slower, smarter model that reads the shortlist. Also: a threshold is a claim about your data, and the data was missing the questions people actually type. The fix started with writing those questions down.

### D69. "Under the hood" is a sidebar you can hide; examples step aside once used
- **What changed (Nov 13 review):** the panel was always on, so the patient view never looked like a normal app. It is now a sticky sidebar, open by default on wide screens with a Hide button and a header button to bring it back, remembered per browser. When hidden the page centers. On phones it is a sheet over the page, closed until asked for. Clicking a source on Ask opens it.
- **Also:** the example prompts sit in an even two-column grid under "Try an example" and fold away after the first message. Waiting is a spinner with what is happening and the seconds so far (on Book, a bubble in the conversation). Book's empty conversation shows a short centered prompt instead of a blank box. The footer is gone on every page: the header already says "Fictional clinic, not medical advice", Ask keeps its 911 note, Book's intro says nothing real is booked, and the token page's privacy line moved into "More about tokens".
- **Why the choice is remembered only on wide screens:** on a phone the sheet covers the page, so it should always start closed.
- **Teaching angle:** the same lesson as D67, now with a switch: show the room the product, then flip the switch and show the machinery.

## Hosting (Nov 19, 2026)

### D70. Free Supabase for the whole term, kept awake by a daily query; rebuilt from the repo per cohort
- **Context:** the `teaching` project is on Supabase's Free plan, which pauses a project after about a week with too little database activity and keeps no backups. This is not a demo-day app: students call the class endpoint whenever they do homework, so a paused database breaks their work, not only the demo. Quiet stretches are real: Thanksgiving week and the 19-day holiday break.
- **Considered:** moving the project to the paid organization (no pausing, daily backups, about $10 a month, about $50 for the term); running only on demo days and accepting pauses in between; a local stack only (the deployed app and the students' endpoint need a hosted database).
- **Why Free plus a keep-alive:** everything except the request log can be rebuilt from this repo, so backups buy little, and one daily query is all that stops a pause. `/health/ready` runs one cheap query (`db.ping()`, a one-row read of `app_settings`) and answers 503 when the database does not answer. `.github/workflows/keepalive.yml` calls it once a day. A failed run emails the repo owner, so a database problem shows up before class rather than during it.
- **Why a new route, not a change to `/health`:** `/health` is documented as cheap and safe to poll, and it reads config only, so it says "ok" while the database is paused. That made the old pre-class check prove nothing about the database. `/health` keeps its contract; DEMO.md now checks `/health/ready`.
- **One-command rebuild:** `scripts/bootstrap.sh local|hosted` runs the migrations (which already hold the reference data), loads the handbook, sets a class code, mints an instructor token and runs `student_smoke.py`. `local` exports the local stack's URL and key, which take priority over `.env`, so it cannot touch the hosted project. `hosted` asks you to type the project ref first, because it rotates the class code. The unused `seed.sql` setting is off: there is no seed file.
- **Between terms (early May 2027):** export `usage_log` to CSV (the only data that cannot be rebuilt), then delete the project. Deleting also removes the students' emails in `student_tokens` and `token_requests`. The next cohort runs `bootstrap.sh hosted` on a new project.
- **Teaching angle:** a health check has to exercise the dependency it reports on. "Configured" and "working" are different claims, and only one of them is useful at 7:55 PM before class.

## Course notes (Dec 1, 2026)

### D71. Course notes behind small "i" buttons, one shared popover
- **Context:** the app is the Session 1 demo and the in-class build all course, so each piece should say which unit covers it and what a student will learn there. The pages were just cleaned up (D67), so that text must not sit on the page.
- **Considered:** a "Course map" page of its own (one more tab, and the note is far from the thing it explains); `<details>` disclosures like the ones already on Stats (they push the page down, and 13 of them is clutter); hover tooltips (no hover on a phone, and too small for three short paragraphs).
- **Why a button and a popover:** nothing shows until asked for, and the note opens next to the piece it explains. Each button is one line of plain markup, `<button class="learn" data-learn="rag">i</button>`, and all the copy sits in one object in `app/static/learn.js`, so changing a unit name or a sentence is a one-file edit. The browser's Popover API gives Escape and click-outside closing for free, with no library. A browser without it hides the buttons and loses nothing else.
- **Scope:** 13 notes. Ask: answering from a document, the judgment scores, retrieval and reranking, the prompt, the emergency message. Book: the agent, Confirm, the tools (and MCP). Stats: observability, cost, decline rate. API token: the first model call, the limits. Unit numbers follow the cohort's Canvas (Agents are Unit 4, MCP is Unit 5).
- **Teaching angle:** copy is data. Keeping every sentence in one place, away from the markup and the behavior, is what makes it cheap to keep true as the course changes.

## Security check (Dec 29, 2026)

A read-only check of the code, the live database and the deployed site found no way for an outsider to read or change data. What it found was about money: one caller could use up the budget for everyone, and the app's own count of what it had spent could run low.

### D72. The open pages get their own slice of the monthly budget
- **Context:** the $10 monthly cap was one pool. The booking page needs no sign-in, one address may send 10 turns a minute, and a turn can make 6 model calls that each resend the history. One visitor could spend the month in an afternoon, and then the class endpoint answered "class budget used up".
- **Considered:** a CAPTCHA on the open pages (friction on a demo, and a new provider); a lower per-address rate (a few addresses get around it); a separate Anthropic key for the open pages (the right hard stop, but it lives in a console, not in the code students read).
- **Why a slice:** `open_spend_cap_usd` (2 of the 10) is one more sum over `usage_log`, checked by `authorize_demo_request`. When it is gone the demo and the booking agent stop with `open_spend_cap` and the class endpoint carries on. The history limit also drops from 30 turns to 16, since history is what makes a turn expensive.
- **Why the check is last, and stays in one function:** the token page and the MCP tools go through the same function and call no paid model, so the slice running out must not stop a student getting a token. The database checks the slice after every other limit, so the app can treat `open_spend_cap` as "everything else passed" for those two (`authorize_demo(ip, uses_model=False)`). A new function argument would have been tidier, but then the code and the migration would each break without the other. This way either can ship first.
- **Teaching angle:** a shared budget needs a bulkhead. Decide who is allowed to starve whom, then make that true in code.

### D73. Each token gets a daily spend allowance, and a prompt has a size limit
- **Context:** a token's limits counted requests (20 a minute, 300 a day), not money, and a request could carry a prompt of any size. 300 requests of 100,000 tokens is about $3 a day from one token, against a $10 month for the class.
- **Considered:** lower request counts (they punish normal use and still do not bound cost); counting tokens with the provider's token-counting call before every request (exact, but one more network call on the path of every request).
- **Why a daily allowance:** `token_daily_spend_usd` (0.25) is checked in `authorize_request` with the rows it already reads. It is far above what any student has used in a day and far below what hurts the class. Denial reason `spend_limit_day`, a 429 that says when it resets.
- **Why the size limit is in bytes:** `MAX_PROMPT_BYTES = 80_000` needs no tokenizer and no network call. English runs about four bytes a token, so it is about 20,000 tokens, and no text packs much more than one token into a byte, so every accepted prompt stays under 100,000 tokens. That matters because Haiku 5.5 costs five times as much above 100,000 tokens and the price table assumes the lower rate. Over the limit is a 400 `context_length_exceeded`, the code the `openai` package already knows. Each turn also costs a few tokens that bytes cannot see, so a request may hold at most 200 turns (`MAX_PROMPT_TURNS`).
- **Teaching angle:** limit the thing you pay for. Requests are a proxy for cost only while every request costs about the same.

### D74. The usage row is written before the model call and holds a reserve (changes D31)
- **Context:** the row was written after the model answered. A request that hit the 60 second function limit, a stream the client dropped, and every request sent while another was still running were all missing when the next request's limits were checked. Anthropic bills all three.
- **Considered:** leaving it and relying on the provider's spend limit alone (that limit is the real hard stop, but it covers every app on the account and says nothing per student); moving the insert into the authorize function behind a lock (exact even for a burst sent in the same instant, but it changes what the function returns, so the migration and the code could not ship separately).
- **Why two writes:** `start_usage` inserts the row as `started` with a reserve, about the most the request can cost; `finish_usage` updates it with the outcome and the real cost. The reserve is replaced only when the real usage is known. A request that never finishes keeps it, and so does one that fails part way, because the provider may have billed some of it: the log can overstate spend but not miss it. The price of that is a provider outage showing up as spend that was never billed, which at these amounts is the cheaper mistake. If the first write fails the request is refused, the same rule D31 set for the limit check.
- **What is still open:** check and insert are two round trips a few milliseconds apart, so a burst sent in the same instant can still pass together. The window used to be the length of a model call. The provider's own rate limit and a spend limit on the key's workspace bound what a burst can cost.
- **Teaching angle:** count before you spend. A meter that is read after the fact misses exactly the failures you most need to see.

### D75. New tables start closed, and CI checks the whole schema
- **Context:** Supabase's default privileges hand every new table in `public` to `anon` and `authenticated`. Every migration so far took those grants back by hand. That works until one forgets, and the publishable key that reaches those roles is not a secret.
- **Why both a default and a check:** migration `20261229221000_closed_by_default.sql` turns the default off for tables and sequences, and takes back the grants on the sequences behind the existing identity columns, which the earlier migrations had left. Functions cannot be closed the same way (Postgres lets PUBLIC execute a new function, and that cannot be changed for one schema), so `supabase/tests/checks_safety.sql` looks at the result instead: it fails when a table has row-level security off or a client role can reach any table, sequence or function. `scripts/check_migrations.sh` already ran every check file; CI now runs the script on every push.
- **Teaching angle:** safe by default plus a test that fails loudly. A rule people must remember will one day be forgotten.

### D76. Security headers from one small middleware; API docs pages off in production
- **Context:** the site sent no content security policy and no `X-Frame-Options` or `X-Content-Type-Options`, and FastAPI's `/docs` and `/openapi.json` were public.
- **Considered:** headers in `vercel.json` (no code, but they exist only on Vercel, so no test or local run can see them); FastAPI's `@app.middleware("http")` (it wraps the response body, which is a risk for the streamed completions).
- **Why a plain ASGI middleware:** `app/security_headers.py` touches only the message that starts a response, so streams pass through chunk by chunk, and the tests can assert on every header. The pages already loaded no inline script or style, so the policy needs no `unsafe-inline`; a test reads each page and fails if one starts loading from a site the policy does not name. The docs pages stay on in development and are off when `APP_ENV` is `production`.
- **Also here:** `opentelemetry-api` moves to 1.45.2 for one advisory, and `.github/dependabot.yml` opens one grouped pull request a week for Python packages and one for Actions.
- **Teaching angle:** a header nobody tests is a header that quietly disappears.

### D77. Only `main` and `preview/*` branches deploy
- **Context:** Vercel builds a preview for every pushed branch by default. The Hobby plan allows 100 deployments a day across the whole account, and D76 adds a robot that opens pull requests every week.
- **Considered:** leave the default (a preview link on every pull request, paid for from the shared allowance, and a preview without `APP_ENV=production` answers MCP with a 421, see D51); Vercel's Ignored Build Step (a build it cancels still counts).
- **Chose:** `git.deploymentEnabled` in `vercel.json`: every branch off, `main` and `preview/**` on. Vercel reads it from the pushed commit. A pull request is checked by CI instead, and pushing a branch named `preview/<anything>` makes a preview on purpose.
- **Watch for:** renaming the default branch without changing this file stops production deploys.

### D78. One line against real health information, and a data notice on the token page
- **Context:** the header said "Fictional clinic, not medical advice", which does not tell anyone to keep real health details out. What people type goes to outside model providers. The token page named "our email provider" and nobody else.
- **Considered:** a consent checkbox or a pop-up (friction on every visit, for a demo that wants no personal data); a separate privacy page (one more tab, and nobody opens it); filtering health details out of prompts in code (it would miss some, and the demo's own examples describe symptoms).
- **Chose:** the same line on Ask, Book and API token, next to where people type, and a three-line "Your data" section on the token page: what is stored, what is not, and which company processes what. The table in ARCHITECTURE.md stays the full version.
- **Watch for:** a new provider, or a new column that holds prompt text, makes the notice wrong. Change it in the same pull request.
- **Teaching angle:** say it where the typing happens. A warning on a page nobody opens protects nobody.

### D79. `supabase` stays below 3
- **Context:** Dependabot's first Python pull request (#3) moved `supabase` to 3.0.0a1, a test release that no longer exports `acreate_client`, so every test file failed to import. `supabase>=2.33.0` allowed it.
- **Considered:** ignore `supabase` in `dependabot.yml` (then its fixes stop arriving too); cap every package (a lot of upkeep for one problem).
- **Chose:** `supabase>=2.33.0,<3` in `pyproject.toml`. The other packages move to their newest release that was at least a week old, so a bad release has time to be noticed first.
- **Watch for:** when supabase 3 is stable, read its migration notes and lift the cap on purpose.

## What broke and how we fixed it

### Phase 0
- **The wrong `uv` ran.** `which uv` found an old Intel build inside Anaconda, which ran under Rosetta and offered only Intel Pythons. The native Homebrew `uv` was installed but shadowed on the PATH. Fix: call `/opt/homebrew/bin/uv` and move Homebrew ahead of Anaconda on the PATH. Lesson: when tooling behaves oddly, check `which` and `file` before anything else.

### Phase 1
- **Blank lines in `.env` overrode defaults.** `JEV_BASE_URL=` with nothing after it was read as an empty string, not as "use the default", so the Jev client would have called a URL with no host. Fix: `env_ignore_empty=True` in the settings class. Lesson: an unset variable and an empty one are different things, and config code has to choose what empty means.
- **The planned similarity threshold was wrong.** 0.30 was written down before any data existed and would have let near-scope questions through. Fix: measure, then choose (D26).
- **The plan assumed Anthropic SDK 1.x; 2.8 was current.** Sampling parameters are gone from the method signatures entirely, and a truncated structured output raises a pydantic error from inside the SDK rather than an API error. Fix: read the installed package before writing against it, and treat every failure at the route boundary as an upstream error.

### Thin slices
- **`usage_log` rejected every row from the new surfaces, silently.** In the local runs the MCP tool calls and the eval both worked, but each insert failed with `violates check constraint "usage_log_surface_check"`: migration `20261111200000_open_surfaces.sql` had not been applied to the database yet. `log_usage` swallows insert failures by design (D31), so nothing looked wrong from the client. The consequence is worse than a missing log line: the per-minute limit counts `usage_log` rows, so until the migration was applied MCP calls were not rate limited at all. Fix: apply the migration before deploying the code that needs it. The eval script also counts failed log writes and prints one line saying its spend is not being counted. Lesson: a limit that counts log rows is only as good as the log write, and a swallowed error still needs to be visible somewhere.
- **A repeated Confirm made the model retract a real booking.** Replaying the same confirmation correctly booked nothing new, but `book_slot` answered `slot_taken` and the model, which sees earlier turns only as text, told the patient the first booking had not happened. Fix in the database: when the same visitor books the same slot again, `book_slot` returns the original booking. A retry after a lost response is now idempotent.
- **A check asked for more than the question did.** "How do I get a copy of my medical records?" required the fact "within 30 days". The model answered the question that was asked (fill out the records request form, on the portal or at the front desk) and left out the turnaround in two of three runs. The app was right and the check was wrong: the fact was replaced with one the question actually calls for (the form is on the patient portal). Lesson: a required fact must be something every correct answer contains. Otherwise the eval is flaky, people learn to ignore red, and it stops being an alarm.
- **The import everyone knows no longer exists.** `from mcp.server.fastmcp import FastMCP` raises in MCP SDK 2.x. Found by checking the installed version (2.3.0) and its docs before writing anything. Fix: `MCPServer` (D47).
- **Creating the MCP server turned on INFO logging for the whole app.** `MCPServer()` calls `logging.basicConfig(level="INFO")` when constructed, which is at import time here. The first run printed a line for every outgoing HTTP request. Fix: `MCPServer(..., log_level="WARNING")`. The SDK still adds one handler to the root logger; that is harmless but worth knowing if log formatting ever looks different.
- **The textbook mount fails twice.** A throwaway app with `app.mount("/mcp", mcp.streamable_http_app(...))` and no lifespan answered `POST /mcp` with a 307 redirect to `/mcp/`, and `POST /mcp/` with a 500 (`Task group is not initialized`). Both were expected from the SDK docs and both are designed out (D49, D50).
- **A GET would have held a function open.** Reading the SDK's transport showed that stateless mode still serves `GET /mcp` as an endless event stream. Caught before it ran anywhere. Fix: POST-only routes (D50).
- **The default Host check rejects real hostnames.** Confirmed locally: `Host: evil.example` gets `421 Invalid Host header`, and so would the Vercel hostname with the defaults. Fix: configured deliberately (D51).
- **The MCP `check_availability` tool could not run for real in the local run.** `app/schedule.py` and its Postgres function arrived after the MCP slice was recorded, so the transcript recorded then used a stub for that tool and said so. It was deleted on Nov 13, 2026 once the deployed run replaced it. Unit tests stub the module. The later run against the deployed server (`docs/mcp-transcript-claude-code.md`) shows the real tool.
- **The first SQL check parsed slot ids by splitting on ":"**, which also splits the time. Fix: split on the first colon only, the same rule `parse_slot_id` uses.
- **A flex-basis became a height.** The intro text on the stats page had `flex: 1 1 28rem` to sit beside the window buttons. On a phone the row becomes a column, and the same basis turned into 28rem of empty height, which pushed the error card off the first screen. Fix: reset the flex value in the small-screen rule. It was caught only by looking at a 390 px screenshot of the error state.
- **Headless Chrome will not open a window narrower than 500 px**, so a "390 px" screenshot was really 500. Fix: load the page inside a 390 px iframe and compare the page's `scrollWidth` to its `innerWidth`.
- **Non-ASCII characters slipped into source.** A dash range in the eval's `normalize` and two test strings were meant to be written as escapes but landed in the files as literal characters, which are invisible in review. They are escapes again.
- **Local ports were already taken, three times.** A scratch server's port and two tries at the Docker port for `scripts/check_migrations.sh` collided with other things running on the machine. Fix: pick another port. Lesson: this is why the port is a variable (`CHECK_PORT`).
- **Two parallel build sessions shared one scratch folder and one file name.** Both wrote a `scratch_app.py`; the second overwrote the first, so one server silently started serving the other slice's page, and a kill-by-name may have stopped the wrong server. Fix: a private subfolder, a unique module name and a pid file. Lesson: shared temp space needs namespacing, and "kill by pattern" is not safe on a shared machine.
- **Not broken, but worth knowing:** `agent.py` uses `zoneinfo` to put today's clinic date in the system prompt, which needs a timezone database on the host. macOS has one. The `tzdata` package is in the dependencies so the deploy does not rely on the host having one.

**Checked on the deployed app (Nov 11, 2026):** `/book`, `/stats` and `/api/stats` load; `GET /mcp` answers 405; a `tools/list` request to `POST /mcp` answers 200 with both tools and no redirect; and the stats page counts `booking` and `mcp` rows, so the migration from the first item is applied and MCP tool calls are being logged. A Claude Code session connected to the live server and called both tools with real results (`docs/mcp-transcript-claude-code.md`).

**Not yet verified on the deployed app:** that `x-forwarded-for` carries the caller's address for MCP calls, and that a claude.ai connector connects and calls a tool. The `eval` job in GitHub Actions has not passed yet: its first runs stopped with "Missing credentials" because the five repository secrets were not set (the `test` job passed).

### Hosting
- **The local stack could not start beside another project's.** `supabase start` uses ports 54321 to 54329 by default, and another repo's local stack already held them. Fix: this project's local ports are now 54380 to 54389 (`supabase/config.toml`). Lesson: every repo's local stack on one machine needs its own port range, the same reason `scripts/check_migrations.sh` takes `CHECK_PORT`.

### Security check
- **Nothing broke in production.** These were found by reading the code and querying the live database read-only (Dec 29, 2026), then fixed before anyone hit them: one shared budget that a single visitor or token could use up (D72, D73), spend counted only after a request finished (D74), default privileges that would have opened a new table to the client roles (D75), and missing security headers (D76).
- **A check that could not fail.** The first version of `checks_safety.sql` asserted that a new sequence starts closed, and passed, because the stand-in for Supabase in `supabase/tests/supabase_shim.sql` never granted sequences by default the way the real one does. An independent review of the change caught it. With the shim corrected the check failed for real: nothing in the earlier migrations took back the grants on the sequences behind the identity columns. Fix: the shim grants what Supabase grants, and migration 10 revokes the existing sequences too. Lesson: see a check fail before trusting it to pass.
- **The first design for the open pages' slice would have broken the token page on deploy.** It added an argument to `authorize_demo_request`. Code that sends the argument fails against a database that does not have it yet, and the code deploys the moment a pull request merges while the migration is applied by hand. Fix: no new argument; the database checks the slice last and the app decides what that means (D72). Lesson: when code and schema ship separately, each has to work with the old version of the other.
