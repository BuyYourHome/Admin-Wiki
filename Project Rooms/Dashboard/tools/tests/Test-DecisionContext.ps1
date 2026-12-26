$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\DecisionContext.ps1')
$url = 'https://outlook.office365.com/owa/?ItemID=abc%2B1&exvsurl=1&viewmodel=ReadMessageItem'
$record = [pscustomobject]@{
    authoritative=$true; message_id='fixture'; state='Needs Wes'
    source=@{project_room='Email Monitor'}
    destination=@{project_room='Invoice Entry'; machine='TEST'}
    references=@(@{outlook_message_id='abc+1'; outlook_link=$url; subject='Test invoice'})
    payload=@{outlook_message_id='abc+1'; outlook_link=$url; summary='Invoice received.'}
    result=@{data=@{decision_question='Should the invoice be recorded?'}}
}
function Get-PrMessageDigest($Text) { '0123456789abcdef' }
function Test-PrMessageHashValid($Value) { $true }
function Read-Fixture([bool]$LocalView, $Rows) {
    $item = [ordered]@{messageId='fixture'; blocker='Needs review.'}
    $entry = [pscustomobject]@{ref='0123456789abcdef'; room='Invoice Entry'; machine='TEST'; count=1}
    Add-DecisionContext $Rows @($item) @($entry) $LocalView
    $entry.decisionContext
}
$local = Read-Fixture $true @($record)
if ($local.mail.link -cne $url -or !$local.question) { throw 'Missing verified context' }
$remote = Read-Fixture $false @($record)
if (!$remote.question -or $remote.mail) { throw 'Incorrect remote projection' }
if (Read-Fixture $true @($record,$record)) { throw 'Ambiguous reference' }
$record.references[0].outlook_message_id = $record.payload.outlook_message_id = 'different'
if ((Read-Fixture $true @($record)).mail.link) { throw 'Wrong email' }
$record.payload.summary = 'password: private'
if ((Read-Fixture $true @($record)).mail.summary) { throw 'Private summary' }
'PASS local and remote context, duplicate references, wrong email and private summary'
