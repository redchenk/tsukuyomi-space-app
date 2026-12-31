// Read only route declarations. Never execute the router, imports or guards.
import { createRequire } from 'node:module';
import fs from 'node:fs';
import path from 'node:path';

const root = path.resolve(process.argv[2] || '../tsukuyomi-space');
const { parse } = createRequire(path.join(root, 'package.json'))('@babel/parser');
const source = fs.readFileSync(path.join(root, 'src/frontend/router/index.js'), 'utf8');
const declarations = parse(source, {sourceType: 'module'}).program.body
  .flatMap(node => node.declaration?.declarations || []);
const routes = declarations.find(node => node.id.name === 'routes')?.init?.elements;
if (!routes?.length) throw Error('Could not read the website route list');
const values = {
  '/article': '/article?id=42',
  '/articles/:id/:slug?': '/articles/42/a-story',
  '/wiki/characters/:slug': '/wiki/characters/guide',
  '/wiki/terms/:slug': '/wiki/terms/guide',
  '/room/shared/:shareId': '/room/shared/room-preview',
  '/users/:username': '/users/alice',
  '/arena/:pathMatch(.*)*': '/arena/recent',
};
const paths = new Set();
for (const route of routes) {
  const fields = Object.fromEntries(route.properties.map(p => [p.key.name, p.value]));
  if (fields.children) throw Error('Review nested routes');
  for (const node of [fields.path, ...(fields.alias ? [fields.alias] : [])]) {
    const url = node?.value;
    if (!url?.startsWith('/') || (url.includes(':') && !values[url])) {
      throw Error('Choose representative parameters for '+url);
    }
    paths.add(values[url] || url);
  }
}
const file = 'test/fixtures/site_routes.json';
const json = JSON.stringify([...paths].sort(), null, 2)+'\n';
if (process.argv.includes('--check')) {
  if (fs.readFileSync(file, 'utf8') !== json) throw Error('Website route list changed. Refresh the native route fixtures.');
} else {
  fs.writeFileSync(file, json);
}
console.log(routes.length, 'website routes,', paths.size, 'paths including aliases');
