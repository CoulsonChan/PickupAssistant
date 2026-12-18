export type Parcel = {
  id: number; code: string; station: string; carrier: string; arrival: number;
  text: string; taken?: number
}
export type Report = { added: Parcel[]; repeated: Parcel[]; failed: string[] }
const pad = (n:number) => String(n).padStart(2, '0')
export function dateKey(time:number) {
  const d = new Date(time)
  return [d.getFullYear(),pad(d.getMonth()+1),pad(d.getDate())].join('-')
}
export function dayTime(hour:number,minute:number,offset=0){
  const d = new Date()
  d.setDate(d.getDate()+offset)
  return d.setHours(hour,minute,0,0)
}
export function clock(time:number) {
  const d = new Date(time)
  return pad(d.getHours())+':'+pad(d.getMinutes())
}
export function when(time:number){
  const day = dateKey(time)
  return (day===dateKey(Date.now())?'今天':day===dateKey(dayTime(12,0,-1))?'昨天':day)+' '+clock(time)
}
export const east = '东门驿站'
export const example = '【中通快递】您的快递已到东门驿站，请凭 3-207 取件。'
let seq=0
function sample(station:string,code:string,carrier:string,arrival:number):Parcel {
  return {id:++seq,station,code,carrier,arrival,text:'【'+carrier+'】您的快递已到'+station+'，请凭 '+code+' 取件。'}
}
export const initial = [
  sample(east,'3-206','中通快递',dayTime(14,20)),
  sample(east,'7-125','圆通速递',dayTime(12,5)),
  sample(east,'5-308','顺丰速运',dayTime(18,40,-1)),
  sample('西门快递柜','682419','京东快递',dayTime(11,30))
]
export function grouped(items:Parcel[]){
  const map = new Map<string,Parcel[]>()
  for(const p of [...items].sort((a,b)=>b.arrival-a.arrival || b.id-a.id)){
    if(!map.has(p.station))map.set(p.station,[])
    map.get(p.station)!.push(p)
  }
  return [...map].sort(([a,x],[b,y])=>Number(!a)-Number(!b)||y.length-x.length||y[0].arrival-x[0].arrival)
}
export function matches(p:Parcel,q:Parcel){
  return p.code===q.code && p.station===q.station && dateKey(p.arrival)===dateKey(q.arrival)
}
function stationName(text:string) {
  const body=text.replace(/^【[^】]*】/,'').trim()
  const place = /(?:已(?:送达|存入|放至|放入|到达|到|放在|存放在)|请到|请前往|请至|取件地点[：:]?|取件地址[：:]?|位于|存放于|送至|送达|放在|存入|到达|放至|存至|至|于|在)\s*([^，,。！!；;：:\n]{1,40}?(?:驿站|快递柜|自提柜|快递站|代收点|自提点|服务站|智能柜|快递超市|快递点|丰巢柜|丰巢))/u
  const simple = /(?:^|[，,。；;：:\s】])([\w\u4e00-\u9fff（）()·-]{0,24}(?:驿站|快递柜|自提柜|快递站|代收点|自提点|服务站|智能柜|快递超市|快递点|丰巢柜))/
  return (body.match(place)?.[1] || body.match(simple)?.[1] || '').trim()
}
const companies:Record<string,string>={中通:'中通快递',圆通:'圆通速递',顺丰:'顺丰速运',京东:'京东快递',韵达:'韵达快递',邮政:'中国邮政',申通:'申通快递',极兔:'极兔速递',德邦:'德邦快递',菜鸟:'菜鸟',丰巢:'丰巢'}
function readCodes(text:string) {
  if(!/快递|包裹|取件|取货|驿站|丰巢|菜鸟|自提|速递|取包/.test(text)||/验证码|优惠券|折扣|退订|营销|促销|满减/.test(text))return []
  const code = /(?<![A-Z0-9-])(?:[A-Z]?\d{1,5}(?:-\d{1,6}){1,3}|[A-Z]{1,2}\d{3,8}|\d{4,8})(?![A-Z0-9-])/gi
  const values:string[]=[]
  for (const m of text.matchAll(/(?:取件码|提取码|取货码|自提码|开柜码|凭码?|密码|提货码|取件号|出库码|凭借)\s*(?:为|是)?\s*[：:【“]?\s*([A-Za-z\d-]+(?:[、，,\s和及与\/]+[A-Za-z\d-]+)*)/g)){
    values.push(...(m[1].match(code)??[]))
  }
  if(!values.length)values.push(...(text.match(code)?.filter(c=>c.includes('-')||text.includes(c+'取件'))??[]))
  return values.map(c=>c.toUpperCase())
}
export function parse(text:string,arrival:number,all:Parcel[]):Report{
  const report:Report={added:[],repeated:[],failed:[]}
  for(const part of text.trim().split(/\n\s*\n/).filter(Boolean)){
    const raw=part.normalize('NFKC').replace(/[—–]/g,'-')
    const codes=readCodes(raw)
    if(!codes.length){report.failed.push(part);continue}
    const station=stationName(raw)
    const carrier=companies[Object.keys(companies).find(name=>raw.includes(name))??'']??'未知快递'
    for(const code of codes){
      const p={id:++seq,station,carrier,arrival,code,text:part}
      const old=[...all,...report.added].find(other=>matches(p,other))
      if(old)report.repeated.push(old)
      else report.added.push(p)
    }
  }
  return report
}
