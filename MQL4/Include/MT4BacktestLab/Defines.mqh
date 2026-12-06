//+------------------------------------------------------------------+
//|                                                      Defines.mqh |
//|                     MT4 Backtest Lab - Phase 1 (SimulationCore)  |
//+------------------------------------------------------------------+
#property strict

#define LAB_VERSION "v0.11.5-alpha"
#define LAB_TRADE_CSV_FOLDER "Backtest"
#define LAB_SESSION_FOLDER "MT4BacktestLab\\sessions\\"

enum ENUM_PLAYBACK_MODE
  {
   PLAYBACK_PAUSED  = 0,
   PLAYBACK_PLAYING = 1
  };

enum ENUM_LAB_BROKER_DST
  {
   LAB_DST_FIXED = 0, // Fixed UTC offset
   LAB_DST_US    = 1, // US daylight-saving dates (xChief)
   LAB_DST_UK    = 2  // UK/EU daylight-saving dates
  };

enum ENUM_SIM_TIMEFRAME
  {
   SIM_TF_M1  = PERIOD_M1,
   SIM_TF_M5  = PERIOD_M5,
   SIM_TF_M15 = PERIOD_M15,
   SIM_TF_M30 = PERIOD_M30,
   SIM_TF_H1  = PERIOD_H1,
   SIM_TF_H4  = PERIOD_H4
  };

bool IsLabTimeframe(const ENUM_TIMEFRAMES tf)
  {
   return tf == PERIOD_M1 || tf == PERIOD_M5 || tf == PERIOD_M15 ||
          tf == PERIOD_M30 || tf == PERIOD_H1 || tf == PERIOD_H4;
  }

string LabTimeframeName(const ENUM_TIMEFRAMES tf)
  {
   return StringSubstr(EnumToString(tf), 7);
  }
datetime LabMarketPeriodStart(const datetime time, const bool weekly)
  {
   datetime dayStart = (datetime)((long)time - (long)time % 86400);
   if(!weekly)
      return dayStart;
   int daysSinceMonday = (TimeDayOfWeek(dayStart) + 6) % 7;
   return dayStart - daysSinceMonday * 86400;
  }

int LabContextBarLimit(const ENUM_TIMEFRAMES tf, const int days, const int bars, const int maxBars)
  {
   if(days <= 0)
      return 0;
   long byDays = (long)MathMax(14, days) * 86400 / PeriodSeconds(tf);
   int limit = (int)MathMin(MathMax(0, bars), byDays);
   if(maxBars > 0)
      limit = MathMin(limit, maxBars / 2);
   return limit;
  }

enum ENUM_DRAW_TOOL
  {
   TOOL_NONE  = 0,
   TOOL_BOX   = 1,
   TOOL_TREND = 2,
   TOOL_HLINE = 3,
   TOOL_ZOOM_AREA = 4,
   TOOL_RR = 5
  };

enum ENUM_SHAPE_KIND
  {
   SHAPE_BOX   = 1,
   SHAPE_TREND = 2,
   SHAPE_HLINE = 3,
   SHAPE_RR = 4,
   SHAPE_RR_FIB = 5
  };

datetime LabPreviousMonthDate(const datetime serverTime)
  {
   MqlDateTime date;
   TimeToStruct(serverTime, date);
   int requestedDay = date.day;
   date.day = 1;
   date.hour = 0;
   date.min = 0;
   date.sec = 0;
   TimeToStruct(StructToTime(date) - 86400, date);
   date.day = MathMin(requestedDay, date.day);
   return StructToTime(date);
  }

struct SSimBar
  {
   datetime          time;
   double            open;
   double            high;
   double            low;
   double            close;
   long              tick_volume;
   int               spread;
   long              real_volume;
  };

struct SMarketRange
  {
   bool   valid;
   double high;
   double low;
  };

struct SMarketLevels
  {
   SMarketRange previous_day;
   SMarketRange previous_week;
  };

struct SSimShape
  {
   int               id;
   ENUM_SHAPE_KIND   kind;
   datetime          t1;
   double            p1;
   datetime          t2;
   double            p2;
   bool              extend_right;
   color             col;
   double            p3;
  };
