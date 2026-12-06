//+------------------------------------------------------------------+
//|                                       MT4BacktestLab_Phase1.mq4  |
//|         MT4 Backtest Lab - Phase 1 SimulationCore Prototype      |
//+------------------------------------------------------------------+
#property strict

#include <MT4BacktestLab\Defines.mqh>
#include <MT4BacktestLab\HistorySandbox.mqh>
#include <MT4BacktestLab\ChartCanvasRenderer.mqh>
#include <MT4BacktestLab\SessionSerializer.mqh>
#include <MT4BacktestLab\VirtualExecution.mqh>
#include <MT4BacktestLab\LabAnalytics.mqh>


input string             InpSymbol            = "";                          // Target Symbol (empty = current chart symbol)
input datetime           InpStartTime         = 0;                           // Backtest Start Time (unset = previous month)
input datetime           InpEndTime           = 0;                           // Backtest End Time (unset = latest closed)
input int                InpMaxBaseBarsWindow   = 150000;                      // Max Base Bars Loaded in RAM Sandbox
input int                InpInitialContextDays  = 5;                            // History Before Start (min. previous week, 0 = none)
input int                InpInitialContextBars  = 25000;                        // Max Base Bars Before Start (0 = none)
input int                InpStepTfMultiplier    = 3;                            // Multi-Step TF Count (1-100)
input ENUM_SIM_TIMEFRAME InpBaseDataTF         = SIM_TF_M5;                 // Base Data Timeframe (fixed for session)
input ENUM_SIM_TIMEFRAME InpInitialTF         = SIM_TF_M5;                 // Initial Display Timeframe
input int                InpEMAPeriod = 60;                                  // EMA Period (Close)
input int                InpRightShiftBars    = 25;                          // Right Chart Margin (candles, 0-100)
input double             InpTradeRiskPercent = 1.0;                         // Virtual risk per trade (% of balance)
input double             InpTradeRewardRisk  = 2.0;                         // Virtual reward/risk
input double             InpTradeCommission  = 0.0;                         // Round-trip commission per lot
input int                InpTradeSlipPoints  = 0;                           // Adverse fill slippage (points)
input double             InpTradeValuePerPriceUnit = 0.0;                   // Per lot and price unit (0 = snapshot symbol spec)
input double             InpInitialBalance    = 10000.0;                     // Initial Balance
input int                InpFixedSpreadPoints = 20;                          // Fixed Spread (Points)
input bool               InpUseBarSpread      = false;                       // Use Bar Spread if Available
input int                InpTimerMs           = 200;                         // Playback Timer Interval (ms)
input bool               InpStepActiveTfPlay  = false;                        // Advance initial display TF on Play (false = base step)
input string             InpSessionName       = "Batch_01";                // SessionName
input ENUM_BACKTEST_SESSION_MODE InpSessionMode = Resume_Session;             // New Session or Resume Session
input int                InpAutoSaveSeconds   = 30;                        // Periodic checkpoint (seconds, 0 = off)

input int                InpBrokerUTCMinutes    = 120;                          // Broker standard offset from UTC (minutes)
input ENUM_LAB_BROKER_DST InpBrokerDSTRule       = LAB_DST_US;                   // Broker summer-time rule
input string             InpTokyoStart         = "09:00";                      // Tokyo local start
input string             InpTokyoEnd           = "18:00";                      // Tokyo local end
input string             InpLondonStart        = "08:00";                      // London local start
input string             InpLondonEnd          = "17:00";                      // London local end
input string             InpNewYorkStart       = "09:00";                      // New York local start
input string             InpNewYorkEnd         = "18:00";                      // New York local end

CHistorySandbox          g_sandbox;
CMarketSchedule          g_market_schedule;
CChartCanvasRenderer     g_renderer;
ENUM_PLAYBACK_MODE       g_play_mode        = PLAYBACK_PAUSED;
ENUM_TIMEFRAMES          g_active_tf        = PERIOD_M5;
ENUM_TIMEFRAMES          g_base_tf          = PERIOD_M1;
ENUM_TIMEFRAMES          g_play_step_tf     = PERIOD_M1;
double                   g_balance          = 10000.0;
string                   g_active_symbol    = "";
uint                     g_last_step_ms     = 0;
bool                     g_show_day_levels = true;
bool                     g_show_week_levels = true;
bool                     g_show_day_separators = true;
bool                     g_show_week_separators = true;
ENUM_LAB_SESSION_MODE    g_session_mode = LAB_SESSION_COMPACT;
ENUM_LAB_KEY_TIME_MODE   g_key_time_mode = LAB_KEY_TIME_WINDOW;

ENUM_DRAW_TOOL           g_active_tool      = TOOL_NONE;
bool                     g_has_pending_p1   = false;
datetime                 g_pending_t1       = 0;
double                   g_pending_p1       = 0.0;
bool                     g_pending_extend   = false;
bool                     g_mouse_down       = false;

CVirtualExecution g_trades;
bool g_show_ema = false;
CLabAnalytics g_analytics;
bool g_show_analytics=false;
int g_analytics_filter=0, g_analytics_market=-1;
ulong g_analytics_bytes=0;
datetime g_analytics_cutoff=0;
bool g_analytics_valid=false;
string g_analytics_key="", g_analytics_status="";
string g_strategy_names[], g_strategy_setups[];
string g_strategy = "", g_setup = "";
int g_tag_menu = 0;
string g_group_names[6] = {"Replay","Timeframe","Trading","Tools","Context","Analytics"};
int g_group_width[6] = {550,276,1000,780,510,412};
int g_group_choice[6];
bool g_group_open[6];
string g_toolbar_names[];
bool g_build_toolbar = false;
long g_catalog_modified = -1, g_catalog_size = -1;
#define LAB_CATALOG_PATH "Backtest\\StrategySetups.txt"
int g_quick_x = 14, g_quick_y = 195;
bool g_quick_small = false, g_quick_drag = false;
int g_quick_grab_x, g_quick_grab_y;
bool g_quick_tags = false;
int g_quick_dropdown = 0;
string g_draft_strategy, g_draft_setup;
ulong g_tag_stats_size = 0;
string g_tag_stats_filter, g_tag_stats_text;
SBacktestSettings g_settings;
int g_session_lock = INVALID_HANDLE;
bool g_session_ready = false;
bool g_resumed = false;
datetime g_session_start = 0;
datetime g_last_saved = 0;
uint g_last_save_attempt = 0;
string g_save_status = "";
int    g_trade_stage = 0;
int    g_selected_trade = 0;
bool   g_blank_press = false;
int    g_blank_press_x = 0, g_blank_press_y = 0;
bool   g_trade_mouse_captured = false;
int    g_trade_press_y = 0;
ENUM_TRADE_LINE g_dragged_trade_line = TRADE_ENTRY_LINE;
double g_trade_drag_price = 0.0;
double g_trade_draft_entry = 0.0;
string g_trade_status = "";

bool g_shift_held = false;
int  g_zoom_drag_x = -1;
int  g_zoom_drag_y = -1;
double g_pan_drag_x = -1.0;
bool g_view_drag_moved = false;
bool g_zoom_area_wait_release = false;
int  g_wheel_events_logged = 0;

bool IsShiftHeld()
  {
   return g_shift_held;
  }

void CreateButton(const string name, const int x, const int y, const int w, const int h, const string text, const bool active = false, const bool enabled = true)
  {
   long cid = ChartID();
   if(ObjectFind(cid, name) < 0)
      ObjectCreate(cid, name, OBJ_BUTTON, 0, 0, 0);

   ObjectSetInteger(cid, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(cid, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(cid, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(cid, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(cid, name, OBJPROP_YSIZE, h);
   ObjectSetString(cid,  name, OBJPROP_TEXT, text);
   ObjectSetInteger(cid, name, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(cid, name, OBJPROP_COLOR, !enabled ? clrGray : (active ? clrBlack : clrWhite));
   ObjectSetInteger(cid, name, OBJPROP_BGCOLOR, !enabled ? C'31,33,38' : (active ? C'255,193,7' : C'38,46,60'));
   ObjectSetInteger(cid, name, OBJPROP_BORDER_COLOR, active ? C'255,215,64' : C'80,95,120');
   ObjectSetInteger(cid, name, OBJPROP_STATE, active);
   ObjectSetInteger(cid, name, OBJPROP_BACK, false);
   ObjectSetInteger(cid, name, OBJPROP_ZORDER, 100);
  }

ENUM_TIMEFRAMES g_display_periods[6] = {PERIOD_M1, PERIOD_M5, PERIOD_M15, PERIOD_M30, PERIOD_H1, PERIOD_H4};

void AddToolbarButton(int &x, int &y, const int width, const string id, const int buttonWidth,
                      const string caption, const bool active = false, const bool enabled = true)
  {
   if(x > 12 && x + buttonWidth + 12 > width)
     {
      x = 12;
      y += 26;
     }
   if(g_build_toolbar)
     {
      int n = ArraySize(g_toolbar_names);
      if(ArrayResize(g_toolbar_names,n+1,64) == n+1)
         g_toolbar_names[n] = "MT4BL_Btn_" + id;
     }
   CreateButton("MT4BL_Btn_" + id, x, y, buttonWidth, 22, caption, active, enabled);
   x += buttonWidth + 4;
  }

int MultiStepCount() { return MathMax(1, MathMin(100, g_settings.multiplier)); }

bool GetHalfCloseTrade(SReplayOrder &trade)
     {
      int index = g_selected_trade > 0 ? g_trades.FindActiveOrder(g_selected_trade) :
                  (g_trades.ActiveCount() == 1 ? 0 : -1);
      return g_trades.GetActiveOrder(index, trade) && !trade.pending;
     }

string CleanTradeTag(string value)
  {
   value = StringTrimLeft(value);
   value = StringTrimRight(value);
   if(StringLen(value) > 64)
      return "";
   for(int i = 0; i < StringLen(value); i++)
     {
      ushort c = StringGetCharacter(value, i);
      if(c < 32 || c > 126 || c == ',' || c == '"' || c == '|' || c == '=')
         return "";
     }
   return value;
  }

void LoadStrategyCatalog()
  {
   ArrayResize(g_strategy_names, 0);
   ArrayResize(g_strategy_setups, 0);
   bool customized = FileIsExist(LAB_CATALOG_PATH);
   string path = customized ? LAB_CATALOG_PATH : "RM_StrategySetups.txt";
   int file = FileOpen(path, FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(file != INVALID_HANDLE)
     {
      while(!FileIsEnding(file))
        {
         string line = FileReadString(file);
         int colon = StringFind(line, ":");
         if(colon < 1)
            continue;
         string strategy = CleanTradeTag(StringSubstr(line, 0, colon));
         if(strategy == "")
            continue;
         int n = ArraySize(g_strategy_names);
         if(ArrayResize(g_strategy_names, n + 1) != n + 1)
            break;
         if(ArrayResize(g_strategy_setups, n + 1) != n + 1)
           {
            ArrayResize(g_strategy_names, n);
            break;
           }
         g_strategy_names[n] = strategy;
         g_strategy_setups[n] = StringSubstr(line, colon + 1);
        }
      FileClose(file);
     }
   if(ArraySize(g_strategy_names) == 0 && !customized)
     {
      string names[] = {"CYCLE_MATURITY", "SPIKE_TRADING", "CHANNEL_TRADING", "RANGE_TRADING"};
      string setups[] = {"REJECTION_CANDLE,MTR_PB,MTR_LINE_BREAK,MTR_BREAKEVEN_RETEST,TR-BREAKOUT",
                         "BREAKOUT_CANDLE,SP2L_FIRST_PB_CANDLE,SP2L_50,BTB",
                         "TREND_LINE_TOUCH,PREVIOUS_LEG_50,REJECTION_CANDLE",
                         "EDGE_LIMIT,REJECTION_CANDLE"};
      ArrayCopy(g_strategy_names, names);
      ArrayCopy(g_strategy_setups, setups);
     }
   if(!customized)
     {
      int seed = FileOpen(LAB_CATALOG_PATH,FILE_WRITE|FILE_TXT|FILE_ANSI);
      if(seed != INVALID_HANDLE)
        {
         for(int i=0;i<ArraySize(g_strategy_names);i++)
            FileWrite(seed,g_strategy_names[i]+": "+g_strategy_setups[i]);
         FileClose(seed);
        }
     }
  }

int ReadSetupOptions(const string strategy, string &options[])
  {
   for(int i = 0; i < ArraySize(g_strategy_names); i++)
      if(g_strategy_names[i] == strategy)
         return StringSplit(g_strategy_setups[i], ',', options);
   return 0;
  }

int ReadTradeTagOptions(string &options[])
  {
   return g_tag_menu == 1 ? ArrayCopy(options, g_strategy_names) : ReadSetupOptions(g_strategy, options);
  }

bool ValidClassification(const string strategy, const string setup)
  {
   if(strategy == "" || setup == "")
      return false;
   string options[];
   int count = ReadSetupOptions(strategy, options);
   for(int i = 0; i < count; i++)
      if(CleanTradeTag(options[i]) == setup)
         return true;
   return false;
  }

void QuickButton(const string id, const int x, const int y, const int w, const int h,
                 const string text, const bool active = false, const bool enabled = true)
  {
   string name = "MT4BL_Btn_Q_" + id;
   CreateButton(name, x, y, w, h, text, active, enabled);
   ObjectSetInteger(ChartID(), name, OBJPROP_ZORDER, 200);
   if(id == "Market" || id == "Pending")
     {
      ObjectSetInteger(ChartID(), name, OBJPROP_FONTSIZE, 12);
      ObjectSetInteger(ChartID(), name, OBJPROP_COLOR, clrBlack);
      ObjectSetInteger(ChartID(), name, OBJPROP_BGCOLOR, active ? clrGold :
                       (id == "Market" ? C'110,214,191' : C'255,189,104'));
     }
  }

void DrawQuickPanel()
  {
   int cw = (int)ChartGetInteger(ChartID(), CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(ChartID(), CHART_HEIGHT_IN_PIXELS);
   const int w = 108;
   int h = g_quick_small ? 22 : 362;
   g_quick_x = MathMax(0, MathMin(g_quick_x, cw - w));
   g_quick_y = MathMax(0, MathMin(g_quick_y, ch - h));
   int x = g_quick_x, y = g_quick_y;
   QuickButton("Title", x, y, w - 24, 22, "Quick");
   QuickButton("Min", x + w - 24, y, 24, 22, g_quick_small ? "+" : "-");
   if(g_quick_small)
      return;
   y += 24;
   QuickButton("Market", x, y, w, 38, "MARKET", g_trade_stage == 1); y += 40;
   QuickButton("Pending", x, y, w, 38, "PENDING", g_trade_stage >= 2); y += 40;
   string summary = g_strategy == "" ? "Strategy / Setup" :
                    StringSubstr(g_strategy, 0, 7) + " / " + (g_setup == "" ? "-" : StringSubstr(g_setup, 0, 7));
   QuickButton("Tags", x, y, w, 23, summary, g_quick_tags); y += 25;
   ObjectSetString(ChartID(), "MT4BL_Btn_Q_Tags", OBJPROP_TOOLTIP, g_strategy + " / " + g_setup);
   QuickButton("Play", x, y, w, 20, "Play", g_play_mode == PLAYBACK_PLAYING); y += 22;
   QuickButton("Pause", x, y, w, 20, "Pause", g_play_mode == PLAYBACK_PAUSED); y += 22;
   QuickButton("Next", x, y, w, 20, "Next Candle"); y += 22;
   QuickButton("Next3", x, y, w, 20, "Next x3"); y += 24;
   SReplayOrder selected;
   bool valid = g_trades.GetActiveOrder(g_trades.FindActiveOrder(g_selected_trade), selected) && !selected.pending;
   QuickButton("Half", x, y, w, 20, "Half Close", false, valid); y += 22;
   QuickButton("BE", x, y, w, 20, "Break Even", false, valid); y += 22;
   QuickButton("Close", x, y, w, 20, "Close", false, valid); y += 24;
   QuickButton("Trend", x, y, 53, 24, "/", g_active_tool == TOOL_TREND);
   QuickButton("Box", x + 55, y, 53, 24, "[ ]", g_active_tool == TOOL_BOX); y += 26;
   QuickButton("HLine", x, y, 53, 24, "--", g_active_tool == TOOL_HLINE);
   QuickButton("RR", x + 55, y, 53, 24, "R/R", g_active_tool == TOOL_RR);
   if(!g_quick_tags)
      return;

   int px = x + w + 4 + 250 <= cw ? x + w + 4 : MathMax(0, x - 254);
   int py = g_quick_y + 104;
   QuickButton("Drop_Strategy", px, py, 250, 22, "Strategy: " + g_draft_strategy, g_quick_dropdown == 1);
   QuickButton("Drop_Setup", px, py + 24, 250, 22, "Setup: " + g_draft_setup, g_quick_dropdown == 2, g_draft_strategy != "");
   QuickButton("Drop_Apply", px, py + 48, 122, 22, "Apply", false, ValidClassification(g_draft_strategy, g_draft_setup));
   QuickButton("Drop_Cancel", px + 128, py + 48, 122, 22, "Cancel");
   if(g_quick_dropdown == 0)
      return;
   string options[];
   int count = g_quick_dropdown == 1 ? ArrayCopy(options, g_strategy_names) : ReadSetupOptions(g_draft_strategy, options);
   int optionY = MathMax(0, MathMin(py + 72, ch - count * 22));
   if(optionY < py + 72)
      optionY = MathMax(0, py - count * 22);
   for(int i = 0; i < count; i++)
     {
      string label = CleanTradeTag(options[i]);
      if(label != "")
         QuickButton("Drop_Item" + IntegerToString(i), px, optionY + i * 22, 250, 21, label);
     }
  }

bool ReloadCatalog(const bool force)
  {
   long modified = FileGetInteger(LAB_CATALOG_PATH, FILE_MODIFY_DATE);
   long size = FileGetInteger(LAB_CATALOG_PATH, FILE_SIZE);
   if(!force && modified == g_catalog_modified && size == g_catalog_size)
      return false;
   LoadStrategyCatalog();
   g_catalog_modified = FileGetInteger(LAB_CATALOG_PATH, FILE_MODIFY_DATE);
   g_catalog_size = FileGetInteger(LAB_CATALOG_PATH, FILE_SIZE);
   g_tag_menu = 0;
   g_quick_dropdown = 0;
   ObjectsDeleteAll(ChartID(),"MT4BL_Btn_Q_Drop_",0,OBJ_BUTTON);
   return true;
  }

string AnalyticsFilterText()
  {
   string tag = g_analytics_filter == 0 ? "All strategies" :
                (g_analytics_filter == 1 ? g_strategy : g_strategy + " / " + g_setup);
   return tag + " | " + (g_analytics_market < 0 ? "All sessions" : g_market_schedule.SessionName(g_analytics_market));
  }

bool RefreshAnalytics()
  {
   string key = AnalyticsFilterText();
   ulong bytes = g_trades.CsvSize();
   datetime cutoff = g_sandbox.GetSimTime();
   if(g_analytics_valid && g_analytics_bytes == bytes && g_analytics_key == key &&
      g_analytics_cutoff == cutoff)
      return true;
   string path = LAB_TRADE_CSV_FOLDER + "\\" + InpSessionName + ".csv";
   g_analytics_valid = g_analytics.Load(path,g_market_schedule,g_settings.tick_value,
                                       g_settings.commission,g_settings.slip_price,cutoff);
   if(!g_analytics_valid)
      return false;
   string strategy = g_analytics_filter == 0 ? "" : g_strategy;
   string setup = g_analytics_filter == 2 ? g_setup : "";
   g_analytics.Calculate(g_settings.initial_balance,strategy,setup,g_analytics_market);
   g_analytics_bytes = bytes;
   g_analytics_key = key;
   g_analytics_cutoff = cutoff;
   return true;
  }

void AnalyticsLabel(const string id, const int x, const int y, const string value)
  {
   string name = "MT4BL_Analytics_" + id;
   if(ObjectFind(0,name) < 0)
      ObjectCreate(0,name,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,9);
   ObjectSetInteger(0,name,OBJPROP_COLOR,clrWhite);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetString(0,name,OBJPROP_FONT,"Consolas");
   ObjectSetString(0,name,OBJPROP_TEXT,value);
  }

void AnalyticsPair(const string id, const int x, const int top, const string value)
  {
   int split = -1;
   int next = StringFind(value,"  |  ");
   while(next >= 0 && next <= 57)
     {
      split = next;
      next = StringFind(value,"  |  ",next+5);
     }
   AnalyticsLabel(id+"A",x,top,split >= 0 ? StringSubstr(value,0,split) : value);
   AnalyticsLabel(id+"B",x,top+15,split >= 0 ? StringSubstr(value,split+5) : "");
  }

void UpdateAnalyticsLabels(const int x, const int top)
  {
   bool ok = RefreshAnalytics();
   AnalyticsPair("Totals",x,top,ok ? g_analytics.Summary() : "Cannot read trade CSV");
   AnalyticsPair("Risk",x,top+30,ok ? g_analytics.RiskSummary() : "");
   AnalyticsLabel("Status",x,top+60,StringSubstr(g_analytics_status,0,62));
  }

void BeginToolbarGroup(int &x, int &y, const int width, const int naturalWidth)
  {
   if(x > 12 && x + MathMin(naturalWidth,width - 24) + 12 > width)
     {
      x = 12;
      y += 26;
     }
  }

void ClearHiddenToolbarButtons()
  {
   for(int i = ObjectsTotal(ChartID(),0,OBJ_BUTTON)-1; i >= 0; i--)
     {
      string name = ObjectName(ChartID(),i,0,OBJ_BUTTON);
      if(StringFind(name,"MT4BL_Btn_") != 0 || StringFind(name,"MT4BL_Btn_Q_") == 0)
         continue;
      bool visible = false;
      for(int j=0; j<ArraySize(g_toolbar_names); j++)
         if(g_toolbar_names[j]==name)
           {
            visible=true;
            break;
           }
      if(!visible)
         ObjectDelete(ChartID(),name);
     }
  }

int fixtureWidth = 1200;
void CreateControlButtons()
  {
   int width = fixtureWidth;
   int budget = MathMax(0,width - 24);
   for(int group=0;group<6;group++)
      if(g_group_choice[group] == 1)
         budget -= g_group_width[group];
   for(int group=0;group<6;group++)
     {
      g_group_open[group] = g_group_choice[group] == 1 ||
                            (g_group_choice[group] == 0 && budget >= g_group_width[group]);
      if(g_group_open[group] && g_group_choice[group] == 0)
         budget -= g_group_width[group];
     }

   int x=12,y=49;
   g_build_toolbar=true;
   ArrayResize(g_toolbar_names,0);
   for(int i=0;i<6;i++)
     {
      string name="Group"+IntegerToString(i);
      AddToolbarButton(x,y,width,name,20+StringLen(g_group_names[i])*8,
                       (g_group_open[i] ? "- " : "+ ") + g_group_names[i],g_group_open[i]);
      ObjectSetString(ChartID(),"MT4BL_Btn_"+name,OBJPROP_TOOLTIP,
                      "Click to open/close. Shift+click restores automatic layout.");
     }
   y+=26;
   x=12;
   bool any=false;
   if(g_group_open[0])
     {
      BeginToolbarGroup(x,y,width,g_group_width[0]);
      AddToolbarButton(x, y, width, "Play", 50, g_play_mode == PLAYBACK_PLAYING ? "Pause" : "Play",
                       g_play_mode == PLAYBACK_PLAYING);
      AddToolbarButton(x, y, width, "Step", 54, "Step TF");
      AddToolbarButton(x, y, width, "StepMulti", 82, "Step TF x" + IntegerToString(MultiStepCount()));
      AddToolbarButton(x, y, width, "StepBase", 62, "Step Base");
      AddToolbarButton(x, y, width, "Start0", 48, "ToStart");
      AddToolbarButton(x, y, width, "Save", 88, "Save Session");
      AddToolbarButton(x, y, width, "Load", 38, "Load");
      AddToolbarButton(x, y, width, "ScrollBack", 28, "<");
      AddToolbarButton(x, y, width, "ScrollFwd", 28, ">");
      AddToolbarButton(x, y, width, "SnapLive", 34, "LIVE");
      any=true;
     }
   if(g_group_open[1])
     {
      BeginToolbarGroup(x,y,width,g_group_width[1]);
      for(int i = 0; i < 6; i++)
        {
         ENUM_TIMEFRAMES tf = g_display_periods[i];
         string label = LabTimeframeName(tf);
         AddToolbarButton(x, y, width, "TF_" + label, 42, label, tf == g_active_tf, g_sandbox.SupportsTimeframe(tf));
        }
      any=true;
     }
   if(g_group_open[2])
     {
      BeginToolbarGroup(x,y,width,g_group_width[2]);
      AddToolbarButton(x, y, width, "TradeMarket", 62, "Market", g_trade_stage == 1);
      AddToolbarButton(x, y, width, "TradePending", 66, "Pending", g_trade_stage == 2 || g_trade_stage == 3);
      AddToolbarButton(x, y, width, "TradeClose", 100, "Close / Cancel", false, g_trades.ActiveCount() > 0);
      SReplayOrder halfTrade;
      bool canHalfClose = GetHalfCloseTrade(halfTrade);
      AddToolbarButton(x, y, width, "TradeHalf", 72, "Half Close", false, canHalfClose);
      x += 12;
      AddToolbarButton(x, y, width, "RiskHalf", 72, "Risk 0.5%", MathAbs(g_settings.risk - 0.5) < 0.000001);
      AddToolbarButton(x, y, width, "RiskOne", 62, "Risk 1%", MathAbs(g_settings.risk - 1.0) < 0.000001);
      x += 8;
      for(int ratio = 1; ratio <= 3; ratio++)
        {
         string value = IntegerToString(ratio);
         AddToolbarButton(x, y, width, "Reward" + value, 34, value + "R",
                          MathAbs(g_settings.rr - ratio) < 0.000001);
        }
      AddToolbarButton(x,y,width,"Strategy",138,"Strategy: " + (g_strategy == "" ? "None" : g_strategy),g_tag_menu == 1);
      AddToolbarButton(x,y,width,"Setup",131,"Setup: " + (g_setup == "" ? "None" : g_setup),g_tag_menu == 2,g_strategy != "");
      AddToolbarButton(x,y,width,"Catalog",106,"Reload catalog");
      any=true;
     }
   if(g_group_open[3])
     {
      BeginToolbarGroup(x,y,width,g_group_width[3]);
      AddToolbarButton(x, y, width, "ZoomIn", 44, "Zoom+");
      AddToolbarButton(x, y, width, "ZoomOut", 48, "Zoom-");
      AddToolbarButton(x, y, width, "ZoomArea", 76, "Zoom Area", g_active_tool == TOOL_ZOOM_AREA);
      AddToolbarButton(x, y, width, "ZoomBack", 76, "Zoom Back", false, g_renderer.CanZoomBack());
      AddToolbarButton(x, y, width, "AutoScale", 78, "Auto Scale");
      AddToolbarButton(x, y, width, "PriceUp", 30, "Y+");
      AddToolbarButton(x, y, width, "PriceDn", 30, "Y-");
      x += 12;
      AddToolbarButton(x, y, width, "Box", 38, "Box", g_active_tool == TOOL_BOX);
      AddToolbarButton(x, y, width, "Trend", 44, "Trend", g_active_tool == TOOL_TREND);
      AddToolbarButton(x, y, width, "HLine", 44, "HLine", g_active_tool == TOOL_HLINE);
      AddToolbarButton(x, y, width, "ExtRay", 34, "Ray");
      AddToolbarButton(x, y, width, "DelShape", 34, "Del");
      AddToolbarButton(x, y, width, "UndoShape", 40, "Undo");
      AddToolbarButton(x, y, width, "EMA", 78, "EMA " + IntegerToString(MathMax(1, InpEMAPeriod)), g_show_ema);
      any=true;
     }
   if(g_group_open[4])
     {
      BeginToolbarGroup(x,y,width,g_group_width[4]);
      AddToolbarButton(x, y, width, "Context", 58, "Context", g_renderer.IsContextFitEnabled());
      AddToolbarButton(x, y, width, "DayLevels", 66, "Prev Day", g_show_day_levels);
      AddToolbarButton(x, y, width, "WeekLevels", 72, "Prev Week", g_show_week_levels);
      AddToolbarButton(x, y, width, "DaySeparators", 48, "Days", g_show_day_separators);
      AddToolbarButton(x, y, width, "WeekSeparators", 52, "Weeks", g_show_week_separators);
      string sessionCaption = "Sessions";
      if(g_session_mode == LAB_SESSION_COMPACT)
         sessionCaption = "Sess Compact";
      else if(g_session_mode == LAB_SESSION_EXPANDED)
         sessionCaption = "Sess Expanded";
      AddToolbarButton(x, y, width, "Sessions", 96, sessionCaption, g_session_mode != LAB_SESSION_OFF);
      string keyCaption = "Key Time";
      if(g_key_time_mode == LAB_KEY_TIME_FULL)
         keyCaption = "Key Full";
      else if(g_key_time_mode == LAB_KEY_TIME_COMPACT)
         keyCaption = "Key Compact";
      else if(g_key_time_mode == LAB_KEY_TIME_WINDOW)
         keyCaption = "Key Window";
      AddToolbarButton(x, y, width, "KeyTime", 85, keyCaption, g_key_time_mode != LAB_KEY_TIME_OFF);
      any=true;
     }
   if(g_group_open[5])
     {
      BeginToolbarGroup(x,y,width,g_group_width[5]);
      AddToolbarButton(x,y,width,"Analytics",72,"Stats",g_show_analytics);
      if(g_strategy == "" || (g_analytics_filter == 2 && g_setup == ""))
         g_analytics_filter = 0;
      string filter = g_analytics_filter == 0 ? "All trades" : (g_analytics_filter == 1 ? "Selected strategy" : "Selected setup");
      AddToolbarButton(x,y,width,"AnalyticsFilter",126,filter);
      AddToolbarButton(x,y,width,"AnalyticsMarket",94,g_analytics_market<0 ? "All sessions" : g_market_schedule.SessionName(g_analytics_market));
      AddToolbarButton(x,y,width,"AnalyticsExport",104,"Export report");
      any=true;
     }
   if(g_group_open[2] && g_tag_menu != 0)
     {
      string options[];
      int count = ReadTradeTagOptions(options);
      x = 12;
      y += 25;
      AddToolbarButton(x,y,width,"TagChoice_None",54,"None");
      for(int i = 0; i < count; i++)
        {
         string option = CleanTradeTag(options[i]);
         if(option == "")
            continue;
         int w = MathMin(250,18+StringLen(option)*7);
         if(x+w+12 > width)
           {
            x=12;
            y+=26;
           }
         AddToolbarButton(x,y,width,"TagChoice_"+IntegerToString(i),w,option,
                          option==(g_tag_menu==1 ? g_strategy : g_setup));
        }
      any=true;
     }
   if(g_group_open[5] && g_show_analytics)
     {
      UpdateAnalyticsLabels(12,y+25);
      y+=64;
     }
   else
      ObjectsDeleteAll(ChartID(),"MT4BL_Analytics_",0,OBJ_LABEL);
   g_build_toolbar=false;
   ClearHiddenToolbarButtons();
   g_renderer.SetPlotTop(y+(any ? 32 : 6));
   DrawQuickPanel();
  }

void DeleteControlButtons()
  {
   ObjectsDeleteAll(ChartID(), "MT4BL_Btn_", 0, OBJ_BUTTON);
   ObjectsDeleteAll(ChartID(), "MT4BL_Analytics_", 0, OBJ_LABEL);
   ObjectsDeleteAll(ChartID(), "MT4BL_Catalog_", 0, OBJ_EDIT);
  }

void SetDisplayTimeframe(const ENUM_TIMEFRAMES tf)
  {
   if(tf != g_active_tf && g_sandbox.SupportsTimeframe(tf))
     {
      if(g_play_mode == PLAYBACK_PLAYING)
         g_renderer.FollowPlayback(true);
      else
         g_renderer.PreserveHistoryOnTimeframeChange(g_sandbox, tf);
      g_active_tf = tf;
     }
  }

string ClassificationStats()
  {
   if(!ValidClassification(g_strategy, g_setup))
      return "";
   string filter = "strategy=" + g_strategy + "|setup=" + g_setup;
   ulong bytes = g_trades.CsvSize();
   if(g_tag_stats_size == bytes && g_tag_stats_filter == filter)
      return g_tag_stats_text;
   string path = LAB_TRADE_CSV_FOLDER + "\\" + InpSessionName + ".csv";
   int file = FileOpen(path, FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(file == INVALID_HANDLE)
      return "";
   int tagged[], closed = 0;
   double net = 0;
   while(!FileIsEnding(file))
     {
      string fields[];
      if(StringSplit(FileReadString(file), ',', fields) != 13)
         continue;
      int id = (int)StringToInteger(fields[0]);
      string event = fields[2];
      if((event == "OPEN" || event == "PENDING") && fields[12] == filter)
        {
         int n = ArraySize(tagged);
         if(ArrayResize(tagged, n + 1, 64) == n + 1)
            tagged[n] = id;
        }
      if(event != "CLOSE" && event != "PARTIAL_CLOSE")
         continue;
      for(int i = ArraySize(tagged) - 1; i >= 0; i--)
         if(tagged[i] == id)
           {
            net += StringToDouble(fields[10]);
            if(event == "CLOSE")
               closed++;
            break;
           }
     }
   FileClose(file);
   g_tag_stats_size = bytes;
   g_tag_stats_filter = filter;
   g_tag_stats_text = StringFormat(" | Setup closed=%d net=%.2f", closed, net);
   return g_tag_stats_text;
  }

string BuildHudText()
  {
   string sessionLabel = StringFormat(" | %s %s | %s %s", InpSessionName, g_resumed ? "Resumed" : "New",
                                      g_save_status, g_last_saved > 0 ? TimeToString(g_last_saved, TIME_DATE | TIME_SECONDS) : "");
   string modeStr = (g_play_mode == PLAYBACK_PLAYING) ? "PLAY" : "PAUSED";
   return sessionLabel + StringFormat(" | [%s] %s | %s | Base %s | View %s | simTime=%s | Closed=%d | Bars=%d | Bal=%.2f",
                       LAB_VERSION,
                       modeStr,
                       g_active_symbol,
                       LabTimeframeName(g_base_tf),
                       LabTimeframeName(g_active_tf),
                       TimeToString(g_sandbox.GetSimTime(), TIME_DATE | TIME_MINUTES | TIME_SECONDS),
                       g_sandbox.GetCursorIndex() + 1,
                       g_sandbox.GetBarCount(g_active_tf),
                       g_balance) +
          StringFormat(" | Eq=%.2f | Active=%d | Closed Trades=%d | %s",
                       g_trades.Equity(g_sandbox.GetCurrentBid(), g_sandbox.GetCurrentAsk()),
                       g_trades.ActiveCount(), g_trades.ClosedCount(), g_trade_status) + ClassificationStats();
  }

void RedrawScene()
  {
   SReplayOrder trade;
   double hoverPrice;
   if(g_trade_stage > 0 && g_renderer.GetHoverPrice(hoverPrice))
     {
      if(g_trade_stage == 2)
         g_renderer.SetTradeOverlay(hoverPrice, 0.0, 0.0, "Entry", "Click Entry");
      else
        {
         string error = g_trades.Preview(g_trade_stage == 3, g_trade_draft_entry, hoverPrice,
                                         g_sandbox.GetCurrentBid(), g_sandbox.GetCurrentAsk(),
                                         g_settings.risk, g_settings.rr,
                                         g_sandbox.GetPriceDigits(), trade);
         if(error == "")
           {
            string side = trade.buy ? "Buy" : "Sell";
            string kind = trade.kind == REPLAY_MARKET ? "Market" : (trade.kind == REPLAY_LIMIT ? "Limit" : "Stop");
            string label = side + " " + kind;
            g_renderer.SetTradeOverlay(trade.entry, trade.sl, trade.tp, "Entry",
                                       StringFormat("Click SL | %s | %.4g lots | Entry %s | SL %s | TP %s", label, trade.lots,
                                                    DoubleToString(trade.entry, g_sandbox.GetPriceDigits()),
                                                    DoubleToString(trade.sl, g_sandbox.GetPriceDigits()),
                                                    DoubleToString(trade.tp, g_sandbox.GetPriceDigits())));
           }
         else
            g_renderer.SetTradeOverlay(g_trade_stage == 3 ? g_trade_draft_entry : 0.0, 0.0, 0.0,
                                       g_trade_stage == 3 ? "Entry" : "", "Click SL | " + error);
        }
     }
   else if(g_trade_stage == 3)
      g_renderer.SetTradeOverlay(g_trade_draft_entry, 0.0, 0.0, "Entry");
   else
      g_renderer.SetTradeOverlay(0.0, 0.0, 0.0, "");

   uint canvasGeneration = g_renderer.GetCanvasGeneration();
   g_renderer.Render(g_sandbox, g_trades, g_sandbox.GetPriceDigits(), g_show_ema ? MathMax(1, InpEMAPeriod) : 0, g_selected_trade,
                     g_dragged_trade_line, g_trade_drag_price, g_active_tf, BuildHudText(), g_show_day_levels, g_show_week_levels,
                     g_show_day_separators, g_show_week_separators,
                     g_market_schedule, g_session_mode, g_key_time_mode,
                     g_active_tool, g_has_pending_p1, g_pending_t1, g_pending_p1,
                     IsShiftHeld() || g_pending_extend);
   if(g_renderer.GetCanvasGeneration() != canvasGeneration)
     {
      // Restore stacking order after the fallback creates a new bitmap label.
      DeleteControlButtons();
      CreateControlButtons();
      ChartRedraw(ChartID());
     }
  }

bool StepAndExecute(const ENUM_TIMEFRAMES tf)
  {
   ulong csvBefore = g_trades.CsvSize();
   int previous = g_sandbox.GetCursorIndex();
   if(!g_sandbox.StepTimeframeBar(tf))
      return false;
   for(int i = previous + 1; i <= g_sandbox.GetCursorIndex() && g_trades.ActiveCount() > 0; i++)
     {
      SSimBar bar;
      double spread;
      datetime closeTime;
      if(g_sandbox.GetClosedBaseBar(i, bar, spread, closeTime))
         g_trades.ProcessBar(bar, spread, closeTime);
     }
   g_balance = g_trades.Balance();
   if(g_trades.CsvSize() != csvBefore)
      TriggerSaveSession();
   return true;
  }

bool AdvanceOneStep()
  {
   return StepAndExecute(g_play_step_tf);
  }

void TogglePlayback()
  {
   if(g_play_mode == PLAYBACK_PLAYING)
     {
      g_play_mode = PLAYBACK_PAUSED;
      g_renderer.ForceRedraw();
      return;
     }

   g_renderer.FollowPlayback(true);
   g_play_mode = AdvanceOneStep() ? PLAYBACK_PLAYING : PLAYBACK_PAUSED;
   g_last_step_ms = GetTickCount();
  }

void StepReplayBars(const ENUM_TIMEFRAMES tf, const int steps)
  {
   g_play_mode = PLAYBACK_PAUSED;
   g_renderer.FollowPlayback(false);
   for(int i = 0; i < steps; i++)
      if(!StepAndExecute(tf))
         break;
  }
void TriggerSaveSession()
  {
   if(!g_session_ready)
      return;
   g_last_save_attempt = GetTickCount();
   g_settings.cursor = g_sandbox.GetCursorIndex();
   g_settings.equity = g_trades.Equity(g_sandbox.GetCurrentBid(), g_sandbox.GetCurrentAsk());
   g_market_schedule.ExportSettings(g_settings.market_schedule);
   g_settings.show_day = g_show_day_levels;
   g_settings.show_week = g_show_week_levels;
   g_settings.show_days = g_show_day_separators;
   g_settings.show_weeks = g_show_week_separators;
   g_settings.session_mode = (int)g_session_mode;
   g_settings.key_mode = (int)g_key_time_mode;
   bool ok = CSessionSerializer::SaveCheckpoint(InpSessionName, g_active_symbol, g_session_start,
                                                g_sandbox.GetSimTime(), g_base_tf, g_active_tf,
                                                g_balance, g_sandbox.GetFixedSpreadPoints(), g_settings,
                                                g_renderer, g_trades);
   if(ok)
      g_last_saved = TimeLocal();
   else
      Print("[MT4BL] Session save failed: ", InpSessionName, " error=", GetLastError());
   g_save_status = ok ? "Saved" : "Save failed";
   g_renderer.ForceRedraw();
  }

bool RestoreNamedSession()
  {
   string symbol;
   datetime start, time;
   ENUM_TIMEFRAMES baseTf, view;
   double balance;
   int spread;
   SBacktestSettings settings;
   int file = CSessionSerializer::OpenCheckpoint(InpSessionName, symbol, start, time,
                                                 baseTf, view, balance, spread, settings);
   if(file == INVALID_HANDLE)
      return false;
   SReplayChartState chartState;
   SSimShape shapes[];
   datetime previousTime = g_sandbox.GetSimTime();
   bool valid = symbol == g_active_symbol && baseTf == g_base_tf && start == g_session_start &&
                g_sandbox.SupportsTimeframe(view) && g_renderer.ReadCheckpoint(file, chartState, shapes) &&
                g_sandbox.SetSimTime(time);
   bool ok = valid && g_trades.RestoreCheckpoint(file, balance);
   FileClose(file);
   if(!ok)
     {
      if(valid)
         g_sandbox.SetSimTime(previousTime);
      return false;
     }

   g_selected_trade = 0;
   g_trade_mouse_captured = false;
   g_dragged_trade_line = TRADE_ENTRY_LINE;
   g_settings = settings;
   g_analytics_valid = false;
   g_strategy = g_trades.Strategy();
   g_setup = g_trades.Setup();
   g_market_schedule.ApplySettings(settings.market_schedule);
   g_play_step_tf = settings.play_by_tf ? view : baseTf;
   g_sandbox.SetFixedSpread(spread);
   g_balance = balance;
   g_active_tf = view;
   g_play_mode = PLAYBACK_PAUSED;
   g_trade_stage = 0;
   g_trade_status = "";
   g_show_day_levels = settings.show_day;
   g_show_week_levels = settings.show_week;
   g_show_day_separators = settings.show_days;
   g_show_week_separators = settings.show_weeks;
   g_session_mode = (ENUM_LAB_SESSION_MODE)settings.session_mode;
   g_key_time_mode = (ENUM_LAB_KEY_TIME_MODE)settings.key_mode;
   g_renderer.ApplyCheckpoint(chartState, shapes);
   g_resumed = true;
   string path = CSessionSerializer::CheckpointPath(InpSessionName);
   g_last_saved = (datetime)FileGetInteger(path, FILE_MODIFY_DATE);
   g_save_status = "Saved";
   return true;
  }

void TriggerLoadSession()
  {
   if(!RestoreNamedSession())
      Alert("Cannot resume ", InpSessionName, ". Check saved history and matching trade CSV.");
   CreateControlButtons();
  }

void RunPlaybackTick()
  {
   if(g_play_mode != PLAYBACK_PLAYING || g_renderer.IsZoomAreaDragging())
      return;

   uint nowMs = GetTickCount();
   uint interval = (uint)MathMax(50, g_settings.timer_ms);
   if(g_last_step_ms != 0 && (nowMs - g_last_step_ms) < interval)
      return;

   g_last_step_ms = nowMs;
   if(!AdvanceOneStep())
     {
      g_play_mode = PLAYBACK_PAUSED;
      Print("[MT4BacktestLab] Playback reached end of loaded history at ",
            TimeToString(g_sandbox.GetSimTime(), TIME_DATE | TIME_MINUTES));
     }
   CreateControlButtons();
   g_renderer.ForceRedraw();
   RedrawScene();
  }

void CancelZoomAreaTool()
  {
   g_zoom_area_wait_release = g_renderer.IsZoomAreaDragging();
   g_view_drag_moved = g_zoom_area_wait_release;
   g_renderer.CancelZoomArea();
   g_active_tool = TOOL_NONE;
  }

void ToggleDrawTool(const ENUM_DRAW_TOOL tool)
  {
   g_trade_stage = 0;
   g_trade_status = "";
   if(g_active_tool == TOOL_ZOOM_AREA)
      g_renderer.CancelZoomArea();
   g_active_tool    = (g_active_tool == tool) ? TOOL_NONE : tool;
   g_has_pending_p1 = false;
   g_pending_extend = false;
   CreateControlButtons();
   g_renderer.ForceRedraw();
  }

int OnInit()
  {
   Print("[MT4BL] OnInit begin ",LAB_VERSION);
   if(InpBrokerUTCMinutes < -720 || InpBrokerUTCMinutes > 840)
     {
      Print("[MT4BL] Broker offset must be between -720 and +840 minutes.");
      return INIT_PARAMETERS_INCORRECT;
     }
   g_market_schedule.Configure(InpBrokerUTCMinutes, InpBrokerDSTRule, InpTokyoStart, InpTokyoEnd,
                               InpLondonStart, InpLondonEnd, InpNewYorkStart, InpNewYorkEnd);
   g_active_symbol = (InpSymbol == "") ? _Symbol : InpSymbol;
   g_active_tf     = (ENUM_TIMEFRAMES)InpInitialTF;
   g_base_tf       = (ENUM_TIMEFRAMES)InpBaseDataTF;
   g_balance       = InpInitialBalance;
   g_last_step_ms  = 0;
   g_active_tool   = TOOL_NONE;
   g_has_pending_p1 = false;
   g_pending_extend = false;
   g_mouse_down     = false;
   g_zoom_area_wait_release = false;

   ChartSetInteger(ChartID(), CHART_EVENT_MOUSE_MOVE, true);
   ResetLastError();
   bool wheelEnabled = ChartSetInteger(ChartID(), CHART_EVENT_MOUSE_WHEEL, true);
   int wheelError = GetLastError();
   Print("[MT4BL] Wheel setup | build=", TerminalInfoInteger(TERMINAL_BUILD),
         " | set=", wheelEnabled, " | error=", wheelError);

   datetime startT = InpStartTime;
   datetime endT = InpEndTime > 0 ? InpEndTime : TimeCurrent();
   int spreadPts = InpFixedSpreadPoints;
   datetime resumeTime = 0;
   g_session_ready = false;
   g_selected_trade = 0;
   g_trade_mouse_captured = false;
   g_dragged_trade_line = TRADE_ENTRY_LINE;
   g_resumed = false;
   g_last_saved = 0;
   if(!CSessionSerializer::ValidName(InpSessionName))
     {
      Alert("Invalid session name. Use letters, digits, spaces, hyphens or underscores.");
      return INIT_PARAMETERS_INCORRECT;
     }
   FolderCreate(LAB_TRADE_CSV_FOLDER);
   string checkpoint = CSessionSerializer::CheckpointPath(InpSessionName);
   g_session_lock = FileOpen(checkpoint + ".lock", FILE_READ | FILE_WRITE | FILE_BIN);
   if(g_session_lock == INVALID_HANDLE)
     {
      Alert("Session is open in another chart or cannot be locked: ", InpSessionName);
      return INIT_FAILED;
     }
   g_trades.SetSessionName(InpSessionName);
   g_strategy = "";
   g_setup = "";
   g_tag_menu = 0;
   g_trades.SetClassification("", "");
   ReloadCatalog(true);
   if(GlobalVariableCheck("MT4BL.Quick.X"))
      g_quick_x = (int)GlobalVariableGet("MT4BL.Quick.X");
   if(GlobalVariableCheck("MT4BL.Quick.Y"))
      g_quick_y = (int)GlobalVariableGet("MT4BL.Quick.Y");
   bool namedResume = InpSessionMode == Resume_Session && FileIsExist(checkpoint);
   if(InpSessionMode == New_Session && (FileIsExist(checkpoint) || g_trades.HasCsv()))
     {
      Alert("Session already exists. Select Resume Session or enter a different name.");
      return INIT_PARAMETERS_INCORRECT;
     }

   g_settings.end_time = InpEndTime;
   g_settings.initial_balance = InpInitialBalance;
   g_settings.risk = InpTradeRiskPercent;
   g_settings.rr = InpTradeRewardRisk;
   g_settings.commission = InpTradeCommission;
   g_settings.max_bars = InpMaxBaseBarsWindow;
   g_settings.context_days = InpInitialContextDays;
   g_settings.context_bars = InpInitialContextBars;
   g_settings.multiplier = InpStepTfMultiplier;
   g_settings.timer_ms = InpTimerMs;
   g_settings.bar_spread = InpUseBarSpread;
   g_settings.play_by_tf = InpStepActiveTfPlay;

   if(InpSessionMode == Resume_Session)
     {
      string savedSym;
      ENUM_TIMEFRAMES savedTf = g_active_tf, savedBase = g_base_tf;
      bool loaded = false;
      if(namedResume)
        {
         int file = CSessionSerializer::OpenCheckpoint(InpSessionName, savedSym, startT, resumeTime,
                                                       savedBase, savedTf, g_balance, spreadPts, g_settings);
         if(file != INVALID_HANDLE)
           {
            FileClose(file);
            loaded = true;
            endT = g_settings.end_time > 0 ? g_settings.end_time : TimeCurrent();
           }
        }
      else if(!g_trades.HasCsv())
         loaded = CSessionSerializer::LoadSession(InpSessionName, savedSym, resumeTime,
                                                  savedTf, g_balance, spreadPts, savedBase);

      if(!loaded)
        {
         Alert("Could not read saved session: ", InpSessionName);
         return INIT_FAILED;
        }
      g_resumed = true;
      if(savedSym != "")
         g_active_symbol = savedSym;
      g_base_tf = savedBase;
      g_active_tf = savedTf;
     }

   string coverage;
   string suggestion;
   datetime oldest, suggestedStart;
   if(!CDataQualityChecker::InspectCoverage(g_active_symbol, g_base_tf, g_settings.max_bars,
                                            g_settings.context_days, g_settings.context_bars, coverage, suggestion, oldest, suggestedStart))
     {
      Alert("MT4 Backtest Lab: available dates could not be checked for ", g_active_symbol,
            " ", LabTimeframeName(g_base_tf), ".\nOpen that timeframe, let MT4 load its history, then retry.");
      return INIT_FAILED;
     }

   Print("[MT4BL] ", coverage, " | ", suggestion);
   if(startT > 0 && startT < oldest)
     {
      string requested = TimeToString(startT, TIME_DATE | TIME_MINUTES);
      string reason = "Requested start " + requested + " is older than the available history.";
      Print("[MT4BL] ", reason);
      Alert("MT4 Backtest Lab: ", reason, "\n", coverage, "\n", suggestion);
      return INIT_FAILED;
     }
   if(startT == 0)
     {
      // Use the wider history window when opening an existing saved session.
      startT = resumeTime > 0 ? suggestedStart : (datetime)MathMax(LabPreviousMonthDate(TimeCurrent()), suggestedStart);
      Print("[MT4BL] Automatic start: ", TimeToString(startT, TIME_DATE | TIME_MINUTES));
     }

   if(!g_sandbox.Initialize(g_active_symbol, g_base_tf, startT, endT, g_settings.max_bars,
                            spreadPts, g_settings.bar_spread, g_settings.context_days, g_settings.context_bars, oldest))
     {
      Alert("MT4 Backtest Lab: no usable closed ", LabTimeframeName(g_base_tf),
            " bars in the requested range for ", g_active_symbol, ".\n", coverage, "\n", suggestion);
      return INIT_FAILED;
     }

   if(resumeTime > 0 && !g_sandbox.SetSimTime(resumeTime))
     {
      Alert("MT4 Backtest Lab: saved time is outside the loaded session range.");
      return INIT_FAILED;
     }

   if(!g_sandbox.SupportsTimeframe(g_active_tf))
      g_active_tf = g_base_tf;
   g_session_start = startT;
   g_play_step_tf = g_settings.play_by_tf ? g_active_tf : g_base_tf;
   double point = MarketInfo(g_active_symbol, MODE_POINT);
   double tickSize = MarketInfo(g_active_symbol, MODE_TICKSIZE);
   double value = InpTradeValuePerPriceUnit;
   if(value == 0.0 && tickSize > 0.0)
      value = MarketInfo(g_active_symbol, MODE_TICKVALUE) / tickSize;
   if(!namedResume)
     {
      g_settings.tick_value = value;
      g_settings.lot_step = MarketInfo(g_active_symbol, MODE_LOTSTEP);
      g_settings.lot_min = MarketInfo(g_active_symbol, MODE_MINLOT);
      g_settings.lot_max = MarketInfo(g_active_symbol, MODE_MAXLOT);
      g_settings.slip_price = InpTradeSlipPoints * point;
     }
   g_trades.Configure(g_settings.tick_value, g_settings.lot_step, g_settings.lot_min, g_settings.lot_max,
                      g_settings.commission, g_settings.slip_price);
   g_trades.Reset(g_balance);
   g_trade_stage = 0;
   g_trade_status = "";
   g_renderer.SetRightShiftBars(InpRightShiftBars);
   g_renderer.SetContextFit(g_settings.context_days > 0 && g_settings.context_bars > 0);
   if(namedResume && !RestoreNamedSession())
     {
      Alert("Cannot restore checkpoint. Verify that the session CSV matches the saved state.");
      return INIT_FAILED;
     }
   string dataSummary = g_sandbox.DescribeData();
   Print("[MT4BL] ", dataSummary);
   g_renderer.SetStartupDataSummary(dataSummary, g_sandbox.GetSimTime(), suggestion);

   if(!g_renderer.AttachCleanCanvas())
     {
      Alert("MT4 Backtest Lab: Failed to attach CleanCanvas.");
      return INIT_FAILED;
     }

   CreateControlButtons();
   bool timerOk = EventSetMillisecondTimer(MathMax(50, g_settings.timer_ms));
   Print("[MT4BacktestLab] Initialized ", LAB_VERSION,
         " | TimerOk=", (timerOk ? "true" : "false"),
         " | StartSimTime=", TimeToString(g_sandbox.GetSimTime(), TIME_DATE | TIME_MINUTES),
         " | Cursor=", g_sandbox.GetCursorIndex() + 1);

   g_renderer.ForceRedraw();
   RedrawScene();
   g_session_ready = true;
   TriggerSaveSession();
   RedrawScene();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   if(g_session_ready)
      TriggerSaveSession();
   g_session_ready = false;
   g_trades.EndRun();
   if(g_session_lock != INVALID_HANDLE)
     {
      FileClose(g_session_lock);
      g_session_lock = INVALID_HANDLE;
     }
   Print("[MT4BL] OnDeinit reason=",reason);
   EventKillTimer();
   DeleteControlButtons();
   g_renderer.DetachCleanCanvas();
  }

void OnTick()
  {
   RunPlaybackTick();
  }

void OnTimer()
  {
   if(ReloadCatalog(false))
     {
      CreateControlButtons();
      g_renderer.ForceRedraw();
     }
   RunPlaybackTick();
   uint interval = (uint)MathMax(0, MathMin(86400, InpAutoSaveSeconds)) * 1000;
   if(interval > 0 && GetTickCount() - g_last_save_attempt >= interval && !g_renderer.IsDraggingEdit())
      TriggerSaveSession();
   RedrawScene();
  }

bool HandleTradeLineMouse(const int x, const int y, const bool leftDown)
  {
   if(g_trade_mouse_captured)
     {
      bool inPlot = g_renderer.IsInPlotArea(x, y);
      datetime time;
      double price;
      bool moved = MathAbs(y - g_trade_press_y) >= 3;
      if(inPlot && moved && g_dragged_trade_line != TRADE_ENTRY_LINE)
        {
         g_renderer.ScreenToTimePrice(x, y, time, price);
         g_trade_drag_price = NormalizeDouble(price, g_sandbox.GetPriceDigits());
         if(!leftDown)
           {
            bool target = g_dragged_trade_line == TRADE_TP_LINE;
            bool changed = g_trades.ModifyOrder(g_selected_trade, target, g_trade_drag_price,
                                                g_sandbox.GetCurrentBid(), g_sandbox.GetCurrentAsk(),
                                                g_sandbox.GetSimTime());
            g_trade_status = changed ? (target ? "TP updated" : "SL updated") : "Price rejected for selected SL/TP";
            if(changed)
               TriggerSaveSession();
           }
        }
      if(!leftDown)
        {
         g_trade_mouse_captured = false;
         g_dragged_trade_line = TRADE_ENTRY_LINE;
         g_view_drag_moved = moved && inPlot;
        }
      g_renderer.ForceRedraw();
      RedrawScene();
      return true;
     }

   if(!leftDown || g_mouse_down || g_active_tool != TOOL_NONE || g_trade_stage > 0 ||
      !g_renderer.IsInPlotArea(x, y))
      return false;

   int id = g_selected_trade;
   ENUM_TRADE_LINE line = TRADE_ENTRY_LINE;
   bool onLabel = g_renderer.HitTradeLabel(x, y, id, line);
   SReplayOrder order;
   if(!g_trades.GetActiveOrder(g_trades.FindActiveOrder(id), order))
      return false;
   if(!onLabel)
     {
      if(order.pending)
         return false;
      line = g_renderer.HitProtectionLine(y, order.sl, order.tp);
      if(line == TRADE_ENTRY_LINE)
         return false;
     }

   g_renderer.CancelEditMode();
   g_selected_trade = id;
   g_blank_press = false;
   g_trade_mouse_captured = true;
   g_trade_press_y = y;
   g_dragged_trade_line = order.pending ? TRADE_ENTRY_LINE : line;
   g_trade_drag_price = line == TRADE_TP_LINE ? order.tp : order.sl;
   if(g_dragged_trade_line != TRADE_ENTRY_LINE)
      g_play_mode = PLAYBACK_PAUSED;
   g_trade_status = "trade" + IntegerToString(id) + (order.pending ? " selected" : " selected | Drag SL or TP");
   CreateControlButtons();
   g_renderer.ForceRedraw();
   RedrawScene();
   return true;
  }

void DeselectTrade()
  {
   g_selected_trade = 0;
   g_trade_status = "";
   CreateControlButtons();
   g_renderer.ForceRedraw();
  }

bool InsideQuickPanel(const int x, const int y)
  {
   if(x >= g_quick_x && x < g_quick_x + 108 && y >= g_quick_y && y < g_quick_y + (g_quick_small ? 22 : 362))
      return true;
   if(!g_quick_tags)
      return false;
   for(int i = ObjectsTotal(ChartID(), 0, OBJ_BUTTON) - 1; i >= 0; i--)
     {
      string name = ObjectName(ChartID(), i, 0, OBJ_BUTTON);
      if(StringFind(name, "MT4BL_Btn_Q_Drop_") != 0)
         continue;
      int left = (int)ObjectGetInteger(ChartID(), name, OBJPROP_XDISTANCE);
      int top = (int)ObjectGetInteger(ChartID(), name, OBJPROP_YDISTANCE);
      int width = (int)ObjectGetInteger(ChartID(), name, OBJPROP_XSIZE);
      int height = (int)ObjectGetInteger(ChartID(), name, OBJPROP_YSIZE);
      if(x >= left && x < left + width && y >= top && y < top + height)
         return true;
     }
   return false;
  }

void QuickAction(const string action)
  {
   if(action == "Min")
     {
      g_quick_small = !g_quick_small;
      g_quick_tags = false;
      g_quick_dropdown = 0;
      ObjectsDeleteAll(ChartID(), "MT4BL_Btn_Q_", 0, OBJ_BUTTON);
     }
   else if(action == "Tags")
     {
      g_quick_tags = !g_quick_tags;
      g_quick_dropdown = 0;
      g_draft_strategy = g_strategy;
      g_draft_setup = g_setup;
     }
   else if(action == "Drop_Strategy")
      g_quick_dropdown = g_quick_dropdown == 1 ? 0 : 1;
   else if(action == "Drop_Setup" && g_draft_strategy != "")
      g_quick_dropdown = g_quick_dropdown == 2 ? 0 : 2;
   else if(StringFind(action, "Drop_Item") == 0 && g_quick_dropdown > 0)
     {
      string options[];
      int count = g_quick_dropdown == 1 ? ArrayCopy(options, g_strategy_names) : ReadSetupOptions(g_draft_strategy, options);
      int i = (int)StringToInteger(StringSubstr(action, 9));
      if(i >= 0 && i < count)
        {
         if(g_quick_dropdown == 1 && g_draft_strategy != CleanTradeTag(options[i]))
           {
            g_draft_strategy = CleanTradeTag(options[i]);
            g_draft_setup = "";
           }
         else if(g_quick_dropdown == 2)
            g_draft_setup = CleanTradeTag(options[i]);
        }
      g_quick_dropdown = 0;
     }
   else if(action == "Drop_Apply" && ValidClassification(g_draft_strategy, g_draft_setup))
     {
      g_strategy = g_draft_strategy;
      g_setup = g_draft_setup;
      g_trades.SetClassification(g_strategy, g_setup);
      g_quick_tags = false;
      TriggerSaveSession();
     }
   else if(action == "Drop_Cancel")
      g_quick_tags = false;
   else if(action == "Play" && g_play_mode == PLAYBACK_PAUSED)
      TogglePlayback();
   else if(action == "Pause" && g_play_mode == PLAYBACK_PLAYING)
      TogglePlayback();
   else if(action == "Next" || action == "Next3")
      StepReplayBars(g_active_tf, action == "Next3" ? 3 : 1);
   else if(action == "RR")
      ToggleDrawTool(TOOL_RR);
   else if(action == "Half" || action == "Close" || action == "BE")
     {
      SReplayOrder selected;
      if(g_trades.GetActiveOrder(g_trades.FindActiveOrder(g_selected_trade), selected) && !selected.pending)
        {
         double bid = g_sandbox.GetCurrentBid(), ask = g_sandbox.GetCurrentAsk();
         datetime time = g_sandbox.GetSimTime();
         bool ok = true;
         if(action == "Half")
            ok = g_trades.HalfCloseOrder(selected.id, time, bid, ask);
         else if(action == "BE")
            ok = (selected.buy ? selected.sl < selected.entry : selected.sl > selected.entry) &&
                 g_trades.ModifyOrder(selected.id, false, selected.entry, bid, ask, time);
         else
           {
            g_trades.CloseOrder(selected.id, time, bid, ask);
            g_selected_trade = 0;
           }
         g_balance = g_trades.Balance();
         g_trade_status = ok ? action + " trade " + IntegerToString(selected.id) :
                          (action == "BE" ? "Break Even unavailable at current price" : "Half close unavailable at current volume");
         if(ok)
            TriggerSaveSession();
        }
     }
   ObjectsDeleteAll(ChartID(), "MT4BL_Btn_Q_Drop_", 0, OBJ_BUTTON);
   CreateControlButtons();
   g_renderer.ForceRedraw();
  }

void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
  {
   int maxBars = MathMax(1, g_sandbox.GetBarCount(g_active_tf));
   int scrollStep = MathMax(8, g_renderer.GetVisibleBars() / 5);

   if(id == CHARTEVENT_OBJECT_CLICK)
     {
      string control = sparam;
      string quick = "MT4BL_Btn_Q_";
      if(StringFind(control, quick) == 0)
        {
         string action = StringSubstr(control, StringLen(quick));
         if(action == "Market" || action == "Pending" || action == "Trend" || action == "Box" || action == "HLine")
            control = "MT4BL_Btn_" + (action == "Market" || action == "Pending" ? "Trade" : "") + action;
         else
           {
            QuickAction(action);
            RedrawScene();
            return;
           }
        }
      if(g_renderer.IsZoomAreaDragging())
         return;
      if(StringFind(control,"MT4BL_Btn_Group") == 0)
        {
         int group=(int)StringToInteger(StringSubstr(control,StringLen("MT4BL_Btn_Group")));
         if(group >= 0 && group < 6)
           {
            g_group_choice[group]=IsShiftHeld() ? 0 : (g_group_open[group] ? -1 : 1);
            if(group == 2)
               g_tag_menu=0;
           }
        }
      else if(control == "MT4BL_Btn_Analytics")
        {
         g_show_analytics = !g_show_analytics;
         if(!g_show_analytics)
           {
            ObjectsDeleteAll(ChartID(),"MT4BL_Analytics_",0,OBJ_LABEL);
            ObjectsDeleteAll(ChartID(),"MT4BL_Btn_AnalyticsFilter",0,OBJ_BUTTON);
            ObjectsDeleteAll(ChartID(),"MT4BL_Btn_AnalyticsMarket",0,OBJ_BUTTON);
            ObjectsDeleteAll(ChartID(),"MT4BL_Btn_AnalyticsExport",0,OBJ_BUTTON);
           }
        }
      else if(control == "MT4BL_Btn_AnalyticsFilter")
        {
         int choices = g_strategy == "" ? 1 : (g_setup == "" ? 2 : 3);
         g_analytics_filter = (g_analytics_filter + 1) % choices;
        }
      else if(control == "MT4BL_Btn_AnalyticsMarket")
         g_analytics_market = g_analytics_market == 2 ? -1 : g_analytics_market+1;
      else if(control == "MT4BL_Btn_AnalyticsExport")
        {
         g_analytics_status = RefreshAnalytics() && g_analytics.Export(InpSessionName,AnalyticsFilterText()) ?
                              "Saved CSV, equity CSV and HTML in MQL4/Files/Backtest." : "Report export failed.";
        }
      else if(control == "MT4BL_Btn_Catalog")
        {
         ReloadCatalog(true);
         g_trade_status = "Catalog reloaded: MQL4/Files/Backtest/StrategySetups.txt";
        }
      else if(control == "MT4BL_Btn_Strategy")
         g_tag_menu = g_tag_menu == 1 ? 0 : 1;
      else if(control == "MT4BL_Btn_Setup" && g_strategy != "")
         g_tag_menu = g_tag_menu == 2 ? 0 : 2;
      else if(g_tag_menu != 0 && StringFind(control, "MT4BL_Btn_TagChoice_") == 0)
        {
         string suffix = StringSubstr(control, StringLen("MT4BL_Btn_TagChoice_"));
         string choice = "";
         if(suffix != "None")
           {
            string options[];
            int count = ReadTradeTagOptions(options);
            int index = (int)StringToInteger(suffix);
            if(index < 0 || index >= count)
               return;
            choice = CleanTradeTag(options[index]);
            if(choice == "")
               return;
           }
         if(g_tag_menu == 1 && choice != g_strategy)
           {
            g_strategy = choice;
            g_setup = "";
           }
         else if(g_tag_menu == 2)
            g_setup = choice;
         g_tag_menu = 0;
         g_trades.SetClassification(g_strategy, g_setup);
         TriggerSaveSession();
        }
      else if(control == "MT4BL_Btn_Play")
         TogglePlayback();
      else if(control == "MT4BL_Btn_Step")
         StepReplayBars(g_active_tf, 1);
      else if(control == "MT4BL_Btn_StepMulti")
         StepReplayBars(g_active_tf, MultiStepCount());
      else if(control == "MT4BL_Btn_StepBase")
         StepReplayBars(g_base_tf, 1);
      else if(StringFind(control, "MT4BL_Btn_TF_") == 0)
        {
         for(int i = 0; i < 6; i++)
            if(control == "MT4BL_Btn_TF_" + LabTimeframeName(g_display_periods[i]))
               SetDisplayTimeframe(g_display_periods[i]);
        }
      else if(control == "MT4BL_Btn_ScrollBack")
        {
         g_renderer.AdjustScroll(+scrollStep, maxBars);
        }
      else if(control == "MT4BL_Btn_ScrollFwd")
        {
         g_renderer.AdjustScroll(-scrollStep, maxBars);
        }
      else if(control == "MT4BL_Btn_SnapLive")
        {
         g_renderer.SnapToSimTimeFrontier();
        }
      else if(control == "MT4BL_Btn_Context")
        {
         g_renderer.SetContextFit(!g_renderer.IsContextFitEnabled());
        }
      else if(control == "MT4BL_Btn_DayLevels")
        {
         g_show_day_levels = !g_show_day_levels;
         g_renderer.ForceRedraw();
        }
      else if(control == "MT4BL_Btn_WeekLevels")
        {
         g_show_week_levels = !g_show_week_levels;
         g_renderer.ForceRedraw();
        }
      else if(control == "MT4BL_Btn_DaySeparators")
        {
         g_show_day_separators = !g_show_day_separators;
         g_renderer.ForceRedraw();
        }
      else if(control == "MT4BL_Btn_WeekSeparators")
        {
         g_show_week_separators = !g_show_week_separators;
         g_renderer.ForceRedraw();
        }
      else if(control == "MT4BL_Btn_Sessions")
        {
         g_session_mode = g_session_mode == LAB_SESSION_EXPANDED ?
                          LAB_SESSION_OFF : (ENUM_LAB_SESSION_MODE)((int)g_session_mode + 1);
         g_renderer.ForceRedraw();
        }
      else if(control == "MT4BL_Btn_KeyTime")
        {
         g_key_time_mode = g_key_time_mode == LAB_KEY_TIME_WINDOW ?
                           LAB_KEY_TIME_OFF : (ENUM_LAB_KEY_TIME_MODE)((int)g_key_time_mode + 1);
         g_renderer.ForceRedraw();
        }
      else if(control == "MT4BL_Btn_ZoomIn")
        {
         g_renderer.AdjustZoom(-20);
        }
      else if(control == "MT4BL_Btn_ZoomOut")
        {
         g_renderer.AdjustZoom(+60);
        }
      else if(control == "MT4BL_Btn_ZoomArea")
         ToggleDrawTool(TOOL_ZOOM_AREA);
      else if(control == "MT4BL_Btn_ZoomBack")
         g_renderer.ZoomBack();
      else if(control == "MT4BL_Btn_AutoScale")
         g_renderer.ResetPriceScale();
      else if(control == "MT4BL_Btn_PriceUp")
        {
         g_renderer.AdjustPriceZoom(-0.15);
        }
      else if(control == "MT4BL_Btn_PriceDn")
        {
         g_renderer.AdjustPriceZoom(+0.15);
        }
      else if(control == "MT4BL_Btn_Box")
        {
         ToggleDrawTool(TOOL_BOX);
        }
      else if(control == "MT4BL_Btn_Trend")
        {
         ToggleDrawTool(TOOL_TREND);
        }
      else if(control == "MT4BL_Btn_HLine")
        {
         ToggleDrawTool(TOOL_HLINE);
        }
      else if(control == "MT4BL_Btn_ExtRay")
        {
         g_renderer.ToggleSelectedExtendRight();
         TriggerSaveSession();
        }
      else if(control == "MT4BL_Btn_DelShape")
        {
         g_has_pending_p1 = false;
         g_renderer.DeleteSelectedShape();
         TriggerSaveSession();
        }
      else if(control == "MT4BL_Btn_EMA")
        {
         g_show_ema = !g_show_ema;
         g_renderer.ForceRedraw();
        }
      else if(control == "MT4BL_Btn_UndoShape")
        {
         g_has_pending_p1 = false;
         g_renderer.UndoLastShape();
         TriggerSaveSession();
        }
      else if(control == "MT4BL_Btn_TradeMarket" || control == "MT4BL_Btn_TradePending")
        {
         if(!ValidClassification(g_strategy, g_setup))
           {
            g_trade_status = "Select Strategy and Setup before placing an order";
            g_quick_tags = true;
            g_quick_dropdown = 1;
            g_draft_strategy = g_strategy;
            g_draft_setup = g_setup;
            g_quick_small = false;
            CreateControlButtons();
            g_renderer.ForceRedraw();
            RedrawScene();
            return;
           }
         bool pending = control == "MT4BL_Btn_TradePending";
         bool cancel = pending ? (g_trade_stage == 2 || g_trade_stage == 3) : g_trade_stage == 1;
         CancelZoomAreaTool();
         g_active_tool = TOOL_NONE;
         g_has_pending_p1 = false;
         g_pending_extend = false;
         g_renderer.CancelEditMode();
         g_play_mode = PLAYBACK_PAUSED;
         g_trade_stage = cancel ? 0 : (pending ? 2 : 1);
         g_trade_status = cancel ? "" : (pending ? "Click Entry" : "Click SL");
         g_renderer.ForceRedraw();
        }
      else if(control == "MT4BL_Btn_RiskHalf" || control == "MT4BL_Btn_RiskOne")
        {
         g_settings.risk = control == "MT4BL_Btn_RiskHalf" ? 0.5 : 1.0;
         TriggerSaveSession();
        }
      else if(control == "MT4BL_Btn_Reward1" || control == "MT4BL_Btn_Reward2" || control == "MT4BL_Btn_Reward3")
        {
         g_settings.rr = (double)StringToInteger(StringSubstr(control, StringLen("MT4BL_Btn_Reward")));
         TriggerSaveSession();
        }
      else if(control == "MT4BL_Btn_TradeHalf")
        {
         SReplayOrder trade;
         if(!GetHalfCloseTrade(trade))
            g_trade_status = "Select an open trade to half close";
         else if(g_trades.HalfCloseOrder(trade.id, g_sandbox.GetSimTime(), g_sandbox.GetCurrentBid(), g_sandbox.GetCurrentAsk()))
           {
            g_balance = g_trades.Balance();
            g_trade_status = "trade" + IntegerToString(trade.id) + " half closed";
            TriggerSaveSession();
           }
         else
            g_trade_status = "Half close unavailable at current volume";
         g_renderer.ForceRedraw();
        }
      else if(control == "MT4BL_Btn_TradeClose")
        {
         SReplayOrder latest;
         if(g_trades.Latest(latest))
            g_trades.CloseOrder(latest.id, g_sandbox.GetSimTime(), g_sandbox.GetCurrentBid(), g_sandbox.GetCurrentAsk());
         g_balance = g_trades.Balance();
         TriggerSaveSession();
         g_renderer.ForceRedraw();
        }
      else if(control == "MT4BL_Btn_Start0")
        {
         g_play_mode = PLAYBACK_PAUSED;
         if(g_trades.HasCsv())
           {
            Alert("Start a new named session to replay from the beginning with a clean trade history.");
            return;
           }
         g_sandbox.ResetToSessionStart();
         g_balance = g_settings.initial_balance;
         g_trades.Reset(g_balance);
         g_trade_stage = 0;
         g_trade_status = "";
         g_renderer.ClearAreaZoomOnRewind();
         g_renderer.SnapToSimTimeFrontier();
        }
      else if(control == "MT4BL_Btn_Save")
        {
         TriggerSaveSession();
        }
      else if(control == "MT4BL_Btn_Load")
        {
         TriggerLoadSession();
        }
      CreateControlButtons();
     }
   else if(id == CHARTEVENT_MOUSE_WHEEL)
     {
      if(g_renderer.IsZoomAreaDragging())
         return;
      if(g_wheel_events_logged < 6)
        {
         g_wheel_events_logged++;
         Print("[MT4BL] Wheel event | delta=", dparam, " | packed=", lparam);
        }
      if(dparam == 0.0)
         return;

      // Wheel delta is signed. lparam carries the pointer coordinates and flags.
      double turns = MathMax(-8.0, MathMin(8.0, dparam / 120.0));
      int visibleBars = g_renderer.GetVisibleBars();
      int zoomedBars = (int)MathRound(visibleBars * MathPow(1.2, -turns));
      if(zoomedBars == visibleBars)
         zoomedBars += (turns > 0.0) ? -1 : 1;
      g_renderer.AdjustZoom(zoomedBars - visibleBars);
     }
   else if(id == CHARTEVENT_MOUSE_MOVE)
     {
      int mx = (int)lparam;
      int my = (int)dparam;
      uint mouseState = (uint)StringToInteger(sparam);
      g_shift_held = ((mouseState & 4) != 0);
      bool leftDown = ((mouseState & 1) != 0);
      if(g_quick_drag)
        {
         if(leftDown)
           {
            g_quick_x = mx - g_quick_grab_x;
            g_quick_y = my - g_quick_grab_y;
            DrawQuickPanel();
            ChartRedraw();
           }
         else
           {
            g_quick_drag = false;
            GlobalVariableSet("MT4BL.Quick.X", g_quick_x);
            GlobalVariableSet("MT4BL.Quick.Y", g_quick_y);
           }
         return;
        }
      if(!g_mouse_down && !g_trade_mouse_captured && !g_renderer.IsZoomAreaDragging() && InsideQuickPanel(mx, my))
        {
         if(leftDown && mx >= g_quick_x && mx < g_quick_x + 84 && my >= g_quick_y && my < g_quick_y + 22)
           {
            g_quick_grab_x = mx - g_quick_x;
            g_quick_grab_y = my - g_quick_y;
            g_quick_drag = true;
           }
         return;
        }
      if(g_trade_mouse_captured && HandleTradeLineMouse(mx, my, leftDown))
         return;
      if(g_zoom_area_wait_release)
        {
         if(!leftDown)
            g_zoom_area_wait_release = false;
         return;
        }
      if(g_active_tool == TOOL_ZOOM_AREA)
        {
         if(leftDown)
           {
            if(g_renderer.IsZoomAreaDragging())
               g_renderer.UpdateZoomArea(mx, my);
            else
               g_renderer.BeginZoomArea(mx, my);
           }
         else if(g_renderer.IsZoomAreaDragging())
           {
            g_renderer.FinishZoomArea(mx, my);
            g_active_tool = TOOL_NONE;
            g_view_drag_moved = true;
            CreateControlButtons();
           }
         RedrawScene();
         return;
        }

      if(!leftDown)
        {
         g_zoom_drag_x = -1;
         g_zoom_drag_y = -1;
        }
      else if(g_zoom_drag_x >= 0 ||
              (g_zoom_drag_y < 0 && !g_mouse_down && g_renderer.IsInTimeAxis(mx, my)))
        {
         if(g_zoom_drag_x < 0)
           {
            g_zoom_drag_x = mx;
            g_view_drag_moved = false;
           }
         int dx = mx - g_zoom_drag_x;
         if(MathAbs(dx) >= 4)
           {
            int visibleBars = g_renderer.GetVisibleBars();
            int zoomedBars = (int)MathRound(visibleBars * MathPow(1.2, -dx / 40.0));
            g_renderer.AdjustZoom(zoomedBars - visibleBars);
            g_zoom_drag_x = mx;
            g_view_drag_moved = true;
            RedrawScene();
           }
         return;
        }

      else if(g_zoom_drag_y >= 0 || (!g_mouse_down && g_renderer.IsInPriceAxis(mx, my)))
        {
         if(g_zoom_drag_y < 0)
           {
            g_zoom_drag_y = my;
            g_view_drag_moved = false;
           }

         int dy = my - g_zoom_drag_y;
         if(MathAbs(dy) >= 4)
           {
            g_renderer.AdjustPriceZoom(dy * 0.008);
            g_zoom_drag_y = my;
            g_view_drag_moved = true;
            RedrawScene();
           }
         return;
        }

      g_renderer.UpdateHover(mx, my);
      if(HandleTradeLineMouse(mx, my, leftDown))
         return;
      if(g_trade_stage > 0)
        {
         g_renderer.ForceRedraw();
         RedrawScene();
         return;
        }

      if(leftDown)
        {
         if(!g_mouse_down && g_renderer.IsInPlotArea(mx, my))
           {
            g_mouse_down = true;
            g_blank_press = false;
            g_view_drag_moved = false;
            datetime curT = 0;
            double curP = 0.0;
            g_renderer.ScreenToTimePrice(mx, my, curT, curP);

            if(g_active_tool == TOOL_BOX || g_active_tool == TOOL_TREND)
              {
               if(!g_has_pending_p1)
                 {
                  g_has_pending_p1 = true;
                  g_pending_t1     = curT;
                  g_pending_p1     = curP;
                  g_pending_extend = IsShiftHeld();
                 }
              }
            else if(g_active_tool == TOOL_NONE)
              {
               if(g_renderer.GetEditMode() > 0)
                  g_renderer.UpdateEditAt(mx, my, false);
               else if(!g_renderer.SelectOrBeginEditAt(mx, my, true))
                 {
                  g_pan_drag_x = mx;
                  g_blank_press = g_selected_trade > 0;
                  g_blank_press_x = mx;
                  g_blank_press_y = my;
                 }
              }
           }
         else if(g_pan_drag_x >= 0.0)
           {
            double barWidth = g_renderer.GetBarPixelWidth();
            int bars = (int)((mx - g_pan_drag_x) / barWidth);
            if(bars != 0)
              {
               g_renderer.AdjustScroll(bars, maxBars);
               g_pan_drag_x += bars * barWidth;
               g_view_drag_moved = true;
              }
           }
         else if(g_mouse_down && g_active_tool == TOOL_NONE && g_renderer.GetEditMode() > 0)
           {
            g_renderer.UpdateEditAt(mx, my, false);
           }
        }
      else
        {
         if(g_mouse_down)
           {
            g_mouse_down = false;
            g_pan_drag_x = -1.0;
            bool blankClick = g_blank_press && !g_view_drag_moved && g_renderer.IsInPlotArea(mx, my) &&
                              MathAbs(mx - g_blank_press_x) <= 6 && MathAbs(my - g_blank_press_y) <= 6;
            g_blank_press = false;
            if(blankClick && g_selected_trade > 0)
               DeselectTrade();
            if(g_active_tool == TOOL_NONE && g_renderer.IsDraggingEdit())
              {
               g_renderer.UpdateEditAt(mx, my, true);
               TriggerSaveSession();
              }
           }
        }
     }
   else if(id == CHARTEVENT_CLICK)
     {
      if(g_active_tool == TOOL_ZOOM_AREA || g_zoom_area_wait_release)
         return;
      if(g_view_drag_moved)
        {
         g_view_drag_moved = false;
         return;
        }
      int mx = (int)lparam;
      int my = (int)dparam;
      if(InsideQuickPanel(mx, my) || g_quick_drag)
         return;
      if(g_renderer.IsInPlotArea(mx, my))
        {
         datetime clickT = 0;
         double clickP = 0.0;
         g_renderer.ScreenToTimePrice(mx, my, clickT, clickP);
         int orderId;
         ENUM_TRADE_LINE orderLine;
         if(g_trade_stage == 0 && g_active_tool == TOOL_NONE &&
            g_renderer.HitTradeLabel(mx, my, orderId, orderLine) && g_trades.FindActiveOrder(orderId) >= 0)
           {
            g_selected_trade = orderId;
            g_trade_status = "trade" + IntegerToString(orderId) + " selected";
            CreateControlButtons();
            g_renderer.ForceRedraw();
            RedrawScene();
            return;
           }

         if(g_selected_trade > 0 && !g_trade_mouse_captured && g_trade_stage == 0 &&
            g_active_tool == TOOL_NONE && g_renderer.GetEditMode() == 0)
           {
            SReplayOrder selected;
            if(!g_trades.GetActiveOrder(g_trades.FindActiveOrder(g_selected_trade), selected) ||
               selected.pending || g_renderer.HitProtectionLine(my, selected.sl, selected.tp) == TRADE_ENTRY_LINE)
               DeselectTrade();
           }

         if(g_trade_stage > 0 && g_active_tool == TOOL_NONE)
           {
            if(g_trade_stage == 2)
              {
               g_trade_draft_entry = clickP;
               g_trade_stage = 3;
               g_trade_status = "Click SL";
              }
            else
              {
               int digits = g_sandbox.GetPriceDigits();
               if(!ValidClassification(g_strategy, g_setup))
                 {
                  g_trade_status = "Select Strategy and Setup before placing an order";
                  g_renderer.ForceRedraw();
                  RedrawScene();
                  return;
                 }
               string tags = "strategy=" + g_strategy + "|setup=" + g_setup;
               g_trade_status = g_trades.Submit(g_trade_stage == 3, g_trade_draft_entry, clickP,
                                                g_sandbox.GetCurrentBid(), g_sandbox.GetCurrentAsk(),
                                                g_settings.risk, g_settings.rr, digits, g_sandbox.GetSimTime(), tags);
               if(StringFind(g_trade_status, "Virtual ") == 0)
                 {
                  g_trade_stage = 0;
                  TriggerSaveSession();
                 }
              }
            CreateControlButtons();
            g_renderer.ForceRedraw();
           }
         else if(g_active_tool == TOOL_RR)
           {
            if(!g_has_pending_p1)
              {
               g_pending_t1 = clickT;
               g_pending_p1 = clickP;
               g_has_pending_p1 = true;
              }
            else if(clickP != g_pending_p1)
              {
               g_renderer.AddTrendLine(clickT, clickP, g_pending_t1, g_pending_p1, false,
                                       C'162,169,180', SHAPE_RR_FIB);
               g_active_tool = TOOL_NONE;
               g_has_pending_p1 = false;
               TriggerSaveSession();
               CreateControlButtons();
              }
            g_renderer.ForceRedraw();
           }
         else if(g_active_tool == TOOL_HLINE)
           {
            g_renderer.AddHLine(clickT, clickP, C'255,138,101');
            TriggerSaveSession();
            g_active_tool    = TOOL_NONE;
            g_has_pending_p1 = false;
            g_pending_extend = false;
            CreateControlButtons();
           }
         else if(g_active_tool == TOOL_BOX || g_active_tool == TOOL_TREND)
           {
            if(!g_has_pending_p1)
              {
               g_has_pending_p1 = true;
               g_pending_t1     = clickT;
               g_pending_p1     = clickP;
               g_pending_extend = IsShiftHeld();
               g_renderer.ForceRedraw();
              }
            else
              {
               bool extFlag = IsShiftHeld() || g_pending_extend;
               if(g_active_tool == TOOL_BOX)
                  g_renderer.AddBox(g_pending_t1, g_pending_p1, clickT, clickP, C'255,193,7');
               else
                  g_renderer.AddTrendLine(g_pending_t1, g_pending_p1, clickT, clickP, extFlag, C'79,195,247');
               TriggerSaveSession();
               g_has_pending_p1 = false;
               g_pending_extend = false;
               g_active_tool    = TOOL_NONE;
               CreateControlButtons();
              }
           }
         else
           {
            if(g_renderer.GetEditMode() > 0)
              {
               g_renderer.UpdateEditAt(mx, my, true);
               TriggerSaveSession();
              }
            else
               g_renderer.SelectOrBeginEditAt(mx, my, false);
           }
        }
     }
   else if(id == CHARTEVENT_KEYDOWN)
     {
      int key = (int)lparam;
      if(key == 27 && g_tag_menu != 0)
        {
         g_tag_menu = 0;
         CreateControlButtons();
         RedrawScene();
         return;
        }
      if(g_trade_mouse_captured)
        {
         if(key == 27)
           {
            g_trade_mouse_captured = false;
            g_dragged_trade_line = TRADE_ENTRY_LINE;
            g_view_drag_moved = true;
            g_renderer.ForceRedraw();
            RedrawScene();
           }
         return;
        }
      if(g_renderer.IsZoomAreaDragging() && key != 27)
         return;
      if(key == 'P' || key == 'p')
        {
         TogglePlayback();
         CreateControlButtons();
        }
      else if(key == 'N' || key == 'n')
        {
         StepReplayBars(g_active_tf, 1);
         CreateControlButtons();
        }
      else if(key == 'M' || key == 'm')
        {
         StepReplayBars(g_base_tf, 1);
         CreateControlButtons();
         g_renderer.ForceRedraw();
        }
      else if(key == 'B' || key == 'b') { ToggleDrawTool(TOOL_BOX); }
      else if(key == 'T' || key == 't') { ToggleDrawTool(TOOL_TREND); }
      else if(key == 'H' || key == 'h') { ToggleDrawTool(TOOL_HLINE); }
      else if(key == 'E' || key == 'e') { g_renderer.ToggleSelectedExtendRight(); TriggerSaveSession(); }
      else if(key == 46) // Delete key removes selected shape
        {
         g_has_pending_p1 = false;
         g_pending_extend = false;
         g_renderer.DeleteSelectedShape();
         TriggerSaveSession();
        }
      else if(key == 27 && g_active_tool == TOOL_ZOOM_AREA)
        {
         CancelZoomAreaTool();
         CreateControlButtons();
        }
      else if(key == 27) // ESC cancels active tool or edit
        {
         g_quick_tags = false;
         g_quick_dropdown = 0;
         ObjectsDeleteAll(ChartID(), "MT4BL_Btn_Q_Drop_", 0, OBJ_BUTTON);
         if(g_selected_trade > 0)
            DeselectTrade();
         g_trade_stage = 0;
         g_trade_status = "";
         g_active_tool    = TOOL_NONE;
         g_has_pending_p1 = false;
         g_pending_extend = false;
         g_renderer.CancelEditMode();
         CreateControlButtons();
         g_renderer.ForceRedraw();
        }
      else if(key >= '1' && key <= '6')
        {
         SetDisplayTimeframe(g_display_periods[key - '1']);
         CreateControlButtons();
        }
      else if(key == 'Z' || key == 'z') { g_renderer.AdjustZoom(-20); }
      else if(key == 'X' || key == 'x') { g_renderer.AdjustZoom(+60); }
      else if(key == 38)  { g_renderer.AdjustPriceZoom(-0.15); }
      else if(key == 40)  { g_renderer.AdjustPriceZoom(+0.15); }
      else if(key == 37)  { g_renderer.AdjustScroll(+scrollStep, maxBars); }
      else if(key == 39)  { g_renderer.AdjustScroll(-scrollStep, maxBars); }
      else if(key == 35)  { g_renderer.SnapToSimTimeFrontier(); }
      else if(key == 'S' || key == 's') { TriggerSaveSession(); }
      else if(key == 'L' || key == 'l') { TriggerLoadSession(); }
     }
   else if(id == CHARTEVENT_CHART_CHANGE)
     {
      if(g_renderer.IsZoomAreaDragging() && g_renderer.CanvasSizeChanged())
         CancelZoomAreaTool();
      CreateControlButtons();
      g_renderer.ForceRedraw();
     }

   RedrawScene();
  }

