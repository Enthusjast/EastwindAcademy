import { readFileSync } from 'node:fs';
import { z } from '@eastwind/shared';
import type { Content } from '../context.ts';
import type { DB } from './client.ts';
export function loadContent():Content{const content=JSON.parse(readFileSync(new URL('../../../content/game.json',import.meta.url),'utf8')) as Content;const ids=new Set(content.characters.map(c=>c.characterId));if(ids.size!==content.characters.length||content.courses.length<3||content.characters.length<6)throw new Error('Invalid content definitions');for(const c of content.characters)if(!content.skills.some(s=>s.skillId===c.skillId))throw new Error('Missing skill '+c.skillId);return content;}
export function seed(db:DB,content:Content){db.transaction(()=>{for(const c of content.characters)db.run('INSERT INTO character_definitions VALUES(?,?) ON CONFLICT(id) DO UPDATE SET data_json=excluded.data_json',c.characterId,JSON.stringify(c));for(const c of content.courses)db.run('INSERT INTO courses VALUES(?,?) ON CONFLICT(id) DO UPDATE SET data_json=excluded.data_json',c.courseId,JSON.stringify(c));});}
