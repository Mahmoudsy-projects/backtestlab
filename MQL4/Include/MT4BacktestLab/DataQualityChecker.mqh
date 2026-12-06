#property strict

#include "Defines.mqh"

class CDataQualityChecker
  {
public:
   static bool InspectCoverage(const string symbol, const ENUM_TIMEFRAMES tf, const int maxBars,
                               const int contextDays, const int contextBars, string &coverage, string &suggestion,
                               datetime &oldest, datetime &suggestedStart)
     {
      oldest = 0;
      suggestedStart = 0;
      coverage = "";
      suggestion = "";
      if(!IsLabTimeframe(tf))
         return false;

      int seconds = PeriodSeconds(tf);
      datetime latest[];
      if(CopyTime(symbol, tf, TimeCurrent() - seconds, 1, latest) != 1)
         return false;
      int latestShift = iBarShift(symbol, tf, latest[0], true);
      int bars = iBars(symbol, tf);
      int terminalMax = (int)TerminalInfoInteger(TERMINAL_MAXBARS);
      if(terminalMax > 0)
         bars = MathMin(bars, terminalMax);
      if(latestShift < 0 || latestShift >= bars)
         return false;

      oldest = iTime(symbol, tf, bars - 1);
      datetime lastClose = latest[0] + seconds;
      int budget = bars - latestShift;
      if(maxBars > 0)
        {
         int reserved = LabContextBarLimit(tf, contextDays, contextBars, maxBars);
         budget = MathMin(budget, maxBars - reserved);
        }
      datetime budgetStart = iTime(symbol, tf, latestShift + budget - 1);
      if(oldest <= 0 || budgetStart <= 0)
         return false;

      datetime targetStart = (datetime)MathMax(budgetStart, lastClose - 365 * 86400);
      int targetShift = iBarShift(symbol, tf, targetStart, false);
      suggestedStart = iTime(symbol, tf, MathMax(latestShift, targetShift));
      if(suggestedStart < targetStart && targetShift > latestShift)
         suggestedStart = iTime(symbol, tf, targetShift - 1);
      if(suggestedStart < budgetStart || suggestedStart > latest[0])
         suggestedStart = budgetStart;

      coverage = StringFormat("Available %s %s: %s to %s (MT4 time)",
                              symbol, LabTimeframeName(tf),
                              TimeToString(oldest, TIME_DATE | TIME_MINUTES),
                              TimeToString(lastClose, TIME_DATE | TIME_MINUTES));
      suggestion = StringFormat("Suggested: %s to %s (up to 365 days, subject to bar limit)",
                                TimeToString(suggestedStart, TIME_DATE | TIME_MINUTES),
                                TimeToString(lastClose, TIME_DATE | TIME_MINUTES));
      return true;
     }

   static string Describe(const ENUM_TIMEFRAMES baseTf, const SSimBar &bars[], const int count)
     {
      if(count == 0)
         return "No closed base bars in the requested range. Check symbol history and session dates.";

      int seconds = PeriodSeconds(baseTf);
      int gaps = 0;
      int largestGapMinutes = 0;
      int irregular = 0;
      for(int i = 0; i < count; i++)
        {
         if(bars[i].high < MathMax(bars[i].open, bars[i].close) ||
            bars[i].low > MathMin(bars[i].open, bars[i].close))
            irregular++;
         if(i == 0)
            continue;
         int missingMinutes = (int)((bars[i].time - bars[i - 1].time - seconds) / 60);
         if(missingMinutes > 0)
           {
            gaps++;
            largestGapMinutes = MathMax(largestGapMinutes, missingMinutes);
           }
        }
      return StringFormat("Base %s | %d-min closed OHLC | %s to %s | gaps %d (max %d min incl. closures) | OHLC errors %d",
                          LabTimeframeName(baseTf), seconds / 60,
                          TimeToString(bars[0].time, TIME_DATE | TIME_MINUTES),
                          TimeToString(bars[count - 1].time + seconds, TIME_DATE | TIME_MINUTES),
                          gaps, largestGapMinutes, irregular);
     }
  };
