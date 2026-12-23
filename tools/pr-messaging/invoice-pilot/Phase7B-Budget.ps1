# Reserve whole child deadlines before any irreversible step. The manager
# call and adapter consume a single, monotonically decreasing tick budget.
function Test-LtTickBudget([string]$Stage){
    $required=switch -CaseSensitive ($Stage){
        'Plan'    {225} # plan 10 + claim 120 + checks 25 + adapter 60 + finish 10
        'Claim'   {215}
        'Adapter' {70}
        default   {throw 'UnknownBudgetStage'}
    }
    $available=[math]::Floor($cfg.max_tick_seconds-$watch.Elapsed.TotalSeconds)
    $health.diagnostics["budget_$Stage"]=@{available=$available;required=$required}
    return $available -ge $required
}
