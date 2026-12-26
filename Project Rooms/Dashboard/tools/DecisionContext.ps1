function Get-DecisionText($Value, [int]$Limit = 400) {
    if ($Value -isnot [string] -or $Value.Length -gt $Limit -or
        $Value -match '(?i)https?:|www\.|@|\\|[a-f0-9]{32}|token|password|credential|secret|api[_ -]?key|[<>]') { return }
    ($Value -replace '\s+', ' ').Trim()
}

function Get-DecisionMail($Record) {
    if ($Record.source.project_room -ne 'Email Monitor') { return }
    $sources = @($Record.references | Where-Object { $_.outlook_message_id })
    if ($sources.Count -ne 1) { return }
    $mail = $sources[0]
    if ($mail.outlook_message_id -isnot [string] -or
        $mail.outlook_message_id -cne $Record.payload.outlook_message_id -or
        $mail.outlook_link -isnot [string] -or $mail.outlook_link -cne $Record.payload.outlook_link) { return }
    $subject = Get-DecisionText $mail.subject 180
    if (!$subject) { return }
    $source = [ordered]@{subject=$subject; summary=Get-DecisionText $Record.payload.summary}
    if ($mail.received_at_utc -is [datetime] -or $mail.received_at_utc -match '^\d{4}-\d\d-\d\dT') {
        $source.received = ([datetimeoffset]$mail.received_at_utc).UtcDateTime.ToString('o')
    }
    if ($mail.outlook_link -match '^https://outlook\.(office365|office)\.com/owa/\?ItemID=([a-zA-Z0-9%._~+/=-]+)(&exvsurl=1)?&viewmodel=ReadMessage(Item)?$' -and
        [uri]::UnescapeDataString($Matches[2]) -ceq $mail.outlook_message_id) {
        $source.link = $mail.outlook_link
    }
    return $source
}

function Add-DecisionContext($Records, $Items, $Deferred, [bool]$LocalView) {
    $byRef = @{}
    $visible = @{}
    foreach ($item in $Items) {
        if ($item.messageId -and !$item.emailApprovalId -and !$item.workflowRef) {
            $visible[$item.messageId] = $item
        }
    }
    foreach ($record in $Records) {
        if (!$record.message_id) { continue }
        $key = (Get-PrMessageDigest $record.message_id).Substring(0,16)
        $byRef[$key] = if (!$byRef.ContainsKey($key)) { $record }
    }
    foreach ($entry in $Deferred) {
        $record = $byRef[$entry.ref]
        if (!$record -or $entry.count -ne 1 -or $record.destination.project_room -cne $entry.room -or
            $record.destination.machine -cne $entry.machine -or $record.authoritative -isnot [bool] -or
            !$record.authoritative -or 'pr-workflow-v1' -in $record.references.reference_id) { continue }
        $item = $visible[$record.message_id]
        if (!$item -or $item.messageId -cne $record.message_id) { continue }
        try {
            if (!(Test-PrMessageHashValid $record)) { continue }
            $facts = [ordered]@{}
            foreach ($field in 'reference','amount','project','company','blocker') {
                $facts[$field] = Get-DecisionText $item[$field] 700
            }
            if ($record.state -eq 'Needs Wes') {
                $question = Get-DecisionText $record.result.data.decision_question
                if (!$question -and $facts.blocker -match '^[^?!]+[?]$') { $question = $facts.blocker }
                if ($question -match '^[^?!]+[?]$') { $facts.question = $question }
            }
            if ($LocalView) { $facts.mail = Get-DecisionMail $record }
            $entry | Add-Member -NotePropertyName decisionContext -NotePropertyValue $facts
            $item.decisionContext = $facts
        } catch { continue }
    }
}
