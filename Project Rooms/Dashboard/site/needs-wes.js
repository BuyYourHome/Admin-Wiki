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

  function renderGroups(target, items, decisions) {
    target.replaceChildren();
    const groups = new Map();
    items.forEach(item => {
      const room = item.destinationRoom || "Unassigned";
      if (!groups.has(room)) groups.set(room, []);
      groups.get(room).push(item);
    });
    [...groups.keys()].sort().forEach(room => {
      const section = document.createElement("details");
      section.open = room === "Email Monitor" && decisions;
      section.append(text("summary", `${room} (${groups.get(room).length})`));
      groups.get(room).forEach(item => {
        const row = document.createElement("article");
        row.className = "wes-request";
        row.append(text("h4", item.reference || item.messageId));
        row.append(text("p", `${item.state} | ${item.destinationMachine || "Machine unverified"} | Updated ${item.updatedAt || "unknown"}`, "wes-request-meta"));
        const decisionDetail = item.exactDecision || item.blocker;
        if (decisionDetail) row.append(text("p", decisionDetail));
        row.append(text("p", item.nextAction || "Owning Project Room review required."));
        if (decisions) {
          const review = document.createElement("button");
          review.type = "button";
          review.textContent = "Review request";
          const detail = document.createElement("div");
          detail.hidden = true;
          detail.append(text("p", "Awaiting confirmation in the owning chat. No approval or send has been recorded."));
          const request = item.emailApprovalId ? `email approval ${item.emailApprovalId}` : `central request ${item.messageId}`;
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
    if (!items.length) target.append(text("p", decisions ? "No pending decisions in the returned attention records." : "No blockers in the returned attention records."));
  }

  // Reuse the attention snapshot. Opening a room never polls a worker or a queue.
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
    if (count !== 1 || scope === "system" || !/^[A-Za-z0-9][A-Za-z0-9 .&()/,_-]{0,79}$/.test(room) ||
        !machine || !/^[A-Za-z0-9][A-Za-z0-9-]{0,62}$/.test(machine)) {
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
      copy.hidden = field.hidden = !field.value;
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
      } catch {
        field.value = prompt;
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
          typeof item.ref !== "string" || !/^[a-f0-9]{16}$/.test(item.ref) ||
          !Object.hasOwn(priority, item.priority) || !Object.hasOwn(scope, item.scope) ||
          !Number.isSafeInteger(count) || count < 1) {
        partial = true;
        continue;
      }
      const created = date(item.createdAt), due = date(item.dueAt);
      if ((item.createdAt != null && created === null) || (item.dueAt != null && due === null)) partial = true;
      if (!groups.has(item.room)) groups.set(item.room, { room: item.room, rows: [], count: 0, oldest: Infinity });
      const group = groups.get(item.room);
      group.rows.push({ item, created, due, count });
      group.count += count;
      group.oldest = created === null || group.oldest === null ? null : Math.min(group.oldest, created);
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
      : total ? "Expand a room and choose a review to copy into the owning chat. Copying sends and approves nothing."
        : "No deferred work was reported at this snapshot.");

    const rank = { system: 0, "time-sensitive": 1, routine: 2 };
    const compare = (a, b) => rank[a.item.priority] - rank[b.item.priority] ||
      (a.due ?? Infinity) - (b.due ?? Infinity) || (a.created ?? Infinity) - (b.created ?? Infinity);
    const rooms = [...groups.values()];
    rooms.forEach(group => group.rows.sort(compare));
    rooms.sort((a, b) => compare(a.rows[0], b.rows[0]) || a.room.localeCompare(b.room));
    for (const group of rooms) {
      const section = document.createElement("details");
      const heading = text("summary", `${group.room} (${group.count}) · Oldest age ${age(group.oldest)}`);
      const top = group.rows[0].item.priority;
      if (top !== "routine") heading.append(text("span", ` · ${priority[top]}`, "wes-priority"));
      section.append(heading);
      let rendered = false;
      section.addEventListener("toggle", () => {
        if (!section.open || rendered) return;
        rendered = true;
        for (const { item, created, due, count } of group.rows) {
          const row = document.createElement("article");
          row.className = "wes-request";
          row.append(text("h4", item.reason));
          const timing = [priority[item.priority], `Age ${age(created)}`];
          if (due !== null) timing.push(`Due ${eastern.format(due)}`);
          row.append(text("p", timing.join(" · "), item.priority === "routine" ? "" : "wes-priority"));
          row.append(text("p", item.nextAction));
          const coverage = count > 1 ? `${scope[item.scope]} · ${count} messages` : scope[item.scope];
          row.append(text("p", `${coverage} · ${item.machine || "Machine unknown"} · Ref ${item.ref}`, "wes-request-meta"));
          addOwnerReview(row, item, count);
          section.append(row);
        }
      });
      byId("wesDeferredGroups").append(section);
    }
  }

  async function load() {
    refresh.disabled = true;
    status.textContent = "Checking current attention records...";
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
      status.textContent = `${decisions.length} pending decision${decisions.length === 1 ? "" : "s"} | Snapshot ${data.generatedAtUtc || "time unavailable"}`;
      if (data.emailApprovalFeed !== "available") {
        feedStatus.textContent = data.emailApprovalFeed === "not-initialized"
          ? "Email approval tracking has not reported any status yet. This does not confirm that there are no approvals."
          : "Email approval tracking is unavailable. Some decisions or approved sends may be missing.";
        feedStatus.hidden = false;
      }
      // A missing or malformed deferral feed must not hide approval requests.
      try {
        renderDeferrals(data.deferrals, data.generatedAtUtc);
      } catch {
        deferredStatus("Status unknown", "The deferred work report could not be displayed.");
      }
    } catch (error) {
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
