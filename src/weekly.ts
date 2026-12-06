import {type State,type WeeklySchedule,type Baseline,weekOf,reportedTotals} from './tracker.ts';
export const defaultSchedule=(startDate:string):WeeklySchedule=>({enabled:false,startDate,therapy:20,other:12,supervision:1,closeDay:4,closeHour:16,supervisorName:'',notes:''});
export function addDays(date:string,days:number){const d=new Date(date+'T12:00:00Z');d.setUTCDate(d.getUTCDate()+days);return d.toISOString().slice(0,10);}
export function nyClock(now:Date){const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'America/New_York',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',hourCycle:'h23'}).formatToParts(now);const v=(key:string)=>parts.find(p=>p.type===key)?.value||'';return {date:`${v('year')}-${v('month')}-${v('day')}`,hour:Number(v('hour'))};}
// Convert every stored Monday label to its containing Sunday. Actual activity
// dates, hire dates, hours, notes, review state and stable record IDs are preserved.
export function normalizeSundayCalendar(state:State):State{
 const weeks=new Set<string>();let changed=state.calendarVersion!=='sunday-v1';
 const baselines=state.baselines.map(b=>{const week=weekOf(b.week);if(weeks.has(week))throw new Error('Two weekly records fall in the same Sunday–Thursday week. Review them before saving.');weeks.add(week);if(week===b.week)return b;changed=true;return {...b,week};});
 const updatedThrough=state.updatedThrough?weekOf(state.updatedThrough):undefined;
 if(updatedThrough!==state.updatedThrough)changed=true;
 return changed?{...state,calendarVersion:'sunday-v1',baselines,...(updatedThrough?{updatedThrough}:{})}:state;
}
export function workWeekLabel(week:string){
 const format=(date:string,year=false)=>new Date(date+'T12:00:00Z').toLocaleDateString('en-US',{month:'short',day:'numeric',...(year?{year:'numeric' as const}:{}),timeZone:'UTC'});
 return format(week)+' – '+format(addDays(week,4),true);
}
// "other" in the template includes supervision. Legacy weekly records store
// other work EXCLUDING supervision, so the one supervision hour is never added twice.
export function ensureWeeklyRecords(state:State,now=new Date()):State{
 state=normalizeSundayCalendar(state);
 const s=state.weeklySchedule;if(!s?.enabled)return state;
 const clock=nyClock(now),existing=new Set(state.baselines.map(b=>b.week)),added:Baseline[]=[];
 for(let week=weekOf(s.startDate),n=0;week<=clock.date&&n<1000&&state.baselines.length+added.length<1000;week=addDays(week,7),n++){
  const closes=addDays(week,s.closeDay);
  if(closes< s.startDate||closes>clock.date||(closes===clock.date&&clock.hour<s.closeHour)||existing.has(week))continue;
  added.push({id:'weekly-'+week,week,therapy:s.therapy,other:s.other-s.supervision,supervision:s.supervision,notes:s.notes||'Recorded from recurring weekly schedule.',source:'recurring',reviewed:false});
 }
 return added.length?{...state,baselines:[...state.baselines,...added],updatedThrough:added.at(-1)!.week}:state;
}
export function weeklyRows(state:State){
 const weeks=[...new Set([...state.baselines.map(b=>b.week),...state.entries.map(e=>weekOf(e.date))])].sort();let running=0;
 return weeks.map(week=>{const base=state.baselines.find(b=>b.week===week),entries=state.entries.filter(e=>weekOf(e.date)===week),t=reportedTotals(state,entries,base?[base]:[]);const therapy=t.therapy/60,supervision=t.supervision/60,other=(t.other+t.supervision)/60,total=t.total/60;running+=total;return {week,base,entries,therapy,other,supervision,total,running};});
}
export function nextWeek(state:State,now=new Date()){
 const s=state.weeklySchedule;if(!s?.enabled)return null;const clock=nyClock(now);let week=weekOf(clock.date);
 const close=addDays(week,s.closeDay);if(close<clock.date||(close===clock.date&&clock.hour>=s.closeHour))week=addDays(week,7);
 if(week<weekOf(s.startDate))week=weekOf(s.startDate);
 return {week,date:addDays(week,s.closeDay)};
}

