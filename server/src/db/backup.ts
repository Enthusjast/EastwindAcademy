import { resolve,join } from 'node:path';
import { existsSync,mkdirSync } from 'node:fs';
import { loadEnv } from '../env.ts';
import { DB } from './client.ts';
const output=process.argv[2];if(!output)throw new Error('Usage: pnpm backup /absolute/path/snapshot.sqlite');const env=loadEnv();const path=resolve(output);if(existsSync(path))throw new Error('Refusing to overwrite backup');mkdirSync(resolve(path,'..'),{recursive:true});const db=new DB(env.DATABASE_PATH??join(env.DATA_DIR,'eastwind.sqlite'));try{db.raw.prepare('VACUUM INTO ?').run(path);const restored=new DB(path);try{if(restored.raw.pragma('integrity_check',{simple:true})!=='ok'||restored.migrationVersion!==db.migrationVersion)throw new Error('Snapshot verification failed');console.log(JSON.stringify({backup:path,migrationVersion:restored.migrationVersion,integrity:'ok'}));}finally{restored.close();}}finally{db.close();}
