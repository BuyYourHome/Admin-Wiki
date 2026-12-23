'use strict'

// Compare two supplied JSON summaries offline. This is neither a host inspector
// nor an installer. A match cannot authenticate evidence or authorize a change.
// Keep these historical pins separate from fresh observations. A new host or
// predecessor needs its own independent review, even with identical payloads.
const OFFICEASSIST_0416 = Object.freeze({
  machine: 'OFFICEASSIST',
  sid: 'S-1-5-21-2400897705-814644915-876046736-1010',
  dispatcher: '01a09d84-a309-7591-a790-e770fcb53dee',
  elevated: false,
  task: 'BYH PR Messaging Worker - OFFICEASSIST',
  release: '0.4.16',
  enabled: false,
  instances: 0,
  execution_seconds: 390,
  interval_seconds: 60,
  overlap: 'IgnoreNew',
  trigger_override: false,
  // Phase 7M selected task, security descriptor, payload and transition.
  xml_sha256: '4F58F95AF6B3A81E6DCE5D77E985322906D88D418FB4EBA2B739C0AADC8F792F',
  descriptor_sha256: '21FA3AD0F434B30301866403F81EDE252FC307DB560D0A2710A2C663A40D7B35',
  payload_sha256: '94CBF5D1AABF53B22989873326937D2646C4FF7713D087534C650A910B00A082',
  config_sha256: '8F24B05DA3337BB6E1F53820E2DC8EC1B1358D2A7BBF3865622D975C9728A881',
  intent_sha256: '9AEFF3798B24B7F3EC8DAAFA711369041CEBCD47B1EE7E0AF4D1CD405678227F',
  // Phase 7N installed.proof and installed.owner_digest, not a claim about
  // the separate historical message coverage check, which was incomplete.
  proof_sha256: '21F40066BE7AEE7472272FE6B511D1A5111A0F31C85EB0A8B5AEE9D61168E300',
  owner_sha256: '8282C8A9EB3B7221827A40B8ACE2B1866F067264819B6B04F1185B5DD89BD556',
  holds_sha256: '62D75169B867BFD6D5C61B9E8F209FDE972D7B5A6C47EA692F75D2E9CBAF3FEA',
  journal_sha256: '3DC529495B27595C8328BA3011A465504F90F079E77E083464EC8EA6C7F69B5A',
  markers: 36,
  // Computed using the original 0.4.15 XML and the current markers per 7M.
  original_xml_markers_sha256: 'C7B8AE9DC4F809502C3FD9B6CCB2B935AEA3430E7C508706192AFAE997837BA3',
  cli_package: 'OpenAI.Codex_26.1215.8310.0_x64__2p2nqsd0c76g0',
  cli_sha256: '682A6CDCB52E465A186EC5F075D12A38D1CF49A9B220BB2303303E922FDC5F4E',
  cli_signer: 'E52BBC27A101A27D2DE3FCF62E8D18A31DEF4D28',
  cli_identity: '95-3C-53-C6-7D-53-C6-76-F0-86-0A-00-00-00-09-00-00-00-00-00-00-00-00-00',
  cli_signature_valid: true
})

// candidate_sha256 is SHA-256 of the candidate's sorted inventory bytes
// (lowercase digest, two spaces, relative slash path and LF per file).
// It must come from the independent review, never from an observed fallback.
function compareUpgrade(review, observed) {
  const base = OFFICEASSIST_0416
  const scope = { machine: base.machine, release: base.release, candidate: '0.4.17-review' }
  const blockers = []
  const check = (label, input, pins) => {
    if (!input || typeof input !== 'object' || Array.isArray(input)) {
      blockers.push('Unknown/' + label)
      return
    }
    for (const [key, pin] of Object.entries(pins)) {
      const value = Object.getOwnPropertyDescriptor(input, key)?.value
      const field = label + '/' + key
      if (value == null || value === '') blockers.push('Unknown/' + field)
      else if (key === 'candidate_sha256') {
        if (typeof value !== 'string' || !/^[0-9a-f]{64}$/i.test(value) ||
            /^0+$/.test(value) || value.toUpperCase() === base.payload_sha256)
          blockers.push('Invalid/' + field)
        else if (pin && value.toUpperCase() !== pin) blockers.push('Drift/' + field)
      } else if (typeof value === 'string' && (key.endsWith('_sha256') || key === 'cli_signer')) {
        if (!/^[0-9a-f]+$/i.test(value) || value.toUpperCase() !== pin) blockers.push('Drift/' + field)
      } else if (value !== pin) blockers.push('Drift/' + field)
    }
    if (Object.keys(input).some(key => !Object.hasOwn(pins, key)))
      blockers.push('UnexpectedFields/' + label)
  }
  check('review', review, { ...scope, candidate_sha256: null })
  const digest = Object.getOwnPropertyDescriptor(review ?? {}, 'candidate_sha256')?.value
  check('observed', observed, {
    ...base, ...scope,
    candidate_sha256: typeof digest === 'string' ? digest.toUpperCase() : null,
    candidate_enabled: false,
    candidate_holds_sha256: base.holds_sha256,
    // A successor would roll back to the currently selected disabled 0.4.16,
    // not its own predecessor 0.4.15 and never to an enabled task.
    rollback_release: base.release,
    rollback_enabled: false,
    rollback_xml_sha256: base.xml_sha256,
    rollback_descriptor_sha256: base.descriptor_sha256,
    rollback_holds_sha256: base.holds_sha256
  })
  return {
    status: blockers.length ? 'Blocked' : 'Compared', blockers,
    freshReviewRequired: blockers.length > 0, approved: false, authority: 'None'
  }
}

module.exports = { compareUpgrade, OFFICEASSIST_0416 }
