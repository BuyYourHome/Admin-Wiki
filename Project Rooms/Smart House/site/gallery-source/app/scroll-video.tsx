'use client';

import { useCallback, useEffect, useRef, useState, type ReactNode } from 'react';
import GalleryMediaControls,{type GalleryMediaControlsProps} from './gallery-media-controls';
import useHorizontalSwipe from './use-horizontal-swipe';

export default function ScrollVideo({ label, ratio, children,media }: { label: string; ratio: string; children: ReactNode;media?:GalleryMediaControlsProps }) {
  const shell = useRef<HTMLDivElement>(null);
  const stage = useRef<HTMLDivElement>(null);
  const [expanded, setExpanded] = useState(false);
  const swipe = useHorizontalSwipe<HTMLDivElement>({
    enabled: Boolean(media?.canBrowse),
    onPrevious: () => media?.onPrevious(),
    onNext: () => media?.onNext(),
    resetKey: `${label}:${expanded}`,
  });

  const dismiss = useCallback((returnFocus = false) => {
    setExpanded(false);
    if (returnFocus) shell.current?.querySelector('video')?.focus({ preventScroll: true });
  }, []);
  // Design videos stay inline during scrolling; only an explicit command expands them.
  useEffect(()=>{
    const node=shell.current;if(!node)return;
    const expand=()=>{if(document.querySelector('dialog[open]'))return;setExpanded(true);};
    const collapse=()=>dismiss(true);
    node.addEventListener('pondster-video-expand',expand);node.addEventListener('pondster-video-collapse',collapse);
    return()=>{node.removeEventListener('pondster-video-expand',expand);node.removeEventListener('pondster-video-collapse',collapse);};
  },[dismiss]);

  useEffect(() => {
    if (!expanded) return;
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape' && !document.fullscreenElement) { event.preventDefault(); dismiss(true); }
    };
    const onFocus = (event: FocusEvent) => {
      if (event.target instanceof Node && !stage.current?.contains(event.target)) dismiss();
    };
    document.documentElement.classList.add('has-expanded-scroll-video');
    document.addEventListener('keydown', onKey);
    document.addEventListener('focusin', onFocus);
    return () => {
      document.documentElement.classList.remove('has-expanded-scroll-video');
      document.removeEventListener('keydown', onKey);
      document.removeEventListener('focusin', onFocus);
    };
  }, [expanded, dismiss]);

  return <><div ref={shell} className="scroll-video-shell" style={{ aspectRatio: ratio }} data-expanded={expanded ? 'true' : 'false'}>
    <div ref={stage} {...swipe} className={`scroll-video-stage${expanded ? ' is-expanded' : ''}${media?' has-media-controls':''}`} role="group" aria-label={label}>
      {children}
      {expanded&&media&&<GalleryMediaControls {...media} onClose={()=>dismiss(true)}/>}
      {expanded && !media && <>
        <div className="scroll-video-toolbar"><span>{label}</span><button type="button" onClick={() => dismiss(true)}>Back to my gallery <span aria-hidden="true">↓</span></button></div>
        <p className="scroll-video-hint">Choose Back to my gallery to keep exploring my designs.</p>
      </>}
    </div>
  </div>{!expanded&&media&&<GalleryMediaControls {...media}/>}</>;
}
