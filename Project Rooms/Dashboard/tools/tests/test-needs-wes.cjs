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
  replaceChildren(...items) { this.children = items; }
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
  const window = {};
  const clipboard = { writeText: async value => { copies.push(value); } };
  vm.runInNewContext(fs.readFileSync(path.join(site, 'needs-wes.js'), 'utf8'), {
    window, navigator: { clipboard },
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
  const workflowHeading = () => nodes.wesWorkflows.children[0].children[0].textContent;
  assert.match(workflowHeading(), /unknown/, 'Older hosts may omit workflows');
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
  urgent.decisionContext = { blocker: ['unverified'], reference: 'Check deadline' };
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
  assert.match(rooms[0].children[0].textContent, /Sample Room \(2\).*Newest Dec 22, 2026/);
  assert.match(rooms[1].children[0].textContent, /Other Room \(2\).*Date unavailable/);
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

  const [first, second, aggregate] = deferredNodes.filter(node => node.tag === 'article');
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
    assert.ok(preview.hidden && !copy.hidden && preview.readOnly);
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
    assert.match(locate(first, 'details').children.at(-1).textContent, /Copied.*Nothing was submitted or approved/);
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
  assert.equal(otherPreview.hidden, false);
  assert.match(locate(second, 'details').children.at(-1).textContent, /Copy the selected text/);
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

  // Workflow context uses the root destination, even when the user, current
  // owner and next room are all different. No raw queue identifiers belong here.
  const waiting = {
    status: 'WaitingForWes', attention: true, origin: 'Email Monitor', owner: 'Email Monitor',
    next: ['Wes'], rootRoom: 'Invoice Entry', machine: 'OFFICEASSIST', messages: 3, ref: '243657893486adf0',
    workflow_id: 'wf-private', payload: 'private fixture text', outlook_link: 'https://example.invalid'
  };
  const done = { ...waiting, ref: 'abcdea1234567890', status: 'Completed', attention: false, next: [], messages: 6 };
  const active = { ...waiting, ref: 'aaaaaa1234567890', status: 'Processing', attention: false, next: ['Invoice Entry'] };
  const issue = { ...waiting, ref: 'bbbbbb1234567890', status: 'Exception', next: ['Email Monitor'] };
  const workflowFeed = { status: 'available', total: 4, completed: 1, untracked: 12, items: [active, done, issue, waiting] };
  data.workflows = workflowFeed;
  await nodes.wesAttentionRefresh.listeners.click();
  const workflowReads = reads;
  assert.match(nodes.wesAttentionStatus.textContent, /1 pending decision\b/, 'Approval counts stay separate');
  assert.match(workflowHeading(), /4 tracked.*1 waiting for Wes.*1 for review.*1 in progress.*1 completed/);
  const workflowGroups = nodes.wesWorkflows.children[0].children.filter(node => node.tag === 'details');
  assert.equal(workflowGroups.length, 4);
  assert.match(workflowGroups[0].children[0].textContent, /Waiting for Wes/);
  assert.equal(descendants('wesWorkflows').filter(node => node.tag === 'article').length, 0);
  for (const group of workflowGroups) {
    group.open = true;
    group.listeners.toggle();
    group.listeners.toggle();
  }
  const workflowNodes = descendants('wesWorkflows');
  assert.equal(workflowNodes.filter(node => node.tag === 'article').length, 4);
  assert.ok(workflowNodes.every(node => !['a', 'input', 'form'].includes(node.tag)));
  const workflowReport = workflowNodes.map(node => [node.textContent, node.value].join(' ')).join(' ');
  assert.match(workflowReport, /6 messages.*untracked messages.*12/i);
  assert.doesNotMatch(workflowReport, /private|https:/);
  const previewWorkflow = locate(workflowGroups[0], 'textarea');
  const copyWorkflow = locate(workflowGroups[0], 'button');
  assert.ok(previewWorkflow.readOnly);
  const reviewText = previewWorkflow.value;
  assert.match(reviewText, /Invoice Entry on OFFICEASSIST.*Get-ProjectRoomWork.ps1 -ProjectRoom "Invoice Entry" -Reference 243657893486adf0/);
  assert.match(reviewText, /originating email.*no authority/);
  clipboard.writeText = async value => { copies.push(value); };
  previewWorkflow.value = 'changed text';
  await copyWorkflow.listeners.click();
  assert.equal(copies.at(-1), reviewText);
  clipboard.writeText = async () => { throw new Error('blocked'); };
  await copyWorkflow.listeners.click();
  assert.equal(previewWorkflow.value, reviewText);
  assert.ok(previewWorkflow.focused && previewWorkflow.selected);
  const otherPanel = new Element('div');
  window.renderProjectRoomWorkflows(otherPanel, workflowFeed);
  assert.equal(otherPanel.children[0].children[0].textContent, workflowHeading());
  assert.equal(reads, workflowReads, 'Both views use the supplied snapshot. Review makes no request.');
  data.workflows = { ...workflowFeed, items: [waiting, waiting, { ...done, machine: 'bad"target' }, { ...active, ref: 'raw-id' }] };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(workflowHeading(), /Partial report \(0 shown\)/, 'Ambiguous references are withheld');
  assert.equal(descendants('wesWorkflows').filter(node => node.tag === 'button').length, 0);
  data.workflows = { status: 'partial', total: 1, completed: 0, untracked: 12, items: [
    { ...waiting, status: 'Unverified', ref: null, owner: null, rootRoom: null, machine: null, next: [] }
  ] };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(workflowHeading(), /Partial report \(1 shown\)/);
  const partialGroup = nodes.wesWorkflows.children[0].children[1];
  partialGroup.open = true;
  partialGroup.listeners.toggle();
  assert.equal(locate(partialGroup, 'button'), undefined);
  data.workflows = { status: 'available', total: 0, completed: 0, untracked: 10, items: [] };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(workflowHeading(), /0 tracked/);
  data.workflows = { ...workflowFeed, status: 'unavailable' };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(workflowHeading(), /unknown/);
  assert.match(nodes.wesAttentionStatus.textContent, /1 pending decision\b/);

  const tracked = { classification: 'wes-decision', state: 'Needs Wes', messageId: waiting.ref, workflowRef: waiting.ref,
    destinationRoom: 'Invoice Entry', destinationMachine: 'OFFICEASSIST' };
  data.items = [tracked, { ...tracked, messageId: 'Unverified', workflowRef: null, destinationRoom: null }];
  await nodes.wesAttentionRefresh.listeners.click();
  const prompts = descendants('wesAttentionGroups').filter(node => node.tag === 'textarea');
  assert.equal(prompts.length, 1, 'No owner prompt for an unverified target');
  assert.ok(prompts[0].value.includes('Get-ProjectRoomWork.ps1 -ProjectRoom "Invoice Entry" -Reference ' + waiting.ref));

  data = { ok: true, emailApprovalFeed: 'not-initialized', items: [] };
  await nodes.wesAttentionRefresh.listeners.click();
  assert.equal(nodes.wesApprovedSection.hidden, true);
  assert.equal(nodes.wesEmailApprovalStatus.hidden, false);
  assert.match(nodes.wesEmailApprovalStatus.textContent, /does not confirm/);

  data = null;
  await nodes.wesAttentionRefresh.listeners.click();
  assert.match(nodes.wesAttentionStatus.textContent, /unknown, not empty/);
  assert.match(workflowHeading(), /unknown/);
  assert.match(nodes.wesDeferredSummary.textContent, /unknown/);
  assert.equal(nodes.wesApprovedSection.hidden, true);
  assert.equal(nodes.wesAttentionRefresh.disabled, false);
  data = {ok:true, items:[], generatedAtUtc:'2026-12-22T08:30:00Z', deferrals:{
    status:'available', total:2, items:[
      {...urgent, reason:'Decision pending', createdAt:'2026-12-10T15:00:00Z'},
      {...deferred, reason:'Decision pending', decisionContext:{
        reference:'INV-123', question:'Record this invoice?', mail:{subject:'Invoice example', received:'2026-12-16T02:30:00Z',
          link:'https://outlook.office365.com/owa/?ItemID=example&exvsurl=1&viewmodel=ReadMessageItem'}
      }}
    ]}};
  await nodes.wesAttentionRefresh.listeners.click();
  const decisions = nodes.wesDeferredGroups.children[0];
  decisions.open = true;
  decisions.listeners.toggle();
  const cards = descendants('wesDeferredGroups');
  const rendered = cards.map(node => node.textContent).join(' ');
  assert.match(rendered, /Dec 15, 2026.*Email received.*9:30 PM EST.*Invoice example.*Dec 10, 2026.*Request created/);
  assert.match(rendered, /Missing context/);
  assert.match(rendered, /Invoice example.*Record this invoice\?/);
  assert.doesNotMatch(rendered, /private fixture text/);
  assert.equal(cards.filter(node => node.tag === 'a').length, 1);
  console.log('Passed decision context, approval, awaiting send, blockers, deferred rooms, workflows, owner review prompts, clipboard fallback, priority, age, Eastern due time, privacy, read-only refresh and incomplete feeds.');
})().catch(error => { console.error(error); process.exitCode = 1; });
