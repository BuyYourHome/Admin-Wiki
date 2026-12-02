'use client';

import type { Design, Gallery } from '../lib/designs';
import { designImageSource, designPictures, galleryPictures, movePicture, pictureIndex, pictureSelection } from '../lib/design-views';
import { pairedDesignSelection, selectedViewLabel } from '../lib/paired-designs';
import PairedDesignSelectors from './paired-design-selectors';
import useHorizontalSwipe from './use-horizontal-swipe';
import DesignPaintReferences from './design-paint-references';

type Props = {
  gallery: Gallery; selection: Design | null; onChange: (design: Design) => void; onOpen: (design: Design) => void;
  scores: Record<string, number>; total: number; selectedVote: string | null;
  loading: boolean; failed: boolean; saving: boolean; onVote: (id: string) => void;
};

export default function PairedDesignGallery({ gallery, selection, onChange, onOpen, scores, total, selectedVote, loading, failed, saving, onVote }: Props) {
  const current = pairedDesignSelection(gallery.designs, selection)!;
  const label = selectedViewLabel(gallery.designs, current);
  const compact = gallery.id === 'master-bath';
  const pictures = compact ? galleryPictures(gallery.designs) : designPictures(current);
  const index = Math.max(0, pictureIndex(pictures, current));
  const chosen = selectedVote === current.id;
  const votes = scores[current.id] ?? 0;
  const percent = total ? Math.round(votes / total * 100) : 0;
  const advance = (direction: -1 | 1) => {
    if (pictures.length > 1) onChange(pictureSelection(pictures[movePicture(index, direction, pictures.length)]));
  };
  const swipe = useHorizontalSwipe<HTMLButtonElement>({ onPrevious: () => advance(-1), onNext: () => advance(1), enabled: pictures.length > 1 && !saving, allowRootButton: true, resetKey: `${current.id}:${current.image}` });
  return <article className={`design-card full-scene paired-design-gallery${compact?' has-compact-selectors':''}${chosen ? ' chosen' : ''}`} aria-label={`${gallery.name} color scheme and room view`}>
    {!compact&&<PairedDesignSelectors designs={gallery.designs} selection={current} onChange={onChange} disabled={saving}/>}
    <button type="button" className="image-open paired-design-image" {...swipe} onClick={() => onOpen(current)} aria-label={`Enlarge ${current.title}: ${label}`}>
      <img src={designImageSource(current.image)} alt={`My AI design concept: ${current.title}, ${label}`} loading="eager" decoding="async" draggable={false}/>
      <span>VIEW FULL IMAGE ↗</span>
    </button>
    <div className={compact?'paired-design-toolbar':undefined}>
    {compact&&<PairedDesignSelectors compact designs={gallery.designs} selection={current} onChange={onChange} disabled={saving}/>}
    <div className="paired-design-navigation" role="group" aria-label={`${compact ? 'Pictures' : 'Views'} of ${gallery.name}`}>
      <button type="button" disabled={saving || pictures.length < 2} onClick={() => advance(-1)} aria-label={`Previous ${compact ? 'picture' : 'view'} in ${gallery.name}`}>Previous {compact ? 'picture' : 'view'}</button>
      <p role="status" aria-live="polite" aria-atomic="true"><strong>{current.title} · {label}</strong><span>{compact ? 'Picture' : 'View'} {index + 1} of {pictures.length} · one color-scheme choice</span></p>
      <button type="button" disabled={saving || pictures.length < 2} onClick={() => advance(1)} aria-label={`Next ${compact ? 'picture' : 'view'} in ${gallery.name}`}>Next {compact ? 'picture' : 'view'}</button>
    </div>
    </div>
    <div className="card-content">
      <p>{current.detail}</p>
      <DesignPaintReferences design={current}/>
      <button type="button" className={`vote-button${chosen ? ' selected' : ''}`} disabled={saving || loading || failed || chosen} aria-pressed={chosen} onClick={() => onVote(current.id)}>
        <span className="vote-button-copy"><strong>{current.title}</strong><small>{saving ? 'I’m saving…' : chosen ? '✓ Your choice' : selectedVote ? 'Change your vote' : 'Vote for my design'}</small></span>
      </button>
      <p className="paired-design-vote-note">I keep one vote for this color scheme across both views. Choosing a view or color does not cast a vote.</p>
      <div className="result-line"><span>{loading ? 'I’m loading…' : failed ? 'I can’t load totals' : `${votes} ${votes === 1 ? 'vote' : 'votes'}`}</span><span>{!loading && !failed ? `${percent}%` : ''}</span></div>
      <div className="result-track" aria-hidden="true"><i style={{ width: `${percent}%` }}/></div>
    </div>
  </article>;
}
