import { ledStripDiagram, rgbcctWiringDiagram } from '../lib/led-strip-diagram';
import './lighting-controls.css';
import BelongCard from './belong-card';

export default function LedStripDiagram() {
  return <BelongCard id="pondster-own-led-strip-diagram" className="lighting-diagram" title="My LED-strip diagrams and controls" headingId="led-strip-diagram-heading">
    <BelongCard id="pondster-own-rgbcct-wiring" title={rgbcctWiringDiagram.title} headingId="rgbcct-wiring-heading" level={3}>
      <span className="pending-tag">12-VOLT CONNECTION REFERENCE</span>
      <p>{rgbcctWiringDiagram.summary}</p>
      <figure><a href={rgbcctWiringDiagram.pdf} target="_blank" rel="noopener noreferrer" aria-label="View my 12-volt RGB+CCT wiring PDF"><img src={rgbcctWiringDiagram.image} width={1584} height={1224} loading="lazy" alt="12-volt RGB+CCT wiring: one matched 12-volt supply powers the strip common positive and Shelly Pro RGBWW PM; O1 to R, O2 to G, O3 to B, O4 to warm white, O5 to cool white."/></a><figcaption>{rgbcctWiringDiagram.caption}</figcaption></figure>
      <p>{rgbcctWiringDiagram.limits}</p>
      <div className="lighting-diagram-links"><a className="solid-link" href={rgbcctWiringDiagram.pdf} target="_blank" rel="noopener noreferrer">View my 12-volt RGB+CCT wiring (PDF)</a><a href={rgbcctWiringDiagram.pdf} download="rgbcct-12v-wiring.pdf">Download my 12-volt diagram</a></div>
    </BelongCard>
    <h3>{ledStripDiagram.title}</h3>
    <span className="pending-tag">SUPPLIED PLANNING EXAMPLE</span>
    <p>{ledStripDiagram.summary}</p>
    <figure><a href={ledStripDiagram.pdf} target="_blank" rel="noopener noreferrer" aria-label="View the supplied generic 12-volt LED-strip example PDF"><img src={ledStripDiagram.image} width={1320} height={1020} loading="lazy" alt="Supplied LED example: a BLU Bluetooth wall station and a separate wired manual switch both control one Pro RGBWW PM, which dims 12-volt strips."/></a><figcaption>{ledStripDiagram.caption}</figcaption></figure>
    <p>{ledStripDiagram.limits}</p>
    <p>The Pro’s stated limits are 6 amps per output and 16 amps combined. My source output plan keeps channel quantities separate from controller quantities; supply sizing, cable routes, protection and exact equipment acceptance still need review.</p>
    <div className="lighting-diagram-links"><a className="solid-link" href={ledStripDiagram.pdf} target="_blank" rel="noopener noreferrer">View my LED-strip example (PDF)</a><a href={ledStripDiagram.pdf} download="generic-led-strip-control.pdf">Download the supplied PDF</a></div>
  </BelongCard>;
}
