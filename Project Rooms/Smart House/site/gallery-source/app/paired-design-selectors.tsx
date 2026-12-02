'use client';

import type { Design } from '../lib/designs';
import { pairedDesignSelection, pairedViewLabels, selectedViewLabel } from '../lib/paired-designs';

type Props = { designs: readonly Design[]; selection: Design; onChange: (design: Design) => void; disabled?: boolean };

export default function PairedDesignSelectors({ designs, selection, onChange, disabled = false }: Props) {
  const labels = pairedViewLabels(designs);
  if (!labels) return null;
  const currentLabel = selectedViewLabel(designs, selection);
  const choose = (designId?: string, label?: string) => {
    const next = pairedDesignSelection(designs, selection, designId, label);
    if (next) onChange(next);
  };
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
