# Individual delivery development worker

This local SQLite test handles one notification per pass. It accepts new synthetic
requests after startup and needs no fixed list of message IDs. Run from
`tools/pr-messaging/sqlite-dev` with the verified development Node runtime.

~~~powershell
node --test lifecycle/individual/individual.test.cjs lifecycle/lifecycle.test.cjs regression.test.cjs
~~~

## Scope and evidence

- The baseline is the pinned lifecycle authority, synthetic policy and existing
  simulated worker. Preparation builds a separate copy outside Git with its own
  fixture marker. A changed authority fingerprint stops preparation.
- OA 48 demonstrated same-room contention and OA 49 demonstrated newest-first
  delivery for ten requests plus independent work. Those tests used fixed plans.
  This variant selects from the current queue on every pass.
- The current dispatcher releases the notification hold on acceptance. This
  experiment also skips a destination with an accepted or processing request
  until a terminal outcome exists. An accepted return has no processing phase.
  A missing outcome can therefore stall that destination. Other rooms remain
  eligible. Sustained newest-first traffic may delay older requests.
- Each pass checks open attempts for acknowledgment evidence before making at
  most one new submission. Missing evidence stays unresolved. A malformed
  acknowledgment or protocol error stops the loop for inspection. Never replay
  an ambiguous submission. Stop requests allow an in-flight report to finish.

## Remaining integration

The tests simulate the room and notification adapter. They do not validate a
persistent Windows transport, real Desktop activation, actual business work,
or production recovery. The next cross-machine test needs an idle worker,
fresh arrivals during operation, verified source confirmations, and independent
Desktop turn evidence. Keep scheduling disabled on OFFICEASSIST. No production
queue, permanent holds, approved package pins or prior attempts are changed.
