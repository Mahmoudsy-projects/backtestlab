#ifndef LAB_ANALYTICS_MQH
#define LAB_ANALYTICS_MQH
#include "MarketSchedule.mqh"

struct SLabAnalyticsTrade
  {
   int id, sessions;
   string strategy, setup, side;
   datetime entry_time, close_time, key_time;
   double pnl, risk;
  };

struct SLabCashflow
  {
   int trade;
   bool final_close;
   datetime time;
   double pnl;
  };

struct SLabAnalyticsTotals
  {
   int trades, wins, losses, flat, risk_count, win_streak, loss_streak;
   double net, gross_win, gross_loss, total_r, max_drawdown, max_drawdown_pct;
  };

class CLabAnalytics
  {
private:
   SLabAnalyticsTrade m_trade[];
   SLabCashflow m_flow[];
   int m_closed[];
   double m_equity[];
   datetime m_equity_time[];
   SLabAnalyticsTotals m_total;
   double m_initial;

   int FindTrade(const int id) const
     {
      for(int i = ArraySize(m_trade) - 1; i >= 0; i--)
         if(m_trade[i].id == id)
            return i;
      return -1;
     }

   void RecordEntry(SLabAnalyticsTrade &trade, string &row[], const CMarketSchedule &schedule,
                    const double value, const double commission, const double slippage)
     {
      trade.entry_time = StringToTime(row[1]);
      trade.risk = (MathAbs(StringToDouble(row[5]) - StringToDouble(row[6])) * value +
                    slippage * value + commission) * StringToDouble(row[8]);
      if(value <= 0)
         trade.risk = 0;
      trade.sessions = 0;
      datetime day = (datetime)((long)trade.entry_time / 86400 * 86400);
      for(int market = 0; market < 3; market++)
         for(int offset = -1; offset <= 1; offset++)
           {
            datetime from, to;
            if(schedule.ResolveSession(market, day + offset * 86400, from, to) &&
               trade.entry_time >= from && trade.entry_time < to)
               trade.sessions |= 1 << market;
           }
      SKeyTimeMarker previous, next;
      schedule.ResolveKeyTimeWindow(trade.entry_time, previous, next);
      trade.key_time = previous.broker_time;
     }

   bool Matches(const SLabAnalyticsTrade &t, const string strategy, const string setup, const int market) const
     {
      return (strategy == "" || strategy == t.strategy) &&
             (setup == "" || setup == t.setup) &&
             (market < 0 || (t.sessions & (1 << market)) != 0);
     }

   string Timestamp(const datetime time) const
     {
      return time > 0 ? TimeToString(time, TIME_DATE | TIME_MINUTES) : "";
     }

   string Html(string value) const
     {
      StringReplace(value, "&", "&amp;");
      StringReplace(value, "<", "&lt;");
      StringReplace(value, ">", "&gt;");
      StringReplace(value, "\"", "&quot;");
      return value;
     }

   string SessionLabel(const int mask) const
     {
      string result = "";
      if((mask & 1) != 0) result = "Tokyo";
      if((mask & 2) != 0) result += (result == "" ? "" : " / ") + "London";
      if((mask & 4) != 0) result += (result == "" ? "" : " / ") + "New York";
      return result == "" ? "Outside" : result;
     }

public:
   bool Load(const string path, const CMarketSchedule &schedule, const double value,
             const double commission, const double slippage, const datetime cutoff)
     {
      ArrayFree(m_trade);
      ArrayFree(m_flow);
      if(!FileIsExist(path))
         return true;
      int file = FileOpen(path, FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(file == INVALID_HANDLE)
         return false;
      while(!FileIsEnding(file))
        {
         string row[];
         if(StringSplit(FileReadString(file), ',', row) != 13)
            continue;
         int id = (int)StringToInteger(row[0]);
         datetime time = StringToTime(row[1]);
         if(id <= 0 || time <= 0 || time > cutoff)
            continue;
         string event = row[2];
         int i = FindTrade(id);
         if(event == "OPEN" || event == "PENDING")
           {
            if(i >= 0)
               continue;
            i = ArraySize(m_trade);
            if(ArrayResize(m_trade, i + 1, 128) != i + 1)
              {
               FileClose(file);
               return false;
              }
            ZeroMemory(m_trade[i]);
            m_trade[i].id = id;
            m_trade[i].side = row[3];
            int tag = StringFind(row[12], "|setup=");
            if(StringFind(row[12], "strategy=") == 0 && tag >= 9)
              {
               m_trade[i].strategy = StringSubstr(row[12],9,tag - 9);
               m_trade[i].setup = StringSubstr(row[12],tag + 7);
              }
            if(event == "OPEN")
               RecordEntry(m_trade[i], row, schedule, value, commission, slippage);
            continue;
           }
         if(i < 0 || m_trade[i].close_time > 0)
            continue;
         if(event == "FILL")
            RecordEntry(m_trade[i], row, schedule, value, commission, slippage);
         else if((event == "PARTIAL_CLOSE" || event == "CLOSE") && m_trade[i].entry_time > 0)
           {
            int n = ArraySize(m_flow);
            if(ArrayResize(m_flow,n + 1,128) != n + 1)
              {
               FileClose(file);
               return false;
              }
            m_flow[n].trade = i;
            m_flow[n].final_close = event == "CLOSE";
            m_flow[n].time = time;
            m_flow[n].pnl = StringToDouble(row[10]);
            m_trade[i].pnl += m_flow[n].pnl;
            if(event == "CLOSE")
               m_trade[i].close_time = time;
           }
        }
      FileClose(file);
      return true;
     }

   void Calculate(const double initial, const string strategy, const string setup, const int market)
     {
      m_initial = initial;
      ZeroMemory(m_total);
      ArrayFree(m_closed);
      ArrayFree(m_equity);
      ArrayFree(m_equity_time);
      double equity = initial, peak = initial;
      int winRun = 0, lossRun = 0;
      for(int i = 0; i < ArraySize(m_flow); i++)
        {
         int j = m_flow[i].trade;
         SLabAnalyticsTrade t = m_trade[j];
         if(t.close_time <= 0 || !Matches(t,strategy,setup,market))
            continue;
         equity += m_flow[i].pnl;
         peak = MathMax(peak,equity);
         double dd = peak - equity;
         m_total.max_drawdown = MathMax(m_total.max_drawdown,dd);
         if(peak > 0)
            m_total.max_drawdown_pct = MathMax(m_total.max_drawdown_pct,dd / peak * 100);
         int n = ArraySize(m_equity);
         if(ArrayResize(m_equity,n+1,128) == n+1 && ArrayResize(m_equity_time,n+1,128) == n+1)
           {
            m_equity[n] = equity;
            m_equity_time[n] = m_flow[i].time;
           }
         if(!m_flow[i].final_close)
            continue;
         n = ArraySize(m_closed);
         if(ArrayResize(m_closed,n+1,128) == n+1)
            m_closed[n] = j;
         m_total.trades++;
         m_total.net += t.pnl;
         if(t.pnl > 0.0000001)
           {
            m_total.wins++; m_total.gross_win += t.pnl; winRun++; lossRun = 0;
            m_total.win_streak = MathMax(m_total.win_streak,winRun);
           }
         else if(t.pnl < -0.0000001)
           {
            m_total.losses++; m_total.gross_loss -= t.pnl; lossRun++; winRun = 0;
            m_total.loss_streak = MathMax(m_total.loss_streak,lossRun);
           }
         else
           {
            m_total.flat++; winRun = 0; lossRun = 0;
           }
         if(t.risk > 0)
           {
            m_total.risk_count++;
            m_total.total_r += t.pnl/t.risk;
           }
        }
     }

   string Summary() const
     {
      double n = m_total.trades;
      string pf = m_total.gross_loss > 0 ? DoubleToString(m_total.gross_win/m_total.gross_loss,2) :
                  (m_total.gross_win > 0 ? "Inf" : "-");
      return StringFormat("Closed %d  |  W %d / L %d / BE %d  |  Win %.1f%%  |  PF %s  |  Net %.2f  |  Expectancy %.2f",
                          m_total.trades,m_total.wins,m_total.losses,m_total.flat,n>0 ? m_total.wins/n*100 : 0,
                          pf,m_total.net,n>0 ? m_total.net/n : 0);
     }

   string RiskSummary() const
     {
      return StringFormat("Avg R %s  |  Total R %s  |  Realized DD %.2f (%.2f%%)  |  Best streak W%d / L%d",
                          m_total.risk_count>0 ? DoubleToString(m_total.total_r/m_total.risk_count,2) : "-",
                          m_total.risk_count>0 ? DoubleToString(m_total.total_r,2) : "-",
                          m_total.max_drawdown,m_total.max_drawdown_pct,m_total.win_streak,m_total.loss_streak);
     }

   bool Export(const string name, const string filter) const
     {
      string base = LAB_TRADE_CSV_FOLDER + "\\" + name + "-analysis";
      int csv = FileOpen(base+".csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
      if(csv == INVALID_HANDLE) return false;
      int graph = FileOpen(base+"-equity.csv",FILE_WRITE|FILE_CSV|FILE_ANSI,',');
      int page = FileOpen(base+".html",FILE_WRITE|FILE_TXT|FILE_ANSI,0,CP_UTF8);
      if(graph==INVALID_HANDLE || page==INVALID_HANDLE)
        {
         FileClose(csv);
         if(graph!=INVALID_HANDLE) FileClose(graph);
         if(page!=INVALID_HANDLE) FileClose(page);
         return false;
        }
      FileWrite(csv,"id","opened","closed","side","strategy","setup","sessions_at_entry","previous_key_time","pnl","initial_risk_estimate","R");
      FileWrite(graph,"replay_time","realized_equity");
      FileWrite(page,"<!doctype html><html lang='fa' dir='rtl'><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'><title>داشبورد بک‌تست</title>");
      FileWrite(page,"<style>:root{color-scheme:dark;--bg:#101720;--panel:#192432;--fg:#eef3fa;--muted:#aebdcc;--line:#314154;--green:#58d6ac;--red:#ff8585}body.light{color-scheme:light;--bg:#eaf0f7;--panel:#fff;--fg:#182637;--muted:#4a5c6f;--line:#bdcbdb;--green:#007c61;--red:#b52f44}*{box-sizing:border-box}body{font:15px Tahoma,system-ui;margin:0;background:var(--bg);color:var(--fg)}main{max-width:1450px;margin:auto;padding:22px}header,.panel,.controls,.card{background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:14px;margin-bottom:12px}header,.controls{display:flex;gap:10px;align-items:center;flex-wrap:wrap}h1,h2{margin:0 0 8px}header h1{margin:0;font-size:22px}header button{margin-inline-start:auto}small,.muted{color:var(--muted)}button,select{font:inherit;color:var(--fg);background:var(--bg);border:1px solid var(--line);border-radius:6px;padding:6px 10px}.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:8px}.card b{display:block;font-size:23px;margin-top:5px;direction:ltr;text-align:right}.charts{display:grid;grid-template-columns:repeat(auto-fit,minmax(310px,1fr));gap:12px}svg{width:100%;height:180px;direction:ltr}table{width:100%;border-collapse:collapse;white-space:nowrap}td,th{padding:8px;border-bottom:1px solid var(--line);text-align:right}.scroll{overflow:auto}.up{color:var(--green)}.down{color:var(--red)}</style><body><main>");
      FileWrite(page,"<header><div><h1>داشبورد معاملات بک‌تست</h1><small>"+Html(name)+" · "+Html(filter)+"</small></div><button id='theme' type='button'>تیره / روشن</button></header>");
      FileWrite(page,"<div class='controls'><select id='period' aria-label='بازه زمانی'><option value='0'>همهٔ تاریخ‌ها</option><option value='1'>آخرین روز</option><option value='7'>۷ روز آخر</option><option value='30'>۳۰ روز آخر</option></select><select id='strategy' aria-label='استراتژی'></select><select id='setup' aria-label='ستاپ'></select><select id='session' aria-label='سشن'></select></div>");
      FileWrite(page,"<section class='cards' id='cards'></section><p class='muted' id='summary'>"+Html(Summary())+" · "+Html(RiskSummary())+"</p>");
      FileWrite(page,"<div class='charts'><section class='panel'><h2>منحنی سرمایه</h2><svg id='equity' viewBox='0 0 1000 240' role='img' aria-label='منحنی سرمایه'><polyline fill='none' stroke='#58d6ac' stroke-width='3' points='");
      double low=m_initial, high=m_initial;
      for(int i=0;i<ArraySize(m_equity);i++) { low=MathMin(low,m_equity[i]); high=MathMax(high,m_equity[i]); }
      double span=MathMax(0.01, high-low);

      int count = ArraySize(m_equity);
      FileWrite(page,"12,"+IntegerToString(224-(int)MathRound((m_initial-low)/span*208)));
      for(int i=0;i<count;i++)
        {
         FileWrite(graph,Timestamp(m_equity_time[i]),DoubleToString(m_equity[i],2));
         int x=12+(i+1)*976/MathMax(1,count), y=224-(int)MathRound((m_equity[i]-low)/span*208);
         FileWrite(page,IntegerToString(x)+","+IntegerToString(y));
        }
      FileWrite(page,"'/></svg></section><section class='panel'><h2>افت از اوج</h2><svg id='drawdown' viewBox='0 0 1000 240' role='img' aria-label='افت سرمایه'></svg></section></div><section class='panel'><h2>عملکرد استراتژی و ستاپ</h2><div class='scroll'><table id='groups'></table></div></section><section class='panel'><h2>فهرست معاملات</h2><div class='scroll'><table id='trades'><thead><tr><th>شناسه<th>ورود<th>خروج<th>جهت<th>استراتژی<th>ستاپ<th>سشن<th>Key Time<th>سود/زیان<th>R</thead><tbody>");
      for(int i=0;i<ArraySize(m_closed);i++)
        {
         SLabAnalyticsTrade t=m_trade[m_closed[i]];
         string rr=t.risk>0 ? DoubleToString(t.pnl/t.risk,4) : "";
         FileWrite(csv,t.id,Timestamp(t.entry_time),Timestamp(t.close_time),t.side,t.strategy,t.setup,
                   SessionLabel(t.sessions),Timestamp(t.key_time),DoubleToString(t.pnl,2),DoubleToString(t.risk,2),rr);
         FileWrite(page,"<tr><td>"+IntegerToString(t.id)+"<td>"+Timestamp(t.entry_time)+"<td>"+Timestamp(t.close_time)+
                   "<td>"+Html(t.side)+"<td>"+Html(t.strategy)+"<td>"+Html(t.setup)+"<td>"+SessionLabel(t.sessions)+
                   "<td>"+Timestamp(t.key_time)+"<td>"+DoubleToString(t.pnl,2)+"<td>"+rr);
        }
      FileWrite(page,"</tbody></table></div></section><small>بازه‌ها بر اساس زمان شبیه‌سازی‌اند. نمودار فیلترشده بر اساس نتیجهٔ نهایی معاملات بسته‌شده است.</small></main>");
      FileWrite(page,"<script>const initial="+DoubleToString(m_initial,2)+", by=id=>document.getElementById(id), fmt=(v,d=2)=>Number(v).toLocaleString('fa-IR',{maximumFractionDigits:d}), rows=[...document.querySelectorAll('#trades tbody tr')].map(tr=>({tr,v:[...tr.cells].map(c=>c.textContent)}));");
      FileWrite(page,"const strategy=by('strategy'),setup=by('setup'),session=by('session'),period=by('period');function choices(el,all,values){const old=el.value;el.replaceChildren(new Option(all,''),...[...new Set(values.filter(Boolean))].sort().map(v=>new Option(v,v)));el.value=[...el.options].some(o=>o.value===old)?old:'';}choices(strategy,'همهٔ استراتژی‌ها',rows.map(r=>r.v[4]));choices(session,'همهٔ سشن‌ها',rows.flatMap(r=>r.v[6].split(' / ')));function setups(){choices(setup,'همهٔ ستاپ‌ها',rows.filter(r=>!strategy.value||r.v[4]===strategy.value).map(r=>r.v[5]));}");
      FileWrite(page,"const day=s=>Date.parse(s.slice(0,10).replace(/[.]/g,'-')+'T00:00:00Z'),last=Math.max(0,...rows.map(r=>day(r.v[2])));function curve(id,values,color){let lo=Math.min(...values),hi=Math.max(...values);if(hi===lo){hi+=1;lo-=1;}const points=values.map((v,i)=>[12+i*976/Math.max(1,values.length-1),224-(v-lo)*208/(hi-lo)].join(',')).join(' ');const svg=by(id),line=document.createElementNS('http://www.w3.org/2000/svg','polyline');line.setAttribute('points',points);line.setAttribute('fill','none');line.setAttribute('stroke',color);line.setAttribute('stroke-width',3);svg.replaceChildren(line);}");
      FileWrite(page,"function card(title,value){const box=document.createElement('div'),label=document.createElement('small'),b=document.createElement('b');box.className='card';label.textContent=title;b.textContent=value;box.append(label,b);return box;}function cell(tr,tag,value){const c=document.createElement(tag);c.textContent=value;tr.append(c);}");
      FileWrite(page,"function render(){const days=+period.value, selected=rows.filter(r=>(!days||day(r.v[2])>=last-(days-1)*86400000)&&(!strategy.value||r.v[4]===strategy.value)&&(!setup.value||r.v[5]===setup.value)&&(!session.value||r.v[6].split(' / ').includes(session.value)));const kept=new Set(selected);rows.forEach(r=>r.tr.hidden=!kept.has(r));let bal=initial,peak=initial,dd=0,win=0,plus=0,minus=0,totalR=0,countR=0;const eq=[bal],draw=[0],groups=new Map();for(const {v} of selected){const pnl=+v[8];if(pnl>0){win++;plus+=pnl;}else minus-=pnl;if(v[9]!==''){totalR+=+v[9];countR++;}bal+=pnl;peak=Math.max(peak,bal);dd=Math.max(dd,peak-bal);eq.push(bal);draw.push(bal-peak);const key=(v[4]||'بدون استراتژی')+' / '+(v[5]||'بدون ستاپ'),g=groups.get(key)||[0,0,0];g[0]++;g[1]+=pnl;if(pnl>0)g[2]++;groups.set(key,g);}");
      FileWrite(page,"by('cards').replaceChildren(card('معاملات بسته',fmt(selected.length,0)),card('نرخ برد',fmt(selected.length?100*win/selected.length:0,1)+'٪'),card('سود خالص',fmt(bal-initial)),card('Profit Factor',minus?fmt(plus/minus):plus?'∞':'—'),card('میانگین R',countR?fmt(totalR/countR):'—'),card('افت سرمایه',fmt(dd)));curve('equity',eq,'#58d6ac');curve('drawdown',draw,'#ff8585');const table=by('groups'),header=document.createElement('tr');table.replaceChildren(header);['استراتژی / ستاپ','تعداد','نرخ برد','سود خالص'].forEach(t=>cell(header,'th',t));for(const [k,v] of groups){const tr=document.createElement('tr');[k,fmt(v[0],0),fmt(v[2]/v[0]*100,1)+'٪',fmt(v[1])].forEach(t=>cell(tr,'td',t));table.append(tr);}}");
      FileWrite(page,"strategy.onchange=()=>{setups();render();};[setup,session,period].forEach(el=>el.onchange=render);by('theme').onclick=()=>document.body.classList.toggle('light');setups();render();</script></body></html>");
      FileClose(csv); FileClose(graph); FileClose(page);
      return true;
     }
  };
#endif
