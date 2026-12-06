import {createClient, type SupabaseClient} from '@supabase/supabase-js';
import {stateSchema} from './schema';
import {initial,type State} from './tracker';
import {ensureWeeklyRecords,normalizeSundayCalendar} from './weekly';
let client:SupabaseClient|null=null;
export async function initializeCloud(){
  const r=await fetch(import.meta.env.BASE_URL+'config.json',{cache:'no-store'});
  if(!r.ok)throw new Error('Cloud configuration could not be loaded.');
  const c=await r.json();
  if(!c.supabaseUrl||!c.supabasePublishableKey)throw new Error('Cloud saving is not configured yet.');
  const url=new URL(c.supabaseUrl);
  if(url.protocol!=='https:'||!url.hostname.endsWith('.supabase.co'))throw new Error('Use your HTTPS Supabase project URL.');
  if(c.supabasePublishableKey.startsWith('sb_secret_'))throw new Error('A secret key cannot be used in the website. Use the project publishable key.');
  client=createClient(url.origin,c.supabasePublishableKey,{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});
  return client;
}
export function cloud(){if(!client)throw new Error('Cloud saving is not configured.');return client;}
export async function loadWorkspace(userId:string):Promise<{state:State,revision:number}>{
  const {data,error}=await cloud().from('hours_workspaces').select('payload,revision').eq('user_id',userId).maybeSingle();
  if(error)throw new Error(error.message);
  if(!data){const claim=await cloud().rpc('claim_hours_bootstrap');if(claim.error)throw new Error(claim.error.message);const loaded=await cloud().from('hours_workspaces').select('payload,revision').eq('user_id',userId).maybeSingle();if(loaded.error)throw new Error(loaded.error.message);if(!loaded.data)return {state:structuredClone(initial),revision:0};return {state:stateSchema.parse(loaded.data.payload) as State,revision:Number(loaded.data.revision)};}
  return {state:stateSchema.parse(data.payload) as State,revision:Number(data.revision)};
}
export async function saveWorkspace(state:State,expectedRevision:number):Promise<number>{
  const valid=stateSchema.parse(normalizeSundayCalendar(state));
  const {data,error}=await cloud().rpc('save_hours_workspace',{p_expected_revision:expectedRevision,p_payload:valid});
  if(error){if(error.code==='40001')throw new Error('Your hours changed on another device. Close this form and refresh the cloud record before saving. Your current draft has not been uploaded.');throw new Error(error.message);}
  if(!Number.isSafeInteger(Number(data))||Number(data)<1)throw new Error('The cloud save did not return a valid revision.');
  return Number(data);
}
export function parseBackup(text:string):State{
  if(new TextEncoder().encode(text).length>8*1024*1024)throw new Error('The backup is larger than 8 MB.');
  const parsed=JSON.parse(text);return normalizeSundayCalendar(stateSchema.parse(parsed.state??parsed) as State);
}


// Catch up after a paused database or missed background run. Existing weeks,
// including vacation edits, are preserved. A concurrent save is reloaded once.
export async function loadWeeklyWorkspace(userId:string){
 for(let attempt=0;attempt<2;attempt++){
  const record=await loadWorkspace(userId),next=ensureWeeklyRecords(record.state);
  if(next===record.state)return record;
  try{return {state:next,revision:await saveWorkspace(next,record.revision)};}
  catch(error){if(attempt===1||!(error instanceof Error)||!error.message.includes('another device'))throw error;}
 }
 throw new Error('Please refresh your cloud record.');
}

