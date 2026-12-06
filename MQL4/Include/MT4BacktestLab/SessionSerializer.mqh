//+------------------------------------------------------------------+
//|                                            SessionSerializer.mqh |
//|     Save & Restore Simulation Session State Across MT4 Restarts  |
//+------------------------------------------------------------------+
#property strict

#include "Defines.mqh"
#include "VirtualExecution.mqh"
#include "MarketSchedule.mqh"

enum ENUM_BACKTEST_SESSION_MODE { New_Session, Resume_Session };

struct SBacktestSettings
  {
   datetime end_time;
   int cursor;
   double equity;
   SMarketScheduleSettings market_schedule;
   double initial_balance, risk, rr, commission, slip_price, tick_value, lot_step, lot_min, lot_max;
   int max_bars, context_days, context_bars, multiplier, timer_ms;
   bool bar_spread, play_by_tf, show_day, show_week, show_days, show_weeks;
   int session_mode, key_mode;
  };

class CSessionSerializer
  {
public:
   static string CheckpointPath(const string name)
     {
      return LAB_TRADE_CSV_FOLDER + "\\" + name + ".sim";
     }

   static bool ValidName(const string name)
     {
      if(StringLen(name) < 1 || StringLen(name) > 64 ||
         StringGetCharacter(name, 0) == 32 || StringGetCharacter(name, StringLen(name) - 1) == 32)
         return false;
      for(int i = 0; i < StringLen(name); i++)
        {
         ushort c = StringGetCharacter(name, i);
         if((c < '0' || c > '9') && (c < 'A' || c > 'Z') && (c < 'a' || c > 'z') &&
            c != ' ' && c != '-' && c != '_')
            return false;
        }
      return true;
     }

   static bool SaveCheckpoint(const string name, const string symbol, const datetime start,
                              const datetime time, const ENUM_TIMEFRAMES baseTf, const ENUM_TIMEFRAMES view,
                              const double balance, const int spread, const SBacktestSettings &settings,
                              CChartCanvasRenderer &renderer, CVirtualExecution &execution)
     {
      string path = CheckpointPath(name);
      string temp = path + "." + IntegerToString(ChartID()) + ".tmp";
      int handle = FileOpen(temp, FILE_WRITE | FILE_BIN | FILE_ANSI);
      if(handle == INVALID_HANDLE)
         return false;
      int length = StringLen(symbol);
      bool ok = FileWriteInteger(handle, 0x4D543403) == 4 &&
                FileWriteInteger(handle, length) == 4 && FileWriteString(handle, symbol, length) == length &&
                FileWriteLong(handle, (long)start) == 8 && FileWriteLong(handle, (long)time) == 8 &&
                FileWriteInteger(handle, (int)baseTf) == 4 && FileWriteInteger(handle, (int)view) == 4 &&
                FileWriteDouble(handle, balance) == 8 && FileWriteInteger(handle, spread) == 4 &&
                FileWriteStruct(handle, settings) == sizeof(SBacktestSettings) &&
                renderer.WriteCheckpoint(handle) && execution.WriteCheckpoint(handle);
      FileFlush(handle);
      FileClose(handle);
      if(ok)
         ok = FileMove(temp, 0, path, FILE_REWRITE);
      if(!ok)
         FileDelete(temp);
      return ok;
     }

   static int OpenCheckpoint(const string name, string &symbol, datetime &start, datetime &time,
                             ENUM_TIMEFRAMES &baseTf, ENUM_TIMEFRAMES &view, double &balance, int &spread,
                             SBacktestSettings &settings)
     {
      int handle = FileOpen(CheckpointPath(name), FILE_READ | FILE_BIN | FILE_ANSI);
      if(handle == INVALID_HANDLE)
         return INVALID_HANDLE;
      if(FileSize(handle) < 65 || FileReadInteger(handle) != 0x4D543403)
        {
         FileClose(handle);
         return INVALID_HANDLE;
        }
      int length = FileReadInteger(handle);
      if(length < 1 || length > 128 || FileSize(handle) < (ulong)(64 + length))
        {
         FileClose(handle);
         return INVALID_HANDLE;
        }

      symbol = FileReadString(handle, length);
      start = (datetime)FileReadLong(handle);
      time = (datetime)FileReadLong(handle);
      baseTf = (ENUM_TIMEFRAMES)FileReadInteger(handle);
      view = (ENUM_TIMEFRAMES)FileReadInteger(handle);
      balance = FileReadDouble(handle);
      spread = FileReadInteger(handle);
      if(start <= 0 || time < start || !IsLabTimeframe(baseTf) || !IsLabTimeframe(view) ||
         !MathIsValidNumber(balance) || spread < 0 ||
         FileReadStruct(handle, settings) != sizeof(SBacktestSettings) ||
         !MathIsValidNumber(settings.initial_balance) || settings.timer_ms < 0)
        {
         FileClose(handle);
         return INVALID_HANDLE;
        }
      return handle;
     }

   static bool SaveSession(const string sessionName,
                           const string symbol,
                           const datetime simTime,
                           const ENUM_TIMEFRAMES tf,
                           const double balance,
                           const int spreadPoints, const ENUM_TIMEFRAMES baseTf)
     {
      string path = LAB_SESSION_FOLDER + sessionName + ".sim";
      int handle = FileOpen(path, FILE_WRITE | FILE_BIN | FILE_COMMON);
      if(handle == INVALID_HANDLE)
        {
         handle = FileOpen(path, FILE_WRITE | FILE_BIN);
         if(handle == INVALID_HANDLE)
            return false;
        }

      FileWriteString(handle, "MT4BL_SIM_V2", 12);
      FileWriteString(handle, symbol, 16);
      FileWriteLong(handle, (long)simTime);
      FileWriteInteger(handle, (int)tf, INT_VALUE);
      FileWriteDouble(handle, balance);
      FileWriteInteger(handle, spreadPoints, INT_VALUE);
      FileWriteInteger(handle, (int)baseTf, INT_VALUE);
      FileClose(handle);
      return true;
     }

   static bool LoadSession(const string sessionName,
                           string &outSymbol,
                           datetime &outSimTime,
                           ENUM_TIMEFRAMES &outTf,
                           double &outBalance,
                           int &outSpreadPoints, ENUM_TIMEFRAMES &outBaseTf)
     {
      string path = LAB_SESSION_FOLDER + sessionName + ".sim";
      int handle = FileOpen(path, FILE_READ | FILE_BIN | FILE_COMMON);
      if(handle == INVALID_HANDLE)
        {
         handle = FileOpen(path, FILE_READ | FILE_BIN);
         if(handle == INVALID_HANDLE)
            return false;
        }

      string magic = FileReadString(handle, 12);
      if((magic != "MT4BL_SIM_V1" && magic != "MT4BL_SIM_V2") || FileSize(handle) < (ulong)(magic == "MT4BL_SIM_V1" ? 52 : 56))
        {
         FileClose(handle);
         return false;
        }

      outSymbol       = FileReadString(handle, 16);
      outSimTime      = (datetime)FileReadLong(handle);
      outTf           = (ENUM_TIMEFRAMES)FileReadInteger(handle, INT_VALUE);
      outBalance      = FileReadDouble(handle);
      outSpreadPoints = FileReadInteger(handle, INT_VALUE);
      outBaseTf = PERIOD_M1;
      if(magic == "MT4BL_SIM_V2")
         outBaseTf = (ENUM_TIMEFRAMES)FileReadInteger(handle, INT_VALUE);
      else
         outSimTime += 60; // V1 saved the opening time of the last revealed M1 bar.
      FileClose(handle);
      return IsLabTimeframe(outBaseTf) && IsLabTimeframe(outTf);
     }
  };
