'use client';

import type { Design } from '../lib/designs';
import { pairedDesignSelection, pairedViewLabels, selectedViewLabel } from '../lib/paired-designs';

type Props = { designs: readonly Design[]; selection: Design; onChange: (design: Design) => void; disabled?: boolean; compact?: boolean };

export default function PairedDesignSelectors({ designs, selection, onChange, disabled = false, compact = false }: Props) {
  const labels = pairedViewLabels(designs);
  if (!labels) return null;
  const currentLabel = selectedViewLabel(designs, selection);
  const choose = (designId?: string, label?: string) => {
    const next = pairedDesignSelection(designs, selection, designId, label);
    if (next) onChange(next);
  };
  if (compact) return <div className="paired-design-selectors is-compact">
    <label className="paired-design-axis"><strong>Color scheme</strong><span className="paired-design-select-field">
      <select aria-label="Color scheme" value={selection.id} disabled={disabled} onChange={event=>choose(event.target.value)}>
        {designs.map(design=><option key={design.id} value={design.id}>{design.title}</option>)}
      </select>
    </span></label>
    <label className="paired-design-axis"><strong>Room view</strong><span className="paired-design-select-field">
      <select aria-label="Room view" value={currentLabel??labels[0]} disabled={disabled} onChange={event=>choose(undefined,event.target.value)}>
        {labels.map(label=><option key={label} value={label}>{label}</option>)}
      </select>
    </span></label>
  </div>;
  return <div className="paired-design-selectors">
    {designs.length > 1 && <div className="paired-design-axis">
      <strong>Color scheme</strong>
      <div className="paired-design-options" role="group" aria-label="Color schemes">
        {designs.map(design => <button key={design.id} type="button" disabled={disabled} aria-pressed={selection.id === design.id}
          aria-label={`Choose ${design.title} color scheme`} onClick={() => choose(design.id)}>{design.title}</button>)}
      </div>
    </div>}
    <div className="paired-design-axis">
      <strong>Room view</strong>
      <div className="paired-design-options" role="group" aria-label="Room viewpoints">
        {labels.map(label => <button key={label} type="button" disabled={disabled} aria-pressed={currentLabel?.trim().toLowerCase() === label.trim().toLowerCase()}
          aria-label={`Show ${label}`} onClick={() => choose(undefined, label)}>{label}</button>)}
      </div>
    </div>
  </div>;
}
