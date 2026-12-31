// Generate native, data-only archives from the adjacent original website.
// Usage: node tool/sync_site_archive.mjs ../tsukuyomi-space
import fs from 'node:fs';
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import vm from 'node:vm';
const root = path.resolve(process.argv[2] || '../tsukuyomi-space');
const read = file => fs.readFileSync(path.join(root, 'src/frontend', file), 'utf8');
const strip = source => source.replace(/^import[^;]+;\s*/gm, '').replace(/export\s+(?=(?:const|function))/g, '');
function evaluate(file, names, supplied = {}) {
  return vm.runInNewContext(`(function(){${strip(read(file))};return {${names.join(',')}}})()`, supplied);
}
const media = evaluate('data/sourceMediaAssets.js', ['findSourceMedia', 'sourceMediaCount'], {sourceMediaNames: JSON.parse(read('data/sourceMediaNames.json'))});
const wikiNames = ['verifiedAt', 'tocEntries', 'infoRows', 'timeline', 'characterGroups', 'characters', 'terms', 'quickEntries', 'spoilerSteps', 'musicGroups', 'music', 'staff', 'cast', 'boxOfficeMilestones', 'derivativeWorks', 'references', 'navigationGroups'];
const wiki = evaluate('data/cosmicKaguyaWiki.js', wikiNames, media);
const entries = evaluate('data/cosmicKaguyaWikiEntries.js', ['allWikiEntries', 'relatedWikiEntries', 'entrySongs'], wiki);
const parser = evaluate('utils/mediaWikiArticle.js', ['parseMediaWikiArticle', 'parseKaguyaMediaWiki'], media);
wiki.entries = entries.allWikiEntries.map(entry => ({
  ...entry,
  related: entries.relatedWikiEntries(entry),
  songs: entries.entrySongs(entry),
  source: entry.sourceArticle ? (entry.sourceArticle === 'kaguya' ? parser.parseKaguyaMediaWiki : parser.parseMediaWikiArticle)(read(`data/wiki-sources/${entry.sourceArticle}.mediawiki`)) : null,
}));
const page = read('pages/WikiPage.vue');
function sections(language) {
  return Object.fromEntries(wiki.tocEntries.map(({id}) => {
    const tag = [...page.matchAll(/<section\b[^>]*>/g)].find(m => m[0].includes('id="'+id+'"'));
    if (!tag) throw Error('Missing Wiki section '+id);
    const content=page.slice(tag.index, page.indexOf('</section>',tag.index)).split('<details')[0];
    const prose=[...content.matchAll(/<(p|blockquote)(?:\s[^>]*)?>([\s\S]*?)<\/\1>/g)]
      .filter(m => !m[0].includes('v-for') && !m[2].includes('{{') && !m[0].includes('wiki-result-count') &&
        !(m[0].startsWith('<p v-if="interfaceLanguage') && language!=='en') &&
        !(m[0].startsWith('<p v-else>') && language==='en'))
      .map(m => '<'+m[1]+'>'+m[2]+'</'+m[1]+'>').join('\n')
      .replace(/<button[^>]*openTerm\('([^']+)'[^>]*>([\s\S]*?)<\/button>/g, '<a href="/wiki/terms/$1">$2</a>')
      .replace(/<TsIcon[^>]*\/?>/g, '');
    if (['overview','story','references'].includes(id)&&prose.length<80) throw Error('Missing Wiki body '+id);
    return [id,prose];
  }));
}
wiki.sectionProse = sections('zh');
wiki.englishProse = sections('en');
wiki.english = JSON.parse(read('data/wiki.en.json'));
const walk = read('data/archiveWalk.js');
wiki.walk=[...walk.matchAll(/slug: '(\w+)'.+?name: uiText\('([^']+)'\), description: uiText\('([^']+)'\)/g)]
  .map(([,slug,name,description])=>({slug,name,description}));
if(wiki.walk.length!==5 || wiki.characters.length!==12) throw Error('Recheck Wiki scenes and portraits');
const locales = evaluate('i18n/messages.en.js', ['en']);
const {i18n} = evaluate('i18n/messages.js', ['i18n'], locales);
const realityScript = read('pages/RealityPage.vue').split('<script setup>')[1].split('</script>')[0];
const reality = vm.runInNewContext(`(function(){${strip(realityScript)};return {privacyHeaders:privacyHeaders.value,privacyRows:privacyRows.value,rightsCards:rightsCards.value,noticePrefixes:noticePrefixes.value};})()`, {
  defineProps: () => ({lang: 'zh', t: i18n.zh}), defineEmits: () => () => {}, useRoute: () => ({}), ref: value => ({value}), watch: () => {}, computed: fn => ({get value() {return fn();}}),
});
reality.copy = Object.fromEntries(Object.entries(i18n.zh).filter(([key]) => key.startsWith('reality')));
// Include the same complete Chinese source/technology attributions as the site.
const template = read('pages/RealityPage.vue').split('<template>')[1];
reality.attributions = [...template.matchAll(/<p v-else-if="!isJa">([\s\S]*?)<\/p>/g)].map(match => match[1].trim());
reality.localized = Object.fromEntries(['ja', 'en'].map(lang => {
  const value = vm.runInNewContext(`(function(){${strip(realityScript)};return {privacyHeaders:privacyHeaders.value,privacyRows:privacyRows.value,rightsCards:rightsCards.value,noticePrefixes:noticePrefixes.value};})()`, {
    defineProps: () => ({lang, t: i18n[lang]}), defineEmits: () => () => {}, useRoute: () => ({}), ref: value => ({value}), watch: () => {}, computed: fn => ({get value() {return fn();}}),
  });
  value.copy = Object.fromEntries(Object.entries(i18n[lang]).filter(([key]) => key.startsWith('reality')));
  const pattern = lang === 'en' ? /<p v-if="isEnglish">([\s\S]*?)<\/p>/g : /<p v-else>([\s\S]*?)<\/p>/g;
  value.attributions = [...template.matchAll(pattern)].map(match => match[1].trim());
  return [lang, value];
}));
const archive = {wiki, reality, access: Object.fromEntries(['title','heroCopy','access','connecting','loading','sync','welcome'].map(key => [key, i18n.zh[key]])), sourceCommit: execFileSync('git', ['-C', root, 'rev-parse', 'HEAD'], {encoding:'utf8'}).trim()};
let assetCount = 0;
const imageRoot = path.join(root, 'assets/images/wiki');
function visit(directory) {
  for (const entry of fs.readdirSync(directory, {withFileTypes:true})) {
    const source = path.join(directory, entry.name);
    if (entry.isDirectory()) visit(source);
    else {
      const relative = path.relative(path.join(root,'assets/images'), source).replaceAll(path.sep,'/');
      fs.copyFileSync(source, path.join('assets/images', relative.replaceAll('/','_')));
      assetCount++;
    }
  }
}
visit(imageRoot);
fs.copyFileSync(path.join(root,'assets/images/support/afdian-redchenk.jpg'),'assets/images/afdian-redchenk.jpg');
const json = JSON.stringify(archive);
if (json.includes("'''")) throw new Error('Dart raw string delimiter in archive');
fs.writeFileSync('lib/features/site/site_archive_data.dart', `// Generated by tool/sync_site_archive.mjs from the original website.\nconst siteArchiveJson = r'''${json}''';\n`);
console.log(`Generated ${wiki.entries.length} complete Wiki entries, ${assetCount} Wiki images and Reality / Access content.`);
