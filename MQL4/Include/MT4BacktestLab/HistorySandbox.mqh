#property strict

#include "IBarProvider.mqh"
#include "DataQualityChecker.mqh"

class CHistorySandbox : public CBarProviderBase
  {
private:
   SSimBar           m_bars[];
   int               m_count;
   SClosedEmaPoint   m_ema[];
   int               m_ema_period, m_ema_seconds, m_ema_next, m_ema_count;
   double            m_ema_value;
   datetime          m_ema_clock;
   int               m_cursor;
   datetime          m_start_time;
   datetime          m_history_coverage_start;
   datetime          m_sim_time;
   ENUM_TIMEFRAMES   m_base_tf;
   int               m_base_seconds;
   int               m_digits;
   double            m_point;
   int               m_fixed_spread;
   bool              m_use_bar_spread;

   static datetime PeriodStart(const datetime time, const int seconds)
     {
      return (datetime)((long)time - (long)time % seconds);
     }

   datetime CloseTime(const int index) const
     {
      return m_bars[index].time + m_base_seconds;
     }

   int LastOpenAtOrBefore(const datetime time) const
     {
      int lo = 0;
      int hi = m_count;
      while(lo < hi)
        {
         int mid = lo + (hi - lo) / 2;
         if(m_bars[mid].time <= time)
            lo = mid + 1;
         else
            hi = mid;
        }
      return lo - 1;
     }

   void ScanMarketRange(const datetime start, const int last, SMarketRange &range) const
     {
      if(last < 0 || m_bars[last].time < start)
         return;

      range.valid = true;
      range.high = m_bars[last].high;
      range.low = m_bars[last].low;
      for(int i = last - 1; i >= 0 && m_bars[i].time >= start; i--)
        {
         range.high = MathMax(range.high, m_bars[i].high);
         range.low = MathMin(range.low, m_bars[i].low);
        }
     }

   void ReadPreviousMarketPeriod(const datetime time, const int cursor, const bool weekly,
                                 SMarketRange &previous) const
     {
      datetime start = LabMarketPeriodStart(time, weekly);

      int previousLast = MathMin(cursor, LastOpenAtOrBefore(start - m_base_seconds));
      if(previousLast >= 0)
        {
         datetime previousStart = LabMarketPeriodStart(m_bars[previousLast].time, weekly);
         if(m_history_coverage_start <= previousStart)
            ScanMarketRange(previousStart, previousLast, previous);
        }
     }

public:
   CHistorySandbox()
     {
      m_ema_period = 0;
      m_count = 0;
      m_cursor = -1;
      m_start_time = 0;
      m_history_coverage_start = 0;
      m_sim_time = 0;
      m_base_tf = PERIOD_M1;
      m_base_seconds = 60;
      m_digits = _Digits;
      m_point = _Point;
      m_fixed_spread = 20;
      m_use_bar_spread = false;
     }

   bool Initialize(const string symbol, const ENUM_TIMEFRAMES baseTf,
                   const datetime startTime, const datetime endTime, const int maxBars,
                   const int spreadPoints, const bool useBarSpread, const int contextDays, const int contextBars,
                   const datetime oldestAvailable = 0)
     {
      if(!IsLabTimeframe(baseTf))
         return false;
      m_ema_period = 0;
      m_count = 0;
      m_cursor = -1;
      m_base_tf = baseTf;
      m_base_seconds = PeriodSeconds(baseTf);
      m_digits = (int)MarketInfo(symbol, MODE_DIGITS);
      m_point = MarketInfo(symbol, MODE_POINT);
      if(m_point <= 0.0)
        {
         m_digits = _Digits;
         m_point = _Point;
        }
      m_fixed_spread = MathMax(0, spreadPoints);
      m_use_bar_spread = useBarSpread;

      datetime latestClose = (datetime)MathMin(endTime, TimeCurrent());
      datetime latestOpen = latestClose - m_base_seconds;
      if(latestOpen < startTime)
         return false;

      MqlRates replay[];
      ArraySetAsSeries(replay, false);
      int replayCount = CopyRates(symbol, baseTf, startTime, latestOpen, replay);
      if(replayCount <= 0)
         return false;

      MqlRates context[];
      ArraySetAsSeries(context, false);
      int limit = LabContextBarLimit(baseTf, contextDays, contextBars, maxBars);
      int contextCount = 0;
      int contextOffset = 0;
      datetime contextStart = replay[0].time;
      if(limit > 0)
        {
         long daysStart = (long)startTime - (long)contextDays * 86400;
         datetime previousMonday = LabMarketPeriodStart(startTime, true) - 7 * 86400;
         contextStart = (datetime)MathMax(oldestAvailable, MathMin(daysStart, (long)previousMonday));
         datetime lastContextOpen = startTime - m_base_seconds;
         int copied = 0;
         if(contextStart <= lastContextOpen)
            copied = CopyRates(symbol, baseTf, contextStart, lastContextOpen, context);
         if(copied > 0)
           {
            contextCount = MathMin(copied, limit);
            contextOffset = copied - contextCount;
           }
        }
      if(maxBars > 0)
         replayCount = MathMin(replayCount, maxBars - contextCount);
      int total = contextCount + replayCount;
      if(ArrayResize(m_bars, total) != total)
         return false;

      for(int i = 0; i < total; i++)
        {
         MqlRates rate;
         if(i < contextCount)
            rate = context[contextOffset + i];
         else
            rate = replay[i - contextCount];

         if(i > 0 && rate.time < CloseTime(i - 1))
            return false;

         m_bars[i].time = rate.time;
         m_bars[i].open = rate.open;
         m_bars[i].high = rate.high;
         m_bars[i].low = rate.low;
         m_bars[i].close = rate.close;
         m_bars[i].tick_volume = rate.tick_volume;
         m_bars[i].spread = rate.spread;
         m_bars[i].real_volume = rate.real_volume;
        }

      m_count = total;
      m_history_coverage_start = (contextCount > 0 && contextOffset == 0) ? contextStart : m_bars[0].time;
      m_start_time = startTime;
      Print("[MT4BL] Context loaded ", contextCount, " ", LabTimeframeName(baseTf),
            " bars | requested context days=", contextDays,
            " | replay starts=", TimeToString(m_start_time, TIME_DATE | TIME_MINUTES));
      return ResetToSessionStart();
     }

   string DescribeData() const { return CDataQualityChecker::Describe(m_base_tf, m_bars, m_count); }

   bool SupportsTimeframe(const ENUM_TIMEFRAMES tf) const
     {
      return IsLabTimeframe(tf) && PeriodSeconds(tf) >= m_base_seconds;
     }

   bool SetSimTime(const datetime time)
     {
      if(m_count == 0 || time < m_start_time || time > CloseTime(m_count - 1))
         return false;
      m_sim_time = time;
      m_cursor = LastOpenAtOrBefore(time - m_base_seconds);
      return true;
     }

   bool ResetToSessionStart() { return SetSimTime(m_start_time); }

   bool StepBaseBar()
     {
      if(m_cursor + 1 >= m_count)
         return false;
      return SetSimTime(CloseTime(m_cursor + 1));
     }

   bool StepTimeframeBar(const ENUM_TIMEFRAMES tf)
     {
      if(tf == m_base_tf)
         return StepBaseBar();
      if(!SupportsTimeframe(tf) || m_cursor + 1 >= m_count)
         return false;
      int seconds = PeriodSeconds(tf);
      datetime period = PeriodStart(m_bars[m_cursor + 1].time, seconds);
      datetime boundary = period + seconds;
      int lastInPeriod = LastOpenAtOrBefore(boundary - m_base_seconds);
      return SetSimTime(CloseTime(lastInPeriod));
     }

   virtual void GetClosedMarketRange(const datetime from, const datetime to, SMarketRange &range) const override
     {
      ZeroMemory(range);
      if(from >= to || from < m_history_coverage_start || m_cursor < 0)
         return;
      int last = MathMin(m_cursor, LastOpenAtOrBefore(to - m_base_seconds));
      ScanMarketRange(from, last, range);
     }

   virtual void GetMarketLevelsAt(const datetime time, SMarketLevels &levels) const override
     {
      ZeroMemory(levels);
      datetime cutoff = time < m_sim_time ? time : m_sim_time;
      int cursor = MathMin(m_cursor, LastOpenAtOrBefore(cutoff - m_base_seconds));
      if(cursor < 0)
         return;
      ReadPreviousMarketPeriod(cutoff, cursor, false, levels.previous_day);
      ReadPreviousMarketPeriod(cutoff, cursor, true, levels.previous_week);
     }

   bool GetClosedBaseBar(const int index, SSimBar &bar, double &spread, datetime &closeTime) const
     {
      if(index < 0 || index > m_cursor)
         return false;
      bar = m_bars[index];
      int points = m_use_bar_spread && bar.spread > 0 ? bar.spread : m_fixed_spread;
      spread = points * m_point;
      closeTime = CloseTime(index);
      return true;
     }

   int GetPriceDigits() const { return m_digits; }
   int GetCursorIndex() const { return m_cursor; }
   virtual datetime GetSimTime() const override { return m_sim_time; }

   virtual int GetBarCount(const ENUM_TIMEFRAMES tf) const override
     {
      if(m_cursor < 0 || !SupportsTimeframe(tf))
         return 0;
      int seconds = PeriodSeconds(tf);
      datetime first = PeriodStart(m_bars[0].time, seconds);
      datetime last = PeriodStart(m_bars[m_cursor].time, seconds);
      return (int)((last - first) / seconds) + 1;
     }

   virtual bool GetBar(const ENUM_TIMEFRAMES tf, const int shift, SSimBar &outBar) const override
     {
      if(shift < 0 || shift >= GetBarCount(tf))
         return false;

      int seconds = PeriodSeconds(tf);
      datetime start = (datetime)((long)PeriodStart(m_bars[m_cursor].time, seconds) - (long)shift * seconds);
      int last = MathMin(m_cursor, LastOpenAtOrBefore(start + seconds - m_base_seconds));
      if(last < 0 || m_bars[last].time < start)
         return false;

      outBar = m_bars[last];
      outBar.time = start;
      for(int i = last - 1; i >= 0 && m_bars[i].time >= start; i--)
        {
         outBar.open = m_bars[i].open;
         outBar.high = MathMax(outBar.high, m_bars[i].high);
         outBar.low = MathMin(outBar.low, m_bars[i].low);
         outBar.tick_volume += m_bars[i].tick_volume;
         outBar.real_volume += m_bars[i].real_volume;
        }
      return true;
     }

   virtual int CopyClosedEma(const ENUM_TIMEFRAMES tf, const int period, const datetime first,
                             const datetime last, SClosedEmaPoint &points[]) override
     {
      if(period <= 0 || m_cursor < 0 || !SupportsTimeframe(tf))
         return 0;
      int seconds = PeriodSeconds(tf);
      if(m_ema_period != period || m_ema_seconds != seconds || m_sim_time < m_ema_clock)
        {
         ArrayFree(m_ema);
         m_ema_period = period;
         m_ema_seconds = seconds;
         m_ema_next = 0;
         m_ema_count = 0;
         m_ema_value = 0;
        }
      m_ema_clock = m_sim_time;
      double alpha = 2.0 / (period + 1.0);
      while(m_ema_next <= m_cursor)
        {
         datetime bucket = PeriodStart(m_bars[m_ema_next].time, seconds);
         datetime end = bucket + seconds;
         if(end > m_sim_time)
            break;

         int i = m_ema_next;
         while(i < m_cursor && m_bars[i + 1].time < end)
            i++;
         double close = m_bars[i].close;
         if(m_ema_count + 1 < period)
            m_ema_value += close;
         else
           {
            int n = ArraySize(m_ema);
            if(ArrayResize(m_ema, n + 1, 1024) != n + 1)
               return 0;
            m_ema_value = m_ema_count + 1 == period ?
                          (m_ema_value + close) / period : m_ema_value + alpha * (close - m_ema_value);
            m_ema[n].time = bucket;
            m_ema[n].value = m_ema_value;
           }
         m_ema_count++;
         m_ema_next = i + 1;
        }

      int lo = 0, hi = ArraySize(m_ema);
      while(lo < hi)
        {
         int middle = (lo + hi) / 2;
         if(m_ema[middle].time < first)
            lo = middle + 1;
         else
            hi = middle;
        }
      int endIndex = lo;
      while(endIndex < ArraySize(m_ema) && m_ema[endIndex].time <= last)
         endIndex++;
      int count = endIndex - lo;
      if(count <= 0 || ArrayResize(points, count) != count)
         return 0;
      return ArrayCopy(points, m_ema, 0, lo, count);
     }

   void SetFixedSpread(const int spreadPoints) { m_fixed_spread = MathMax(0, spreadPoints); }
   int GetFixedSpreadPoints() const { return m_fixed_spread; }

   virtual int GetEffectiveSpreadPoints() const override
     {
      if(m_use_bar_spread && m_cursor >= 0 && m_bars[m_cursor].spread > 0)
         return m_bars[m_cursor].spread;
      return m_fixed_spread;
     }

   virtual double GetCurrentBid() const override
     {
      return m_cursor >= 0 ? NormalizeDouble(m_bars[m_cursor].close, m_digits) : 0.0;
     }

   virtual double GetCurrentAsk() const override
     {
      if(m_cursor < 0)
         return 0.0;
      return NormalizeDouble(m_bars[m_cursor].close + GetEffectiveSpreadPoints() * m_point, m_digits);
     }
  };
