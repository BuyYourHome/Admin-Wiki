# This private manager only performs transport. Recipient actions use the canonical manager.
if($QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$' -or $ForceOffline){throw 'PilotQueue'}
$pilotId='test-em-invoice-5de7a0392ad4439d8b1944d7a061c7bd'
switch -CaseSensitive ($Action){
    'List' {if($DestinationMachine -cne 'OFFICEASSIST'){throw 'PilotInventory'}}
    'Get' {if($MessageId -cnotin @($pilotId,
        'prmsg-email-monitor-invoice-entry-capitalone-6426-statement-20261212-001',
        'prmsg-codex-environment-handoff-repair-20261008-doc-scan-001')){throw 'PilotRead'}}
    {$_ -cin 'ConditionalClaim','ReconcileAttempt'} {
        if($MessageId -cne $pilotId -or $Mode -cne 'Live' -or
           $TransportOwner -cne 'low-token-officeassist' -or $Generation -cne '0.4.0' -or
           $ActorTaskId -cne '01a09d84-a309-7591-a790-e770fcb53dee'){throw 'PilotWrite'}
    }
    default {throw 'PilotAction'}
}
