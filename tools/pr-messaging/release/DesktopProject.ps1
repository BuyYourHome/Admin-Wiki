# A project ID is opaque. Only this reviewed validation route uses a local ID.
# The installed worker's destination map remains separate.
function Get-PrStudioValidationPin {
    [pscustomobject]@{
        machine='WESSTUDIO'; project_room='Jean Wright'
        task_id='019e8e54-f8c3-7233-88dd-e1dffd79c9a6'
        project_id='local-179b46f1e14235c8cabe83ed20bc4ece'
        workspace='C:\Codex\Wiki Files'
    }
}

function Test-PrDesktopProjectId($ProjectId,$ThreadId) {
    if ($ProjectId -isnot [string] -or $ThreadId -isnot [string]) { return $false }
    $studio=Get-PrStudioValidationPin
    if ([string]::Equals($ThreadId,$studio.task_id,[StringComparison]::Ordinal)) {
        return [string]::Equals($ProjectId,$studio.project_id,[StringComparison]::Ordinal)
    }
    return $ProjectId -cmatch '^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z'
}

function Test-PrDesktopProjectPin($Pin) {
    if (!(Test-PrDesktopProjectId $Pin.project_id $Pin.task_id)) { return $false }
    if ($Pin.project_id.StartsWith('local-',[StringComparison]::Ordinal)) {
        $studio=Get-PrStudioValidationPin
        foreach ($key in 'machine','project_room','workspace') {
            if ($Pin.$key -isnot [string] -or ![string]::Equals($Pin.$key,$studio.$key,[StringComparison]::Ordinal)) { return $false }
        }
    }
    return $true
}
