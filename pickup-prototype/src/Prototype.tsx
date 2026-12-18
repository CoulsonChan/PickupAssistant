import { useState, useSyncExternalStore, useRef, useEffect, useLayoutEffect, type ReactNode } from 'react'
import { IoHome, IoHomeOutline, IoPerson, IoPersonOutline, IoChevronForward, IoChevronBack, IoNavigateOutline, IoCheckmarkCircleOutline, IoCopyOutline, IoChevronDown, IoCheckmark, IoCheckmarkDoneOutline, IoFileTrayOutline } from 'react-icons/io5'
import { FiUpload, FiCheck } from 'react-icons/fi'
import { MobileScroll, Carousel, KeyboardInput, KeyboardTextarea, useKeyboard, useKeyboardInsets, BottomSheet, useMobileDevice } from './mobile'
import { type Parcel,type Report, parse, grouped, matches, when, dateKey, clock, dayTime, example, initial } from './parcels'

// Preview links override only the appearance, never the app state or routing.
const previewTheme = new URLSearchParams(window.location.search).get('theme')
const darkPreference = window.matchMedia('(prefers-color-scheme: dark)')
function watchAppearance(notify: () => void) {
  darkPreference.addEventListener('change', notify)
  return () => darkPreference.removeEventListener('change', notify)
}
function getAppearance() {
  if (previewTheme === 'light' || previewTheme === 'dark') return previewTheme
  return darkPreference.matches ? 'dark' : 'light'
}

type Page='首页'|'导入'|'我的'|'驿站'|'包裹详情'|'已归档'|'自动导入'|'提醒设置'|'使用帮助'|'隐私政策'
type Sheet='batch'|'delete'|'time'|'assign'|'address'|'clear'|'maps'
type Toast={label:string;undo?:number[]}
const tabs=['首页','导入','我的'] as const
const codeProps=(s:string)=>s.length>7?{className:'longCode',style:{'--length':s.length} as React.CSSProperties}:{}
const nameOf=(s:string)=>s||'未分类'
const arrow=<IoChevronForward className="arrow" aria-hidden/>
function Row({title,sub,action}:{title:string;sub?:string;action:()=>void}){
  return <button className="line" onClick={action}><b>{title}</b><span>{sub}</span>{arrow}</button>
}
function Heading({children}:{children:ReactNode}){
  return <h1 className="heading">{children}</h1>
}
export default function Prototype(){
  const theme = useSyncExternalStore(watchAppearance, getAppearance)
  const keyboard=useKeyboard()
  const {bottomInset}=useKeyboardInsets()
  const {device}=useMobileDevice()
  const [all,setAll]=useState<Parcel[]>(initial)
  const [total,setTotal]=useState(initial.length)
  const [page,setPage]=useState<Page>('首页')
  const [station,setStation]=useState('')
  const [focus,setFocus]=useState(0)
  const [addresses,setAddresses]=useState<Record<string,string>>({})
  const [sms,setSms]=useState(example)
  const [time,setTime]=useState(dayTime(14,20))
  const [report,setReport]=useState<Report|null>(null)
  const [loading,setLoading]=useState(false)
  const [expanded,setExpanded]=useState(false)
  const [days,setDays]=useState(3)
  const [toast,setToast]=useState<Toast|null>(null)
  const [modal,setModal]=useState<Sheet>('batch')
  const [open,setOpen]=useState(false)
  const [draft,setDraft]=useState('')
  const [err,setErr]=useState('')
  const [batch,setBatch]=useState<number[]>([])
  const container=useRef<HTMLDivElement>(null)
  const positions=useRef<Record<string,number>>({})
  const pending=all.filter(p=>!p.taken)
  const archived=all.filter(p=>p.taken).sort((a,b)=>b.taken!-a.taken!)
  const groups=grouped(pending)
  const here=groups.find(([s])=>s===station)?.[1]??[]
  const current=all.find(p=>p.id===focus)
  const root=tabs.some(t=>t===page)
  const footer=page==='驿站'&&!!station&&!!here.length||page==='包裹详情'
  const key=page+(page==='驿站'?station:page==='导入'&&report&&(report.added.length||report.repeated.length)?'result':'')
  const scroll=()=>container.current?.querySelector('.mobile-scroll')
  useLayoutEffect(()=>{const view=scroll();if(view)view.scrollTop=positions.current[key]??0},[key])
  useEffect(()=>{if(toast){const id=setTimeout(()=>setToast(null),4500);return()=>clearTimeout(id)}},[toast])
  function close(){keyboard.hide();setOpen(false)}
  function go(next:Page,restore=false){
    positions.current[key]=scroll()?.scrollTop??0
    if(!restore)positions.current[next]=0
    close();setToast(null);setExpanded(false);setPage(next)
  }
  function back(){
    if(page==='包裹详情')go('驿站',true)
    else if(page==='驿站')go('首页',true)
    else if(page==='自动导入')go('导入',true)
    else go('我的',true)
  }
  function enter(s:string){
    setStation(s);positions.current['驿站'+s]=0;go('驿站')
  }
  function show(kind:Sheet,id?:number){
    keyboard.hide();setToast(null);setErr('')
    if(id)setFocus(id)
    if(kind==='batch')setBatch(here.map(p=>p.id))
    setDraft(kind==='address'?addresses[station]??'':kind==='time'?dateKey(time)+' '+clock(time):'')
    setModal(kind);setOpen(true)
  }
  function take(ids:number[]){
    const at=Date.now()
    setAll(list=>list.map(p=>ids.includes(p.id)?{...p,taken:at}:p))
    if(here.every(p=>ids.includes(p.id)))go('首页',true)
    else if(page==='包裹详情')go('驿站',true)
    else close()
    setToast({label:'已标记 '+ids.length+' 件为已取',undo:ids})
  }
  function undo(ids:number[]){
    setAll(list=>list.map(p=>ids.includes(p.id)?{...p,taken:undefined}:p))
    setToast({label:'已恢复 '+ids.length+' 件待取包裹'})
  }
  function remove(){
    setAll(all.filter(p=>p.id!==focus))
    if(page==='驿站'&&here.length===1)go('首页',true)
    else close()
    setToast({label:'已删除记录'})
  }
  function assign(value:string){
    const s=value.trim()
    if(!current||!s)return
    if(all.some(p=>p.id!==focus&&matches({...current,station:s},p))){setErr('该驿站已有同日同码包裹，请核对原文。');return}
    const update=(p:Parcel)=>p.id===focus?{...p,station:s}:p
    setAll(all.map(update));if(report)setReport({...report,added:report.added.map(update)})
    enter(s);setToast({label:'已归入'+s})
  }
  function submit(){
    if(!sms.trim()||loading)return
    keyboard.hide()
    setLoading(true)
    const result=parse(sms,time,all)
    window.setTimeout(()=>{
      setLoading(false)
      if(result.added.length){setAll(old=>[...result.added,...old]);setTotal(n=>n+result.added.length)}
      setReport(result)
      if (!result.added.length && !result.repeated.length) scroll()?.scrollTo({top:0})
    },260)
  }
  function again(failed=false){
    setSms(failed?report?.failed.join('\n\n')??'':'')
    if(!failed)setTime(Date.now())
    setReport(null);positions.current['导入']=0
  }
  async function copy(text:string){
    try{await navigator.clipboard.writeText(text);setToast({label:'已复制到剪贴板'})}
    catch{setToast({label:'未能复制，请长按文字手动复制'})}
  }
  function saveTime(){
    const v=draft.trim().replace('T',' ')
    const val=Date.parse(v.replace(' ','T'))
    if(!Number.isFinite(val)||dateKey(val)+' '+clock(val)!==v){setErr('请按“年-月-日 时:分”填写有效时间');return}
    setTime(val);close()
  }
  function home(){
    return <div className="home">
      <h1>取件助手</h1>
      <p>待取 <span className="count">{pending.length}</span> 件 · <span className="count">{groups.filter(([s])=>s).length}</span> 个驿站</p>
      {groups.map(([s,list])=>s?<button className="station" key={s} onClick={()=>enter(s)}>
        <span className="cardTitle"><strong>{s}</strong><b><span className="count">{list.length}</span> 件</b>{arrow}</span>
        <span className="latest">最近到站 {when(list[0].arrival)}</span>
        <span className="codes">{list.map(p=><b key={p.id} {...codeProps(p.code)}>{p.code}</b>)}</span>
      </button>:<button key="" className="station" onClick={()=>enter('')}>
        <span className="cardTitle"><strong>未分类</strong><b><span className="count">{list.length}</span> 件</b>{arrow}</span>
        <span className="latest">有取件码待补充驿站</span>
        <span className="codes">{list.map(p=><b key={p.id} {...codeProps(p.code)}>{p.code}</b>)}</span>
      </button>)}
      {!pending.length&&<div className="empty"><IoCheckmarkDoneOutline/><h2>{archived.length?'全部取完了':'暂无待取包裹'}</h2><p>粘贴取件短信，按驿站查看取件码</p><button className="primary" onClick={()=>go('导入')}>去导入</button></div>}
    </div>
  }
  function list(archive=false){
    const items=archive?archived:here
    return <div className="list">
      <div className="summary"><h2>{archive?'已取':'待取'} <span className="count">{items.length}</span> 件</h2><span>{archive?'左滑撤销已取':'左滑标记已取'}</span></div>
      {items.map(p=><Carousel key={p.id} className="swipe" ariaLabel={'取件码 '+p.code}>
        {archive?<div className="archiveInfo">
          <strong {...codeProps(p.code)}>{p.code}</strong><span>{nameOf(p.station)}<small>{when(p.taken!)}</small></span>
          <button onClick={()=>undo([p.id])}>撤销</button>
        </div>:<button className="parcelRow" onClick={()=>{setFocus(p.id);go('包裹详情')}}>
          <strong {...codeProps(p.code)}>{p.code}</strong><span>{p.carrier}<small>{when(p.arrival)}</small></span>{arrow}
        </button>}
        <button className="slideAction" onClick={()=>archive?undo([p.id]):take([p.id])}>{archive?'撤销已取':'已取'}</button>
        <button className="slideAction danger" onClick={()=>show('delete',p.id)}>删除</button>
      </Carousel>)}
      {archive&&(!items.length?<div className="empty"><IoFileTrayOutline/><p>暂无归档记录</p></div>:<p className="note">归档记录默认保留 30 天</p>)}
      {!archive&&!station&&<p className="note">点开包裹，核对短信并指定驿站。</p>}
    </div>
  }
  function parcel(p:Parcel){
    return <div className="detail">
      <div className="bigCode"><span>取件码</span><strong {...codeProps(p.code)}>{p.code}</strong><button onClick={()=>copy(p.code)}><IoCopyOutline/> 一键复制</button></div>
      <div className="meta">快递公司<span>{p.carrier}</span></div>
      {station?<><div className="meta">驿站名称<span>{station}</span></div><Row title="驿站地址" sub={addresses[station]||'补充地址'} action={()=>show('address')}/></>:<Row title="指定驿站" sub="未分类" action={()=>show('assign')}/>}
      <div className="meta">到站时间<span>{when(p.arrival)}</span></div>
      <button className="line" onClick={()=>setExpanded(!expanded)} aria-expanded={expanded}><b>短信原文</b><IoChevronDown style={{transform:expanded?'rotate(180deg)':''}}/></button>
      {expanded&&<p className="raw">{p.text}</p>}
    </div>
  }
  function result(r:Report){
    const fresh=r.added.length>0
    const items=fresh?r.added:r.repeated
    const destinations=grouped(items)
    const one=destinations.length===1
    function jump(s:string){
      const records=items.map(p=>all.find(a=>a.id===p.id)).filter(p=>p?.station===s)
      if(records.some(p=>p&&!p.taken))enter(s)
      else if(records.length)go('已归档')
      else go('首页')
    }
    return <div className="importPage result">
      <Heading>导入</Heading>
      <div className="success" role="status">
        {theme==='dark' ? <IoCheckmarkCircleOutline aria-hidden/> : <FiCheck className="check" aria-hidden/>}
        <h2>{fresh ? <>已导入 <span className="count">{r.added.length}</span> 件</> : '这些包裹已存在'}</h2>
      <p>已存在 {r.repeated.length} 件 · 无法识别 {r.failed.length} 段</p></div>
      {destinations.map(([s,ps])=><button className="receipt" key={s} onClick={()=>jump(s)}>
        <span className="receiptHead">{nameOf(s)}{!one&&<>{' · '+ps.length+' 件'}{arrow}</>}</span>
        {ps.map((p,i)=><span key={i} className="receiptLine"><b {...codeProps(p.code)}>{p.code}</b><span>{p.carrier} · {when(p.arrival)}</span></span>)}
      </button>)}
      <button className="primary" onClick={()=>one?jump(destinations[0][0]):go('首页')}>{one?'查看'+nameOf(destinations[0][0]):'回首页'}</button>
      {r.failed.length>0&&<button className="textBtn" onClick={()=>again(true)}>修改未识别内容</button>}
      <button className="textBtn" onClick={()=>again()}>继续导入</button>
    </div>
  }
  const importAction=<button className="primary" onClick={submit} disabled={!sms.trim()||loading}>{loading?'正在识别…':'识别并导入'}</button>
  function imports(){
    if(report&&(report.added.length||report.repeated.length))return result(report)
    return <div className="importPage">
      <Heading>导入</Heading>
      <Row title="自动导入" sub="设置快捷指令" action={()=>go('自动导入')}/>
      <h2>手动粘贴</h2>
      <KeyboardTextarea aria-label="取件短信" placeholder="在这里粘贴取件短信" value={sms} onChange={e=>{setSms(e.target.value);setReport(null)}} onBlur={()=>keyboard.hide()} disabled={loading}/>
      <p className="tip">多条短信请用空行分隔</p>
      {!!report&&<p role="alert" className="problem">未识别到快递信息，请核对取件码后重试。</p>}
      <Row title="到站时间" sub={when(time)} action={()=>show('time')}/>
      {!keyboard.visible&&importAction}
    </div>
  }
  function more(){
    if(page==='我的')return <div className="other"><Heading>我的</Heading>
      <div className="stats"><span>累计导入<b>{total} 件</b></span><span>已取件<b>{archived.length} 件</b></span></div>
      <Row title="已归档包裹" action={()=>go('已归档')}/>
      <Row title="提醒设置" sub={'第 '+days+' 天'} action={()=>go('提醒设置')}/>
      <Row title="使用帮助" action={()=>go('使用帮助')}/>
      <Row title="隐私政策" action={()=>go('隐私政策')}/>
      <button className="textBtn destructive" onClick={()=>show('clear')}>清空本地数据</button></div>
    if(page==='提醒设置')return <div className="other"><h2>到站后第几天提醒</h2>{[1,2,3,4,5,6,7].map(n=><button key={n} className="line" onClick={()=>setDays(n)}>第 {n} 天{days===n&&<IoCheckmark/>}</button>)}<p className="note">原型仅演示提醒设置，不发送系统通知。</p></div>
    if(page==='自动导入')return <div className="other prose"><h2>用快捷指令转发短信</h2><p>仅处理你主动转发的短信内容。请在 iPhone 上自行完成设置。</p>
      <h3>1　创建个人自动化</h3><p>打开“快捷指令”，在“自动化”中新建“收到信息”自动化。</p>
      <h3>2　选择触发关键词</h3><p>点击关键词即可复制。</p><div className="keywords">{['取件码','驿站','快递柜','菜鸟','丰巢'].map(k=><button key={k} onClick={()=>copy(k)}>{k} <IoCopyOutline/></button>)}</div>
      <h3>3　转发信息内容</h3><p>把收到的信息内容交给取件助手，选择“立即运行”。</p><p className="note">此处为操作说明，网页原型未接入系统快捷指令。</p></div>
    if(page==='使用帮助')return <div className="other prose"><h2>如何导入</h2><p>把取件通知粘贴到导入页。多条请用空行分隔。可试用以下示例。</p>
      <p className="raw">【顺丰速运】您的快递已到北门驿站，取件码 8-123、8-124。</p><button className="primary" onClick={()=>{again();setSms('【顺丰速运】您的快递已到北门驿站，取件码 8-123、8-124。');go('导入')}}>用示例试试</button>
      <h2>如何撤销</h2><p>标记已取后点击“撤销”，也可在“我的”中打开已归档包裹，逐件撤销。</p><h2>数据保留</h2><p>正式版计划仅存本机，删除 App 或换机可能丢失数据。网页原型刷新后恢复示例数据。</p></div>
    return <div className="other prose"><h2>原型隐私说明</h2><p>此原型仅处理你主动粘贴的内容，不访问短信列表。包裹和设置保存在当前页面内存中，刷新后重置。</p><p>点击复制会将所选内容写入系统剪贴板。只有确认打开地图时，所选驿站的名称或地址才会用于 Apple 地图搜索。</p><p>建议使用模拟短信体验。</p></div>
  }
  const sheets:Record<Sheet,[string,string,string,()=>void]>={
    batch:['确认已取走全部 '+batch.length+' 件包裹？',station,'确认已取',()=>take(batch)],
    delete:['删除这条包裹记录？',current?.code||'记录删除后无法恢复','确认删除',remove],
    time:['修改到站时间','本次导入的包裹共用此时间','完成',saveTime],
    assign:['指定驿站','输入站名或选择已有驿站','保存',()=>assign(draft)],
    address:['编辑驿站地址','此地址将用于同一驿站的导航','保存',()=>{setAddresses({...addresses,[station]:draft.trim()});close()}],
    maps:['使用 Apple 地图搜索',addresses[station]||station,'打开地图',()=>{window.open('https://maps.apple.com/?q='+encodeURIComponent(addresses[station]||station),'_blank','noopener,noreferrer');close()}],
    clear:['清空本地数据？','将清空待取包裹、归档和地址','确认清空',()=>{setAll([]);setTotal(0);setAddresses({});again();setDays(3);close();setToast({label:'已清空本地数据'})}]
  }
  const [title,desc,label,confirm]=sheets[modal]
  const icons=[page==='首页'?IoHome:IoHomeOutline,FiUpload,page==='我的'?IoPerson:IoPersonOutline]
  const editing=['assign','address','time'].includes(modal)
  // Keep the target in place through mouseup. Closing the keyboard on
  // mousedown would move buttons before their click is dispatched.
  const holdFocus=(e:React.MouseEvent)=>{
    if(keyboard.visible && (e.target as Element).closest('button'))e.preventDefault()
  }
  return <div data-theme={theme} onMouseDownCapture={holdFocus} ref={container} className={'pickup '+(root?'rootPage':'pushed')} style={{'--safe':device.geometry.safeArea.top+'px','--inset':bottomInset+'px'} as React.CSSProperties}>
    {!root&&<header className="bar"><button onClick={back} aria-label="返回"><IoChevronBack/></button><strong className={page==='驿站'&&station.length>8?'longName':''}>{page==='驿站'?nameOf(station):page}</strong>
      {page==='驿站'&&station&&<button className="nav" onClick={()=>show('maps')}><IoNavigateOutline/>导航</button>}</header>}
    <MobileScroll key={key} className={page==='首页'?'overview':'surface'}>
      <main className={root?'base':footer?'withFooter':'deep'}>
      {page==='首页'?home():page==='驿站'?list():page==='已归档'?list(true):page==='包裹详情'&&current?parcel(current):page==='导入'?imports():more()}
      </main>
    </MobileScroll>
    {page==='导入'&&keyboard.visible&&!open&&<div className="typingDock">{importAction}</div>}
    {root&&!keyboard.visible&&<nav className="tabs" aria-label="底部导航">{tabs.map((t,i)=>{const Icon=icons[i];return <button key={t} aria-current={page===t?'page':undefined} onClick={()=>{if(page===t)scroll()?.scrollTo({top:0,behavior:'smooth'});else go(t,true)}}><Icon/>{t}</button>})}</nav>}
    {footer&&<div className="dock"><button className="primary" onClick={()=>page==='驿站'?show('batch'):take([focus])}>{page==='驿站'?'全部标记为已取件':'标记为已取件'}</button></div>}
    {toast&&<div role="status" className={'toast '+(root||footer?'lift':'')}>{toast.label}{toast.undo&&<button onClick={()=>undo(toast.undo!)}>撤销</button>}</div>}
    <BottomSheet open={open} onOpenChange={v=>{if(!v)close()}} title={title} description={desc}>
      <div className="choices" data-action={modal}>
        {editing&&<div className="edit">
          <KeyboardInput value={draft} aria-label={title} placeholder={modal==='time'?'YYYY-MM-DD HH:mm':modal==='address'?'请输入详细地址':'请输入驿站名称'} onChange={e=>{setDraft(e.target.value);setErr('')}} onBlur={()=>keyboard.hide()} onKeyDown={e=>{if(e.key==='Enter'&&!e.nativeEvent.isComposing)confirm()}}/>
          {modal==='time'&&<button onClick={()=>{setDraft(dateKey(Date.now())+' '+clock(Date.now()));setErr('')}}>使用当前时间</button>}
          {modal==='assign'&&groups.filter(([s])=>s).map(([s])=><button key={s} onClick={()=>assign(s)}>{s}</button>)}
          {err&&<p role="alert">{err}</p>}
        </div>}
        <button disabled={modal==='assign'&&!draft.trim()} onClick={confirm}>{label}</button>
        <button onClick={close}>取消</button>
      </div>
    </BottomSheet>
  </div>
}
