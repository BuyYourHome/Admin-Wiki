const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

class Element {
  constructor(tag) {
    this.tag = tag;
    this.children = [];
    this.listeners = {};
    this.textContent = '';
  }
  append(...items) { this.children.push(...items); }
  replaceChildren() { this.children = []; }
  querySelector(tag) { return this.children.find(child => child.tag === tag); }
  addEventListener(name, fn) { this.listeners[name] = fn; }
  setAttribute() {}
  focus() { this.focused = true; }
  select() { this.selected = true; }
  *descendants() {
    for (const child of this.children) {
      yield child;
      yield* child.descendants();
    }
  }
}

(async () => {
  const site = path.join(__dirname, '../../site');
  const html = fs.readFileSync(path.join(site, 'index.html'), 'utf8');
  const nodes = Object.fromEntries([...html.matchAll(/\bid="(wes\w+)"/g)].map(([, id]) => [id, new Element('root')]));
  const item = (classification, state) => ({
    classification, state, messageId: classification, emailApprovalId: classification,
    destinationRoom: 'Email Monitor', destinationMachine: 'OFFICEASSIST'
  });
  let data = {
    ok: true, emailApprovalFeed: 'available', items: [
      item('wes-decision', 'Approval needed'),
      item('approved-awaiting-send', 'Approved, awaiting send'),
      item('system-blocker', 'Email send blocked')
    ]
  };
  let reads = 0;
  const copies = [];
  const clipboard = { writeText: async value => { copies.push(value); } };
  vm.runInNewContext(fs.readFileSync(path.join(site, 'needs-wes.js'), 'utf8'), {
    navigator: { clipboard },
    document: { getElementById: id => nodes[id], createElement: tag => new Element(tag) },
    fetch: async (route, options) => {
      reads++;
      assert.equal(route, '__dashboard-transaction-attention');
      assert.equal(options.method, undefined, 'Dashboard status is read-only');
      return data ? { ok: true, json: async () => data } : { ok: false, status: 503 };
    }
  });
  await new Promise(resolve => setImmediate(resolve));

  const descendants = id => [...nodes[id].descendants()];
  assert.match(nodes.wesAttentionStatus.textContent, /1 pending decision\b/);
  assert.equal(nodes.wesApprovedSection.hidden, false);
  assert.equal(nodes.wesApprovedSummary.textContent, 'Approved, awaiting send (1)');
  assert.equal(nodes.wesSystemSummary.textContent, 'System and workflow blockers (1)');
  assert.match(descendants('wesAttentionGroups').find(node => node.tag === 'textarea').value, /Review email approval wes-decision/);
  for (const target of ['wesApprovedGroups', 'wesSystemGroups']) {
    assert.ok(descendants(target).every(node => node.tag !== 'button'));
  }

  // Older hosts may still have the approval feed but no deferred-work report.
  assert.match(nodes.wesDeferredSummary.textContent, /unknown/);
  const deferred = {
    room: 'Sample Room', machine: 'FIXTURE', ref: '0123456789abcdef', reason: 'Source missing',
    priority: 'routine', scope: 'item', createdAt: '2026-12-18T06:30:00Z', dueAt: null,
    nextAction: 'Check the source in the owning room.', payload: 'private fixture text',
    outlook_link: 'https://example.invalid/private', message_id: 'raw-transaction-name'
  };
  const urgent = {
    ...deferred, priority: 'time-sensitive', ref: '1111111111111111', reason: 'Check deadline',
    createdAt: '2026-12-22T07:30:00Z', dueAt: '2026-12-22T15:05:00Z'
  };
  const hostIssue = {
    ...deferred, priority: 'system', ref: '2222222222222222', scope: 'system',
    room: 'Other Room', reason: 'Host unavailable', createdAt: null, count: 2
  };
  data.generatedAtUtc = '2026-12-22T08:30:00Z';
  data.deferrals = { status: 'available', total: 4, items: [deferred, urgent, hostIssue] };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(nodes.wesDeferredSummary.textContent, /4 messages.*1 time-sensitive/);
  assert.match(nodes.wesAttentionStatus.textContent, /1 pending decision\b/);
  assert.equal(nodes.wesApprovedSection.hidden, false);
  const rooms = nodes.wesDeferredGroups.children;
  assert.equal(rooms.length, 2);
  assert.match(rooms[0].children[0].textContent, /Other Room \(2\).*unknown/);
  assert.match(rooms[1].children[0].textContent, /Sample Room \(2\).*4d 2h/);
  assert.equal(rooms[1].children.length, 1, 'Large lists render only when expanded');
  for (const room of rooms) {
    for (const open of [true, false, true]) {
      room.open = open;
      room.listeners.toggle();
    }
  }
  assert.equal(reads, 2, 'One request per refresh, none on room expansion');
  const deferredNodes = descendants('wesDeferredGroups');
  assert.equal(deferredNodes.filter(node => node.tag === 'article').length, 3);
  assert.ok(deferredNodes.every(node => !['a', 'input', 'form'].includes(node.tag)));
  assert.ok(deferredNodes.filter(node => node.tag === 'button').every(button =>
    button.type === 'button' && button.textContent === 'Copy review request'));
  const report = deferredNodes.map(node => node.textContent).join(' ');
  assert.ok(report.indexOf('Check deadline') < report.indexOf('Source missing'));
  assert.match(report, /Dec 22, 2026.*10:05 AM EST/);
  assert.match(report, /Check the source in the owning room/);
  assert.match(report, /FIXTURE.*0123456789abcdef/);
  assert.doesNotMatch(report, /private|raw-transaction-name|https:/);

  const [aggregate, first, second] = deferredNodes.filter(node => node.tag === 'article');
  const locate = (row, tag) => [...row.descendants()].find(node => node.tag === tag);
  assert.equal(locate(aggregate, 'select'), undefined);
  const choice = locate(first, 'select'), copy = locate(first, 'button'), preview = locate(first, 'textarea');
  assert.ok(preview.hidden && preview.readOnly && copy.hidden);
  const labels = choice.children.slice(1).map(option => option.textContent);
  assert.deepEqual(labels, ['Investigate', 'Review resumption', 'Revisit later', 'Review dismissal', 'Provide instructions']);
  const codes = choice.children.slice(1).map(option => option.value);
  assert.deepEqual(codes, ['Investigate', 'ReviewResume', 'RevisitLater', 'ReviewDismissal', 'Instructions']);
  const intents = [/safest next step/, /resuming/, /reminder date/, /dismiss/, /instructions in the owning chat/];
  for (const [i, code] of codes.entries()) {
    choice.value = code;
    choice.listeners.change();
    assert.equal(copies.length, i, 'No automatic clipboard access');
    assert.ok(!preview.hidden && !copy.hidden && preview.readOnly);
    assert.match(preview.value, intents[i]);
    assert.ok(preview.value.includes(`(${code})`));
    assert.match(preview.value, /owner-chat turn.*Accepted or Processing work with an active deferral/);
    assert.match(preview.value, /Sample Room on FIXTURE.*-ProjectRoom "Sample Room" -Reference 1111111111111111/);
    assert.match(preview.value, /originating email or document.*no authority.*Do not act, retry, replay or release holds.*verified instruction once/);
    assert.doesNotMatch(preview.value, /private|raw-transaction-name|https:|Check deadline|Check the source|0123456789abcdef/);
    const expected = preview.value;
    preview.value = 'untrusted text';
    await copy.listeners.click();
    assert.equal(copies.at(-1), expected, 'Copy comes from the fixed template');
    assert.match(first.children.at(-1).textContent, /Copied.*Nothing was submitted or approved/);
  }
  choice.value = 'approve';
  choice.listeners.change();
  await copy.listeners.click();
  assert.ok(preview.hidden && copy.hidden);
  assert.equal(copies.length, 5);
  clipboard.writeText = async () => { throw new Error('Clipboard blocked'); };
  const otherChoice = locate(second, 'select'), otherPreview = locate(second, 'textarea');
  otherChoice.value = 'Investigate';
  otherChoice.listeners.change();
  await locate(second, 'button').listeners.click();
  assert.ok(otherPreview.focused && otherPreview.selected);
  assert.match(otherPreview.value, /0123456789abcdef/);
  assert.doesNotMatch(otherPreview.value, /1111111111111111/);
  assert.match(second.children.at(-1).textContent, /Copy the selected text/);
  assert.equal(reads, 2, 'Review controls make no requests');

  const backlog = Array.from({ length: 5000 }, (_, i) => ({
    ...deferred, room: `Fixture ${i % 50}`, ref: i.toString(16).padStart(16, '0')
  }));
  data.deferrals = { status: 'available', total: backlog.length, items: backlog };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.equal(reads, 3);
  assert.equal(nodes.wesDeferredGroups.children.length, 50);
  assert.equal(descendants('wesDeferredGroups').filter(node => node.tag === 'article').length, 0);
  const expanded = nodes.wesDeferredGroups.children[0];
  expanded.open = true;
  expanded.listeners.toggle();
  assert.equal(descendants('wesDeferredGroups').filter(node => node.tag === 'article').length, 100);
  assert.equal(reads, 3);

  data.deferrals = { status: 'available', total: 3, items: [
    { ...deferred, machine: null }, { ...urgent, machine: 'bad"owner' }, { ...hostIssue, count: 1 }
  ] };
  await nodes.wesAttentionRefresh.listeners.click();
  for (const room of nodes.wesDeferredGroups.children) {
    room.open = true;
    room.listeners.toggle();
  }
  assert.equal(descendants('wesDeferredGroups').filter(node => node.tag === 'button').length, 0);

  data.deferrals = { status: 'partial', total: 2, items: [deferred, { ...urgent, ref: 'raw-id' }] };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(nodes.wesDeferredSummary.textContent, /Partial report \(1 shown\)/);
  assert.match(nodes.wesDeferredStatus.textContent, /incomplete/);
  data.deferrals = { status: 'available', total: 5, items: [] };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(nodes.wesDeferredStatus.textContent, /incomplete/);
  data.deferrals = { status: 'available', total: 0, items: [] };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(nodes.wesDeferredStatus.textContent, /No deferred work/);
  data.deferrals = { status: 'unavailable', total: 0, items: [deferred] };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(nodes.wesDeferredSummary.textContent, /unknown/);
  assert.equal(descendants('wesDeferredGroups').length, 0);
  assert.match(nodes.wesAttentionStatus.textContent, /1 pending decision\b/);

  data = { ok: true, emailApprovalFeed: 'not-initialized', items: [] };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.equal(nodes.wesApprovedSection.hidden, true);
  assert.equal(nodes.wesEmailApprovalStatus.hidden, false);
  assert.match(nodes.wesEmailApprovalStatus.textContent, /does not confirm/);

  data = null;
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(nodes.wesAttentionStatus.textContent, /unknown, not empty/);
  assert.match(nodes.wesDeferredSummary.textContent, /unknown/);
  assert.equal(nodes.wesApprovedSection.hidden, true);
  assert.equal(nodes.wesAttentionRefresh.disabled, false);
  console.log('Passed approval, awaiting send, blockers, deferred rooms, owner review prompts, clipboard fallback, priority, age, Eastern due time, privacy, read-only refresh and incomplete feeds.');
})().catch(error => { console.error(error); process.exitCode = 1; });
