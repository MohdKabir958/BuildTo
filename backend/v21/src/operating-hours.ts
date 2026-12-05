// India-only operating hours, explicitly supported by the reviewed schema.
// All date arithmetic uses UTC plus the fixed +05:30 local offset; no server
// timezone dependency. End minutes are exclusive.
export type ScheduleVersion={id:string;effectiveFrom:Date|null;timezone:string;weeklyHours:unknown;exceptions:unknown};
type Window=[number,number];
const OFFSET=330*60000,DAY=86400000;
function dayStart(ms:number){return Math.floor((ms+OFFSET)/DAY)*DAY-OFFSET;}
function dateKey(ms:number){return new Date(ms+OFFSET).toISOString().slice(0,10);}
function windows(row:ScheduleVersion,ms:number):Window[]|null{
 if(row.timezone!=='Asia/Kolkata'||!Array.isArray(row.weeklyHours)||row.weeklyHours.length!==7||!row.exceptions||typeof row.exceptions!=='object'||Array.isArray(row.exceptions))return null;
 const date=new Date(ms+OFFSET),key=dateKey(ms),exceptions=row.exceptions as Record<string,unknown>;
 const source=Object.prototype.hasOwnProperty.call(exceptions,key)?exceptions[key]:row.weeklyHours[(date.getUTCDay()+6)%7];
 if(!Array.isArray(source)||source.length>24)return null;
 let end=0;const result:Window[]=[];
 for(const slot of source){
  if(!Array.isArray(slot)||slot.length!==2||!Number.isInteger(slot[0])||!Number.isInteger(slot[1])||slot[0]<end||slot[0]>=slot[1]||slot[1]>1440)return null;
  result.push([slot[0],slot[1]]);end=slot[1];
 }
 return result;
}
export function evaluateOperatingHours(versions:readonly ScheduleVersion[],now:Date,completeFuture=true){
 const t=now.getTime();
 const sorted=versions.filter(x=>x.effectiveFrom&&Number.isFinite(x.effectiveFrom.getTime())).slice().sort((a,b)=>b.effectiveFrom!.getTime()-a.effectiveFrom!.getTime());
 const at=(ms:number)=>sorted.find(x=>x.effectiveFrom!.getTime()<=ms);
 const current=at(t),w=current?windows(current,t):null;
 if(!current||!w)return {status:'UNVERIFIED' as const,nextOpening:null};
 if(w.some(([a,b])=>t>=dayStart(t)+a*60000&&t<dayStart(t)+b*60000))return {status:'OPEN' as const,nextOpening:null};
 // Never invent an opening when future schedule data was truncated or
 // there is no verified interval within the bounded 31-day horizon.
 if(!completeFuture)return {status:'CLOSED' as const,nextOpening:null};
 const horizon=t+31*DAY;
 for(let d=dayStart(t);d<horizon;d+=DAY){
  const from=Math.max(t,d),to=Math.min(d+DAY,horizon);
  const cuts=[from,...sorted.map(x=>x.effectiveFrom!.getTime()).filter(x=>x>from&&x<to).sort((a,b)=>a-b),to];
  for(let i=0;i+1<cuts.length;i++){
   const row=at(cuts[i]);const valid=row?windows(row,cuts[i]):null;
   if(!valid)return {status:'CLOSED' as const,nextOpening:null};
   for(const [a,b] of valid){
    const start=Math.max(cuts[i],d+a*60000),end=Math.min(cuts[i+1],d+b*60000);
    if(start>t&&start<end)return {status:'CLOSED' as const,nextOpening:new Date(start).toISOString()};
   }
  }
 }
 return {status:'CLOSED' as const,nextOpening:null};
}
