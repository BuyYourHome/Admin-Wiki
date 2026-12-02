import type { Design } from '../lib/designs';

export default function DesignPaintReferences({design}:{design:Pick<Design,'paintReferences'|'paintReferenceNote'>}) {
  if(!design.paintReferences?.length)return null;
  return <details className="design-paint-references">
    <summary>My paint color references</summary>
    <dl>{design.paintReferences.map(paint=><div key={paint.role}>
      <dt>{paint.role}</dt><dd><a href={paint.url} target="_blank" rel="noopener noreferrer">{paint.code} {paint.name}</a></dd>
    </div>)}</dl>
    <p>{design.paintReferenceNote??'These are visual matches. Compare physical samples beside my tile under my bathroom lighting before ordering.'}</p>
  </details>;
}
