#ifndef MT4BL_VIRTUAL_EXECUTION_MQH
#define MT4BL_VIRTUAL_EXECUTION_MQH
#include "Defines.mqh"

enum ENUM_REPLAY_ORDER
  {
   REPLAY_MARKET, REPLAY_LIMIT, REPLAY_STOP
  };

struct SReplayOrder
  {
   int id;
   bool buy;
   bool pending;
   ENUM_REPLAY_ORDER kind;
   double entry, sl, tp, lots;
  };

class CVirtualExecution
  {
private:
   SReplayOrder m_orders[];
   double m_balance, m_value, m_commission, m_slippage, m_lot_step, m_min_lot, m_max_lot;
   int m_log, m_next_id, m_closed;
   string m_csv_path, m_strategy, m_setup;

   void Log(const string event, const SReplayOrder &order, const datetime time,
            const double price, const double pnl, const string note)
     {
      FileWrite(m_log, order.id, TimeToString(time, TIME_DATE | TIME_SECONDS), event,
                order.buy ? "BUY" : "SELL", EnumToString(order.kind), order.entry,
                order.sl, order.tp, order.lots, price, pnl, m_balance, note);
      FileFlush(m_log);
     }

   void Remove(const int index)
     {
      int last = ArraySize(m_orders) - 1;
      for(int i = index; i < last; i++)
         m_orders[i] = m_orders[i + 1];
      ArrayResize(m_orders, last);
     }

   void Close(const int index, const datetime time, const double price, const string note)
     {
      SReplayOrder order = m_orders[index];
      double pnl = (price - order.entry) * (order.buy ? 1.0 : -1.0) * m_value * order.lots
                   - m_commission * order.lots;
      m_balance += pnl;
      m_closed++;
      Log("CLOSE", order, time, price, pnl, note);
      Remove(index);
     }

public:
   CVirtualExecution() { m_log = INVALID_HANDLE; m_balance = 0.0; m_next_id = 1; m_closed = 0; }

   void SetSessionName(const string name)
     {
      m_csv_path = LAB_TRADE_CSV_FOLDER + "\\" + name + ".csv";
     }

   bool HasCsv() const { return FileIsExist(m_csv_path); }

   ulong CsvSize() const { return m_log == INVALID_HANDLE ? 0 : FileSize(m_log); }

   bool OpenSessionCsv(const bool resume, const ulong expectedSize = 0)
     {
      if(m_log != INVALID_HANDLE)
         return true;
      bool exists = FileIsExist(m_csv_path);
      if(!resume && exists)
         return false;
      if(resume && !exists)
         return expectedSize == 0;
      m_log = FileOpen(m_csv_path, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_SHARE_READ, ',');
      if(m_log == INVALID_HANDLE)
         return false;
      if(resume && FileSize(m_log) != expectedSize)
        {
         EndRun();
         return false;
        }
      if(!exists)
         FileWrite(m_log, "id", "server_time", "event", "side", "type", "entry", "sl", "tp",
                   "lots", "fill", "pnl", "balance", "note");
      FileSeek(m_log, 0, SEEK_END);
      FileFlush(m_log);
      return true;
     }

   void SetClassification(const string strategy, const string setup)
     {
      m_strategy = strategy;
      m_setup = setup;
     }

   string Strategy() const { return m_strategy; }
   string Setup() const { return m_setup; }

   bool WriteCheckpoint(const int handle)
     {
      if(m_log != INVALID_HANDLE)
         FileFlush(m_log);
      if(FileWriteLong(handle, (long)CsvSize()) != 8 ||
         FileWriteInteger(handle, m_next_id) != 4 ||
         FileWriteInteger(handle, m_closed) != 4 ||
         FileWriteInteger(handle, ActiveCount()) != 4)
         return false;
      for(int i = 0; i < ActiveCount(); i++)
         if(FileWriteStruct(handle, m_orders[i]) != sizeof(SReplayOrder))
            return false;
      if(m_strategy == "")
         return true;
      int strategyLength = StringLen(m_strategy), setupLength = StringLen(m_setup);
      return FileWriteInteger(handle, strategyLength) == 4 && FileWriteInteger(handle, setupLength) == 4 &&
             FileWriteString(handle, m_strategy, strategyLength) == strategyLength &&
             (setupLength == 0 || FileWriteString(handle, m_setup, setupLength) == setupLength);
     }

   bool RestoreCheckpoint(const int handle, const double balance)
     {
      if(FileSize(handle) - FileTell(handle) < 20)
         return false;
      ulong expectedSize = (ulong)FileReadLong(handle);
      int nextId = FileReadInteger(handle);
      int closed = FileReadInteger(handle);
      int count = FileReadInteger(handle);
      if(nextId < 1 || count < 0 || count > 100000 || closed < 0 || count >= nextId || closed >= nextId)
         return false;
      SReplayOrder orders[];
      if(ArrayResize(orders, count) != count)
         return false;
      for(int i = 0; i < count; i++)
         if(FileReadStruct(handle, orders[i]) != sizeof(SReplayOrder) || orders[i].id <= 0 ||
            orders[i].id >= nextId || orders[i].lots <= 0.0)
            return false;
      string strategy = "", setup = "";
      if(FileTell(handle) != FileSize(handle))
        {
         if(FileSize(handle) - FileTell(handle) < 8)
            return false;
         int n = FileReadInteger(handle), m = FileReadInteger(handle);
         if(n < 1 || n > 64 || m < 0 || m > 64 || FileSize(handle) - FileTell(handle) != (ulong)(n + m))
            return false;
         strategy = FileReadString(handle, n);
         if(m > 0)
            setup = FileReadString(handle, m);
        }
      if(m_log != INVALID_HANDLE && CsvSize() != expectedSize)
         return false;
      if(!OpenSessionCsv(true, expectedSize))
         return false;
      if(ArrayResize(m_orders, count) != count)
         return false;
      if(count > 0)
         ArrayCopy(m_orders, orders);
      m_balance = balance;
      m_next_id = nextId;
      m_closed = closed;
      SetClassification(strategy, setup);
      return true;
     }

   void EndRun()
     {
      if(m_log != INVALID_HANDLE)
         FileClose(m_log);
      m_log = INVALID_HANDLE;
     }

   void Reset(const double balance)
     {
      EndRun();
      ArrayResize(m_orders, 0);
      m_balance = balance;
      m_next_id = 1;
      m_closed = 0;
     }

   void Configure(const double value, const double lotStep, const double minLot, const double maxLot,
                  const double commission, const double slippage)
     {
      m_value = value;
      m_lot_step = lotStep;
      m_min_lot = minLot;
      m_max_lot = maxLot;
      m_commission = MathMax(0.0, commission);
      m_slippage = MathMax(0.0, slippage);
     }

   double Balance() const { return m_balance; }
   int ActiveCount() const { return ArraySize(m_orders); }
   int ClosedCount() const { return m_closed; }

   bool GetActiveOrder(const int index, SReplayOrder &order) const
     {
      if(index < 0 || index >= ActiveCount())
         return false;
      order = m_orders[index];
      return true;
     }

   int FindActiveOrder(const int id) const
     {
      for(int i = 0; i < ActiveCount(); i++)
         if(m_orders[i].id == id)
            return i;
      return -1;
     }

   bool Latest(SReplayOrder &order) const
     {
      return GetActiveOrder(ActiveCount() - 1, order);
     }

   double Equity(const double bid, const double ask) const
     {
      double equity = m_balance;
      for(int i = 0; i < ActiveCount(); i++)
        {
         if(m_orders[i].pending)
            continue;
         double delta = m_orders[i].buy ? bid - m_orders[i].entry : m_orders[i].entry - ask;
         equity += (delta * m_value - m_commission) * m_orders[i].lots;
        }
      return equity;
     }

   string Preview(const bool pending, const double entry, const double sl, const double bid, const double ask,
                 const double riskPct, const double rr, const int digits, SReplayOrder &order) const
     {
      if(bid <= 0 || ask < bid || m_value <= 0 || m_lot_step <= 0 || m_min_lot <= 0 || m_max_lot < m_min_lot)
         return "Replay quote or symbol sizing unavailable";
      if(riskPct <= 0 || riskPct > 100 || rr <= 0 || m_balance <= 0)
         return "Invalid risk, R/R or balance";

      order.id = m_next_id;
      order.pending = pending;
      double mid = (bid + ask) * 0.5;
      double reference = pending ? entry : mid;
      order.sl = NormalizeDouble(sl, digits);
      order.buy = order.sl < reference;
      order.entry = pending ? NormalizeDouble(entry, digits) :
                    NormalizeDouble(order.buy ? ask + m_slippage : bid - m_slippage, digits);
      order.kind = REPLAY_MARKET;
      if(pending)
        {
         double quote = order.buy ? ask : bid;
         if(order.entry == mid)
            return "Choose a pending entry away from the mid price";
         order.kind = (order.buy == (order.entry < mid)) ? REPLAY_LIMIT : REPLAY_STOP;
         bool triggerAbove = order.buy == (order.kind == REPLAY_STOP);
         if(triggerAbove ? order.entry <= quote : order.entry >= quote)
            return "Pending entry must be beyond the execution quote";
        }
      if((order.buy && (order.sl >= order.entry || (!pending && order.sl >= bid))) ||
         (!order.buy && (order.sl <= order.entry || (!pending && order.sl <= ask))))
         return "SL must be beyond the executable price";
      double distance = MathAbs(order.entry - order.sl);
      order.tp = NormalizeDouble(order.entry + (order.buy ? 1.0 : -1.0) * distance * rr, digits);
      if(order.tp == order.entry)
         return "Target is below price precision";
      double riskPerLot = (distance + m_slippage) * m_value + m_commission;
      double rawLots = MathMin(m_max_lot, m_balance * riskPct * 0.01 / riskPerLot);
      order.lots = NormalizeDouble(MathFloor(rawLots / m_lot_step) * m_lot_step, 8);
      if(order.lots < m_min_lot)
         return "Calculated lot is below symbol minimum";

      return "";
     }

   string Submit(const bool pending, const double entry, const double sl, const double bid, const double ask,
                 const double riskPct, const double rr, const int digits, const datetime time, const string tagNote = "")
     {
      SReplayOrder order;
      string error = Preview(pending, entry, sl, bid, ask, riskPct, rr, digits, order);
      if(error != "")
         return error;
      if(!OpenSessionCsv(false))
         return "CSV already exists or cannot open. Resume the session or use a new name.";
      int n = ActiveCount();
      if(ArrayResize(m_orders, n + 1) != n + 1)
         return "Cannot allocate virtual order";
      m_orders[n] = order;
      m_next_id++;
      Log(pending ? "PENDING" : "OPEN", order, time, order.entry, 0.0, tagNote);
      return order.buy ? "Virtual BUY registered" : "Virtual SELL registered";
     }

   bool ModifyOrder(const int id, const bool target, const double price, const double bid, const double ask,
                    const datetime time)
     {
      int index = FindActiveOrder(id);
      if(index < 0 || m_orders[index].pending || bid <= 0 || ask < bid)
         return false;
      SReplayOrder order = m_orders[index];
      double quote = order.buy ? bid : ask;
      if(target ? (order.buy ? price <= quote : price >= quote) :
                  (order.buy ? price >= quote : price <= quote))
         return false;
      if(target)
         order.tp = price;
      else
         order.sl = price;
      m_orders[index] = order;
      Log(target ? "MODIFY_TP" : "MODIFY_SL", order, time, price, 0.0, "");
      return true;
     }

   bool HalfCloseOrder(const int id, const datetime time, const double bid, const double ask)
     {
      int index = FindActiveOrder(id);
      if(index < 0 || m_orders[index].pending || bid <= 0.0 || ask < bid || m_lot_step <= 0)
         return false;
      SReplayOrder closed = m_orders[index];
      closed.lots = NormalizeDouble(MathFloor((closed.lots * 0.5 + 1e-10) / m_lot_step) * m_lot_step, 8);
      double remaining = NormalizeDouble(m_orders[index].lots - closed.lots, 8);
      if(closed.lots < m_min_lot || remaining < m_min_lot)
         return false;
      double price = closed.buy ? bid - m_slippage : ask + m_slippage;
      double pnl = ((price - closed.entry) * (closed.buy ? 1.0 : -1.0) * m_value - m_commission) * closed.lots;
      m_orders[index].lots = remaining;
      m_balance += pnl;
      Log("PARTIAL_CLOSE", closed, time, price, pnl, "HALF");
      return true;
     }

   void CloseOrder(const int id, const datetime time, const double bid, const double ask)
     {
      int index = FindActiveOrder(id);
      if(index < 0)
         return;
      SReplayOrder order = m_orders[index];
      if(order.pending)
        {
         Log("CANCEL", order, time, 0.0, 0.0, "");
         Remove(index);
        }
      else if(bid > 0 && ask >= bid)
         Close(index, time, order.buy ? bid - m_slippage : ask + m_slippage, "MANUAL");
     }

   void ProcessBar(const SSimBar &bar, const double spread, const datetime closeTime)
     {
      for(int i = ActiveCount() - 1; i >= 0; i--)
        {
         SReplayOrder order = m_orders[i];
         double exitOffset = order.buy ? 0.0 : spread;
         double exitOpen = bar.open + exitOffset;
         double high = bar.high + exitOffset;
         double low = bar.low + exitOffset;
         bool enteredIntrabar = false;
         if(order.pending)
           {
            double offset = order.buy ? spread : 0.0;
            bool triggerAbove = order.buy == (order.kind == REPLAY_STOP);
            if(triggerAbove ? bar.high + offset < order.entry : bar.low + offset > order.entry)
               continue;
            double openQuote = bar.open + offset;
            enteredIntrabar = triggerAbove ? openQuote < order.entry : openQuote > order.entry;
            if(!enteredIntrabar)
               order.entry = openQuote;
            if(order.kind == REPLAY_STOP)
               order.entry += order.buy ? m_slippage : -m_slippage;
            order.pending = false;
            m_orders[i] = order;
            Log("FILL", order, closeTime, order.entry, 0.0, enteredIntrabar ? "INTRABAR" : "AT_OPEN");
           }

         bool sl = order.buy ? low <= order.sl : high >= order.sl;
         bool tp = order.buy ? high >= order.tp : low <= order.tp;
         bool openSL = !enteredIntrabar && (order.buy ? exitOpen <= order.sl : exitOpen >= order.sl);
         bool openTP = !enteredIntrabar && (order.buy ? exitOpen >= order.tp : exitOpen <= order.tp);
         if(openSL || (!openTP && sl))
            Close(i, closeTime, (openSL ? exitOpen : order.sl) + (order.buy ? -m_slippage : m_slippage),
                  openSL ? "SL_AT_OPEN" : (tp || enteredIntrabar ? "AMBIGUOUS_SL_FIRST" : "SL"));
         else if(openTP || (tp && !enteredIntrabar))
            Close(i, closeTime, openTP ? exitOpen : order.tp, "TP");
         else if(tp)
           {
            double exitClose = bar.close + exitOffset;
            if(order.buy ? exitClose >= order.tp : exitClose <= order.tp)
               Close(i, closeTime, order.tp, "TP_CONFIRMED_BY_CLOSE");
            else
               Log("AMBIGUOUS", order, closeTime, order.tp, 0.0, "ENTRY_TP_ORDER_UNKNOWN");
           }
        }
     }
  };

#endif
