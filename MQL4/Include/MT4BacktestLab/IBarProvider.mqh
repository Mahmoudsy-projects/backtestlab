//+------------------------------------------------------------------+
//|                                                 IBarProvider.mqh |
//|          Strict Time-Bounded Bar & Price Interface (simTime)     |
//+------------------------------------------------------------------+
#property strict

#include "Defines.mqh"

struct SClosedEmaPoint { datetime time; double value; };

class CBarProviderBase
  {
public:
   virtual ~CBarProviderBase() {}

   virtual datetime GetSimTime() const = 0;
   virtual int      GetBarCount(const ENUM_TIMEFRAMES tf) const = 0;
   virtual bool     GetBar(const ENUM_TIMEFRAMES tf, const int shift, SSimBar &outBar) const = 0;
   virtual void GetMarketLevelsAt(const datetime time, SMarketLevels &levels) const { ZeroMemory(levels); }
   virtual void GetClosedMarketRange(const datetime from, const datetime to, SMarketRange &range) const
     {
      ZeroMemory(range);
     }
   virtual int CopyClosedEma(const ENUM_TIMEFRAMES tf, const int period, const datetime first,
                             const datetime last, SClosedEmaPoint &points[]) { return 0; }
   virtual double   GetCurrentBid() const = 0;
   virtual double   GetCurrentAsk() const = 0;
   virtual int      GetEffectiveSpreadPoints() const = 0;
  };
