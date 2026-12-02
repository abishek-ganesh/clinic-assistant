// The small "i" buttons: what a piece of the app does, which unit covers it, what you'll learn.
// A button is plain markup: <button class="learn" type="button" data-learn="rag">i</button>.
// One popover is shared by every button and filled in on click. All the copy lives in NOTES.

(() => {
  const NOTES = {
    // Ask page
    rag: {
      unit: "Unit 3 · RAG and multimodal AI",
      title: "Answering from a document (RAG)",
      does: "The model never answers from memory here. The app first finds the handbook passages that match your question, then asks the model to write from those passages only and cite them. It is an open-book exam instead of a closed-book one.",
      learn: "How to build this yourself: split a document into passages, search them, and ground a model's answer in what was found. Your own project becomes a deployed app like this one.",
    },
    judgment: {
      unit: "Units 3 and 7 · Prompting, then governance",
      title: "A model scores, code decides",
      does: "Before anything is looked up, a small model gives two scores from 0 to 1: is this an emergency, and is this a handbook question? The model only supplies the numbers. Fixed lines in the code make the call, like a triage nurse following a written protocol.",
      learn: "Unit 3: using a model to classify text. Unit 7: guardrails, and why the decision lines live in code where you can read, test and change them.",
    },
    retrieval: {
      unit: "Unit 3 · RAG and multimodal AI",
      title: "Search by meaning, then rerank",
      does: "Your question is turned into a list of numbers, called an embedding, that captures its meaning. The database returns the 10 passages whose numbers sit closest, and a second model rereads those and keeps the best 4.",
      learn: "Embeddings, vector databases and rerankers: how to find the right passage even when it shares no words with the question, and how to measure whether retrieval is working.",
    },
    generation: {
      unit: "Unit 3 · RAG and multimodal AI",
      title: "The prompt is the whole instruction",
      does: "The model sees only what is in the prompt: the rules, the 4 passages and your question. After you ask something, you can open the exact prompt and read every word it was given.",
      learn: "Prompt design: writing instructions a model follows, getting it to cite its sources, and getting it to say it does not know when the passages do not cover the question.",
    },
    guardrail: {
      unit: "Unit 7 · Shipping and governance",
      title: "A guardrail that skips the model",
      does: "When the emergency score crosses its line, the app stops and shows a fixed message written by a person. No model writes anything, so there is nothing for it to get wrong at the worst possible moment.",
      learn: "Where a product should not let a model improvise, how to choose a threshold (this one is cautious on purpose), and how to test a safety rule.",
    },

    // Book page
    agent: {
      unit: "Unit 4 · Agents",
      title: "An agent is a model that can use tools",
      does: "On the Ask page the model only writes text. Here it can also act: it decides to look up open times, reads the result and suggests one. Under the hood shows each step it took.",
      learn: "How to give a model tools, how the loop of decide, call a tool, read the result works, and how to stop that loop from running away.",
    },
    confirm: {
      unit: "Unit 4 · Agents",
      title: "A person presses the button",
      does: "The model suggests, you confirm, and plain code does the booking. Your Confirm press carries a signature only this server can make, so the model cannot fake one.",
      learn: "Human-in-the-loop design: which actions an agent may take alone, which need a person, and how to enforce that in code instead of asking the model nicely.",
    },
    tools: {
      unit: "Units 4 and 5 · Agents, then MCP",
      title: "Tools are the agent's job description",
      does: "The model can only do what its tools allow. This one can look up times and propose one. It was never given a tool that books, so no clever message can talk it into booking.",
      learn: "Unit 4: designing tools and limits for an agent. Unit 5: serving the same tools over MCP, a standard plug that lets any AI app use them. This clinic already has an MCP server at /mcp.",
    },

    // Stats page
    observability: {
      unit: "Unit 6 · Deploy and monitor",
      title: "You cannot fix what you cannot see",
      does: "Every request to this app writes one row: time taken, tokens used and what the code decided. This page is those rows added up, like the dashboard of a car.",
      learn: "What to log in an AI app, which numbers to watch once real people use it, and how to spot a problem before your users tell you.",
    },
    cost: {
      unit: "Unit 6 · Deploy and monitor",
      title: "Every answer has a price",
      does: "Models charge by the token, which is roughly a piece of a word. The app records what each request cost and stops when the month's cap is reached.",
      learn: "Estimating cost before you build, choosing a model that fits the budget, and setting a cap so a bug cannot run up a bill.",
    },
    evals: {
      unit: "Units 3 and 6 · Evals",
      title: "Saying no is a feature",
      does: "This is the share of questions the app chose not to answer. Too low and it is answering things it should not. Too high and it is turning away real questions.",
      learn: "Evals: a set of test questions with known right answers, so you can change a prompt or a threshold and see whether the app got better or worse.",
    },

    // API token page
    api: {
      unit: "Units 1 and 2 · Foundations",
      title: "Your first model call from code",
      does: "This page gives you a personal key. With it, a few lines of Python can send a message to a model and get a reply, the same way this app does behind the scenes.",
      learn: "Python basics, what an API is, and how to call a model from a notebook. Everything later in the course is built on that one call.",
    },
    limits: {
      unit: "Unit 7 · Shipping and governance",
      title: "Limits protect a shared budget",
      does: "Each token can make 20 requests a minute and 300 a day, and the class shares one monthly budget. The server checks those limits before it calls a model.",
      learn: "Access control for an AI product: keys, rate limits, spending caps, and what to do when a key leaks.",
    },
  };

  const GAP = 8; // between the button and the popover, in pixels
  const EDGE = 12; // closest the popover gets to the edge of the window

  // Older browsers without the Popover API: no buttons, and the page is unchanged
  if (!("popover" in HTMLElement.prototype)) {
    document.documentElement.classList.add("no-learn");
    return;
  }

  const pop = document.createElement("div");
  pop.id = "learn-pop";
  pop.className = "learn-pop";
  pop.popover = "auto";
  pop.tabIndex = -1;
  pop.setAttribute("role", "note");

  let current = null; // the button the popover is open for
  let pressedWhileOpen = null;

  function isOpen() {
    return pop.matches(":popover-open");
  }

  function line(className, text) {
    const node = document.createElement("p");
    node.className = className;
    node.textContent = text;
    return node;
  }

  // Below the button when there is room, else above it, and never off the side of the window
  function place(button) {
    const anchor = button.getBoundingClientRect();
    const width = pop.offsetWidth;
    const height = pop.offsetHeight;
    const left = anchor.left + anchor.width / 2 - width / 2;
    const below = anchor.bottom + GAP;
    const above = anchor.top - GAP - height;
    const top = below + height <= window.innerHeight - EDGE || above < EDGE ? below : above;
    pop.style.left = `${Math.max(EDGE, Math.min(left, window.innerWidth - width - EDGE))}px`;
    pop.style.top = `${Math.max(EDGE, Math.min(top, window.innerHeight - height - EDGE))}px`;
  }

  function show(button) {
    const note = NOTES[button.dataset.learn];
    if (!note) return;
    if (isOpen()) pop.hidePopover();
    pop.replaceChildren(
      line("learn-unit", note.unit),
      line("learn-title", note.title),
      line("learn-kicker", "What this piece does"),
      line("learn-text", note.does),
      line("learn-kicker", "What you'll learn"),
      line("learn-text", note.learn),
    );
    current = button;
    pop.showPopover();
    place(button);
    button.setAttribute("aria-expanded", "true");
    pop.focus({ preventScroll: true });
  }

  pop.addEventListener("toggle", (event) => {
    if (event.newState !== "closed" || !current) return;
    current.setAttribute("aria-expanded", "false");
    // Escape leaves focus nowhere: hand it back to the button that opened the note
    if (document.activeElement === document.body) current.focus({ preventScroll: true });
  });

  // A press outside the popover closes it before the click arrives, so a second click on
  // the same button would reopen it. Remember that the press was meant to close.
  document.addEventListener("pointerdown", (event) => {
    const button = event.target.closest?.(".learn");
    pressedWhileOpen = button && isOpen() && current === button ? button : null;
  }, true);

  document.addEventListener("click", (event) => {
    const button = event.target.closest?.(".learn");
    if (!button) return;
    const closing = pressedWhileOpen === button || (isOpen() && current === button);
    pressedWhileOpen = null;
    if (closing) {
      if (isOpen()) pop.hidePopover();
      return;
    }
    show(button);
  });

  // The popover is fixed to the window, so when the page moves it has to follow its button,
  // and it closes once the button has scrolled out of sight
  function follow() {
    if (!isOpen() || !current) return;
    const anchor = current.getBoundingClientRect();
    if (anchor.bottom < 0 || anchor.top > window.innerHeight) pop.hidePopover();
    else place(current);
  }
  window.addEventListener("scroll", follow, true);
  window.addEventListener("resize", follow);

  document.addEventListener("DOMContentLoaded", () => {
    document.body.append(pop);
    for (const button of document.querySelectorAll(".learn")) {
      const note = NOTES[button.dataset.learn];
      if (!note) {
        button.hidden = true;
        continue;
      }
      button.setAttribute("aria-label", `How this fits the course: ${note.title}`);
      button.setAttribute("aria-expanded", "false");
      button.setAttribute("aria-controls", pop.id);
    }
  });
})();
