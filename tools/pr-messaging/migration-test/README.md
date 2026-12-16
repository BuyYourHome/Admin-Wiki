# OA 34 synthetic migration compatibility proof

From this folder on a trusted development host with Node 24 and PowerShell 7 run
`node --test --test-reporter=spec compatibility.test.cjs`. No dependencies to install.
Use a local fixed temporary directory. No input files, production switches, network
listener, scheduling, grant, notification or business handlers are provided.

Fixture.ps1 calls the repository manager with explicit fresh temporary queue and
spool paths, fictional registrations and a child-only machine label. The manager
creates synthetic history, including recipient lifecycle records. The canonical
integrity functions verify original payload hashes and identify their matching
serialization. The reference decisions come from Test-LtRecord and the destination
hold index, with an additional protected-register veto applied to both comparisons.
No ConditionalClaim is issued. The separate register includes a journal-only unknown
attempt and a submitted pending attempt. Neither grants permission to replay.

The unmodified development schema is a negative control. shadow.sql instead stores
the UTF-8 record bytes and digest, payload hash, distinct message and dispatch keys,
parent, budget, ordered historical attempts and projected evidence. It keeps Pending
Host spools separate. A matching duplicate cannot overwrite a central acknowledgment.
A conflict aborts the transaction. The intentionally conflicting third spool is a
separate negative test. No source file is moved or deleted by the importer.

The expected inventory and hold fingerprints stay in the test driver across a
fresh SQLite process. The driver compares every record and derived row before
candidate evaluation and reimport. An interrupted transaction must leave zero
partial rows. A successful second import in reverse order must write zero rows.
Only the fixture's eligible set and ordering are compared. Eligibility never
authorizes action here.

This is a closed-set proof, not a production converter. It assumes trusted input
generation and an intact external inventory, synthetic valid registrations, canonical
bound receipts and test-specific state combinations. The inventory is not a signed
backup or an independent rollback witness. Raw evidence remains authoritative for
JSON numeric precision. Unsupported administrative closures, older receipt formats,
arbitrary producer data, real local journals and markers, production-scale storage,
archive access, concurrent migration and live cutover require separate validation.
The shadow schema never replaces sqlite-dev or the manager. Temporary evidence may
disappear when the sandbox exits.
