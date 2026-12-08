// 两个尺寸共用静态样本与元件。修改数据后以 Chrome 重新截图即可。
const sample = {
  hour:21, minute:8, second:32,
  cores:[18,21,31,27,29,39,73,62,59,32,25,30,69,35,36,22],
  ramUsed:91, ramTotal:128, diskUsed:860, diskTotal:1000,
  upload:[112,125,119,147,151,136,146,170,182,165,132,147,193,237,260,243,202,145,120,127,146,219,261,281,267,244,223,229,238,248]
};
const regular = document.body.classList.contains("regular");
const fmt = n => Number(n.toFixed(2));
const line = (x1,y1,x2,y2,color,w=1,more="") =>
  `<line x1="${fmt(x1)}" y1="${fmt(y1)}" x2="${fmt(x2)}" y2="${fmt(y2)}" stroke="${color}" stroke-width="${w}" ${more}/>`;
const circle = (x,y,r,fill,stroke="none",w=1) =>
  `<circle cx="${fmt(x)}" cy="${fmt(y)}" r="${r}" fill="${fill}" stroke="${stroke}" stroke-width="${w}"/>`;
const path = (d,stroke="none",w=1,fill="none",more="") =>
  `<path d="${d}" fill="${fill}" stroke="${stroke}" stroke-width="${w}" ${more}/>`;
const label = (x,y,s,size=12,fill="#a5b2c8",anchor="middle") =>
  `<text x="${x}" y="${y}" font-size="${size}" fill="${fill}" text-anchor="${anchor}">${s}</text>`;
const pt = (cx,cy,r,a) => [fmt(cx+r*Math.sin(a*Math.PI/180)),fmt(cy-r*Math.cos(a*Math.PI/180))];
const radial = (cx,cy,from,to,a,color,w=1) => line(...pt(cx,cy,from,a),...pt(cx,cy,to,a),color,w);
const arc = (cx,cy,r,a,b,color,w=1) => path(`M${pt(cx,cy,r,a)} A${r} ${r} 0 ${b-a>180?1:0} 1 ${pt(cx,cy,r,b)}`,color,w);
const sequence = (n,fn) => Array.from({length:n},(_,i)=>fn(i)).join("");
const svg = (content,desc) => `<svg viewBox="0 0 300 220" role="img" aria-label="${desc}">${content}</svg>`;
const loadColor = n => n>=85?"#ff908a":n>=60?"#ffce72":"#73e4b9";
const avgCPU = Math.round(sample.cores.reduce((a,b)=>a+b,0)/sample.cores.length);
const lastUp = sample.upload.at(-1);
const ramPct = Math.round(100*sample.ramUsed/sample.ramTotal);
const diskPct = Math.round(100*sample.diskUsed/sample.diskTotal);
const dayPct = Math.round(100*(sample.hour*60+sample.minute)/1440);
const clockString = String(sample.hour).padStart(2,"0")+":"+String(sample.minute).padStart(2,"0");

function clock(){
  const cx=150,cy=110,h=(sample.hour+sample.minute/60)/24*360;
  let s=circle(cx,cy,87,"#182135","#72879f",1)+circle(cx,cy,79,"none","#485773",.8);
  s+=sequence(96,i=>radial(cx,cy,i%4===0?75:81,85,i*3.75,i%4===0?"#c1cee0":"#658099",i%4===0?2:1));
  s+=arc(cx,cy,92,0,h,"#a8d3ee",3)+circle(...pt(cx,cy,92,h),3,"#edf8ff");
  s+=label(150,52,"00",14)+label(212,115,"06",14)+label(150,179,"12",14)+label(88,115,"18",14);
  s+=label(150,141,"24 H",13,"#8ba5bc");
  s+=radial(cx,cy,-10,65,h,"#e2f2ff",3)+circle(cx,cy,5,"#dceefd","#293348",2);
  return svg(s,"24 小时时钟，外环为当日进度");
}
function cpu(){
  const cx=150,cy=145;
  let s="";
  for (const r of [55,68,81,94]) s+=arc(cx,cy,r,-115,115,"#344a54",.75);
  s+=arc(cx,cy,100,-117,117,"#7a9f9d",1);
  s+=sequence(47,i=>radial(cx,cy,i%5===0?103:106,110,-115+i*5,i%5===0?"#b3cfc8":"#597374",1));
  sample.cores.forEach((v,i)=>{
    const a=-112+i*(224/15);
    s+=radial(cx,cy,50,95,a,"#354b51",8);
    s+=radial(cx,cy,50,50+45*v/100,a,loadColor(v),8);
    s+=radial(cx,cy,50+45*v/100,52+45*v/100,a,"#effff1",8);
  });
  s+=arc(cx,cy,43,-115,115,"#79b5a5",1);
  const a=-115+230*avgCPU/100;
  s+=radial(cx,cy,-8,94,a,"#e5ffef",2.4);
  s+=circle(cx,cy,7,"#29453e","#c3f7de",2)+circle(cx,cy,2,"#b2e4cd");
  s+=label(150,181,"16 CORES",14,"#b6cfc7");
  return svg(s,"十六个扇形柱分别表示各核负载，指针为总平均");
}
function memory(){
  const tx=34,ty=108,sx=14.6,sy=3.0,dx=4,dy=-2.6;
  function p(i,j,z){return [fmt(tx+sx*i+dx*j),fmt(ty-sy*i+dy*j+z)]}
  const poly=(points,fill,stroke="none",w=.65)=>`<polygon points="${points.map(q=>q.join(",")).join(" ")}" fill="${fill}" stroke="${stroke}" stroke-width="${w}"/>`;
  let s="";
  // 四层容量，每层 32 GB，阈值色由整体占用确定。
  for(let layer=0;layer<4;layer++){
    let z=82-layer*26;
    const active=Math.max(0,Math.min(32,sample.ramUsed-32*layer));
    s+=poly([p(0,0,z),p(14,0,z),p(14,6,z),p(0,6,z)],"#333147","#a191b6",1);
    s+=poly([p(0,0,z),p(14,0,z),p(14,0,z+6),p(0,0,z+6)],"#232237","#9385a4",1);
    s+=poly([p(14,0,z),p(14,6,z),p(14,6,z+6),p(14,0,z+6)],"#52465a","#9385a4",1);
    for(let c=0;c<16;c++)for(let r=0;r<2;r++){
      const i=.55+c*.817,j=.65+r*2.45;
      const on=c*2+r<active;
      s+=poly([p(i,j,z-.3),p(i+.64,j,z-.3),p(i+.64,j+1.83,z-.3),p(i,j+1.83,z-.3)],on?loadColor(ramPct):"#4c4863",on?"#ffe4a2":"#82748e",.65);
    }
    // 正面也显示占用，堆叠遮挡上表面时仍可辨别容量。
    if(active>0)s+=poly([p(0,0,z+1.4),p(14*active/32,0,z+1.4),p(14*active/32,0,z+4.1),p(0,0,z+4.1)],loadColor(ramPct));
  }
  return svg(s,"四层统一内存容量，每个小格为 1 GB");
}
function network(){
  const points=sample.upload.map((v,i)=>[18+i*263/(sample.upload.length-1),170-v/320*110]);
  const d=points.map(([x,y],i)=>(i?"L":"M")+fmt(x)+" "+fmt(y)).join(" ");
  let s=label(18,38,"TX ↑",15,"#ffacd3","start")+label(281,38,"320 KB/s",13,"#aeb9ce","end");
  for(const y of [60,115,170]) s+=line(18,y,281,y,"#4f526c",.85,'stroke-dasharray="2 5"');
  s+=sequence(31,i=>line(18+263*i/30,171,18+263*i/30,i%5===0?178:174,"#8790a9",1));
  s+=`<defs><linearGradient id="dial-tx" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#f7a3cd" stop-opacity=".36"/><stop offset="1" stop-color="#ec83bd" stop-opacity=".02"/></linearGradient></defs>`;
  s+=path(d+" L281 170 L18 170 Z","none",0,"url(#dial-tx)")+path(d,"#fbaed5",2.6);
  s+=circle(...points.at(-1),4,"#fff0f7","#e19ebe",1.5);
  s+=label(18,201,"−30 s",14,"#aeb9ce","start")+label(281,201,"NOW",14,"#aeb9ce","end");
  return svg(s,"最近 30 秒的上行速率，下行采集不可用");
}
function disk(){
  let s="";const cx=150,cy=109,start=-149,sweep=298;
  for(let i=0;i<6;i++){
    const r=45+6.9*i;
    s+=arc(cx,cy,r,start,start+sweep,"#394052",4.2);
    s+=arc(cx,cy,r,start,start+sweep*diskPct/100,i%2===0?loadColor(diskPct):"#c97676",4.2);
  }
  s+=sequence(61,i=>radial(cx,cy,i%5===0?84:87,92,start+i*sweep/60,i%5===0?"#d7b5b6":"#816674",1.15));
  s+=radial(cx,cy,40,88,start+sweep*diskPct/100,"#fff3e4",1.7);
  s+=circle(cx,cy,33,"#202b3a","#977e84",1)+label(cx,cy+5,"SSD",16,"#d9c8bf");
  s+=label(cx,cy+90,"APFS",13,"#b4a6ad");
  return svg(s,"同心容量刻度，已用空间占 86%");
}
function ghost(kind){
  let s="";
  const ink="#98aac8",light="#6d819f";
  if(kind==="gpu"){
    for(let i=0;i<3;i++){
      const y=63+i*30;
      s+=path(`M57 ${y} l90 -38 96 40 -90 39 Z`,ink,2,i===0?"#222d42":"#1f283a");
      for(let j=1;j<5;j++){const x=60+j*18;s+=line(x,y-j*7.5,x+91,y+39-j*7.5,light,1)}
    }
  } else if(kind==="battery"){
    s+=path("M61 71 h162 q13 0 13 13 v52 q0 13 -13 13 H61 q-13 0 -13 -13 V84 q0 -13 13 -13z M241 91 h8 v38 h-8",ink,2);
    for(let i=0;i<8;i++)s+=line(67+i*20,134,91+i*20,86,light,1.6)
  } else if(kind==="power"){
    s+=path("M117 153 a22 22 0 1 0 24 0 V53 a12 12 0 0 0 -24 0 Z",ink,2);
    s+=line(129,67,129,164,light,3)+circle(129,172,10,"none",ink,2);
    for(let i=0;i<9;i++)s+=line(151,63+i*12,i%2===0?181:167,63+i*12,light,2)
  } else{
    s+=path("M76 72 V53 H97 M203 53 h21 v19 M224 148 v19 h-21 M97 167 H76 v-19",ink,2);
    s+=line(134,110,166,110,light,2)+line(150,94,150,126,light,2)
  }
  return svg(s,"第二阶段，当前无读数");
}
const val=(v,u="")=>`<span class="num">${v}</span><span class="unit">${u}</span>`;
const active=[
  ["clock","时间","LOCAL",clock,val(clockString),"12 月 08 日 · 星期二"],
  ["cpu","处理器","CPU",cpu,val(avgCPU,"%"),"平均负载 · 16 核心"],
  ["ram","内存","MEMORY",memory,val(sample.ramUsed,"/ "+sample.ramTotal+" GB"),"统一内存 · 已用 "+ramPct+"%"],
  ["net","网络","NETWORK",network,'<span class="arrow down-arrow">↓</span><span class="down">—</span><i class="pair-gap"></i><span class="arrow">↑</span>'+val(lastUp,"KB/s"),"下行计数不可用"],
  ["disk","存储","DISK",disk,val(diskPct,"%"),sample.diskUsed+" GB / 1 TB · Macintosh HD"]
];
function cell([id,name,en,stage,value,note]){
  return `<section class="cell ${id}"><div class="heading"><h2>${name}</h2><span class="en">${en}</span></div><div class="stage">${stage()}</div><div class="value">${value}</div><div class="minor">${note}</div></section>`;
}
const ghostCells=[["gpu","图形处理器","GPU"],["battery","电池","BATTERY"],["power","功耗与温度","THERMALS"],["spare","预留","EXPANSION"]].map(([id,n,en])=>["ghost",n,en,()=>ghost(id),'<span class="ghost-value">PHASE 2</span>',""]);
const hero=`<header class="hero"><div><div class="hero-top"><strong>星期二</strong>2026.12.08</div><div class="clock-time">${clockString}<span class="seconds">:${sample.second}</span></div></div><div class="hero-info"><div class="hero-dial">${clock()}</div><div class="hero-details"><div class="info-pair"><span>当日进度</span><b>${dayPct}%</b></div><div class="info-pair"><span>本周进度</span><b>2 / 7</b></div><div class="week" aria-label="本周第二天">${sequence(7,i=>'<i class="'+(i<2?'on':'')+'"></i>')}</div></div></div></header>`;
const mast=`<div class="mast"><div class="brand"><div class="brand-mark" aria-hidden="true"><i></i><i></i><i></i></div>bardesk</div><div class="machine"><span>APPLE M4 MAX</span><span>128 GB</span><span>macOS</span></div></div>`;
document.querySelector("main").innerHTML = mast+(regular?hero:"")+'<div class="grid">'+(regular?[...active.slice(1),...ghostCells]:active).map(cell).join("")+'</div>';
