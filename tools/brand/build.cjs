// Run with Node.js after npm ci in tools/brand.
const fs = require('node:fs');
const path = require('node:path');
const {Resvg} = require('@resvg/resvg-js');
process.chdir(path.resolve(__dirname, '../..'));
const root = 'docs/logo/';
const app = 'apps/desktop/';
const save = (file, data) => fs.writeFileSync(root + file, data);

const layers = [
  ['violet','#3755FF','#AE14E7','M112 186 L398 105 Q474 89 451 166 L359 395 L355 354 Z'],
  ['blue','#00B9FF','#1054FD','M106 186 L356 65 Q418 36 419 106 L358 395 L350 353 Z'],
  ['teal','#27D7AB','#009994','M101 188 L344 91 Q405 69 405 136 L357 395 L349 349 Z'],
  ['gold','#FFEB38','#FFB000','M99 189 L332 116 Q392 99 392 162 L356 395 L344 349 Z'],
  ['amber','#FFB000','#FF6700','M94 193 L322 141 Q380 128 379 187 L355 395 L341 345 Z'],
];
const mountain = 'M88 395 L182 303 Q196 289 210 303 L249 344 Q255 350 261 344 L280 325 Q292 313 304 325 L370 391 L355 414 H73 Z';
const frame = 'M58 235 Q58 205 89 200 L307 163 Q361 154 359 209 L352 377 Q351 416 312 416 H96 Q58 416 58 378 Z';
const windowPath = 'M89 244 Q89 222 110 220 L297 205 Q331 202 331 234 V368 Q331 387 312 387 H108 Q89 387 89 368 Z';
const grad = (name,a,b,axis='x1="0" y1="0" x2=".4" y2="1"') =>
  `<linearGradient id="${name}" ${axis}><stop stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient>`;

function svg(mode, tile) {
  const mono = mode==='mono', dark=mode==='dark';
  const ink = dark?'#FAFAFC':'#20242A';
  const fill = mono?ink:'url(#ink)';
  const edges = mono ?
    '<path d="M120 159 L321 79 Q437 36 433 148 L398 332 M145 174 L332 121 Q404 103 395 191 L376 345" fill="none" stroke="#20242A" stroke-linecap="round" stroke-width="16" stroke-linejoin="round"/>' :
    layers.map(([id,a,b,d])=>`<path fill="url(#${id})" d="${d}"/>`).join('\n');
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512">
<title>InkFrame · Spectrum Frame</title>
<defs>
${layers.map(([id,a,b])=>grad(id,a,b)).join('\n')}
${grad('paper',dark?'#464B54':'#FFFFFF',dark?'#171A1E':'#F5F5F7')}
${grad('ink',dark?'#FFF':'#393E45',dark?'#F4F4F5':'#191D22')}
${grad('sun','#FFDA35','#FFAF00')}
<linearGradient id="rim" x1="0" y1="0" x2=".24" y2=".93">
<stop stop-color="#FB151E"/><stop offset=".45" stop-color="#FF4620"/><stop offset="1" stop-color="${ink}"/>
</linearGradient>
<clipPath id="inside"><path d="${windowPath}"/></clipPath>
</defs>
${tile?'<rect x="8" y="8" width="496" height="496" rx="118" fill="url(#paper)" stroke="'+(dark?'#15191D':'#E3E5E9')+'" stroke-width="4"/>':''}
<g transform="${tile?'translate(10 31) scale(.96)':'translate(-39 -17) scale(1.15)'}">
${edges}
<path fill="${fill}" d="${frame}"/>
${mono?'':`<path fill="url(#rim)" d="M59 228 Q63 204 89 200 L307 163 Q361 154 359 209 L352 377 L330 384 V233 L112 233 Q94 192 59 228Z"/>`}
<path fill="${dark?'#292D33':'#FFFFFF'}" d="${windowPath}"/>
<g clip-path="url(#inside)">
<path fill="${fill}" d="${mountain}"/>
<circle cx="271" cy="264" r="27" fill="${mono?ink:'url(#sun)'}"/>
</g>
</g></svg>`;
}
function png(source,size) {
  return new Resvg(source,{fitTo:{mode:'width',value:size}}).render().asPng();
}
for (const mode of ['light','dark','mono']) {
  const source = svg(mode,true);
  save(mode+'.svg',source);
  save(mode+'.png',png(source,1024));
}
const mark=svg('light',false);
save('inkframe.svg',mark);
save('inkframe.png',png(mark,1024));
fs.writeFileSync(app+'assets/inkframe.png',png(mark,192));

const sizes=[16,20,24,32,40,48,64,128,256,512,1024];
const images = new Map(sizes.map(n=>[n,png(svg('light',true),n)]));
const mac = app+'macos/Runner/Assets.xcassets/AppIcon.appiconset/';
for(const n of [16,32,64,128,256,512,1024])
  fs.writeFileSync(mac+'app_icon_'+n+'.png',images.get(n));

const windows=sizes.filter(n=>n<=256);
const dir=Buffer.alloc(6+16*windows.length);
dir.writeUInt16LE(1,2);
dir.writeUInt16LE(windows.length,4);
let offset=dir.length;
windows.forEach((n,i)=>{
  const pos=6+i*16;
  dir[pos]=dir[pos+1]=n%256;
  dir.writeUInt16LE(1,pos+4);
  dir.writeUInt16LE(32,pos+6);
  dir.writeUInt32LE(images.get(n).length,pos+8);
  dir.writeUInt32LE(offset,pos+12);
  offset+=images.get(n).length;
});
const ico=Buffer.concat([dir,...windows.map(n=>images.get(n))]);
save('InkFrame.ico',ico);
fs.writeFileSync(app+'windows/runner/resources/app_icon.ico',ico);

function chunk(type,data) {
  const head=Buffer.alloc(8);
  head.write(type);
  head.writeUInt32BE(data.length+8,4);
  return Buffer.concat([head,data]);
}
const entries={icp4:16,icp5:32,icp6:64,ic07:128,ic08:256,ic09:512,ic10:1024,ic11:32,ic12:64,ic13:256,ic14:512};
save('InkFrame.icns',chunk('icns',Buffer.concat(
  Object.entries(entries).map(([id,n])=>chunk(id,images.get(n))))));
const samples=['light','dark','mono'].map((mode,i)=>
  '<image x="'+(i*224+16)+'" y="16" width="192" height="192" href="data:image/png;base64,'+png(svg(mode,true),384).toString('base64')+'"/>');
save('preview.png',png('<svg xmlns="http://www.w3.org/2000/svg" width="672" height="224">'+samples.join('')+'</svg>',672));
