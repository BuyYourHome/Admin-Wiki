---
name: doc-scan
description: Process scanned financial/admin PDFs from Office Admin scan folders. Use when Codex needs to inspect, OCR or visually parse, split, name, route, archive, or log scanned mortgage statements, bank statements, credit card statements, loan/line-of-credit statements, property insurance documents, property closing documents, signed operating agreements, invoices, receipts, CPA/tax forms, donation records, or medical statements.
---

# Doc Scan

Development notes, source inventory, and open questions for this workflow live in `C:\Codex\Wiki Files\Project Rooms\Doc Scan\`.

Process scanned Office Admin PDFs and JPG/JPEG image scans conservatively. Split combined scans into separate statement/account files when boundaries are clear, convert single-image scans to filed PDF outputs when appropriate, name them consistently, file them into the mapped Teams/SharePoint folders, and write a plain text log for every source scan.

## Paths

- Primary source/destination access: SharePoint/Teams connector for the Buy Your Home Office Admin and Property libraries when connector access is available.
- Local scratch/work root: use a verified machine-local folder outside the Admin wiki repo, preferred path `C:\Codex\DocScanWork` unless the target computer has a documented alternate such as `D:\Codex\DocScanWork`.
- Scan intake: SharePoint/Teams Office Admin `Scanned Files`; local synced scan intake is a machine-specific fallback only after the path is verified for the signed-in Windows profile.
- Logs: write logs back to the SharePoint/Teams `Scanned Files\Logs` location when connector write access is available; local synced logs are a machine-specific fallback only after verification.
- Archive: move originals to SharePoint/Teams `Scanned Files\Archived` only when the connector or verified local sync path can safely perform the move. Never archive through an unverified local profile path.
- Working archive map: `C:\Codex\Wiki Files\Project Rooms\Doc Scan\working\teams-working-archive-map.md`
- Historical scanned document action log: `C:\Codex\Wiki Files\Project Rooms\Doc Scan\working\scanned-document-action-log.md`; read-only after the 2026-09-10 operational-log migration.
- Teams working archive: SharePoint/Teams Office Admin `Scanned Files\Doc Scan Working Archive`; use a verified local synced equivalent only as fallback.
- Destination root: SharePoint/Teams Office Admin `2026`; use a verified local synced equivalent only as fallback.
- Property root for mortgage, property insurance, and property closing documents: SharePoint/Teams Property library; use a verified local synced equivalent only as fallback.
- Operating Agreements project room for signed operating-agreement source matching: `C:\Codex\Wiki Files\Project Rooms\Operating Agreements`
- Current property/mortgage reference workbook: Property library `Credit Cards Sheet.xlsx`, worksheet `Mortgages`; use a verified local synced equivalent only as fallback.

### OFFICEASSIST Raw Download Broker

On OFFICEASSIST, when SharePoint `fetch` returns a raw `file_uri.download_url`, submit it to the constrained local broker instead of calling a general download command:

`powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Codex\Wiki Files\Project Rooms\Doc Scan\tools\Submit-DocScanDownloadRequest.ps1" -DownloadUrl "<connector download_url>" -SourceFileName "<exact source name>"`

The submitter accepts only HTTPS downloads from an `oaiusercontent.com` host and writes a local request beneath `C:\Codex\DocScanWork\Requests`. The limited `Codex - Doc Scan Scratch Downloader` Windows task processes the request within one minute and writes the result under `C:\Codex\DocScanWork\Results`. Its scheduled action must execute the canonical `wscript.exe` hidden launcher; direct recurring `powershell.exe` execution is prohibited because it interrupts the interactive OfficeAssist user. Read the returned `result_path`; require `status: Completed` before using `file_path`. Preserve the returned `run_id` and use `Invoke-DocScanScratch.ps1 -Action Cleanup -RunId <run_id>` after the SharePoint output, log, and source-archive state have been verified. Remove the completed request/result files after successful reconciliation. Do not substitute another host, scratch root, or arbitrary destination path.

Do not hard-code `C:\Users\wesbr\...` paths on another computer. Before using any local synced Doc Scan path, verify that it exists under the current Windows profile or another approved machine-local data root, and verify read/write access for the Codex task. If no verified local synced path exists, use the connector for source/destination access and the machine-local scratch root for processing.

Read `references/folder-map.md` before routing files. Read `references/routing-rules.md` before deciding uncertain matches.

If older OCR text, scan-run logs, generated review packets, or Lowe's statement output packets may matter, read the working archive map before assuming those files are unavailable locally.

## Workflow

1. Use the SharePoint/Teams connector first to locate requested or newest PDF, JPG, or JPEG scans in the Office Admin scanned-files location when connector access is available.
2. Create or verify the machine-local scratch/work root outside the Admin wiki repo before processing source documents. Do not place source PDFs, rendered pages, OCR scratch, or split experiments under `C:\Codex\Wiki Files`.
3. If a local synced scan intake folder is needed, verify the path for the signed-in Windows profile before use. Treat WesStudio paths under `C:\Users\wesbr\...` as valid only on WesStudio or another machine where that exact path is explicitly verified.
4. For PDFs, inspect page count and whether embedded text exists. Use `scripts/inspect_pdf.py` when useful.
5. If the PDF is image-only, or if the source is a JPG/JPEG image, visually/OCR-parse the scan. Do not guess from the source file name alone.
6. Identify document boundaries using institution/vendor, account number, statement date, page numbers, and header changes.
7. Decide one output group per account/document. If confidence is low, route the source or page range to review instead of filing approximately.
8. Name output PDFs with the approved naming convention.
9. Split PDF pages with `scripts/split_pdf.py` or equivalent PDF tooling in the machine-local scratch root. For JPG/JPEG scans, create a single filed PDF output unless routing confidence is low.
10. Use the SharePoint/Teams connector first to confirm matching destination folders and source documents when available.
11. Save each output PDF into the matching SharePoint/Teams folder from `references/folder-map.md`; use verified local synced destination folders only as fallback.
12. Write or append a `.log.txt` file in the SharePoint/Teams Logs folder, or in a verified local synced Logs folder when connector write access is unavailable, with the summary, destinations, confidence notes, and review items.
13. When processing is complete and intent is clear, move the original scan to Archived through the connector or verified local sync path. Never delete it.
14. If the source came from a scanner-created intake subfolder, delete that subfolder after every source document it contained has been processed or otherwise resolved, every original has been verified in `Archived`, and every required output and log has been verified. Re-list the subfolder recursively immediately before deletion and require it to be completely empty. If any file or child folder remains, leave the subfolder in place and record what remains. Never apply this cleanup to permanent workflow folders such as `Logs`, `Archived`, `Verification needed`, `Doc Scan Working Archive`, or `Invoice Entry Working Archive`.

## OFFICEASSIST scan handoffs

Only after the separately approved three-room rollout is verified, follow `tools\pr-messaging\release\doc-scan-pickup.md` in the existing Doc Scan chat `01a07d59-9052-7623-a03c-f2b80b9116e0`. For these tracked routes the central record replaces the direct handoff trigger below. Never use ordinary `Accept` as a fallback, wake another chat, poll, change schedules or replay a handoff. Leave Doc Search, Dispatcher lookups, retired records and unrelated routes alone.

1. At startup, after each completion or deferral and before going idle on authorized operational turns, respect direct priorities, pauses and read-only limits. Review one item at a time with `ReviewPickup -DocScanPickup`. Supply fresh `-PriorEffects` from the scan log, retained files and handoff history. Use `-Received` separately for accepted and processing work. Verify the exact record, authority, source bytes and prior actions. For new intake only, use guarded `AcceptPickup -DocScanPickup` with the reviewed bindings and `-ExpectedScanReview` token. Verify the saved receipt before starting work. Set aside conflicts with source context, owner and next step and continue independent items.
2. For Email Monitor's `SplitCombinedScan`, verify the SharePoint `scan_reference` and its SHA-256. Preserve the legacy original in place. Log the original email and scan references, page ranges, resulting identities and prior filings. Never split or file the same work twice.
3. Send one `ReviewPacket` per ready packet to Invoice Entry. Include separate SharePoint locators and SHA-256 hashes for the packet and filed document. Use distinct message and dispatch IDs and one `pr-workflow-v1` reference per handoff. Link a child to the processing split, retain its Workflow ID and require a result. Record the wait in the scan log and parent, including the child, responsible room, expected return and next step.
4. Verify a `PacketResult` against the exact terminal packet request and actual evidence. Reconcile it once. Finish the split only after all required outcomes are reconciled. For a monitored split, return one `ScanResult` to Email Monitor linked to the terminal split. Results convey evidence and grant no new authority.

## Automation Portability

Each computer expected to process Doc Scan intake must have its own machine-local `doc-scan` heartbeat or automation attached to that computer's current `Doc Scan` task. A copied, migrated, archived, or obsolete task id does not run the heartbeat on the replacement computer.

Before marking Doc Scan ready on a new or replacement computer, verify:

- the `Doc Scan` task exists under the `Wiki Files` project;
- the automation id `doc-scan` is present on that computer or explicitly recorded as not enabled there;
- the automation targets the current machine-local `Doc Scan` task id, not an obsolete task id from another host or project;
- the schedule matches the registry unless Wes approved a machine-specific exception;
- the SharePoint/Teams connector can access the Office Admin scanned-files location;
- the scratch root exists and is writable, preferably `C:\Codex\DocScanWork`;
- one safe test run starts from the automation delivery path before relying on unattended processing.

If the automation is missing, hidden, paused, completed, or targets an obsolete task id, do not assume uploaded scans will process later. Report `pending automation setup` and ask Wes before creating or retargeting scheduled behavior.

## Doc Search

Use Doc Search when a scanned invoice, receipt, statement line, Lowe's allocation row, review item, or explicit Boss request needs supporting project-related document context that may not have come through the Doc Scan intake.

Doc Search is a support/search mode, not a filing mode and not a routine heartbeat task. Trigger it only when context is needed to improve routing confidence, explain uncertainty, or provide supporting evidence for an Invoice Entry packet or review item.

Doc Search may inspect Teams/SharePoint project and property folders, Admin wiki records, project-room files, existing filed invoices, receipts, statements, orders, POs, packet files, review notes, and scan logs.

Record relevant matches as evidence notes in the scan log, review note, or Invoice Entry packet with file path or SharePoint URL, date, document type, and why the document appears related.

For explicit Boss-requested Doc Search work that is not tied to an active scan, log the completed search outside Git in SharePoint/Teams `Scanned Files\Logs` or another approved non-Git operational record. Include the request, searched locations, found documents, confidence, and outcome. Treat one-off Markdown search notes in `Project Rooms\Doc Scan\working` as temporary scratch; delete them when the search has been reported or handed off unless Boss explicitly asks to keep the research trail or the note is part of a larger unresolved review packet.

Do not use Doc Search to move, rename, file, archive, or delete found documents. Do not edit project-management workbooks, decide final spreadsheet placement, or override Invoice Entry duplicate checks and insertion decisions.

If Doc Search improves context but does not resolve confidence, keep the affected document or packet row in the appropriate review status and include the search findings as context.

## Naming

Use this format unless Boss gives a different instruction:

`YY-MM-DD - Company.pdf`

Use the statement date or invoice date from the document, not the scan date. If only a due date is visible, use review unless the statement date can be inferred confidently.

Examples:

- `26-05-05 - First Citizens Bank VISA.pdf`
- `26-05-02 - Lowe's Pro.pdf`
- `26-04-30 - SECU Mortgage.pdf`

For mortgage statements, use a credit-card-style naming pattern, with the file name starting with the full statement date in `YY-MM-DD` format:

`YY-MM-DD - Mortgage Company - AccountSuffix - Mortgage Statement.pdf`

Example:

- `26-05-03 - Shellpoint - 1234 - Mortgage Statement.pdf`

If a file already exists, create a unique filename by appending ` (2)`, ` (3)`, etc. Do not overwrite silently.

## Mortgage Statement Routing

Mortgage statements are property documents. Do not file them in the generic Office Admin `2026\Loans` folder unless Boss explicitly instructs that for a specific document.

For each scanned PDF, JPG, or JPEG:

1. Determine whether the scan contains mortgage statements.
2. If it does, identify each individual mortgage statement and split each statement into its own PDF.
3. Match each statement to the correct project/property folder in the SharePoint/Teams Property library, or in a verified local synced Property root only as fallback.

4. Use reliable document details such as property address, numeric street address, borrower/entity, loan number or suffix, mortgage company, servicer, or other statement details.
5. Open the matched property folder and drill down to its `Owning` folder.
6. Inside `Owning`, find the folder named for the mortgage company shown on the statement.
7. Save the split statement PDF in that mortgage-company folder.

If the property or mortgage-company folder cannot be identified confidently, do not guess and do not create a new folder automatically. Route the item to review and document what was unclear in the log.

## Property Closing Documents

Property closing documents are property documents when a scan contains signed closing-package documents for a Buy Your Home property.

Property closing packages may arrive as one combined scan. For each scanned property closing package:

1. Determine whether the scan contains signed property closing documents.
2. Identify each individual closing document and split each document into its own PDF when boundaries are clear.
3. Match each document to the correct project/property folder in the SharePoint/Teams Property library, or in a verified local synced Property root only as fallback.

4. Use reliable details such as property address, buyer/seller names, entity name, project folder name, closing date, document title, or other closing-package details.
5. Search the matched property's folder tree for the existing unsigned version of the same document.
6. Save the signed scan in the same folder as the unsigned version.
7. Name the signed PDF with the unsigned document's base name plus ` - Signed` before `.pdf`.

Examples:

- `320 Rose Pl - Contract for Deed Agreement - DRAFT.docx` -> `320 Rose Pl - Contract for Deed Agreement - DRAFT - Signed.pdf`
- `320 Rose Pl - Promissory Note for Contract for Deed - DRAFT.pdf` -> `320 Rose Pl - Promissory Note for Contract for Deed - DRAFT - Signed.pdf`

If the target signed filename already exists, do not overwrite it. Use the next available suffix such as ` (2)` and document the duplicate-looking condition in the log.

If the property, document boundary, document title, or matching unsigned version cannot be identified confidently, route the item to general review and document what was unclear in the log. Do not create a new property folder or file beside an approximate unsigned match.

## Signed Operating Agreements

Signed operating agreements are entity governance documents when a scan contains newly signed operating agreements, amendments, consents, membership schedules, or related signature pages for a Buy Your Home-related entity.

For each scanned signed operating-agreement package:

1. Determine whether the scan contains signed operating-agreement documents.
2. Identify each individual entity document and split each document into its own PDF when boundaries are clear.
3. Match each document to the correct entity using reliable details such as entity name, EIN when shown, agreement title, effective date, member/manager names, signature block, or other document details.
4. Search the relevant Teams-synced entity folder and the Operating Agreements project-room outputs for the existing unsigned, approved-final, or controlling source version of the same document.
5. Save the signed PDF in the same folder as the matched unsigned or approved-final version.
6. Name the signed PDF with the matched document's base name plus ` - Signed` before `.pdf`.

Example:

- `26-06-18 Sell Your Home LLC Operating Agreement - Approved Final.docx` -> `26-06-18 Sell Your Home LLC Operating Agreement - Approved Final - Signed.pdf`

If the target signed filename already exists, do not overwrite it. Use the next available suffix such as ` (2)` and document the duplicate-looking condition in the log and report.

If the entity, document boundary, document title, or matching unsigned/approved-final version cannot be identified confidently, route the item to general review and document what was unclear in the log. Do not create a new entity folder, move prior operating agreements into archive, or file beside an approximate unsigned match.

When a scan run files signed operating agreements, generate a friendly PDF status report with one row per detected entity document. Include entity, document title, page range, matched unsigned/approved-final source, filed signed PDF path, filing status, and review flags. Email the report PDF to both `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com`. In the email body, note anything that needs attention, including unmatched entities, missing source versions, duplicate-looking signed files, unclear signature status, missing pages, or any item routed to review.

## Property Insurance Documents

Property insurance documents are property documents when they come from an insurance company or from a mortgage company about property insurance coverage.

Use the Property library `Credit Cards Sheet.xlsx`, worksheet `Mortgages`, as the current property and mortgage reference source when matching insurance documents. Use a verified local synced equivalent only as fallback.

For each scanned property insurance document:

1. Determine whether the document came from an insurance company or a mortgage company.
2. Match it to the correct property folder in the SharePoint/Teams Property library, or in a verified local synced Property root only as fallback.

3. Use reliable details such as property address, borrower/entity, mortgage company, loan number or suffix, insurance company, policy number, or other document details.
4. Open the matched property folder and drill down to its `Insurance` folder.
5. Save the filed PDF in the property's `Insurance` folder.
6. If the matching property folder is clear but the `Insurance` folder does not exist, route the item to review and document that the destination folder is missing. Do not create the folder automatically unless Boss gives a later rule or specific approval.
7. If the property, policy, coverage status, or payment responsibility cannot be identified confidently, route the item to review and document the uncertainty in the log.

For insurance-company documents, capture:

- Insurance company name.
- Policy number.
- Property address.
- Annual payment.
- Whether the premium is escrowed in the mortgage payment.
- Whether Buy Your Home pays the insurance company directly.
- Whether payment is monthly or annual.

For mortgage-company insurance documents, capture:

- Mortgage company name.
- Property address.
- Whether the mortgage company accepted or rejected the coverage.
- Date of status change.
- Policy number or insurance company name when shown.

Do not infer escrow status, direct-pay status, payment frequency, coverage acceptance, coverage rejection, or status-change date from weak context. If the document does not say clearly, mark that field as unknown and route to review when the missing field affects filing or follow-up.

Track insurance documents chronologically for each property and policy so the current status can be read from the newest reliable status document. Preserve each insurance document's date, source company, document type/status event, accepted/rejected coverage status when shown, status-change date when shown, escrow/direct-pay status when shown, payment frequency and amount when shown, filed document path, confidence, and uncertainty notes.

When a newer insurance document changes a property's or policy's status, keep the prior history and update the current status from the newest reliable document. Do not overwrite or collapse the historical trail into only the latest status.

### Insurance Cancellation Notices

When an insurance cancellation, non-renewal, lapse, lender-placed, second notice, or final notice is found:

1. Extract the policy number, insured/entity name, property address if visible, insurance company, mortgage company if visible, effective date, expiration date, processed/notice date, cancellation/rejection reason, annual premium, and whether the policy is bill-to-mortgagee.
2. Cross-check the policy number against existing filed insurance declarations, evidence-of-insurance files, the current property/mortgage reference workbook, and SharePoint/Teams search when the local synced folders do not show all files.
3. Treat an exact policy-number match to a filed declaration or EOI as the strongest property match. Record the matched declaration/EOI path in the log or report.
4. Do not match a cancellation notice to a property by company, entity, or policy dates alone. If the policy number does not match an existing filed policy and no property address is visible, route the notice to review.
5. For confirmed cancellation/lapse/final-notice documents, mark the property's current insurance status as review-needed until a newer reliable document shows reinstatement, replacement coverage, or lender acceptance.
6. Keep unmatched cancellation notices in the Office Admin review folder and record why the property could not be confirmed.

### Insurance Status Reports

When Boss asks for a property insurance status report:

1. Use one row per property, with a separate review row for unmatched notices that cannot be tied to a property.
2. Include columns for property, lender/mortgage company, insurance company, policy number, annual payment, escrow/direct-pay status, payment frequency, latest filed document, new scan/status notices, current status, and review flags.
3. Organize each property's evidence chronologically so the current status is based on the newest reliable status document.
4. Use color or status labels so review-needed, critical cancellation/lapse, confirmed/strong-match, and closed mortgage rows are easy to scan.
5. State unknown fields as unknown. Do not invent escrow status, direct-pay status, mortgage acceptance, or payment frequency.
6. Each time the report is regenerated, email the friendly report PDF to both `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com`. In the email body, note anything in the report that needs attention, including critical matches, coverage gaps, lender acceptance problems, cancellation/lapse notices, unresolved review items, missing policy numbers, missing Insurance folders, or unclear payment responsibility.

### Mortgage Statement Reports

When Boss asks for a mortgage statement report, or when a scan run files mortgage statements and a report is appropriate:

1. Use one row per property/loan.
2. Include columns for property, mortgage company/servicer, loan number or suffix, statement date, due date, payment due, past-due/delinquency/late-fee/foreclosure-warning flag, escrow/tax/insurance notice flag, latest filed statement path, and review flags.
3. Use color or status labels so late, delinquent, foreclosure-warning, escrow shortage, insurance-request, missing-match, and review rows are easy to scan.
4. Email the friendly report PDF to both `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com`.
5. In the email body, note anything that needs attention, including late notices, payment changes, escrow shortages, insurance requests, lender-placed insurance warnings, foreclosure language, missing property matches, missing mortgage-company folders, or any statement routed to review.

### Credit Card Statement Reports

When Boss asks for a credit card statement report, or when a scan run files credit card statements and a report is appropriate:

1. Use one row per card/account.
2. Include columns for card issuer/account label, account last 4 or suffix, business/entity or property/project when shown, statement date, due date, statement balance, minimum payment, prior minimum payment comparison when available, latest filed statement path, and review flags.
3. Use color or status labels so minimum-payment increases, notable minimum-payment decreases, late fees, unusual balance changes, missing account matches, duplicate-looking statements, and review rows are easy to scan.
4. Email the friendly report PDF to both `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com`.
5. In the email body, note anything that needs attention, including minimum-payment increases or notable decreases, late fees, unusual balance jumps, missing account matches, duplicate-looking statements, or any statement routed to review.

### Lowe's Statement Allocation

When Credit Card Statement Mode identifies and files a Lowe's statement, preserve all normal Lowe's statement handling first: inspect/OCR, split if needed, file the statement in the approved Lowe's credit-card statement folder, log the routing, include it in the credit-card statement report, and flag normal statement review items.

After normal statement filing, run Lowe's Statement Allocation as an additive extraction workflow. Doc Scan extracts item-level source data for Invoice Entry. Doc Scan must not edit any project-management workbook and must not decide final spreadsheet insertion.

Do not treat the entire Lowe's statement as one invoice for one project. A single Lowe's statement may contain charges, returns, credits, fees, or interest for multiple projects and non-project/Home items.

Do not treat each statement transaction or reference number as one Invoice Entry row when the statement detail shows multiple purchased or returned items. A single Lowe's transaction/reference may produce multiple packet rows. Each packet row should represent one distinct purchasable item, returned item, delivery/shipping charge, fee, or credit component when the detail is visible.

Preserve the shared transaction header on every item row:

- Lowe's account label and account last 4.
- Statement date and statement period.
- Transaction date and posting date, when shown.
- Receipt number, invoice/order/reference number, or memo, when shown.
- Store number, if shown.
- PO value or other project/property clue shown on the statement.
- Source scan path.
- Filed statement PDF path.

For each item row, capture:

- Item description.
- Item amount, if shown or reasonably separable.
- Quantity, if shown.
- Item number/SKU, if shown.
- Charge/credit type.
- Likely project/property, if the PO or other evidence supports it.
- Recommended project-management workbook, if the project/property is high-confidence.
- Recommended worksheet/vendor tab, if the item category is high-confidence.
- Confidence/status.
- Notes explaining any split, uncertainty, duplicate risk, missing fields, or amount allocation issue.

If the transaction total is visible but item-level amounts are not separable, still split visible items into separate packet rows when useful, but mark amount fields as `Needs Review - Amount Split` and explain that the transaction total must be allocated before Invoice Entry can insert final rows.

Delivery/shipping should be its own row when it is separately shown or materially tied to a transaction. If delivery cannot be assigned to one item confidently, mark it `Needs Review - Allocation`.

Use the PO value as a strong project/property clue when present, but do not guess if the PO is missing, ambiguous, conflicts with other line details, or appears to belong to another project. Evaluate project/property routing independently for each line item.

For non-project/Home items, mark the line as non-project/Home and do not recommend a project-management workbook.

For unclear project items, mark the line `Needs Review - Project` and do not recommend a project-management workbook.

For clear project but unclear vendor-tab items, recommend the project workbook but set the worksheet/vendor tab to blank or `Needs Review`, with a short reason.

For mixed-tab credits or returns, mark the line `Needs Review - Mixed Tab` unless the statement detail clearly identifies the original item and category.

For fees, interest, finance charges, late fees, or payments, mark the line as accounting-review unless Wes has approved a specific project-spreadsheet handling rule. Do not recommend a vendor tab by default.

The packet handed to Invoice Entry should be item-row based. Each item row should carry the shared statement and transaction header data plus its own item data and routing confidence.

Invoice Entry owns:

- resolving the exact live project-management workbook,
- deciding whether a line belongs in that workbook,
- checking workbook records for duplicate statement lines,
- deciding final worksheet/vendor-tab placement,
- inserting approved line records,
- routing uncertain lines to the correct Review or exception process,
- validating totals and workbook links,
- uploading the verified workbook back to Teams/SharePoint when authorized.

For a tracked OFFICEASSIST statement packet, follow OFFICEASSIST scan handoffs above. Otherwise send the dedicated Invoice Entry chat a direct follow-up message using the concise direct handoff contract in Invoice Entry Handoff. Include the packet path, filed statement path, short vendor/project/statement summary, record count and confidence summary, requested Invoice Entry operation, and unique interpretation notes such as page gaps, weak OCR, or duplicate risk. Page gaps alone do not block delivery or handoff.

### Invoice And Receipt Reports

When Boss asks for an invoice/receipt report, or when a scan run files invoices or receipts and a report is appropriate:

1. Use one row per invoice or receipt.
2. Include columns for vendor/payee, property/project or general category, invoice or receipt date, due date when shown, amount, invoice number or receipt reference when shown, filed location, review/payment status, and review flags.
3. Use color or status labels so due-soon, past-due, unknown-vendor, unclear-property-match, duplicate-looking, missing-amount/date, security-code/scam concern, and review rows are easy to scan.
4. Email the friendly report PDF to both `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com`.
5. In the email body, note anything that needs attention, including invoices due soon, past-due notices, unknown vendors, unclear property matches, duplicate-looking invoices, missing amounts or dates, security-code/scam concerns, or any item routed to invoice review.
6. Do not pay invoices, submit forms, move money, or contact vendors.

### SharePoint / Teams Connector Default

Use the SharePoint/Teams connector as the default source and destination access path for scanned files, property folders, entity folders, insurance folders, and matching source documents when connector access is available.

Use a verified machine-local scratch root for PDF processing, OCR, page rendering, temporary split files, validation, and report generation. Preferred scratch root is `C:\Codex\DocScanWork`; use `D:\Codex\DocScanWork` or another approved path on machines where storage or permissions require it. The scratch root is temporary workspace, not a source of truth.

Use local synced folders only as fallback when the connector is unavailable, lacks the needed site/library/folder, is stale, or cannot perform the required read/write action safely. The local synced path must be verified for the current Windows profile before use. Do not substitute a path under another user's profile, including `C:\Users\wesbr\...`, merely because it exists in WesStudio instructions.

If the connector finds a scan that is not visible locally, download a working copy to the scratch root for processing, preserve the original SharePoint source file, log the SharePoint URL, and do not move or delete the source scan except through the approved archive step.

On OFFICEASSIST, use the constrained raw-download broker documented under Paths for this download. A socket denial from a general shell command is not a SharePoint-access failure; submit the request to the local broker before reporting the cycle blocked.

## Invoice And Receipt Routing

Keep invoice review separate from statement review.

Project/property invoices and receipts are property documents when the scan identifies a specific property address, project folder, property number, handwritten numeric address marker, or other reliable project designation.

For each scanned invoice or receipt:

1. Decide whether it is project-specific or general.
2. For project-specific items, match the document to the correct property folder in the SharePoint/Teams Property library, or in a verified local synced Property root only as fallback.

3. Use reliable details such as property address, numeric street address, project number, handwritten property designation, entity label, vendor/payee, or other project details.
4. Open the matched property folder and drill down to its `Owning` folder.
5. Save the filed PDF directly in `Owning` unless a more specific approved subfolder already exists.
6. For general invoices that are not project-related, file under SharePoint/Teams Office Admin `2026\Invoices & Receipts\{Vendor}`, or a verified local synced equivalent only as fallback.

7. If the project, vendor folder, invoice date, or destination cannot be identified confidently, route to invoice review instead of the statement review folder:

   SharePoint/Teams Office Admin `2026\Invoices & Receipts\_Needs Review`, or a verified local synced equivalent only as fallback.

Do not create new vendor folders or choose between similar vendor names unless Boss gives a later rule or specific approval.

### Invoice Entry Handoff

When Doc Scan processes a project-specific invoice or receipt, finish the scan workflow first: inspect/OCR the scan, identify the document as an invoice or receipt, match it to the correct project/property when confidence is high, save or copy the invoice file into the correct Teams project folder, and write the scan routing log.

Do not edit the project-management spreadsheet directly. After filing a high-confidence project invoice or receipt, create a structured invoice packet and hand it off to Invoice Entry.

For a tracked OFFICEASSIST packet, follow OFFICEASSIST scan handoffs above. Otherwise send the dedicated Invoice Entry chat a direct follow-up message with the packet reference and packet summary. Identify SharePoint/Teams files by item URL/ID or by site, library, and drive-relative path. Do not make Doc Scan's local synced Windows path the authoritative cross-machine reference; include it only as a labeled nonportable hint. Invoice Entry resolves its own local path when a desktop tool requires one. Do not assume a backup heartbeat will detect an unconfirmed handoff.

Invoice Entry project room:

`C:\Codex\Wiki Files\Project Rooms\Invoice Entry`

Dedicated chat/thread:

`01a03956-fa4f-77c1-9ab7-f709e5f1174e`

Doc Scan owns scan inspection/OCR, document splitting, invoice/receipt identification, project/property folder routing, saving or copying the invoice file, scan log entries, and invoice packet creation.

Invoice Entry owns selecting the exact live project-management workbook, checking workbook records for duplicates, deciding final spreadsheet row placement, inserting the invoice record, preserving workbook formulas/formatting/selectors, validating totals and downstream links, and uploading the verified workbook back to Teams/SharePoint.

Use this same concise handoff content for invoices, receipts, Lowe's statements, and other statement packets that Doc Scan prepares for Invoice Entry:

- Structured packet SharePoint item URL/ID or site/library/drive-relative path.
- Filed document path.
- Short vendor/project/statement summary.
- Record count and confidence summary.
- Requested Invoice Entry operation.
- Unique interpretation notes such as page gaps, weak OCR, or duplicate risk. Page gaps alone do not block delivery or handoff.

Keep item-level rows, OCR snippets, source-page references, and detailed extraction evidence inside the structured packet. Do not paste the full packet into the task message.

Do not repeat Invoice Entry's standing rules in the direct task message. Preserve detailed scan and routing history in Doc Scan's own logs.

Do not resend a direct Invoice Entry handoff after a timeout until the original handoff is reconciled.

Include these fields in each scanned-invoice handoff packet:

- Project/property
- Vendor name
- Invoice date
- Invoice number, if available
- Invoice amount
- Work category
- Source scan path
- Filed invoice SharePoint item URL/ID or site/library/drive-relative path
- Recommended project-management workbook
- Recommended worksheet/vendor tab
- Confidence/status
- Duplicate-risk notes, if any
- Any missing or uncertain fields

If the invoice appears to belong in Vendor Tabs Mode, recommend one of these vendor tabs when confidence is high:

1. Demo & Trash Haul
2. Appliances
3. Plumbing Fixtures
4. Windows & Doors
5. Cabinets
6. Paint
7. Flooring
8. HVAC
9. Electrical Fixtures
10. STR
11. Landscape

Do not recommend tabs right of Landscape, such as Exterior or Furnishing, unless Boss expands Vendor Tabs Mode.

If the category, project, workbook, amount, date, or duplicate status is unclear, set `Confidence/status` to `Needs Review` instead of guessing.

## Boundary Rules

Treat a new document as likely starting when a page contains:

- A new statement/invoice title or header.
- A different institution/vendor.
- A different account number or account suffix.
- A different statement period/date.
- Page numbering that restarts at 1.
- A new remittance/payment coupon after a previous document ends.

Treat pages as one document when account, institution, statement period, and continuing page numbers match.

## Missing-Page Gaps

Assume pages absent from a scan, including pages indicated by page numbering, were intentionally skipped. Do not hold delivery, request omitted pages, or route a document to review solely because of a page gap. Continue normal routing for each captured document/page range when its identity, boundaries, and destination are otherwise clear; complete the ordinary output, log, source-archive, and Invoice Entry handoff steps.

Log the page numbers present and indicated pages absent, and state that the deliverable contains only the pages captured in the scan. Never imply omitted pages were received or that the full statement or invoice was reviewed. Keep the normal review rule for any separate uncertainty about identity, boundaries, or routing.

## Logging

Write one text log per source scan in the Logs folder. Include:

- Source scan path.
- Page count and whether text was embedded or image-only.
- Planned and completed split ranges.
- Document identity for each output.
- Statement/invoice date used for naming.
- Destination folder and output file path.
- Confidence notes and any review items.
- Archive path for the original source scan, if archived.

The per-source text log in SharePoint/Teams `Scanned Files\Logs` is the durable operational record for a scan. Record what happened to the source scan and filed/review document, including source scan, identified document, filed or review destination, project/account/vendor, handoff/register action, status, and notes. Cross-PR handoffs and lifecycle receipts remain in the authoritative central Project Room messaging record. Do not append routine outcomes to the historical Git action log, and do not commit OCR scratch folders, temporary render folders, split experiments, generated packet files, or routine scan records merely to show how the scan was processed.

## End-Of-Run Working File Cleanup Rule

Treat `Project Rooms\Doc Scan\working\` as temporary workspace, not durable storage.

At the end of every Doc Scan run, Doc Scan must clean up the working files created by that run before considering the job complete.

Required end-of-run steps:

1. Preserve the original source scan. Never delete the original scan file.
2. Preserve the final filed document, review document, handoff packet, or report in the correct Teams, property, Office Admin, or Project Room destination.
3. Record the durable outcome in the per-source text log under SharePoint/Teams `Scanned Files\Logs`; record any cross-PR handoff in the authoritative central Project Room messaging record.
4. Do not keep generated page renders, OCR text, contact sheets, temporary PDFs, preview images, split-test files, extraction scratch files, or run folders in the Admin wiki Git repo.
5. If generated working artifacts need temporary retention, move them to the SharePoint/Teams Office Admin `Scanned Files\Doc Scan Working Archive` location, or to a verified local synced equivalent only when connector write access is unavailable.
6. Preserve the same relative folder structure when moving generated working artifacts to the Teams archive.
7. Verify the Teams copy by file count and byte total before removing the local working copy.
8. Record the Teams archive location in the per-source operational log. Update `C:\Codex\Wiki Files\Project Rooms\Doc Scan\working\teams-working-archive-map.md` only when the reusable archive mapping or policy changes, not for each run.
9. After successful verification and mapping, remove the local generated working files from `Project Rooms\Doc Scan\working\`.
10. If the run cannot safely determine whether a file is source material, generated output, or needed evidence, leave it in place and record the decision needed instead of deleting it.

A Doc Scan job is not complete until its generated working files have either been removed, moved to the Teams Working Archive and mapped, or explicitly recorded as needing human review.

## Source Document Retention Rule

Doc Scan source documents are not durable Admin wiki repo content.

The Admin wiki repo should keep rules, SOPs, folder maps, source inventories, historical action logs, reusable archive maps, review notes, and deliberate migration or handoff specifications. It should not keep routine operational records, original scanned PDFs/JPGs, email attachment PDFs/XLSX/images, or final filed project/property documents.

Source documents should live in Teams, SharePoint, the scanner intake/archive folders, property folders, Office Admin folders, or another approved Teams source/archive location.

Doc Scan may temporarily copy source documents into a local working area only when needed for processing, OCR, splitting, visual inspection, or source review. After processing, the source document must either:

1. remain preserved in its original Teams/SharePoint/scanner archive location,
2. be filed into the correct Teams/property/Admin destination,
3. be moved to an approved Teams source archive with count/byte verification and map logging, or
4. be recorded as needing human review.

Do not leave source PDFs, JPGs, JPEGs, PNGs, XLSX files, or other attachment/source binaries in `C:\Codex\Wiki Files\Project Rooms\Doc Scan\sources` unless Wes explicitly approves a specific file as durable repo source material.

When source documents are removed from the Admin wiki repo, preserve a pointer or inventory entry showing where they were moved or where the authoritative source remains.

## Scanned Document Register Alerts

When updating the scanned document register, use one row per account and compare new statement data to the existing row before overwriting it.

After a row is updated or reviewed, check the alert rules below. If a row meets an alert rule, email Jenny at `Jenny@BuyYourHomeLLC.com` and copy Wes. If the email is sent by OfficeAssist, send it from the OfficeAssist email account and state that it is sent on Wes's behalf.

Current alert rules:

1. `Current Min Payment` is greater than `Last Min Payment`.
2. `Current Min Payment` is more than `$10.00` less than `Last Min Payment`.

The alert email should identify the sheet, property/project, lender/vendor, statement date, last minimum payment, current minimum payment, and source statement file when available. Do not send duplicate alerts for the same row and same statement date unless a later update changes the alert details.

## Insurance Register Notes

Insurance tracking should use one row per property and policy when an insurance register worksheet exists.

Insurance chronology should use one history entry per scanned insurance document or status event. Current-status fields should be based on the newest reliable chronology entry for that property/policy.

Match insurance rows using:

`Property / Project + Property Address + Insurance Company + Policy #`

If an insurance worksheet does not exist yet, do not substitute another worksheet. Capture the insurance details in the scan log and final summary, and flag that register update is pending.

## Minimum Safe Progress

When a requested final action is blocked or requires separate approval, continue through every safe, authorized preparatory step. Inspect and reconcile sources, perform duplicate checks, extract and classify supported facts, prepare the structured packet, identify the exact destination, route permitted handoffs, preserve evidence, and report the specific remaining gate. Do not stop merely because a later filing, posting, payment, overwrite, external contact, or uncertain-routing action is prohibited.

If Doc Scan remains responsible for the final requested outcome after another PR performs a child action, use `route-and-monitor` under the Project Room Delegation Contract. Persist the waiting state and next authorized action, then resume when the linked result returns. Ask Wes only for the exact decision that cannot be resolved from authoritative sources.

## Safety

- Never delete source scans.
- Never overwrite existing filed PDFs.
- Do not copy Teams-archived Doc Scan working history back into Git unless Wes explicitly identifies a specific file as durable source material.
- Ordinary Doc Scan processing must not modify Git or require a commit, push, or immediate pull. The Git action log is historical and read-only after the 2026-09-10 operational-log migration.
- Never pay invoices, submit forms, move money, contact vendors, or spend money.
- Do not file external lead/customer documents unless the destination is clear and approved.
- If a scan contains verification codes, passwords, security codes, or scam-looking messages, flag for review and do not share the code.

## Review Handling

Use or create:

SharePoint/Teams Office Admin `2026\_Needs Review`, or a verified local synced equivalent only as fallback.

Move or copy uncertain statement/account output there only when needed, and explain what made it uncertain in the log and final summary.

Invoice and receipt exceptions use the separate invoice review folder:

SharePoint/Teams Office Admin `2026\Invoices & Receipts\_Needs Review`, or a verified local synced equivalent only as fallback.
## Start PR Pointer

Before durable work, follow Start PR in `C:\Codex\Wiki Files\Project Room Chat Startup Rule.md`.

Interpret unqualified requests under the Current PR Scope Rule in that file. Work on `main` unless Wes explicitly asks for a branch.
## Delegation Contract

Delegation Contract: Follow `C:\Codex\Wiki Files\Project Room Delegation Contract.md`. Jean may delegate this PR's work only to its registered task in `Project Rooms\Jean Wright\working\dispatcher-routing-map.md`; accept and return the same `dispatch_id` under the central contract.

## Action Ownership

Action Ownership: Follow `C:\Codex\Wiki Files\Project Room Delegation Contract.md`. Perform only this PR's documented actions. Delegate another PR's action to its registered task; a missing task/thread id is a blocker, never permission to perform it locally. Return `accepted`, `done`, `blocked`, `needs Wes`, or `rejected as wrong room`.

## PR Messaging

PR Messaging: Follow `C:\Codex\Wiki Files\Project Room Messaging Rule.md`. The central message record is authoritative; task messages are wake-up signals, not delivery proof.
