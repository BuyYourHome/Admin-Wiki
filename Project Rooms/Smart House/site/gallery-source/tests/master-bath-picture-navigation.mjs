import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import ts from 'typescript';
import React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import {galleries} from '../lib/designs.ts';
import {galleryPictures, pictureSelection} from '../lib/design-views.ts';
import {galleryVoiceSelection} from '../lib/pondster-gallery.ts';

const bath=galleries.find(gallery=>gallery.id==='master-bath');
const pictures=galleryPictures(bath.designs);
const source=JSON.stringify(bath);
assert.equal(pictures.length,12);
let current=galleryVoiceSelection(null,bath.id,'first');
for(const picture of pictures){
 assert.equal(current.id,picture.design.id);assert.equal(current.image,picture.image);
 current=galleryVoiceSelection(current,bath.id,'next');
}
assert.equal(current.image,pictures[0].image,'Spoken next wraps after all twelve pictures.');
current=galleryVoiceSelection(current,bath.id,'previous');
assert.equal(current.id,pictures[11].design.id);assert.equal(current.image,pictures[11].image,'Previous wraps to the sixth Shower view.');
assert.equal(galleryVoiceSelection(current,bath.id,'first').image,pictures[0].image);
const nextScheme=galleryVoiceSelection(pictureSelection(pictures[1]),bath.id,'next-scheme');
assert.equal(nextScheme.id,bath.designs[1].id);assert.equal(nextScheme.image,bath.designs[1].views[1].image,'Next scheme still preserves the Shower angle.');

const require=createRequire(import.meta.url);
for(const extension of ['.ts','.tsx'])require.extensions[extension]=(module,path)=>module._compile(ts.transpileModule(readFileSync(path,'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022}}).outputText,path);
const Gallery=require('../app/paired-design-gallery.tsx').default;
const Viewer=require('../app/gallery-image-viewer.tsx').default;
const Selectors=require('../app/paired-design-selectors.tsx').default;
const swipe=require('../app/use-horizontal-swipe.ts');
const react=require('react');
const savedSwipe=swipe.default;
const savedHooks={useRef:react.useRef,useId:react.useId,useEffect:react.useEffect};
const elements=node=>{const found=[];function visit(item){if(!item||typeof item!=='object')return;if(typeof item.type==='function'){visit(item.type(item.props));return;}found.push(item);React.Children.forEach(item.props?.children,visit);}visit(node);return found;};
const findButton=(node,label)=>elements(node).find(item=>item.type==='button'&&item.props['aria-label']===label);
let votes=0;
const voteIds=[];
const onChange=selection=>{current=selection;};
const galleryProps={gallery:bath,onChange,onOpen(){},scores:{},total:0,selectedVote:null,loading:false,failed:false,saving:false,onVote(id){votes++;voteIds.push(id);}};
try{
 // Only isolate browser hooks; invoke the actual component navigation callbacks.
 swipe.default=()=>({});
 Object.assign(react,{useRef:()=>({current:null}),useId:()=>':test:',useEffect(){}});
 const main=()=>Gallery({...galleryProps,selection:current});
 const modal=()=>Viewer({design:current,onChange,onClose(){},voting:{selected:null,disabled:false,saving:false,onVote(id){votes++;voteIds.push(id);}}});
 for(const [component,label] of [[main,'Next picture in Master Bath'],[modal,'Next picture in Master Bath']]){
  current=bath.designs[0];
  for(const [index,picture] of pictures.entries()){
   assert.equal(current.id,picture.design.id);assert.equal(current.image,picture.image);
   const node=component();assert.match(renderToStaticMarkup(node),new RegExp(`Picture ${index+1} of 12`));
   findButton(node,label).props.onClick();
  }
  assert.equal(current.image,pictures[0].image);
  findButton(component(),'Previous picture in Master Bath').props.onClick();
  assert.equal(current.id,pictures[11].design.id);assert.equal(current.image,pictures[11].image);
 }
 assert.equal(votes,0,'Browsing either component never casts a vote.');
 const selects=()=>elements(Selectors({designs:bath.designs,selection:current,onChange,compact:true})).filter(item=>item.type==='select');
 selects().find(item=>item.props['aria-label']==='Color scheme').props.onChange({target:{value:bath.designs[2].id}});
 assert.equal(current.image,bath.designs[2].views[1].image,'Scheme dropdown keeps the current Shower angle.');
 selects().find(item=>item.props['aria-label']==='Room view').props.onChange({target:{value:'Vanity view'}});
 assert.equal(current.id,bath.designs[2].id);assert.equal(current.image,bath.designs[2].views[0].image,'View dropdown keeps the selected scheme.');
 findButton(main(),'Next picture in Master Bath').props.onClick();
 const mainVote=elements(main()).find(item=>item.type==='button'&&item.props.className?.startsWith('vote-button'));
 mainVote.props.onClick();assert.equal(votes,1,'Only the explicit vote callback casts a vote.');
 assert.deepEqual(voteIds,[bath.designs[2].id]);
 assert.equal(current.id,bath.designs[2].id,'Both views retain the same voting ID.');
 const deck=galleries.find(gallery=>gallery.id==='back-deck');
 current=pictureSelection(galleryPictures(deck.designs)[1]);
 const deckNode=Gallery({...galleryProps,gallery:deck,selection:current});
 assert.match(renderToStaticMarkup(deckNode),/View 2 of 2/);
 findButton(deckNode,'Next view in Back Deck').props.onClick();
 assert.equal(current.id,deck.designs[0].id);assert.equal(current.image,deck.designs[0].image,'Other paired galleries keep within-choice view navigation.');
}finally{
 swipe.default=savedSwipe;Object.assign(react,savedHooks);
}
assert.equal(JSON.stringify(bath),source,'Browsing leaves the source catalog immutable.');
console.log('PASS: Master Bath main/modal/spoken navigation traverses all twelve pictures, wraps both directions, preserves dropdown independence and scheme-angle commands, retains six voting IDs, and leaves Back Deck behavior unchanged.');
