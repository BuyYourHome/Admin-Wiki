import type { Design, DesignPaintReference } from './designs';

const colors = {
  alabaster:['SW 7008','Alabaster','https://www.sherwin-williams.com/en-us/color/color-family/white-paint-colors/SW7008-alabaster'],
  white:['SW 7005','Pure White','https://www.sherwin-williams.com/en-us/color/color-family/white-paint-colors/SW7005-pure-white'],
  patience:['SW 7555','Patience','https://www.sherwin-williams.com/sherwinwilliams/SW7555-patience'],
  creamy:['SW 7012','Creamy','https://www.sherwin-williams.com/en-us/color/color-family/white-paint-colors/SW7012-creamy'],
  naval:['SW 6244','Naval','https://www.sherwin-williams.com/en-us/color/color-family/blue-paint-colors/sw6244-naval'],
  evergreens:['SW 6447','Evergreens','https://www.sherwin-williams.com/en-us/color/color-family/green-paint-colors/SW6447-evergreens'],
  taupe:['SW 7038','Tony Taupe','https://www.sherwin-williams.com/sherwinwilliams/SW7038-tony-taupe'],
  clay:['SW 7701','Cavern Clay','https://www.sherwin-williams.com/sherwinwilliams/SW7701-cavern-clay'],
  daphne:['SW 9151','Daphne','https://www.sherwin-williams.com/sherwinwilliams/SW9151-daphne'],
  mist:['SW 9166','Drift of Mist','https://www.sherwin-williams.com/en-us/color/color-family/neutral-paint-colors/sw9166-drift-of-mist'],
  salt:['SW 6204','Sea Salt','https://www.sherwin-williams.com/en-us/color/color-family/green-paint-colors/SW6204-sea-salt'],
  star:['SW 6246','North Star','https://www.sherwin-williams.com/en-us/color/color-family/blue-paint-colors/SW6246-north-star'],
  black:['SW 6258','Tricorn Black','https://www.sherwin-williams.com/sherwinwilliams/SW6258-tricorn-black'],
  fog:['SW 9130','Evergreen Fog','https://www.sherwin-williams.com/sherwinwilliams/SW9130-evergreen-fog'],
  olive:['SW 6209','Ripe Olive','https://www.sherwin-williams.com/sherwinwilliams/SW6209-ripe-olive'],
  neutral:['SW 7568','Neutral Ground','https://www.sherwin-williams.com/sherwinwilliams/SW7568-neutral-ground'],
  iron:['SW 7069','Iron Ore','https://www.sherwin-williams.com/sherwinwilliams/SW7069-iron-ore'],
  foxhall:['SW 9184','Foxhall Green','https://www.sherwin-williams.com/sherwinwilliams/SW9184-foxhall-green']
} as const;
type Color = keyof typeof colors;
type Pair = [string, Color];
export type PaintMetadata = {paintReferences:DesignPaintReference[];paintReferenceNote:string};
const sampleNote='These are suggested visual color matches, not confirmed installed finishes. Compare physical samples beside my materials under my room or exterior lighting before ordering.';
const references=(pairs:Pair[])=>pairs.map(([role,key])=>{const [code,name,url]=colors[key];return {role,code,name,url};});
const metadata=(pairs:Pair[],note=''):PaintMetadata=>({paintReferences:references(pairs),paintReferenceNote:[sampleNote,note].filter(Boolean).join(' ')});
const designPaint:Record<string,PaintMetadata>={};

const living:[string,Color,Color][]=[['media-01','patience','taupe'],['media-02','fog','creamy'],['media-03','naval','mist'],['media-04','taupe','patience'],['media-05','olive','neutral'],['media-06','iron','clay']];
for(const [id,cabinet,backdrop] of living)designPaint[id]=metadata([['Cabinets and TV frame',cabinet],['TV backdrop',backdrop],['Surrounding painted walls','alabaster'],['Ceiling and trim','white']],'My honey-toned wood floor remains a separate material.');
const baths:[string,Color,Color][]=[['warm-ivory','patience','creamy'],['dusty-blue','daphne','star'],['deep-navy','naval','creamy'],['forest-green','evergreens','salt'],['mushroom-taupe','taupe','mist'],['terracotta','clay','creamy']];
for(const [slug,vanity,wall] of baths)designPaint[`bath-tub-${slug}`]=metadata([['Floating vanity',vanity],['Main painted wall',wall],['Ceiling and trim','white']],'My tile, patterned window, gray floor, white countertop, mirror and gold fixtures remain separate finishes.');
const theatre:[string,Color,Color,Color][]=[['soft-ivory','creamy','creamy','alabaster'],['midnight-navy','naval','naval','patience'],['forest-green','evergreens','creamy','fog'],['charcoal-copper','iron','iron','mist'],['mushroom-clay','taupe','creamy','clay'],['coastal-blue','daphne','white','white']];
for(const [slug,walls,ceiling,brick] of theatre)designPaint[`spiral-basement-${slug}`]=metadata([['Painted walls',walls],['Ceiling',ceiling],['Brick color target',brick]],'My brick reference is a color target for a separately specified masonry finish, not ordinary wall paint. My black staircase, screen, floor and amber lighting remain as shown.');
designPaint['garage-06']=metadata([['Siding','alabaster'],['Fascia, soffit and trim','white']],'My barn door remains stained wood.');
designPaint['garage-07']=metadata([['Siding','foxhall'],['Trim, if the selected view retains white trim','white']],'My barn door remains stained wood; white trim applies only where retained in the selected view.');
designPaint['garage-08']=metadata([['Limewash / mineral masonry color target','alabaster']],'This is a visual target only; specify a suitable limewash or mineral masonry finish separately. My barn door remains stained wood.');
designPaint['front-23']=metadata([['Pale painted surfaces','alabaster']],'Field-sample my dark accent against the selected front image. My wood shutters and stain remain separate.');
designPaint['front-black-shutters']=metadata([['Shutter color target','black'],['Pale painted surfaces','alabaster']],'Confirm my dark siding against the selected elevation image before ordering.');

export function withHousePaintReferences(design:Design):Design {
  return designPaint[design.id]?{...design,...designPaint[design.id]}:design;
}
export function paintReferenceFacts(item:Partial<PaintMetadata>):string {
  return item.paintReferences?.length?`My suggested visual paint references: ${item.paintReferences.map(paint=>`${paint.role}: ${paint.code} ${paint.name}`).join('; ')}. ${item.paintReferenceNote??sampleNote}`:'';
}

type RoomPaint = PaintMetadata & {name:string};
export const roomPaintReferences:Record<string,RoomPaint>={};
const room=(id:string,name:string,pairs:Pair[],note='My coordinating colors are planning suggestions awaiting my render and finish selection.')=>{roomPaintReferences[id]={name,...metadata(pairs,note)};};
const walls=(color:Color):Pair[]=>[['Painted walls',color],['Ceiling and trim','white']];
room('living-room','Living Room',walls('alabaster'),'Carry Alabaster walls continuously through my Living Room, Dining Room and Kitchen. Choose my cabinet and TV-backdrop pair in my Living Room gallery.');
room('kitchen','Kitchen',[...walls('alabaster'),['Suggested perimeter cabinetry','patience']]);
room('dining-room','Dining Room',walls('alabaster'),'My wall color continues through my open Living Room and Kitchen.');
room('master-bedroom','Master Bedroom',walls('mist'));
room('walk-in-closet','Walk-in Closet',[...walls('mist'),['Shelving','white']]);
room('hall','Hall',walls('alabaster'));
room('spiral-stair','Spiral Stair landing',[...walls('alabaster'),['Black metal stair color target, if painted','black']],'Confirm my metal coating system separately. My basement theatre palette is a separate choice.');
room('bedroom-1','Bedroom 1',walls('salt'));
room('bedroom-1-closet','Bedroom 1 Closet',[...walls('salt'),['Shelving','white']]);
room('bedroom-2','Bedroom 2',walls('star'));
room('bedroom-2-closet','Bedroom 2 Closet',[...walls('star'),['Shelving','white']]);
room('pantry','Pantry',[...walls('alabaster'),['Shelves','white']]);
room('laundry','Laundry',[...walls('mist'),['Suggested cabinetry','white']]);
room('utility-closet','Utility Closet',[['Painted walls','white']],'My shelving and equipment finish remain to be confirmed.');
room('existing-garage','Existing Garage interior',walls('white'),'My interior finish is a planning suggestion; exterior concepts do not establish my interior finish.');
room('new-garage','New Garage interior',walls('white'),'My interior finish is a planning suggestion; a partial garage render does not establish the finish throughout.');
