# Dispatcher history staging · development only

This offline package lives beside the development authority. It cannot read a
production queue, import a live journal, issue a grant, submit, release a hold,
or promote any record. It does not modify the released canary package.

Use a private local fixed-drive temporary directory and a trusted checkout.
Node 24 and PowerShell 7.5+ are required for the tests. Run from this folder.

~~~powershell
node --test --test-reporter=spec stage.test.cjs
node stage.cjs
~~~

Each stage() call creates a separate random test directory. The summary reports
the post-commit readback. Its writes field counts changes during readback only.
For restart or a second import of the same inventory, call reopen(dir, input).
This opens the exact same database read-only, checks every byte and projection,
and fails on any difference. Never interpret failure as permission to start
again against an existing database. After a crash, retain incomplete artifacts
for diagnosis. Rebuild only in a fresh disposable directory from verified input.
No output needs to be committed. Sandbox cleanup can remove temporary files.

## Scope and trust

The source is a synthetic representation of the December 16 inventory. The
synthetic.json tuple order is defined by fixture.cjs. The file uses fictional
identities, generated text, dates, evidence and routing codes. No actual message
bodies, production IDs, evidence files, hashes or secrets are required. Labels
01 through 10 preserve the reconciliation groups and have no operational power.
The closed inventory includes 115 open records, 26 supporting records, 36 links,
41 open-set historical attempts plus 9 supporting attempts, and 53 open receipts.
Both permanent holds bind independent attempt identities. The unknown planned
attempt has no central history row. The submitted attempt retains Pending.

A trusted source pin covers synthetic record bytes, group labels and both holds.
Unknown IDs, repeated IDs, missing members or changed input abort admission.
Within that frozen source, an independent plain-JSON hash calculation, receipt
checks and a fictional registry classify historical exceptions. A bad payload
hash stays bad. Missing dispatch IDs stay null. The expected partition is 86 for
review, 27 quarantined and 2 permanent, plus 16 supporting history and 10
quarantined supporting records. No classification confers eligibility. Preserve
the raw UTF-8 records alongside queryable projections. The staging schema uses
a single transaction with deferred parent references and a separate hold table.
Checks include a process interruption, loss or tampering, reverse-order reimport,
and comparison with the canonical PowerShell verifier for these vectors.

## Limits before any production proposal

The fixture pin assumes trusted source code and a private temporary root. It
does not prevent coordinated rollback, hostile filesystem races or source
replacement. PowerShell comparison covers this generated JSON subset only.
Actual legacy encodings, numeric precision, duplicate JSON properties, production
registries, administrative closures, conflicting identifiers, multiple generations,
markers, spools and full journal recovery need separate review. No claim-time
or runtime integration is implied. Require independent source and release review,
writer fencing, verified backups and restore, and new authorization before any cutover.
