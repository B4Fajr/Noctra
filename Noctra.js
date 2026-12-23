// Variables used by Scriptable.
// icon-color: purple; icon-glyph: eye;
const cloud = FileManager.iCloud(), local = FileManager.local()
const cache=local.joinPath(local.documentsDirectory(),"Noctra-v2.json")
const key="noctra.relay.v2"
const pair=cloud.joinPath(cloud.documentsDirectory(),"Noctra-pair.json")
let s={},mac={},notice="",online=false
try {s=JSON.parse(local.readString(cache)||"{}")||{}}catch{}
const now=Date.now()/1000
let id=args.widgetAction?.id
let cleaned=false, switched=false
if(id==="network" && s.switchUntil>now) id="refresh"
if(id==="clean"){
  if(s.arm>now){s.arm=0;id="focus"}else{s.arm=now+20;id="refresh"}
} else if(id && id!=="refresh"){s.arm=0}
const route=({add:"add",start:"add",subtract:"subtract",focus:"focus",network:"toggle-network",power:"power"})[id]||"timer"
const change=route!=="timer"
try{
  if(!Keychain.contains(key)){
    await cloud.downloadFileFromiCloud(pair)
    const cfg=JSON.parse(cloud.readString(pair))
    if(!cfg?.origin?.startsWith("https://") || !(cfg?.token?.length>=32))throw Error()
    Keychain.set(key,JSON.stringify(cfg))
    if(Keychain.contains(key)){try{cloud.remove(pair)}catch{}}
  }
  const cfg=JSON.parse(Keychain.get(key))
  const req=new Request(cfg.origin.replace(/\/$/,"")+"/"+route)
  req.method=change?"POST":"GET"
  req.headers={Authorization:"Bearer "+cfg.token}
  req.timeoutInterval=change?12:6
  const data=await req.loadJSON()
  if(id==="network" && (data?.ok===false || data?.error==="Mac did not confirm"))notice=data?.error==="Mac did not confirm"?"Mac did not confirm":"Allow access on Mac"
  if(!data?.ok || typeof data.active!=="boolean" || (data.active && !Number.isFinite(Date.parse(data.endsAt))))throw Error()
  online=true
  mac={at:Date.now()/1000,end:data.active?Date.parse(data.endsAt)/1000:0,battery:data.batteryPercent,charging:data.isCharging===true,low:data.lowPower,power:typeof data.lowPower==="boolean",network:data.networkKind==="hotspot"?"Hotspot":"Wi-Fi",busy:data.hotspotPhase==="pending"}
  if(id==="network"){
    s.target=mac.network==="Hotspot"?"Wi-Fi":"Hotspot"
    s.switchUntil=Date.now()/1000+65
  }
  if(s.switchUntil){
    // A delayed iOS refresh can arrive after the local retry window.
    // Prefer the Mac's fresh confirmation over that deadline.
    const confirmed=data.hotspotPhase==="requested-done" ||
      (!data.hotspotPhase && ["wifi","hotspot"].includes(data.networkKind) && mac.network===s.target)
    if(id!=="network" && !mac.busy && confirmed && ["wifi","hotspot"].includes(data.networkKind)){
      switched=true
      s.switchUntil=0
      notice=mac.network+" connected"
    } else if(data.hotspotPhase==="failed" || Date.now()/1000>=s.switchUntil){
      notice="Switch unconfirmed"
      s.switchUntil=0
      mac.busy=false
    } else {
      mac.busy=true
      notice="Trying "+s.target+"…"
    }
  } else if(data.hotspotPhase==="requested-done" && ["wifi","hotspot"].includes(data.networkKind)){
    notice=mac.network+" connected"
  }
  s.last=mac
  if(id==="focus"){cleaned=true;notice="Quit requests accepted"}
  else if(s.arm>now)notice="Tap again to quit apps"
  else if(id==="power")notice=mac.low?"Low Power on":"Low Power off"
  else if(mac.busy && !notice)notice="Switching…"
}catch{
  mac={...s.last,busy:s.switchUntil>Date.now()/1000}
  if(mac.busy)notice="Rechecking "+s.target+"…"
  notice=notice || (!Keychain.contains(key)?"Run Noctra in Scriptable":id==="power"?"Allow power on Mac":change?"Unconfirmed · tap time":"Mac offline")
}
try{local.writeString(cache,JSON.stringify(s))}catch{}
const idle=!mac.end || mac.end<=Date.now()/1000
const w = new ListWidget()
w.backgroundColor = new Color("#0D0C19")
w.setPadding(12,10,12,10)
function action(row,id,title,symbol,size) {
  const t=row.addStack()
  t.size=new Size(size,size)
  t.cornerRadius=size/2
  t.borderWidth=1
  t.borderColor=new Color("#938DAD")
  t.centerAlignContent()
  t.addSpacer()
  const i=t.addImage(SFSymbol.named(symbol).image)
  const d=size>26?16:13
  i.imageSize=new Size(d,d)
  i.tintColor=symbol==="checkmark"?new Color("#83EDB2"):Color.white()
  t.addSpacer()
  if(typeof t.setAction==="function") t.setAction(title,{id})
  else notice="Update Scriptable"
}
const top=w.addStack()
top.centerAlignContent()
const m=Math.max(0,Math.ceil((mac.end-Date.now()/1000)/60))||0
const eyeTap=top.addStack()
const eyes={"open": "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", "closed": "iVBORw0KGgoAAAANSUhEUgAAAFoAAABaCAYAAAA4qEECAAAAAXNSR0IArs4c6QAAADhlWElmTU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAAAqACAAQAAAABAAAAWqADAAQAAAABAAAAWgAAAABqtKmNAAAHr0lEQVR4Ae2c7asVRRzHvVqaBqGUWhi9UFAhSgsyNKN7BX2RGoim+SILITQULP+CUl8JUWGRFYYQpD1Al9Qkg7QHr1SSUiIFGRhF9SI1KjRJb5+v7R7mzJ3dndnzcO85Z37wZWdnfo/fs3d2zuyeO2xYlMhAZCAyEBmIDEQGIgORgchAZCAyEBmIDEQGIgORgchAZCAyEBmIDEQGIgORgchAZCAyEBloOANdDY8QEKC/v1/5TAbTwbSkfSPHiWAcuCYBh2EXEpzl+Bv4FfwAvgPfqt3V1dXPcUjIoBINsSNg4W6wAMwGdwERWg/RB/Al6AMfgs8h/hLHzhDIHQWWgN3gLGiWKJZiKvaotmWb4maCl8EfYLBFOSiXmW1BOIV0AV1BfWCoinJTjoM6jZb6wJU0WAFOgFYR5aqcW4NwEp0LvgCtKsp9bqkrrBlGJDcevNGq7DryVi3jm8GddwwSWgV+dyTb6l2qaZU3ETmKNc1HJDEW36+CZTkx2mHoHYp4jHX4ubLFlCYakvUFYze4pWzwFrP7kXwfguwjZfIeXsYIkldjdwh0CsmiSbUeSmrXeZAEEU2Q4eA5IuwAI4MitYeyat4hDsRFSEneUweOFeR1sDwkQBvrvkVtDzOVXPSp0YtoSL4WZ++C+T5OO0hHm1VLIPvvopoLiYbk0Th5H3QXOevQ8YPUvRCyz+fVnzvPQLJ2uXpBd56TDh/rof7ehKtMKjKJxlBju8CCTOs4kDIgjnYlnKV9VcdMotF6Biyp0o4neQyIK3HmFOcczSezHu1tTovYWcTAeubrF22lAURDsnauNMFfZSvHcy8G/kWrB7I/M7WriIZkPQj9CtxkKsV2MAO/YHEnZOuB8RWx5+jX6I0kJ+TUcBCH4rIilSuaq3kSvT9VRmKjHgzczFX9sxzZV3Q9nEcfDgYqRCfM73foxK5yDOxPr2aZV6YOncSboVioi+hmeAdE6w2qK1K5onXGgO6S2p3TEiVKOQbE3XKTZLmpIlodKGj996TaUUox8ETCYZXxAKI1iuILHLTBHyWMgWfhbsC3QrmomqNNn8zX+hD0UDLud5jEZLe1X78Moi+7VDKJljJka5v0PRB38ERIthxg6AFI/idLJZdoGUG2Nv73gR6dRxnAQO0b/3LJp6QnB4uBHttEqWZAnCxOOKoesc6cN0NLR2TrmdgioAeSUf5nQFwsSrgp5MSLaHnBoZ72rgTP67zDRRysTDjxoqJwjnZ5Yd5eTf9LQK8gdJLoYnscgqt25nwIKEW0HEP2bA7xlTAfltHxnjpsf3yqR+ibAbTWbndRjTOSmkvVWppoRSPwOfAgzUfBGdBuopoeUY2qdUgUx1QyAbTbi+gThgS5riQg+14Qf1rhIqeWPkgdAaqemHPeNj8WUm2qsRaOarYlgU3gT3ARvAKuNp1y3rI/fyP3kUlNqk01Pm3W1rQ2gTcCW7ZkJYBiS/2gk3y32MVxvjGrvob0E3AS0Kdsy8migBi0xE+UyfOkXRznqllvCzRHCKYX+lyinSxvwYHm9zngKfABOAPqJfIln/KtGEHzLPoHgUt2eRdoKAZ/MyTyfdgfMnyYTW2yaEu1lOBb+UwG08G0pD0o/0aCXBYSfy9wSTd1fuwaqEsfwXUH/ga4ZE9IEBzcAK4PsalFV7EUM8QH+nuAS8RB1UorxG+hLs43uKLSdwFMKXSAAnqjgf6dg+QyULtqteLjx1dHvsGbQLEkiqeHGYWC3hSg2lyyodBBGQUiTQTnXBHp2+zrE92tDh+bfOyx06/CZiXw2j5AdzOwZatPPOlg6LKXP3Ex0dePtx5Od8q7Q07TN8bXEbrSt+VwkT0GY0GfYaj2WA+7w4ZN2jxdZJeOYzAGuHKWr52pXl2OOJwN0j89BTBlqW8QjKaahka78MkNutsM/bRZ+LI8im+nytZxakDeSy3b9FScaLu4PoKzT1PP1lFPf70F23WWfXq6psgJikdTZeN41MNujaFvNtcV2ZrjGB4wjY32J6Ze6TYO9TX6kuE4beqrqZZh3oJ+b2psHbWkyxX0j1s2Oj2ea8QgOpMddurqLbI1x9GfDlSzLeImeJls+q60ceT6TzLeNxQ5woeWhq7/p3SqEiingW0popPYp7C3RbkELdHQd93IT+SkHTZEgHngL5CKphKvJVIaCf17UmPruD3VyTtiUwvR262Y6emcvJj2GEZamprTqDiZZ+u5zr0+Ub4FfYTDW3GgN5b0xuk++pyvPrmCJH3zM8aa8b6IYrjuA8qpLyOvAd3UfB4euhm4H+gb6wH6vFcw6DdeSNC1zNL8Ns4nOnq1XNHjsHfdZwqXlT65+eh4Lfp9HOXpUOR1jM9y6Bzlijjr6K9rVxLDtULRlx/l1nBpCtFU0QNc01Qzpo2URFcs5dSdKjTy2Cyib8sowlV8hmrN3Vmxbq/Zs4eDZhH9vSMXPcr3vhE57EO7jmDgmqZcuYX6Hhr6zIMjwF6Qihb+K0KyQ/9YamwcjwX60H9qNL90KKegBwIh8QZFl4K087YQrAXa1A8SbPYBW4IfMuBgGlAOyqVZf9FBtQ6qMqRoY8u8GtWu34ZOg6urz3f0BieZuodY3bjWJufbWbZ9nY7FY2QgMtBMBv4DV9dIy/CWCUQAAAAASUVORK5CYII="}
const eye=eyeTap.addImage(Image.fromData(Data.fromBase64String(m?eyes.open:eyes.closed)))
eye.imageSize=new Size(22,22)
eye.tintColor=new Color("#CEC1FF")
eyeTap.setAction?.("Refresh",{id:"refresh"})
top.addSpacer()
action(top,mac.busy?"refresh":"network",mac.busy?"Check switch":"Switch network",switched?"checkmark":mac.busy?"arrow.triangle.2.circlepath":mac.network==="Hotspot"?"personalhotspot":"wifi",24)
top.addSpacer(4)
action(top,cleaned?"refresh":"clean",cleaned?"Refresh":"Quit other apps",cleaned?"checkmark":s.arm>now?"questionmark":"paintbrush",24)
top.addSpacer(5)
const battery=top.addStack()
battery.cornerRadius=4
battery.borderWidth=1
battery.borderColor=new Color(mac.low?"#FFCB54":"#938DAD")
battery.setPadding(3,4,3,4)
battery.centerAlignContent()
if(online && mac.charging){
  const bolt=battery.addImage(SFSymbol.named("bolt.fill").image)
  bolt.imageSize=new Size(8,11)
  bolt.tintColor=new Color(mac.low?"#FFCB54":"#80E6AE")
  battery.addSpacer(2)
} else if(mac.low){
  const leaf=battery.addImage(SFSymbol.named("leaf.fill").image)
  leaf.imageSize=new Size(11,11)
  leaf.tintColor=new Color("#F4C860")
  battery.addSpacer(2)
}
const pct=battery.addText(mac.battery>=0?mac.battery+"%":"—")
pct.font=Font.semiboldSystemFont(10.5)
pct.minimumScaleFactor=0.85
pct.lineLimit=1
pct.textColor=new Color(mac.low?"#FFCB54":"#EAE6FA")
battery.setAction?.("Low Power Mode",{id:"power"})
w.addSpacer(4)
const time=w.addStack()
const line=time.addText(!mac.at?"Noctra":(m>=60?Math.floor(m/60)+"h ":"")+(m%60)+"m")
line.font=Font.boldSystemFont(24)
line.textColor=Color.white()
time.setAction?.("Refresh",{id:"refresh"})
const label=w.addText(notice || (s.arm>now?"Tap again to quit apps":"Tap time to refresh"))
label.font=Font.mediumSystemFont(10)
label.textColor=new Color("#C4CCDC")
label.minimumScaleFactor=0.7
label.lineLimit=1
w.addSpacer()
const row=w.addStack()
action(row,"subtract","Subtract one hour","minus",33)
row.addSpacer()
action(row,"add",idle?"Start one hour":"Add one hour","plus",33)
w.refreshAfterDate=new Date(Date.now()+(cleaned?1000:(mac.busy || s.switchUntil>Date.now()/1000)?10000:s.arm>now?20000:60000))
if (!config.runsInWidget && !args.widgetAction) await w.presentSmall()
Script.setWidget(w)
Script.complete()
