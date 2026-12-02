import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire, stripTypeScriptTypes } from 'node:module';
import ts from 'typescript';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { pairedViewLabels, pairedDesignSelection, movePairedView, movePairedScheme } from '../lib/paired-designs.ts';

// These synthetic pairs exist only in this offline test, never in the public catalog.
const designs = Array.from({length:6},(_,index)=>({id:`test-scheme-${index+1}`,title:`Test scheme ${index+1}`,image:`/test-only/${index+1}-vanity.png`,detail:'Synthetic test fixture',views:[{image:`/test-only/${index+1}-vanity.png`,label:'Vanity view'},{image:`/test-only/${index+1}-shower.png`,label:'Shower view'}]}));
const original=JSON.stringify(designs);
assert.deepEqual(pairedViewLabels(designs),['Vanity view','Shower view']);
let current=pairedDesignSelection(designs,null);
assert.equal(current.id,'test-scheme-1');
current=pairedDesignSelection(designs,current,undefined,'Shower view');
for(const design of designs){
 current=pairedDesignSelection(designs,current,design.id);
 assert.equal(current.id,design.id);assert.equal(current.image,design.views[1].image,'Changing color retains the shower angle.');
 const other=movePairedView(designs,current,1);assert.equal(other.id,current.id,'Changing view retains its voting ID.');assert.equal(other.image,design.image);
}
assert.equal(movePairedScheme(designs,current,1).id,designs[0].id);
assert.equal(movePairedScheme(designs,current,1).image,designs[0].views[1].image,'Scheme wrap retains the angle.');
const reordered={...designs[2],image:designs[2].views[1].image,views:[{...designs[2].views[1],label:'shower VIEW'},designs[2].views[0]]};
const mixed=[designs[0],reordered];assert.ok(pairedViewLabels(mixed));
const retained=pairedDesignSelection(mixed,pairedDesignSelection(mixed,null,designs[0].id,'Shower view'),reordered.id);
assert.equal(retained.image,reordered.views[0].image,'Labels, rather than source array positions, match viewpoints.');
const missing=[designs[0],{...designs[1],views:[designs[1].views[0]]}];assert.equal(pairedViewLabels(missing),null);
assert.equal(pairedDesignSelection(missing,current,designs[1].id,'Shower view').image,designs[1].image,'A missing view falls back safely to that scheme’s first view.');
assert.equal(pairedViewLabels([{...designs[0],views:[designs[0].views[0],designs[0].views[0]]}]),null);
assert.equal(pairedViewLabels([{id:'single',title:'Single',image:'single.png',detail:''}]),null);
assert.equal(pairedDesignSelection([],null),null);assert.equal(movePairedView([],null,1),null);assert.equal(movePairedScheme([],null,1),null);
assert.equal(JSON.stringify(designs),original,'The source catalog remains immutable.');

const require=createRequire(import.meta.url);
for(const extension of ['.ts','.tsx'])require.extensions[extension]=(module,path)=>module._compile(ts.transpileModule(readFileSync(path,'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022}}).outputText,path);
const Selectors=require('../app/paired-design-selectors.tsx').default;
const Gallery=require('../app/paired-design-gallery.tsx').default;
const buttons=node=>{const found=[];function visit(item){if(!item||typeof item!=='object')return;if(item.type==='button')found.push(item);React.Children.forEach(item.props?.children,visit);}visit(node);return found;};
let changes=0;current=designs[0];
const select=label=>buttons(Selectors({designs,selection:current,onChange:next=>{current=next;changes++;}})).find(button=>button.props['aria-label']===label).props.onClick();
select('Show Shower view');select('Choose Test scheme 4 color scheme');assert.equal(current.image,designs[3].views[1].image);assert.equal(changes,2);
const controls=renderToStaticMarkup(React.createElement(Selectors,{designs,selection:current,onChange(){}}));
assert.equal((controls.match(/color scheme"/g)||[]).length,6);assert.match(controls,/aria-label="Show Shower view" aria-pressed|aria-pressed="true" aria-label="Show Shower view"/);
const html=renderToStaticMarkup(React.createElement(Gallery,{gallery:{id:'test',name:'Test room',summary:'',designs},selection:current,onChange(){},onOpen(){},scores:{},total:0,selectedVote:null,loading:false,failed:false,saving:false,onVote(){}}));
assert.match(html,/Test scheme 4, Shower view/);assert.equal((html.match(/Vote for my design/g)||[]).length,1,'One scheme vote serves both pictures.');

const page=readFileSync(new URL('../app/page.tsx',import.meta.url),'utf8');
const start=page.indexOf('  function voteCurrentPicture('),end=page.indexOf('\n  function cancelVoiceHover',start);
const voteBody=stripTypeScriptTypes(page.slice(start,end));let votes=[];
const voteCurrent=new Function('zoom','menu','gallery','pairedSelections','room','pairedViewLabels','pairedDesignSelection','vote',`${voteBody};return voteCurrentPicture();`);
const testGallery={id:'test',designs};
const run=menu=>voteCurrent(null,menu,testGallery,{test:current},'test',pairedViewLabels,pairedDesignSelection,id=>{votes.push(id);return Promise.resolve({status:'saved',designId:id});});
assert.deepEqual(await run('Contact'),{status:'no-picture'});assert.deepEqual(await run('Own'),{status:'no-picture'});assert.equal(votes.length,0,'Hidden paired galleries cannot receive a spoken vote.');
await run('Design');assert.deepEqual(votes,[current.id]);
console.log('PASS: six synthetic schemes/twelve views, angle-preserving scheme changes, independent scheme voting IDs, view wrap, label/order matching, missing-view fallback, real selector callbacks, single vote control and visible-only inline voting; no network or saved votes.');
