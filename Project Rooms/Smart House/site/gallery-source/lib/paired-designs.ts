import type { Design } from './designs';
import { designPictures, movePicture, pictureSelection } from './design-views';

const key = (value: string) => value.trim().toLowerCase();

/** A paired set has the same named viewpoints in every scheme, never inferred pictures. */
export function pairedViewLabels(designs: readonly Design[]): string[] | null {
  const first = designs[0]?.views;
  if (!first || first.length < 2) return null;
  const labels = first.map(view => view.label.trim());
  const keys = labels.map(key);
  if (keys.some(label => !label) || new Set(keys).size !== keys.length) return null;
  return designs.every(design => {
    const views = design.views;
    if (!views || views.length !== keys.length || new Set(views.map(view => key(view.label))).size !== keys.length) return false;
    return keys.every(label => views.some(view => key(view.label) === label));
  }) ? labels : null;
}

export function selectedViewLabel(designs: readonly Design[], current: Design | null): string | null {
  const owner = designs.find(design => design.id === current?.id);
  return owner?.views?.find(view => view.image === current?.image)?.label ?? owner?.views?.[0]?.label ?? null;
}

/** Switching a scheme keeps the named viewpoint; a missing view safely uses its first picture. */
export function pairedDesignSelection(designs: readonly Design[], current: Design | null, designId?: string, viewLabel?: string): Design | null {
  const owner = designs.find(design => design.id === designId)
    ?? designs.find(design => design.id === current?.id)
    ?? designs[0];
  if (!owner) return null;
  const label = viewLabel ?? selectedViewLabel(designs, current);
  const pictures = designPictures(owner);
  const picture = pictures.find(item => label !== null && key(item.label) === key(label)) ?? pictures[0];
  return picture ? pictureSelection(picture) : null;
}

export function movePairedView(designs: readonly Design[], current: Design | null, direction: -1 | 1): Design | null {
  const selection = pairedDesignSelection(designs, current);
  if (!selection) return null;
  const owner = designs.find(design => design.id === selection.id)!;
  const pictures = designPictures(owner);
  const index = Math.max(0, pictures.findIndex(picture => picture.image === selection.image));
  return pictureSelection(pictures[movePicture(index, direction, pictures.length)]);
}

export function movePairedScheme(designs: readonly Design[], current: Design | null, direction: -1 | 1): Design | null {
  if (!designs.length) return null;
  const index = Math.max(0, designs.findIndex(design => design.id === current?.id));
  return pairedDesignSelection(designs, current, designs[movePicture(index, direction, designs.length)].id);
}
