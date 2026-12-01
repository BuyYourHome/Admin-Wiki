# Credit Cards Sheet - BYH Projects Copy

## Authorization And Source

- Wes requested a duplicate of the latest Projects tab containing BYH records only, confirmed the workbook saved and closed, explicitly included Pleasant Garden as BYH, and limited central debt to BYH credit cards.
- Source: Teams `Property/Credit Cards Sheet.xlsx`, item `01ZGFUBDN5Z4V4SGGUH5DYEGSHEVYY7PSC`, saved December 1, 2026 at 12:29:29 PM Eastern; baseline eTag ending `5536`.
- Original Projects and every other existing worksheet remain in place. No project workbook was changed.
- Rollback: `Property/Project Template/Rollback Copies/Credit Cards Sheet - before BYH Projects copy 2026-12-01 1229 ET.xlsx`. Verified cloud hash matches the fetched source.

## New Worksheet

- Added `Projects - BYH` directly beside Projects using native Excel worksheet duplication.
- Kept Pond, Rosebrooks, Pleasant Garden, and Banks. Pleasant Garden's BYH classification applies only to this new view; the original Projects owner label remains untouched.
- Retained each project's existing linked metric formulas and saved values. Compacted the four project columns and recalculated their totals, averages, profit summary, liquidation estimate, and runway.
- Removed the other owners' active records and summaries, mixed-owner historical totals, non-BYH card payments, lines of credit, corporate loans, SYH administration, and personal disbursement from the copy.
- Kept the $28,400 reserve and unassigned Admin, Marketing, Operations, and Tech amounts as explicitly labeled copied planning assumptions. Their ownership allocation is not independently established. The new sheet includes a visible note to review that allocation.
- Existing project-level debt/carrying expenses remain part of each property's unchanged metrics; the credit-card-only restriction applies to the additional central debt-payment forecast.
- Reused the existing highest-interest-first payoff model in grouped support rows 55:768 on the new sheet. Filtered accounts by exact `tblCards[Name] = Buy Your Home`; positive balances only. All-owner Payoff Plan remains unchanged and is not a dependency of the new runway.
- Preserved no-new-charges/current-rates/current-payment-budget assumptions, missing-input warnings, 100-account capacity guard, and 600-month horizon. One BYH account has a blank balance and is excluded and counted as such in the support area.

## Verified Results

- Four project expected profit: $441,563.99; average: $110,391.00.
- BYH card balance: $56,541.75; monthly budget: $1,753.00.
- Project monthly cash flow: -$4,645.03. Retained general operating assumptions: -$3,906.00/month.
- Current modeled monthly cash shortfall: $10,304.03. Annual liquidation run-rate: $123,648.31; two average-profit properties; whole-property surplus: $97,133.68.
- Combined modeled resources remain $469,963.99. Liquidation is a transfer, not added resources.
- Card payoff estimate: January 1, 2031, 49 monthly payments from the December 1 estimate date. Portfolio runway: 3.8008119788 years, displayed as 3.8.
- These are conditional estimates using expected profit and copied reserve/overhead assumptions, not a certification of net liquidation cash, closing timing, or the earlier separate profit-versus-equity reconciliation issue.

## Validation

- Hidden, isolated native Excel only; no visible user application opened. External link updates and macros disabled during file work.
- Compared all 600 monthly card payments and ending balances with an independent account-by-account simulation; matched.
- Passed normal save/reopen, automatic calculation, source table sorting, new non-BYH account exclusion, new BYH account inclusion, missing-rate warning, zero BYH balances, and liquidation-allocation invariance. Disposable test changes discarded.
- Original worksheet values/formulas, styles, and merged areas compare unchanged after normalizing Excel's external-link index renumbering. Existing Private Lenders G31 volatile timestamp advanced during calculation; no formula was edited there.
- New worksheet has no cached formula errors and no references to the all-owner payoff schedule or temporary helper worksheet.
- Reviewed the rendered new worksheet and corrected column widths, wrapping, calculator clipping, and its one-page print layout.
- Rechecked unchanged Teams eTag immediately before publication. Uploaded December 1, 2026 at 1:14:39 PM Eastern.
- Candidate SHA256: `21E87BBE3B40400134ACF19B27D1A32E28E6A5AED9F2FEE9BF401E8A72A457A7`.
- A fresh Teams download matched that SHA256 exactly and reopened normally in hidden read-only Excel with the expected BYH values and automatic calculation. After Wes resumed the paused wrap-up, the live Teams hash still matched the published copy, with eTag ending `5537`.
- Removed the three superseded temporary workbook copies after checking the published and rollback copies. Validation notes/scripts remain outside Git; no workbook binary was added to the repository.

## Reusable Lessons

- An owner-specific view must scope project totals, averages, central debt, and payoff-aware runway together. Never leave an all-owner debt schedule behind an owner-only summary.
- Apply explicit owner exceptions only to the authorized new view. Do not silently reclassify the original data.
- Distinguish explicitly identified owner records from unassigned reserves and overhead. Label retained assumptions instead of asserting an unsupported allocation.
- Duplicate native worksheets and use native cell moves for retained external formulas. Copying to new coordinates and reassigning external formula strings caused a transient missing-cache `#REF!` in an otherwise saved-zero Pond income link. The rejected draft was never published. Native moves preserved both the exact reference and saved value, then passed recalculation and reopening.
- Native Excel may renumber external link IDs after dropping an unused link. Compare resolved source paths and formula semantics, not numeric link indices alone.
- Preserve the source and write only the new view. Revalidate after formatting changes, not merely before them.

No Git push authorized. No other Project Room or shared Admin rule edited.
