// Run from the app root after npm ci in the companion website checkout.
import fs from 'node:fs';
import crypto from 'node:crypto';
import path from 'node:path';
import { createRequire } from 'node:module';

if (!process.argv[2]) throw Error('Pass the website checkout');
const site = fs.realpathSync(process.argv[2]);
const web = path.join(site,'src/frontend');
const {build} = createRequire(path.join(site,'package.json'))('esbuild');
const textures = path.join(web,'assets/access/shrine/materials');
const files = fs.readdirSync(textures).filter(file=>file.endsWith('.webp')).sort();
if(files.length!==8)throw Error('Review changed shrine textures');
const embedded = Object.fromEntries(files.map(file=>[
  file,'data:image/webp;base64,'+fs.readFileSync(path.join(textures,file)).toString('base64')
]));
const compiled = await build({
  absWorkingDir:site, write:false, bundle:true, format:'iife', minify:true,
  // Keep multiline GLSL as escaped string data, including the original spaces.
  target:['es2020'], supported:{'template-literal':false}, legalComments:'inline', metafile:true,
  stdin:{contents:fs.readFileSync('tool/ui/shrine_surface.js','utf8'),resolveDir:web},
  plugins:[{
    name:'shrine-materials',
    setup(builder){
      builder.onLoad({filter:/\/shrine\/renderer\.js$/},args=>{
        const original=fs.readFileSync(args.path,'utf8');
        const contents=original.replace(/^const images = import\.meta\.glob\(.+;$/m,'const images = '+JSON.stringify(embedded)+';');
        if(original===contents)throw Error('Could not inline shrine textures');
        return {contents,loader:'js',resolveDir:path.dirname(args.path)};
      });
    },
  }],
});
for(const file of Object.keys(compiled.metafile.inputs)){
  if(file!=='<stdin>'&&!file.startsWith('src/frontend/services/shrine/')&&!file.startsWith('node_modules/three/')) {
    throw Error('Unreviewed renderer import '+file);
  }
}
const script=compiled.outputFiles[0].text;
if(/<\/script/i.test(script))throw Error('Unexpected script closing tag');
const digest=crypto.createHash('sha256').update(script).digest('base64');
const doc='<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">'+
  '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'sha256-'+digest+'\'; style-src \'unsafe-inline\'; img-src data:; base-uri \'none\'; form-action \'none\'; connect-src \'none\'">'+
  '<title>tsu-sky-loading</title><style>html,body,canvas{background:transparent;margin:0;width:100%;height:100%;display:block;overflow:hidden;touch-action:none;user-select:none}</style></head><body><canvas aria-hidden="true"></canvas><script>'+script+'</script></body></html>\n';
fs.writeFileSync('assets/edition/shrine/shrine-view.html',doc);
fs.copyFileSync(path.join(site,'node_modules/three/LICENSE'),'assets/site/three-LICENSE.txt');
console.log('Packed offline shrine, '+files.length+' materials, '+doc.length+' bytes');
