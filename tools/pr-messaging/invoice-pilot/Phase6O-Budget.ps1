# Fixture only. Never shrink an in-flight claim to make room for delivery.
$pilotSeconds=@{plan=10;claim=120;guards=25;adapter=60;finish=10}
function Test-PilotBudget([string]$Stage){
    $required=$pilotSeconds.adapter+$pilotSeconds.finish
    if($Stage -in 'Plan','Claim'){$required+=$pilotSeconds.claim+$pilotSeconds.guards}
    elseif($Stage -cne 'Adapter'){throw 'InvalidBudgetStage'}
    if($Stage -ceq 'Plan'){$required+=$pilotSeconds.plan}
    $tickLeft=[math]::Floor($cfg.max_tick_seconds-$watch.Elapsed.TotalSeconds)
    $windowLeft=$cfg.invoice_pilot.end-[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-1
    $available=[math]::Min([double]$tickLeft,[double]$windowLeft)
    $health.diagnostics["budget_$Stage"]=@{available=$available;required=$required}
    return $available -ge $required
}
