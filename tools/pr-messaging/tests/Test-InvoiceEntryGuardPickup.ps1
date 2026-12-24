# Offline integration only. No production evidence, scheduler or external actions.
$ErrorActionPreference = 'Stop'
$toolRoot = Split-Path -Parent $PSScriptRoot
$manager = "$toolRoot\Manage-ProjectRoomMessage.ps1"
. "$toolRoot\low-token\Common.ps1"
. "$toolRoot\RecipientPickup.ps1"
. "$toolRoot\release\InvoiceEntryGuard.ps1"
Import-Module "$toolRoot\ProjectRoomDeferrals.psm1" -Scope Local -Force

# Import the actual lock/receipt code and the existing offline test bindings.
# Never run the entry points while loading functions.
foreach ($source in $manager,"$PSScriptRoot\Test-RecipientPickup.ps1") {
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$errors)
    if ($errors.Count) { throw "Cannot load fixture functions from $source" }
    foreach ($node in $ast.EndBlock.Statements) {
        if ($node -is [Management.Automation.Language.FunctionDefinitionAst] -and
            ($source -eq $manager -or $node.Name -in 'Read-Plan','Receive-One','Assert-Case','New-Request')) {
            . ([scriptblock]::Create($node.Extent.Text))
        }
    }
}

$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
Assert-IeDirectory $tempRoot
$fixture = Join-Path $tempRoot "byh-ie-pickup-$([guid]::NewGuid().ToString('N'))"
$QueuePath = Join-Path $fixture 'queue'
$guard = Join-Path $fixture 'guard'
$rooms = Get-PrPickupRooms
$ie = 'Invoice Entry'
$em = 'Email Monitor'
$oldMachine = $env:COMPUTERNAME
$oldThread = $env:CODEX_THREAD_ID
function Get-IeUtcNow { $script:clock }
$script:clock = [DateTimeOffset]'2027-01-04T14:59:00Z'
$null = New-Item -ItemType Directory -Path $fixture
try {
    $null = New-Item -ItemType Directory -Path $guard
    Initialize-IeGuard -Directory $guard
    # Identity simulation exists only in this disposable test process.
    $env:COMPUTERNAME = 'OFFICEASSIST'
    $env:CODEX_THREAD_ID = $rooms[$ie]
    $local = @{QueuePath=$QueuePath; SpoolPath="$fixture\spool"}
    & $manager @local -Action Initialize | Out-Null
    $binding = @{MessageId='fixture-invoice'; ActorProjectRoom=$ie; ActorTaskId=$rooms[$ie]}
    & $manager @local -Action Send -MessageId $binding.MessageId -DispatchId $binding.MessageId -MessageType request `
        -SourceProjectRoom $em -SourceTaskId $rooms[$em] -SourceMachine OFFICEASSIST `
        -DestinationProjectRoom $ie -DestinationTaskId $rooms[$ie] -DestinationMachine OFFICEASSIST `
        -AuthorizationJson '{"authorized_by":"fixture","scope":"intake","instruction":"offline","business_action_authorized":false,"evidence_reference":"origin"}' `
        -ReferencesJson '[{"reference_id":"origin","sender":"fixture","outlook_message_id":"mock-mail"}]' `
        -PayloadJson '{"outlook_message_id":"mock-mail","vendor":"Sample","invoice_number":"123"}' | Out-Null
    $evidence = @{Digest='D'*64; Holds=@(@{project_room=$em;message_id='other-hold'}); BlockingMessageIds=@()}
    $plan = Read-Plan
    $inventory = Read-PrPickupInventory
    $record = & $manager @local @binding -Action Get | ConvertFrom-Json
    Assert-Case ($plan.candidates -eq 1 -and $plan.next_for_review.version -ceq (Get-LtVersion $record)) 'local selection matches exact review'
    $work = @{Directory=$guard; WorkKeys=@(Get-IeRecordKeys $record)}
    $owner = Invoke-IeGuard @work -Action Enter -Mode Direct
    Assert-Case ($owner.status -ceq 'Acquired' -and (Invoke-IeGuard @work -Action Begin -Token $owner.token).status -ceq 'Started') 'direct acquisition before receipt'
    $accepted = Receive-One $plan $inventory
    $saved = & $manager @local @binding -Action Get | ConvertFrom-Json
    Assert-Case ($accepted.version -ceq (Get-LtVersion $saved) -and (Test-LtAcceptedNotification $saved) -and
        $saved.state -ceq 'Accepted' -and !$accepted.business_action_performed) 'canonical receipt verified'
    $null = & $manager @local @binding -Action StartProcessing
    $processing = & $manager @local @binding -Action Get | ConvertFrom-Json
    $digest = Get-LtVersion $processing
    Assert-Case ($processing.state -ceq 'Processing' -and $processing.events.Count -eq 3 -and
        $processing.events[-1].event -ceq 'ProcessingStarted' -and
        $processing.receipt.accepted_at_utc -ceq $saved.receipt.accepted_at_utc) 'one acceptance and one processing transition'

    $script:clock = [DateTimeOffset]'2027-01-04T15:00:01Z'
    $scheduled = @{Mode='Scheduled'; DueUtc='2027-01-04T15:00:00Z'}
    Assert-Case ((Invoke-IeGuard @work -Action Enter -Mode Direct).status -ceq 'Busy' -and
        (Invoke-IeGuard @work -Action Enter @scheduled).status -ceq 'Busy') 'work stays exclusive after queue lock release'
    Assert-Case ((Invoke-IeGuard -Directory $guard -Action Checkpoint -Token $owner.token -Evidence $digest).status -ceq 'Released' -and
        (Invoke-IeGuard @work -Action Enter @scheduled).status -ceq 'SkipSlot') 'checkpoint releases owner without replaying missed slot'

    $script:clock = [DateTimeOffset]'2027-01-04T15:15:01Z'
    $scheduled.DueUtc = '2027-01-04T15:15:00Z'
    $resume = & $manager @local @binding -Action Get | ConvertFrom-Json
    Assert-Case ((Test-LtAcceptedNotification $resume) -and (Get-LtVersion $resume) -ceq $digest -and
        (Read-Plan).candidates -eq 0) 'validated existing receipt, no fresh pickup'
    $work.WorkKeys = @(Get-IeRecordKeys $resume)
    $turn = Invoke-IeGuard @work -Action Enter @scheduled
    Assert-Case ($turn.status -ceq 'Acquired' -and $turn.token -cne $owner.token -and
        (Invoke-IeGuard @work -Action Begin -Token $turn.token).status -ceq 'Started') 'next scheduled turn can resume existing work'
    $isolated = Invoke-IeGuard -Directory $guard -Action Isolate -Token $turn.token -Evidence $digest
    foreach ($key in 'invoice/sample/123','mail/mock-mail') {
        $alias = Invoke-IeGuard -Directory $guard -Action Enter -Mode Direct -WorkKeys @('dispatch/other',$key)
        Assert-Case ($isolated.status -ceq 'Isolated' -and $alias.status -ceq 'Protected' -and
            $alias.reference -ceq $isolated.reference) "new dispatch protected by $key"
    }
    $held = Invoke-IeGuard -Directory $guard -Action Enter -Mode Direct -WorkKeys 'mail/pending'
    $null = Invoke-IeGuard -Directory $guard -Action Isolate -Token $held.token -Evidence ('C'*64)
    $null = New-Request 'first-pending' 'pending'
    $null = New-Request 'next-independent' 'unrelated'
    $inventory = Read-PrPickupInventory
    $rows = @(Get-PrPickupRecords -Root $QueuePath -Inventory $inventory)
    $excluded = @(Get-IeGuardExclusions -Directory $guard -Records $rows)
    $available = Get-PrPickupPlan $rows $ie $evidence $excluded
    Assert-Case ($excluded.Count -eq 2 -and 'first-pending' -in $excluded -and $binding.MessageId -in $excluded -and
        $available.candidates -eq 1 -and $available.next_for_review.message_id -ceq 'next-independent') 'one pass skips isolated queued and processing records'
    $independent = $rows | Where-Object { $_.message_id -ceq $available.next_for_review.message_id }
    $other = Invoke-IeGuard -Directory $guard -Action Enter -Mode Direct -WorkKeys @(Get-IeRecordKeys $independent)
    $final = & $manager @local @binding -Action Get | ConvertFrom-Json
    Assert-Case ($other.status -ceq 'Acquired' -and (Get-LtVersion $final) -ceq $digest -and
        !$final.attempt_count -and !$final.result) 'unrelated work available and original record unchanged'
} finally {
    $env:COMPUTERNAME = $oldMachine
    $env:CODEX_THREAD_ID = $oldThread
    $resolved = (Resolve-Path -LiteralPath $fixture).Path
    if ($resolved -cne $fixture -or (Split-Path -Parent $resolved) -ine $tempRoot -or
        (Split-Path -Leaf $resolved) -cnotmatch '\Abyh-ie-pickup-[0-9a-f]{32}\z' -or
        ([IO.File]::GetAttributes($resolved) -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe fixture cleanup' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
