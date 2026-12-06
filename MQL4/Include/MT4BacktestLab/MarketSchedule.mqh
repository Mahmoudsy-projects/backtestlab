#ifndef MT4BL_MARKET_SCHEDULE_MQH
#define MT4BL_MARKET_SCHEDULE_MQH

#include "Defines.mqh"

enum ENUM_LAB_KEY_TIME_MODE
  {
   LAB_KEY_TIME_OFF,
   LAB_KEY_TIME_FULL,
   LAB_KEY_TIME_COMPACT,
   LAB_KEY_TIME_WINDOW
  };

enum ENUM_LAB_SESSION_MODE
  {
   LAB_SESSION_OFF,
   LAB_SESSION_COMPACT,
   LAB_SESSION_EXPANDED
  };

enum ENUM_LAB_MARKET
  {
   LAB_MARKET_TOKYO,
   LAB_MARKET_LONDON,
   LAB_MARKET_NY,
   LAB_MARKET_FRANKFURT,
   LAB_MARKET_SYDNEY
  };

#define LAB_KEY_TIME_COUNT 16
#define LAB_KEY_TIME_MAIN_COUNT 8

struct SKeyTimeMarker
  {
   datetime utc;
   datetime broker_time;
   int index;
  };

struct SMarketScheduleSettings
  {
   int start[3], finish[3], broker_offset;
   ENUM_LAB_BROKER_DST broker_dst;
  };

class CMarketSchedule
  {
private:
   int m_start[3];
   int m_finish[3];
   int m_broker_offset;
   ENUM_LAB_BROKER_DST m_broker_dst;

   static datetime MonthStart(const int year, const int month)
     {
      MqlDateTime value;
      ZeroMemory(value);
      value.year = year;
      value.mon = month;
      value.day = 1;
      return StructToTime(value);
     }

   static datetime FirstSunday(const datetime first)
     {
      return first + ((7 - TimeDayOfWeek(first)) % 7) * 86400;
     }

   static datetime LastSunday(const datetime nextMonth)
     {
      datetime last = nextMonth - 86400;
      return last - TimeDayOfWeek(last) * 86400;
     }

   static bool IsSummer(const datetime utc, const ENUM_LAB_BROKER_DST rule)
     {
      int year = TimeYear(utc);
      if(rule == LAB_DST_US && year >= 1987)
        {
         bool modern = year >= 2007;
         datetime start = FirstSunday(MonthStart(year, modern ? 3 : 4));
         if(modern)
            start += 7 * 86400;
         datetime finish = modern ? FirstSunday(MonthStart(year, 11)) : LastSunday(MonthStart(year, 11));
         return utc >= start + 7 * 3600 && utc < finish + 6 * 3600;
        }
      if(rule == LAB_DST_UK && year >= 2002)
         return utc >= LastSunday(MonthStart(year, 4)) + 3600 &&
                utc < LastSunday(MonthStart(year, 11)) + 3600;
      return false;
     }

   datetime BrokerTime(const datetime utc) const
     {
      return utc + m_broker_offset * 60 + (IsSummer(utc, m_broker_dst) ? 3600 : 0);
     }

   static bool IsSydneySummer(const datetime utc)
     {
      int year = TimeYear(utc);
      datetime finish = FirstSunday(MonthStart(year, 4)) - 8 * 3600;
      datetime start = FirstSunday(MonthStart(year, 10)) - 8 * 3600;
      return utc < finish || utc >= start;
     }

   static datetime MarketUtc(const ENUM_LAB_MARKET market, const datetime local)
     {
      if(market == LAB_MARKET_TOKYO)
         return local - 9 * 3600;
      if(market == LAB_MARKET_SYDNEY)
        {
         datetime utc = local - 10 * 3600;
         return utc - (IsSydneySummer(utc) ? 3600 : 0);
        }
      int standard = market == LAB_MARKET_NY ? -5 * 3600 : (market == LAB_MARKET_FRANKFURT ? 3600 : 0);
      ENUM_LAB_BROKER_DST rule = market == LAB_MARKET_NY ? LAB_DST_US : LAB_DST_UK;
      datetime utc = local - standard;
      return utc - (IsSummer(utc, rule) ? 3600 : 0);
     }

   datetime BrokerUtc(const datetime local) const
     {
      datetime standard = local - m_broker_offset * 60;
      datetime summer = standard - 3600;
      return BrokerTime(summer) == local ? summer : standard;
     }

   static int ParseClock(const string clock)
     {
      if(StringLen(clock) != 5 || StringGetCharacter(clock, 2) != ':')
         return -1;
      for(int i = 0; i < 5; i++)
        {
         if(i == 2)
            continue;
         ushort digit = StringGetCharacter(clock, i);
         if(digit < '0' || digit > '9')
            return -1;
        }
      int hh = (int)StringToInteger(StringSubstr(clock, 0, 2));
      int mm = (int)StringToInteger(StringSubstr(clock, 3, 2));
      if(hh > 23 || mm > 59)
         return -1;
      return hh * 60 + mm;
     }

   void SetWindow(const int session, const string from, const string to)
     {
      m_start[session] = ParseClock(from);
      m_finish[session] = ParseClock(to);
      if(m_start[session] < 0 || m_finish[session] < 0 || m_start[session] == m_finish[session])
         Print("[MT4BL] Session disabled: ", SessionName(session),
               ". Enter distinct start/end times in HH:MM format.");
     }

public:
   void ExportSettings(SMarketScheduleSettings &settings) const
     {
      for(int i = 0; i < 3; i++)
        {
         settings.start[i] = m_start[i];
         settings.finish[i] = m_finish[i];
        }
      settings.broker_offset = m_broker_offset;
      settings.broker_dst = m_broker_dst;
     }

   void ApplySettings(const SMarketScheduleSettings &settings)
     {
      for(int i = 0; i < 3; i++)
        {
         m_start[i] = settings.start[i];
         m_finish[i] = settings.finish[i];
        }
      m_broker_offset = settings.broker_offset;
      m_broker_dst = settings.broker_dst;
     }

   void Configure(const int brokerOffset, const ENUM_LAB_BROKER_DST brokerDst,
                  const string tokyoFrom, const string tokyoTo, const string londonFrom,
                  const string londonTo, const string nyFrom, const string nyTo)
     {
      m_broker_offset = brokerOffset;
      m_broker_dst = brokerDst;
      SetWindow(0, tokyoFrom, tokyoTo);
      SetWindow(1, londonFrom, londonTo);
      SetWindow(2, nyFrom, nyTo);
     }

   string SessionName(const int session) const
     {
      if(session == 0)
         return "Tokyo";
      if(session == 1)
         return "London";
      return "New York";
     }

   bool ResolveSession(const int session, const datetime date, datetime &from, datetime &to) const
     {
      int weekday = TimeDayOfWeek(date);
      if(weekday == 0 || weekday == 6 || m_start[session] < 0 || m_finish[session] < 0 ||
         m_start[session] == m_finish[session])
         return false;

      datetime localFrom = date + m_start[session] * 60;
      datetime localTo = date + m_finish[session] * 60;
      if(localTo < localFrom)
         localTo += 86400;
      from = BrokerTime(MarketUtc((ENUM_LAB_MARKET)session, localFrom));
      to = BrokerTime(MarketUtc((ENUM_LAB_MARKET)session, localTo));
      return to > from;
     }

   void ResolveKeyTime(const int index, const datetime marketDate, SKeyTimeMarker &marker) const
     {
      // Market-local schedule from Risk Manager MT4 v112 (RM_Tools.mqh).
      int hours[LAB_KEY_TIME_COUNT] = {17,9,10,8,8,9,11,13,13,16,19,8,14,16,17,18};
      int minutes[LAB_KEY_TIME_COUNT] = {0,0,0,0,0,30,0,0,0,0,0,30,0,0,0,0};
      ENUM_LAB_MARKET markets[LAB_KEY_TIME_COUNT] =
        {
         LAB_MARKET_NY, LAB_MARKET_TOKYO, LAB_MARKET_TOKYO, LAB_MARKET_FRANKFURT,
         LAB_MARKET_LONDON, LAB_MARKET_NY, LAB_MARKET_NY, LAB_MARKET_NY,
         LAB_MARKET_TOKYO, LAB_MARKET_SYDNEY, LAB_MARKET_TOKYO, LAB_MARKET_NY,
         LAB_MARKET_NY, LAB_MARKET_NY, LAB_MARKET_LONDON, LAB_MARKET_TOKYO
        };
      datetime date = index == 0 ? marketDate - 86400 : marketDate;
      marker.utc = MarketUtc(markets[index], date + (hours[index] * 60 + minutes[index]) * 60);
      marker.broker_time = BrokerTime(marker.utc);
      marker.index = index;
     }

   void ResolveKeyTimeWindow(const datetime brokerTime, SKeyTimeMarker &elapsed, SKeyTimeMarker &upcoming) const
     {
      ZeroMemory(elapsed);
      ZeroMemory(upcoming);
      datetime utc = BrokerUtc(brokerTime);
      datetime date = LabMarketPeriodStart(utc, false);

      for(int day = -2; day <= 2; day++)
        {
         for(int index = 0; index < LAB_KEY_TIME_COUNT; index++)
           {
            SKeyTimeMarker candidate;
            ResolveKeyTime(index, date + day * 86400, candidate);
            if(candidate.utc <= utc)
              {
               if(candidate.utc > elapsed.utc ||
                  (candidate.utc == elapsed.utc && candidate.index < elapsed.index))
                  elapsed = candidate;
              }
            else if(upcoming.utc == 0 || candidate.utc < upcoming.utc ||
                    (candidate.utc == upcoming.utc && candidate.index < upcoming.index))
               upcoming = candidate;
           }
        }
     }
  };

#endif
