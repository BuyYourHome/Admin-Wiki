(() => {
  const byId = id => document.getElementById(id);
  const status = byId("wesAttentionStatus");
  const refresh = byId("wesAttentionRefresh");
  const text = (tag, value, className) => {
    const node = document.createElement(tag);
    node.textContent = value;
    if (className) node.className = className;
    return node;
  };

  const isRoom = value => typeof value === "string" && /^[A-Za-z0-9][A-Za-z0-9 .&()/,_-]{0,79}$/.test(value);
  const isMachine = value => typeof value === "string" && /^[A-Za-z0-9][A-Za-z0-9-]{0,62}$/.test(value);
  const isRef = value => typeof value === "string" && /^[a-f0-9]{16}$/.test(value);
  const workflowLabels = new Map([
    ["Queued", "Queued"], ["Delivery Attempted", "Delivery attempted"], ["Accepted", "Accepted"],
    ["Processing", "Processing"], ["InProgress", "In progress"], ["Exception", "Exception"],
    ["WaitingForWes", "Waiting for Wes"], ["AwaitingResult", "Waiting for a result"],
    ["Unverified", "Unverified"], ["Completed", "Completed"]
  ]);

  const easternDate = new Intl.DateTimeFormat("en-US", {
    timeZone: "America/New_York", month: "short", day: "numeric", year: "numeric"
  });
  const easternTime = new Intl.DateTimeFormat("en-US", {
    timeZone: "America/New_York", hour: "numeric", minute: "2-digit", timeZoneName: "short"
  });
  function transactionDate(item) {
    for (const [label, value] of [["Email received", item.decisionContext?.mail?.received],
      ["Request created", item.createdAt], ["Updated", item.updatedAt]]) {
      const time = typeof value === "string" ? Date.parse(value) : NaN;
      if (Number.isFinite(time)) return { label, time };
    }
    return { label: "Date unavailable", time: null };
  }
  function newestFirst(a, b) {
    return (transactionDate(b).time ?? -Infinity) - (transactionDate(a).time ?? -Infinity) || 0;
  }
  function dateHeader(item) {
    const { label, time } = transactionDate(item);
    const header = text("div", "", "wes-date");
    header.append(text("strong", time === null ? label : easternDate.format(time)));
    if (time !== null) header.append(text("span", label + " · " + easternTime.format(time)));
    return header;
  }

  function workflowRow(item) {
    const row = document.createElement("article");
    row.className = "wes-request";
    row.append(dateHeader(item));
    row.append(text("h4", [workflowLabels.get(item.status), item.ref].filter(Boolean).join(" · ")));
    row.append(text("p", [
      item.messages + (item.messages === 1 ? " message" : " messages"),
      "Started by " + (item.origin || "unknown room"), "Owner " + (item.owner || "unknown")
    ].join(" · "), "wes-request-meta"));
    if (item.next.length) row.append(text("p", "Next action with " + item.next.join(", ")));
    if (item.status === "Unverified" || !item.ref || !item.rootRoom || !item.machine) {
      row.append(text("p", "The original request could not be uniquely verified.", "wes-request-meta"));
      return row;
    }
    // The lookup is scoped to the original destination. The current owner or
    // next room may differ, so neither can safely substitute for that destination.
    const destination = item.rootRoom + " on " + item.machine;
    const prompt = 'Review only in the registered ' + destination + ' chat. Run Get-ProjectRoomWork.ps1 -ProjectRoom "' +
      item.rootRoom + '" -Reference ' + item.ref + '. Stop unless the original request is uniquely verified. ' +
      'Check linked messages and prior actions. Show Wes the originating email or document context, current owner, ' +
      'and any decision still needed. This review grants no authority to approve, send, retry, replay or change records.';
    const review = document.createElement("details");
    const field = document.createElement("textarea");
    field.readOnly = true;
    field.value = prompt;
    field.setAttribute("aria-label", "Review workflow " + item.ref + " in " + destination);
    const copy = text("button", "Copy review request");
    copy.type = "button";
    const outcome = text("p", "", "wes-request-meta");
    outcome.setAttribute("role", "status");
    copy.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(prompt);
        outcome.textContent = "Copied. Paste into " + destination + ". Nothing was sent or approved.";
      } catch {
        field.value = prompt;
        field.focus();
        field.select();
        outcome.textContent = "Copy the selected text. Nothing was sent or approved.";
      }
    });
    review.append(text("summary", "Review context in " + destination), field, copy, outcome);
    row.append(review);
    return row;
  }

  // Each attention view reuses its supplied snapshot, without extra reads. Message
  // counts and email approvals stay separate from these end-to-end workflows.
  function renderProjectRoomWorkflows(container, feed) {
    const panel = document.createElement("details");
    panel.className = "wes-deferred";
    const heading = text("summary", "Workflows · Status unknown");
    panel.append(heading);
    container.replaceChildren(panel);
    if (!["available", "partial"].includes(feed?.status) || !Array.isArray(feed.items)) {
      panel.append(text("p", "Workflow status is unavailable. Refresh requests to check again."));
      return;
    }
    const count = n => Number.isSafeInteger(n) && n >= 0;
    const groups = [
      { label: "Waiting for Wes", rows: [] }, { label: "For review", rows: [] },
      { label: "In progress", rows: [] }, { label: "Completed", rows: [] }
    ];
    const refs = new Map();
    for (const item of feed.items) {
      if (isRef(item?.ref)) refs.set(item.ref, (refs.get(item.ref) || 0) + 1);
    }
    let partial = feed.status === "partial" || feed.items.length !== feed.total || !count(feed.untracked);
    for (const item of feed.items) {
      if (!workflowLabels.has(item?.status) || typeof item.attention !== "boolean" ||
          !count(item.messages) || !item.messages || !Array.isArray(item.next) || !item.next.every(isRoom) ||
          ![item.origin, item.owner, item.rootRoom].every(name => name == null || isRoom(name)) ||
          (item.machine != null && !isMachine(item.machine)) ||
          (item.ref != null && refs.get(item.ref) !== 1)) {
        partial = true;
        continue;
      }
      if (item.status === "Unverified" || !item.ref || !item.origin || !item.owner || !item.rootRoom || !item.machine) {
        partial = true;
        groups[1].rows.push({ status: "Unverified", messages: item.messages, next: [] });
      } else if (item.status === "WaitingForWes" || item.next.includes("Wes")) groups[0].rows.push(item);
      else if (item.attention || ["Exception", "AwaitingResult"].includes(item.status)) groups[1].rows.push(item);
      else if (item.status === "Completed") groups[3].rows.push(item);
      else groups[2].rows.push(item);
    }
    partial ||= feed.completed !== groups[3].rows.length;
    const total = groups.reduce((sum, group) => sum + group.rows.length, 0);
    const summary = [partial ? "Workflows · Partial report (" + total + " shown)" : "Workflows · " + total + " tracked"];
    for (const group of groups) {
      if (!group.rows.length) continue;
      const section = document.createElement("details");
      summary.push(group.rows.length + " " + group.label[0].toLowerCase() + group.label.slice(1));
      section.append(text("summary", group.label + " (" + group.rows.length + ")"));
      let rendered = false;
      section.addEventListener("toggle", () => {
        if (!section.open || rendered) return;
        rendered = true;
        for (const item of group.rows.sort(newestFirst)) section.append(workflowRow(item));
      });
      panel.append(section);
    }
    heading.textContent = summary.join(" · ");
    const note = "Each workflow counts once across linked messages. Approval requests are counted separately.";
    const coverage = count(feed.untracked) ? " Untracked messages · " + feed.untracked : "";
    panel.append(text("p", (partial ? "Some records could not be verified. Counts may be incomplete. " : "") +
      note + coverage, "wes-request-meta"));
  }
  window.renderProjectRoomWorkflows = renderProjectRoomWorkflows;

  function renderGroups(target, items, decisions) {
    target.replaceChildren();
    const groups = new Map();
    items.forEach(item => {
      const room = item.destinationRoom || "Unassigned";
      if (!groups.has(room)) groups.set(room, []);
      groups.get(room).push(item);
    });
    for (const rows of groups.values()) rows.sort(newestFirst);
    [...groups.keys()].sort((a,b) => newestFirst(groups.get(a)[0], groups.get(b)[0]) || a.localeCompare(b)).forEach(room => {
      const section = document.createElement("details");
      section.open = room === "Email Monitor" && decisions;
      section.append(text("summary", `${room} (${groups.get(room).length})`));
      groups.get(room).forEach(item => {
        const row = document.createElement("article");
        row.className = "wes-request";
        row.append(dateHeader(item));
        if (decisions) {
          presentContext(row, item, room, true);
          const details = document.createElement("details");
          details.append(text("summary", "Details"), text("p", [item.state, item.destinationMachine, item.updatedAt, item.messageId].filter(Boolean).join(" · ")));
          row.append(details);
        } else {
          row.append(text("h4", item.reference || item.messageId));
          row.append(text("p", [item.state, item.destinationMachine].filter(Boolean).join(" · "), "wes-request-meta"));
          if (item.blocker) row.append(text("p", item.blocker));
          row.append(text("p", item.nextAction || "Owning Project Room review required."));
        }
        if (decisions && (!("workflowRef" in item) || (isRef(item.workflowRef) && isRoom(item.destinationRoom)))) {
          const review = document.createElement("button");
          review.type = "button";
          review.textContent = "Review request";
          const detail = document.createElement("div");
          detail.hidden = true;
          detail.append(text("p", "Awaiting confirmation in the owning chat. No approval or send has been recorded."));
          const request = item.workflowRef
            ? `only the unique match from Get-ProjectRoomWork.ps1 -ProjectRoom "${room}" -Reference ${item.workflowRef}`
            : item.emailApprovalId ? `email approval ${item.emailApprovalId}` : `central request ${item.messageId}`;
          const prompt = `Review ${request} in ${room} on ${item.destinationMachine || "its registered machine"}. Verify the current record and whether it is already resolved. Show the exact action, sender/recipients and attachment when applicable, and ask me a specific YES/NO question only if approval is genuinely required. Do not send, retry, or approve anything from this review request.`;
          const field = document.createElement("textarea");
          field.readOnly = true;
          field.value = prompt;
          field.setAttribute("aria-label", `Review request for ${item.messageId}`);
          detail.append(field);
          const copy = document.createElement("button");
          copy.type = "button";
          copy.textContent = "Copy review request";
          const outcome = text("p", "");
          outcome.setAttribute("role", "status");
          copy.addEventListener("click", async () => {
            try {
              await navigator.clipboard.writeText(prompt);
              outcome.textContent = `Copied. Awaiting review in ${room} on ${item.destinationMachine || "its registered machine"}.`;
            } catch {
              field.focus();
              field.select();
              outcome.textContent = "Clipboard unavailable. Request text selected; nothing was submitted.";
            }
          });
          detail.append(copy, outcome);
          review.setAttribute("aria-expanded", "false");
          review.addEventListener("click", () => {
            detail.hidden = !detail.hidden;
            review.setAttribute("aria-expanded", String(!detail.hidden));
          });
          row.append(review, detail);
        }
        section.append(row);
      });
      target.append(section);
    });
    if (!items.length) target.append(text("p", decisions ? "No separate message approvals or decisions in this snapshot." : "No blockers in the returned attention records."));
  }

  // Reuse the attention snapshot. Opening a room never polls a worker or a queue.
  function presentContext(row, item, room, decision) {
    const facts = item.decisionContext || {};
    const mail = facts.mail;
    const amount = /^\d+(\.\d{1,2})?$/.test(facts.amount)
      ? Number(facts.amount).toLocaleString("en-US", { style: "currency", currency: "USD" }) : facts.amount;
    const label = [facts.company, facts.project, facts.reference, amount].filter(Boolean).join(" · ");
    row.append(text("h4", mail?.subject || label || item.reference || item.reason || room));
    if (mail?.subject && label) row.append(text("p", label));
    if (mail?.subject) {
      const source = text("p", "");
      if (/^https:\/\/outlook\.(office365|office)\.com\/owa\/\?ItemID=[\w%+.~=/\-]+(&exvsurl=1)?&viewmodel=ReadMessage(Item)?$/i.test(mail.link)) {
        const link = text("a", "Open original email");
        link.href = mail.link;
        link.target = "_blank";
        link.rel = "noopener noreferrer";
        source.append(link);
      } else source.append(text("span", "Original link unavailable"));
      row.append(source);
      if (mail.summary) row.append(text("p", mail.summary));
    }
    const detail = [facts.blocker, item.blocker].find(value => typeof value === "string" && value.trim()) || "";
    if (detail && detail !== facts.question) {
      row.append(text("strong", "What the room reported"), text("p", detail));
    }
    if (!decision) return;
    if (facts.question && (mail?.summary || label || (detail && detail !== facts.question))) {
      row.append(text("strong", "Question on record"), text("p", facts.question));
    } else {
      row.append(text("strong", facts.question ? "Missing context · Source details unavailable" :
        "Missing context · No exact question recorded"));
      // A reported approval requirement is evidence of an issue, not permission.
      for (const sentence of detail.split(/[.;]\s+/)) {
        const approval = sentence.match(/^(.{2,120}) requires (?:explicit )?(?:Wes |your )?approval\b/i);
        const destination = sentence.match(/^(.{2,80}) has no approved accounting destination\b/i);
        if (approval) row.append(text("p", "For review only · Should " + room + " proceed with the " + approval[1] + "?"));
        if (destination) row.append(text("p", "For review only · Where should " + destination[1] + " be recorded?"));
      }
    }
    row.append(text("p", "Current status unverified. Ask " + room +
      " to confirm what still needs your decision before acting.", "wes-request-meta"));
  }

  function deferredStatus(summary, detail = "") {
    byId("wesDeferredSummary").textContent = `Deferred work · ${summary}`;
    byId("wesDeferredStatus").textContent = detail;
    byId("wesDeferredGroups").replaceChildren();
  }

  const reviewOptions = new Map([
    ["Investigate", ["Investigate", "Explain the blocker and the safest next step."]],
    ["ReviewResume", ["Review resumption", "Check whether the blocker has cleared and what resuming would do."]],
    ["RevisitLater", ["Revisit later", "Ask Wes for a reminder date and time in Eastern time."]],
    ["ReviewDismissal", ["Review dismissal", "Explain what would remain undone if Wes chose to dismiss this item."]],
    ["Instructions", ["Provide instructions", "Ask Wes for instructions in the owning chat after showing the context."]]
  ]);

  // Only the opaque reference and owner belong in a copied request.
  function addOwnerReview(row, { room, machine, ref, scope }, count) {
    if (count !== 1 || scope === "system" || !isRoom(room) || !isMachine(machine)) {
      row.append(text("p", "Review requires one message with a known owning room and machine.", "wes-request-meta"));
      return;
    }
    const owner = `${room} on ${machine}`;
    const controls = document.createElement("div");
    controls.className = "wes-owner-review";
    const choice = document.createElement("select");
    choice.setAttribute("aria-label", `Review with ${owner} for ${ref}`);
    const placeholder = text("option", "Choose a review…");
    placeholder.value = "";
    choice.append(placeholder);
    for (const [code, [label]] of reviewOptions) {
      const option = text("option", label);
      option.value = code;
      choice.append(option);
    }
    const field = document.createElement("textarea");
    field.readOnly = true;
    field.setAttribute("aria-label", `Review request for ${ref}`);
    const copy = text("button", "Copy review request");
    copy.type = "button";
    const outcome = text("p", "", "wes-request-meta");
    outcome.setAttribute("role", "status");
    const request = () => {
      const code = choice.value;
      if (!reviewOptions.has(code)) return "";
      const [, question] = reviewOptions.get(code);
      return `Review only for ${owner} (${code}). Resolve ref ${ref} with Get-ProjectRoomWork.ps1 -ProjectRoom "${room}" -Reference ${ref} in the registered owning chat. ` +
        "Stop if the owner or record is uncertain. Verify current state and prior actions. Show Wes the originating email or document context and the blocker. " +
        `${question} This request grants no authority. Do not act, retry, replay or release holds. ` +
        "Obtain any required YES/NO decision directly from Wes. Log a verified instruction once using his owner-chat turn. Use the deferral audit only on Accepted or Processing work with an active deferral.";
    };
    const preview = () => {
      field.value = request();
      copy.hidden = !field.value;
      field.hidden = true;
      outcome.textContent = "";
    };
    preview();
    choice.addEventListener("change", preview);
    copy.addEventListener("click", async () => {
      const prompt = request();
      if (!prompt) return;
      copy.disabled = choice.disabled = true;
      try {
        await navigator.clipboard.writeText(prompt);
        outcome.textContent = `Copied. Paste into ${owner}. Nothing was submitted or approved.`;
        field.hidden = true;
      } catch {
        field.value = prompt;
        field.hidden = false;
        field.focus();
        field.select();
        outcome.textContent = `Copy the selected text and paste into ${owner}. Nothing was submitted or approved.`;
      } finally {
        copy.disabled = choice.disabled = false;
      }
    });
    controls.append(choice, copy);
    row.append(controls, field, outcome);
  }

  function renderDeferrals(feed, snapshot) {
    if (!["available", "partial"].includes(feed?.status) || !Array.isArray(feed.items)) {
      deferredStatus("Status unknown", "The deferred work report is unavailable. Refresh requests to check again.");
      return;
    }
    const priority = { system: "System issue", "time-sensitive": "Time-sensitive", routine: "Routine" };
    const scope = { item: "One message", destination: "Destination", system: "System-wide" };
    const date = value => {
      const time = typeof value === "string" ? Date.parse(value) : NaN;
      return Number.isFinite(time) ? time : null;
    };
    const asOf = date(snapshot) ?? Date.now();
    const age = created => {
      if (created === null || created > asOf) return "unknown";
      const minutes = Math.floor((asOf - created) / 60000);
      if (minutes < 1) return "under 1 min";
      if (minutes < 60) return `${minutes} min`;
      if (minutes < 1440) return `${Math.floor(minutes / 60)}h`;
      return `${Math.floor(minutes / 1440)}d ${Math.floor(minutes / 60) % 24}h`;
    };
    const eastern = new Intl.DateTimeFormat("en-US", {
      timeZone: "America/New_York", month: "short", day: "numeric", year: "numeric",
      hour: "numeric", minute: "2-digit", timeZoneName: "short"
    });
    const groups = new Map();
    let total = 0, urgent = 0, system = 0;
    let partial = feed.status === "partial";
    for (const item of feed.items) {
      const count = item?.count ?? 1;
      if (!item || !["room", "reason", "nextAction"].every(key => typeof item[key] === "string" && item[key].trim()) ||
          (item.machine != null && typeof item.machine !== "string") ||
          !isRef(item.ref) ||
          !Object.hasOwn(priority, item.priority) || !Object.hasOwn(scope, item.scope) ||
          !Number.isSafeInteger(count) || count < 1) {
        partial = true;
        continue;
      }
      const created = date(item.createdAt), due = date(item.dueAt);
      if ((item.createdAt != null && created === null) || (item.dueAt != null && due === null)) partial = true;
      if (!groups.has(item.room)) groups.set(item.room, { room: item.room, rows: [], count: 0 });
      const group = groups.get(item.room);
      group.rows.push({ item, created, due, count });
      group.count += count;
      total += count;
      if (item.priority === "time-sensitive") urgent += count;
      if (item.priority === "system") system += count;
    }
    partial ||= total !== feed.total;
    const summary = [partial ? `Partial report (${total} shown)` : `${total} message${total === 1 ? "" : "s"}`];
    if (system) summary.push(`${system} system issue${system === 1 ? "" : "s"}`);
    if (urgent) summary.push(`${urgent} time-sensitive`);
    deferredStatus(summary.join(" · "), partial
      ? "Some records could not be verified. These counts may be incomplete."
      : total ? "Newest first within each room. All times Eastern. Copying sends and approves nothing."
        : "No deferred work was reported at this snapshot.");

    const rank = { system: 0, "time-sensitive": 1, routine: 2 };
    const compare = (a, b) => newestFirst(a.item, b.item) || rank[a.item.priority] - rank[b.item.priority] ||
      (a.due ?? Infinity) - (b.due ?? Infinity);
    const rooms = [...groups.values()];
    rooms.forEach(group => group.rows.sort(compare));
    rooms.sort((a, b) => compare(a.rows[0], b.rows[0]) || a.room.localeCompare(b.room));
    for (const group of rooms) {
      const section = document.createElement("details");
      const latest = transactionDate(group.rows[0].item).time;
      const heading = text("summary", group.room + " (" + group.count + ") · " +
        (latest === null ? "Date unavailable" : "Newest " + easternDate.format(latest)));
      const top = group.rows.reduce((best, {item}) => rank[item.priority] < rank[best] ? item.priority : best, "routine");
      if (top !== "routine") heading.append(text("span", ` · ${priority[top]}`, "wes-priority"));
      section.append(heading);
      let rendered = false;
      section.addEventListener("toggle", () => {
        if (!section.open || rendered) return;
        rendered = true;
        for (const { item, created, due, count } of group.rows) {
          const row = document.createElement("article");
          row.className = "wes-request";
          row.append(dateHeader(item));
          const decision = item.reason === "Decision pending";
          if (decision || item.decisionContext) presentContext(row, item, group.room, decision);
          else row.append(text("h4", item.reason));
          const timing = [priority[item.priority], `Age ${age(created)}`];
          if (due !== null) timing.push(`Due ${eastern.format(due)}`);
          row.append(text("p", timing.join(" · "), item.priority === "routine" ? "" : "wes-priority"));
          if (!decision) row.append(text("p", item.nextAction));
          const coverage = count > 1 ? `${scope[item.scope]} · ${count} messages` : scope[item.scope];
          const details = document.createElement("details");
          details.append(text("summary", "Details & review options"),
            text("p", [item.reason, coverage, item.machine || "Machine unknown", "Ref " + item.ref].join(" · "), "wes-request-meta"));
          addOwnerReview(details, item, count);
          row.append(details);
          section.append(row);
        }
      });
      byId("wesDeferredGroups").append(section);
    }
  }

  async function load() {
    refresh.disabled = true;
    status.textContent = "Checking current attention records...";
    const workflows = byId("wesWorkflows");
    workflows.replaceChildren(text("p", "Checking workflows…"));
    deferredStatus("Checking status…");
    const approvedSection = byId("wesApprovedSection");
    const feedStatus = byId("wesEmailApprovalStatus");
    approvedSection.hidden = true;
    feedStatus.hidden = true;
    byId("wesAttentionGroups").replaceChildren();
    byId("wesApprovedGroups").replaceChildren();
    byId("wesSystemGroups").replaceChildren();
    try {
      const response = await fetch("__dashboard-transaction-attention", { cache: "no-store", headers: { Accept: "application/json" } });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const data = await response.json();
      if (data.ok !== true || !Array.isArray(data.items)) throw new Error("Invalid attention response");
      const decisions = data.items.filter(item => item.classification === "wes-decision");
      const approved = data.items.filter(item => item.classification === "approved-awaiting-send");
      const blockers = data.items.filter(item => !["wes-decision", "approved-awaiting-send"].includes(item.classification));
      renderGroups(byId("wesAttentionGroups"), decisions, true);
      if (approved.length) {
        renderGroups(byId("wesApprovedGroups"), approved, false);
        byId("wesApprovedGroups").querySelector("details").open = true;
        byId("wesApprovedSummary").textContent = `Approved, awaiting send (${approved.length})`;
        approvedSection.hidden = false;
      }
      renderGroups(byId("wesSystemGroups"), blockers, false);
      byId("wesSystemSummary").textContent = `System and workflow blockers (${blockers.length})`;
      status.textContent = `Message approvals and requests · ${decisions.length} pending decision${decisions.length === 1 ? "" : "s"} | Workflows counted separately | Snapshot ${data.generatedAtUtc || "time unavailable"}`;
      if (data.emailApprovalFeed !== "available") {
        feedStatus.textContent = data.emailApprovalFeed === "not-initialized"
          ? "Email approval tracking has not reported any status yet. This does not confirm that there are no approvals."
          : "Email approval tracking is unavailable. Some decisions or approved sends may be missing.";
        feedStatus.hidden = false;
      }
      // A missing or malformed optional feed must not hide approval requests.
      try {
        renderProjectRoomWorkflows(workflows, data.workflows);
      } catch {
        renderProjectRoomWorkflows(workflows, null);
      }
      try {
        renderDeferrals(data.deferrals, data.generatedAtUtc);
      } catch {
        deferredStatus("Status unknown", "The deferred work report could not be displayed.");
      }
    } catch (error) {
      renderProjectRoomWorkflows(workflows, null);
      deferredStatus("Status unknown", "The attention service is unavailable.");
      status.textContent = `Requests unavailable: ${error.message}. Queue status is unknown, not empty.`;
      byId("wesSystemSummary").textContent = "System and workflow blockers (unavailable)";
    } finally {
      refresh.disabled = false;
    }
  }
  refresh.addEventListener("click", load);
  load();
})();
