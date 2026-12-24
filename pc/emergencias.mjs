// Copia los teléfonos de emergencia de LongRoam para usarlos sin internet. Uso: node pc/emergencias.mjs
import { createRequire } from 'node:module';
import { writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
const P = createRequire(import.meta.url)(homedir() + '/laboratorio/proyectos/prototipos/longroam/paises.js');
const paises = Object.fromEntries(Object.entries(P.EMERGENCIAS).map(([k, n]) =>
  [k, { nombre: P.nombre(k, 'es'), policia: n[0] || '', ambulancia: n[1] || '', bomberos: n[2] || '', dudoso: P.DUDOSOS.includes ? P.DUDOSOS.includes(k) : P.DUDOSOS.has(k) }]));
writeFileSync(new URL('../Resources/emergencias.json', import.meta.url), JSON.stringify({ paises, ciudades: P.CIUDADES, repetidas: P.REPETIDAS }));
console.log(Object.keys(paises).length, 'países');
