//+------------------------------------------------------------------+
//|                                         ChartCanvasRenderer.mqh  |
//|   Direct Bitmap Canvas Renderer with Live Preview & Anchor Edit   |
//+------------------------------------------------------------------+
#property strict

#include <Canvas\Canvas.mqh>
#include "IBarProvider.mqh"
#include "MarketSchedule.mqh"
#include "VirtualExecution.mqh"

class CLabCanvas : public CCanvas
  {
public:
   void BlendSelection(const int left, const int top, const int right, const int bottom)
     {
      int x0 = MathMax(0, left);
      int y0 = MathMax(0, top);
      int x1 = MathMin(m_width - 1, right);
      int y1 = MathMin(m_height - 1, bottom);
      uint tint = ColorToARGB(C'87,166,238',255);
      for(int y = y0; y <= y1; y++)
        {
         int pixel = y * m_width + x0;
         for(int x = x0; x <= x1; x++, pixel++)
           {
            uint background = m_pixels[pixel];
            uint rb = (((background & 0x00FF00FF) * 3 + (tint & 0x00FF00FF)) >> 2) & 0x00FF00FF;
            uint g = (((background & 0x0000FF00) * 3 + (tint & 0x0000FF00)) >> 2) & 0x0000FF00;
            m_pixels[pixel] = 0xFF000000 | rb | g;
           }
        }
     }
  };

struct SChartZoomState
  {
   int visible_bars;
   int right_offset;
   bool context_fit;
   datetime area_first;
   datetime area_last;
   bool area_following;
   int area_slots;
   bool price_locked;
   double min_price;
   double max_price;
   double price_factor;
  };

struct SReplayChartState
  {
   SChartZoomState zoom;
   bool context_enabled;
   int right_margin;
   int next_shape_id;
   int shape_count;
  };

enum ENUM_TRADE_LINE { TRADE_ENTRY_LINE, TRADE_SL_LINE, TRADE_TP_LINE };

struct STradeLabelHit
  {
   int id, left, right, top, bottom;
   ENUM_TRADE_LINE line;
  };

class CChartCanvasRenderer
  {
private:
   long              m_chart_id;
   string            m_canvas_name;
   CLabCanvas        m_canvas;
   bool              m_canvas_created;
   uint              m_canvas_generation;

   int               m_width;
   int               m_height;
   int               m_visible_bars;
   bool              m_context_fit_enabled;
   bool              m_context_fit_active;
   int               m_right_offset_bars;
   double            m_price_zoom_factor;
   double            m_trade_entry, m_trade_sl, m_trade_tp;
   string            m_trade_label, m_trade_cursor;
   STradeLabelHit    m_trade_hits[];
   bool              m_price_locked;
   double            m_zoom_min_price;
   double            m_zoom_max_price;
   datetime          m_area_first;
   datetime          m_area_last;
   bool              m_area_following;
   int               m_area_slots;
   int               m_right_shift_bars;
   bool              m_area_dragging;
   int               m_area_x1;
   int               m_area_y1;
   int               m_area_x2;
   int               m_area_y2;
   SChartZoomState   m_zoom_history[];

   // Cached plot geometry
   int               m_left_pad;
   int               m_right_pad;
   int               m_top_pad;
   string            m_startup_data_summary;
   string            m_startup_suggestion;
   datetime          m_startup_data_time;
   datetime          m_market_view_time;
   SMarketLevels     m_market_view_levels;
   int               m_bottom_pad;
   int               m_plot_w;
   int               m_plot_h;
   double            m_min_p;
   double            m_max_p;
   double            m_step_x;
   datetime          m_view_start_time;
   int               m_tf_sec;
   int               m_half_body;

   SSimBar           m_drawn_bars[];
   int               m_drawn_count;
   int               m_drawn_right_offset;

   SSimShape         m_shapes[];
   int               m_shape_count;
   int               m_next_shape_id;
   int               m_selected_shape_idx;

   // 0=none, 1=move whole, 2=edit P1/T1, 3=edit P2/T2, 4=edit top-left corner, 5=edit bottom-right corner
   int               m_edit_mode;
   datetime          m_rr_move_time;
   double            m_rr_move_price;
   bool              m_is_dragging;
   bool              m_has_hover;
   int               m_hover_x;
   int               m_hover_y;
   datetime          m_hover_t;
   double            m_hover_p;

   bool              m_prev_show_ohlc;
   bool              m_prev_autoscroll;
   bool              m_prev_scale_fix;
   bool              m_chart_saved;
   long              m_prev_props[18];
   ENUM_CHART_PROPERTY_INTEGER m_props[18];
   bool              m_first_frame;

   datetime          m_last_sim_time;
   ENUM_TIMEFRAMES   m_last_tf;
   int               m_last_visible_bars;
   int               m_last_right_offset;
   double            m_last_zoom_factor;
   int               m_last_w;
   int               m_last_h;
   int               m_last_shape_count;
   int               m_last_selected_idx;

   double PriceToY(const double price, const double minP, const double maxP, const int topPad, const int plotH) const
     {
      double span = maxP - minP;
      if(span <= 0.0)
         span = 1.0;
      double ratio = (price - minP) / span;
      return (double)(topPad + plotH) - ratio * (double)plotH;
     }

   double YToPrice(const int y) const
     {
      if(m_plot_h <= 0 || m_max_p <= m_min_p)
         return m_min_p;
      double ratio = (double)(m_top_pad + m_plot_h - y) / (double)m_plot_h;
      return m_min_p + ratio * (m_max_p - m_min_p);
     }

   datetime XToTime(const int x) const
     {
      if(m_step_x <= 0.0 || m_view_start_time <= 0)
         return m_view_start_time;
      double slotPos = ((double)(x - m_left_pad)) / m_step_x;
      if(slotPos < 0.0)
         slotPos = 0.0;
      int slot = (int)MathFloor(slotPos);
      if(slot < m_drawn_count)
         return m_drawn_bars[slot].time;
      if(m_drawn_count > 0)
         return (datetime)((long)m_drawn_bars[m_drawn_count - 1].time +
                            (long)(slot - m_drawn_count + 1) * m_tf_sec);
      long secOffset = (long)slot * (long)MathMax(60, m_tf_sec);
      return (datetime)((long)m_view_start_time + secOffset);
     }

   int TimeToXCenter(const datetime t) const
     {
      if(m_step_x <= 0.0 || m_view_start_time <= 0)
         return m_left_pad;
      int sec = MathMax(60, m_tf_sec);
      double barIndex = ((double)((long)t - (long)m_view_start_time)) / (double)sec;
      if(m_drawn_count > 0 && t > m_drawn_bars[0].time)
        {
         int lo = 0;
         int hi = m_drawn_count - 1;
         while(lo < hi)
           {
            int mid = lo + (hi - lo + 1) / 2;
            if(m_drawn_bars[mid].time <= t)
               lo = mid;
            else
               hi = mid - 1;
           }
         long elapsed = (long)t - (long)m_drawn_bars[lo].time;
         long span = (lo + 1 < m_drawn_count) ?
                     (long)m_drawn_bars[lo + 1].time - (long)m_drawn_bars[lo].time : sec;
         barIndex = lo + (double)elapsed / (double)span;
        }
      return m_left_pad + (int)MathRound((barIndex + 0.5) * m_step_x);
     }

   int DistToSegmentPx(const int px, const int py, const int x1, const int y1, const int x2, const int y2) const
     {
      double dx = (double)(x2 - x1);
      double dy = (double)(y2 - y1);
      double len2 = dx * dx + dy * dy;
      if(len2 <= 0.0001)
         return (int)MathRound(MathSqrt((double)((px - x1) * (px - x1) + (py - y1) * (py - y1))));
      double t = (((double)(px - x1)) * dx + ((double)(py - y1)) * dy) / len2;
      if(t < 0.0) t = 0.0;
      if(t > 1.0) t = 1.0;
      double projX = (double)x1 + t * dx;
      double projY = (double)y1 + t * dy;
      return (int)MathRound(MathSqrt((double)(px - projX) * (double)(px - projX) + (double)(py - projY) * (double)(py - projY)));
     }

   void ComputeTrendSegmentCoords(const datetime t1, const double p1, const datetime t2, const double p2,
                                  const bool extendRight, int &outX1, int &outY1, int &outX2, int &outY2) const
     {
      outX1 = TimeToXCenter(t1);
      outY1 = (int)MathRound(PriceToY(p1, m_min_p, m_max_p, m_top_pad, m_plot_h));
      outX2 = TimeToXCenter(t2);
      outY2 = (int)MathRound(PriceToY(p2, m_min_p, m_max_p, m_top_pad, m_plot_h));

      if(extendRight && outX2 > outX1)
        {
         int rightEdgeX = m_left_pad + m_plot_w;
         double slope = (double)(outY2 - outY1) / (double)(outX2 - outX1);
         outX2 = rightEdgeX;
         outY2 = (int)MathRound((double)outY1 + slope * (double)(outX2 - outX1));
        }
     }

   bool ClipSegmentToPlot(int &x1, int &y1, int &x2, int &y2) const
     {
      int minX = m_left_pad;
      int maxX = m_left_pad + m_plot_w;
      int minY = m_top_pad;
      int maxY = m_top_pad + m_plot_h;

      double dx = (double)(x2 - x1);
      double dy = (double)(y2 - y1);
      double u0 = 0.0, u1 = 1.0;

      double p[4], q[4];
      p[0] = -dx; q[0] = (double)(x1 - minX);
      p[1] =  dx; q[1] = (double)(maxX - x1);
      p[2] = -dy; q[2] = (double)(y1 - minY);
      p[3] =  dy; q[3] = (double)(maxY - y1);

      for(int k = 0; k < 4; k++)
        {
         if(MathAbs(p[k]) < 0.0000001)
           {
            if(q[k] < 0.0)
               return false;
           }
         else
           {
            double r = q[k] / p[k];
            if(p[k] < 0.0)
              {
               if(r > u1) return false;
               if(r > u0) u0 = r;
              }
            else
              {
               if(r < u0) return false;
               if(r < u1) u1 = r;
              }
           }
        }

      int nx1 = (int)MathRound((double)x1 + u0 * dx);
      int ny1 = (int)MathRound((double)y1 + u0 * dy);
      int nx2 = (int)MathRound((double)x1 + u1 * dx);
      int ny2 = (int)MathRound((double)y1 + u1 * dy);
      x1 = nx1; y1 = ny1; x2 = nx2; y2 = ny2;
      return true;
     }

   bool EnsureCanvasObject(const int w, const int h)
     {
      if(w <= 40 || h <= 40)
         return false;

      if(m_canvas_created && ObjectFind(m_chart_id,m_canvas_name)<0)
        {
         m_canvas.Destroy();
         m_canvas_created=false;
        }
      if(m_canvas_created && (w != m_width || h != m_height))
        {
         // Keep the bitmap label in its original stacking position.
         m_canvas_created=m_canvas.Resize(w,h);
         m_first_frame=true;
        }
      if(!m_canvas_created)
        {
         ObjectDelete(m_chart_id,m_canvas_name);
         ResetLastError();
         if(!m_canvas.CreateBitmapLabel(m_chart_id,0,m_canvas_name,0,0,w,h,COLOR_FORMAT_XRGB_NOALPHA))
           {
            Print("[MT4BL] Canvas create failed err=",GetLastError()," size=",w,"x",h);
            m_canvas.Destroy();
            return false;
           }
         m_canvas_created=true;
         m_canvas_generation++;
         m_first_frame=true;
         Print("[MT4BL] Canvas created size=",w,"x",h," bitmap=",ObjectGetString(m_chart_id,m_canvas_name,OBJPROP_BMPFILE,0));
        }

      m_width  = w;
      m_height = h;
      ObjectSetInteger(m_chart_id, m_canvas_name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(m_chart_id, m_canvas_name, OBJPROP_XDISTANCE, 0);
      ObjectSetInteger(m_chart_id, m_canvas_name, OBJPROP_YDISTANCE, 0);
      ObjectSetInteger(m_chart_id, m_canvas_name, OBJPROP_XSIZE, m_width);
      ObjectSetInteger(m_chart_id, m_canvas_name, OBJPROP_YSIZE, m_height);
      ObjectSetInteger(m_chart_id, m_canvas_name, OBJPROP_BACK, false);
      ObjectSetInteger(m_chart_id, m_canvas_name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(m_chart_id, m_canvas_name, OBJPROP_HIDDEN, false);
      ObjectSetInteger(m_chart_id, m_canvas_name, OBJPROP_ZORDER, 1);
      return true;
     }

public:
   CChartCanvasRenderer()
     {
      m_chart_id            = ChartID();
      m_canvas_name         = "MT4BL_CleanCanvas";
      m_canvas_created      = false;
      m_canvas_generation   = 0;
      m_chart_saved = false;
      m_first_frame = true;
      m_width               = 0;
      m_height              = 0;
      m_visible_bars        = 120;
      m_context_fit_enabled = false;
      m_context_fit_active  = false;
      m_right_offset_bars   = 0;
      m_price_zoom_factor   = 1.0;
      m_price_locked        = false;
      m_zoom_min_price      = 0.0;
      m_zoom_max_price      = 0.0;
      m_area_first          = 0;
      m_area_last           = 0;
      m_area_following      = false;
      m_area_slots          = 0;
      m_right_shift_bars    = 25;
      m_area_dragging       = false;

      m_left_pad            = 14;
      m_right_pad           = 92;
      m_top_pad             = 126;
      m_bottom_pad          = 28;
      m_plot_w              = 600;
      m_plot_h              = 350;
      m_min_p               = 0.0;
      m_max_p               = 1.0;
      m_step_x              = 5.0;
      m_view_start_time     = 0;
      m_tf_sec              = 300;
      m_half_body           = 2;
      m_drawn_count         = 0;
      m_drawn_right_offset  = 0;

      m_shape_count         = 0;
      m_next_shape_id       = 1;
      m_selected_shape_idx  = -1;
      m_edit_mode           = 0;
      m_is_dragging         = false;
      m_has_hover           = false;
      m_hover_x             = 0;
      m_hover_y             = 0;
      m_hover_t             = 0;
      m_hover_p             = 0.0;

      m_last_sim_time       = 0;
      m_last_tf             = PERIOD_CURRENT;
      m_last_visible_bars   = -1;
      m_last_right_offset   = -999999;
      m_last_zoom_factor    = -1.0;
      m_last_w              = -1;
      m_last_h              = -1;
      m_last_shape_count    = -1;
      m_last_selected_idx   = -2;
      ArraySetAsSeries(m_drawn_bars, false);
     }

   int GetVisibleBars() const
     {
      return m_context_fit_active ? MathMax(m_visible_bars, m_last_visible_bars) : m_visible_bars;
     }

   bool IsContextFitEnabled() const { return m_context_fit_enabled; }

   void SetRightShiftBars(const int bars)
     {
      m_right_shift_bars = MathMax(0, MathMin(100, bars));
     }

   void SetContextFit(const bool enabled)
     {
      m_context_fit_enabled = enabled;
      m_context_fit_active = enabled;
      if(enabled)
        {
         m_area_first = 0;
         m_area_following = false;
         m_right_offset_bars = 0;
        }
      ForceRedraw();
     }
   int GetRightOffsetBars() const { return m_right_offset_bars; }
   int GetShapeCount() const { return m_shape_count; }
   bool IsDraggingEdit() const { return m_is_dragging; }
   int GetEditMode() const { return m_edit_mode; }

   int GetSelectedShapeId() const
     {
      if(m_selected_shape_idx >= 0 && m_selected_shape_idx < m_shape_count)
         return m_shapes[m_selected_shape_idx].id;
      return -1;
     }

   bool ToggleSelectedExtendRight()
     {
      if(m_selected_shape_idx < 0 || m_selected_shape_idx >= m_shape_count)
         return false;
      if(m_shapes[m_selected_shape_idx].kind != SHAPE_TREND)
         return false;
      m_shapes[m_selected_shape_idx].extend_right = !m_shapes[m_selected_shape_idx].extend_right;
      ForceRedraw();
      return true;
     }

   bool IsInPlotArea(const int x, const int y) const
     {
      return (x >= m_left_pad && x <= (m_left_pad + m_plot_w) &&
              y >= m_top_pad  && y <= (m_top_pad + m_plot_h));
     }

   void ScreenToTimePrice(const int x, const int y, datetime &outTime, double &outPrice) const
     {
      outTime  = XToTime(x);
      outPrice = NormalizeDouble(YToPrice(y), _Digits);
     }

   void UpdateHover(const int mx, const int my)
     {
      if(!IsInPlotArea(mx, my))
        {
         m_has_hover = false;
         return;
        }
      m_has_hover = true;
      m_hover_x   = mx;
      m_hover_y   = my;
      ScreenToTimePrice(mx, my, m_hover_t, m_hover_p);
     }

   void ClearHover()
     {
      m_has_hover = false;
     }

   int AddBox(const datetime t1, const double p1, const datetime t2, const double p2, const color col = C'255,193,7')
     {
      datetime ta = (t1 < t2) ? t1 : t2;
      datetime tb = (t1 > t2) ? t1 : t2;
      if(ta == tb)
         tb = (datetime)((long)ta + (long)MathMax(60, m_tf_sec) * 4);

      double pa = MathMin(p1, p2);
      double pb = MathMax(p1, p2);
      if(MathAbs(pb - pa) <= _Point)
         pb = pa + _Point * 50.0;

      int idx = m_shape_count;
      ArrayResize(m_shapes, idx + 1);
      m_shapes[idx].id           = m_next_shape_id++;
      m_shapes[idx].kind         = SHAPE_BOX;
      m_shapes[idx].t1           = ta;
      m_shapes[idx].p1           = pa;
      m_shapes[idx].t2           = tb;
      m_shapes[idx].p2           = pb;
      m_shapes[idx].extend_right = false;
      m_shapes[idx].col          = col;
      m_shape_count++;
      m_selected_shape_idx = idx;
      m_edit_mode = 0;
      m_is_dragging = false;
      ForceRedraw();
      return m_shapes[idx].id;
     }

   bool AddRewardRisk(const datetime t1, const datetime t2, const double entry, const double sl, const double tp)
     {
      if(entry == sl || (sl < entry ? tp <= entry : tp >= entry))
         return false;
      int n = m_shape_count;
      if(ArrayResize(m_shapes, n + 1) != n + 1)
         return false;
      ZeroMemory(m_shapes[n]);
      m_shapes[n].id = m_next_shape_id++;
      m_shapes[n].kind = SHAPE_RR;
      m_shapes[n].t1 = t1;
      m_shapes[n].t2 = t2 == t1 ? t1 + m_tf_sec * 8 : t2;
      m_shapes[n].p1 = entry;
      m_shapes[n].p2 = sl;
      m_shapes[n].p3 = tp;
      m_shape_count++;
      m_selected_shape_idx = n;
      m_edit_mode = 0;
      m_is_dragging = false;
      ForceRedraw();
      return true;
     }

   int AddTrendLine(const datetime t1, const double p1, const datetime t2, const double p2,
                    const bool extendRight = false, const color col = C'79,195,247',
                    const ENUM_SHAPE_KIND kind = SHAPE_TREND)
     {
      datetime ta = t1;
      datetime tb = t2;
      if(ta == tb)
         tb = (datetime)((long)ta + (long)MathMax(60, m_tf_sec) * 6);

      int idx = m_shape_count;
      ArrayResize(m_shapes, idx + 1);
      m_shapes[idx].id           = m_next_shape_id++;
      m_shapes[idx].kind         = kind;
      m_shapes[idx].t1           = ta;
      m_shapes[idx].p1           = p1;
      m_shapes[idx].t2           = tb;
      m_shapes[idx].p2           = p2;
      m_shapes[idx].extend_right = extendRight;
      m_shapes[idx].col          = col;
      m_shape_count++;
      m_selected_shape_idx = idx;
      m_edit_mode = 0;
      m_is_dragging = false;
      ForceRedraw();
      return m_shapes[idx].id;
     }

   int AddHLine(const datetime t1, const double p1, const color col = C'255,138,101')
     {
      int idx = m_shape_count;
      ArrayResize(m_shapes, idx + 1);
      m_shapes[idx].id           = m_next_shape_id++;
      m_shapes[idx].kind         = SHAPE_HLINE;
      m_shapes[idx].t1           = t1;
      m_shapes[idx].p1           = p1;
      m_shapes[idx].t2           = (datetime)((long)t1 + (long)MathMax(60, m_tf_sec) * 20);
      m_shapes[idx].p2           = p1;
      m_shapes[idx].extend_right = true;
      m_shapes[idx].col          = col;
      m_shape_count++;
      m_selected_shape_idx = idx;
      m_edit_mode = 0;
      m_is_dragging = false;
      ForceRedraw();
      return m_shapes[idx].id;
     }

   bool SelectOrBeginEditAt(const int mx, const int my, const bool startDrag = true)
     {
      if(!IsInPlotArea(mx, my) || m_shape_count <= 0)
         return false;

      if(m_selected_shape_idx >= 0 && m_selected_shape_idx < m_shape_count)
        {
         SSimShape s = m_shapes[m_selected_shape_idx];
         if(s.kind == SHAPE_HLINE)
           {
            int hy = (int)MathRound(PriceToY(s.p1, m_min_p, m_max_p, m_top_pad, m_plot_h));
            if(MathAbs(my - hy) <= 10)
              {
               m_edit_mode = 2;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
           }
         else if(s.kind == SHAPE_TREND || s.kind == SHAPE_RR_FIB)
           {
            int x1 = TimeToXCenter(s.t1);
            int y1 = (int)MathRound(PriceToY(s.p1, m_min_p, m_max_p, m_top_pad, m_plot_h));
            int x2 = TimeToXCenter(s.t2);
            int y2 = (int)MathRound(PriceToY(s.p2, m_min_p, m_max_p, m_top_pad, m_plot_h));

            if(MathAbs(mx - x1) <= 12 && MathAbs(my - y1) <= 12)
              {
               m_edit_mode = 2;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
            if(MathAbs(mx - x2) <= 12 && MathAbs(my - y2) <= 12)
              {
               m_edit_mode = 3;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
           }
         else if(s.kind == SHAPE_BOX)
           {
            int bx1 = TimeToXCenter(s.t1) - m_half_body;
            int bx2 = TimeToXCenter(s.t2) + m_half_body;
            int by1 = (int)MathRound(PriceToY(s.p2, m_min_p, m_max_p, m_top_pad, m_plot_h));
            int by2 = (int)MathRound(PriceToY(s.p1, m_min_p, m_max_p, m_top_pad, m_plot_h));
            int rx1 = MathMin(bx1, bx2);
            int rx2 = MathMax(bx1, bx2);
            int ry1 = MathMin(by1, by2);
            int ry2 = MathMax(by1, by2);

            if(MathAbs(mx - rx1) <= 12 && MathAbs(my - ry1) <= 12)
              {
               m_edit_mode = 4;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
            if(MathAbs(mx - rx2) <= 12 && MathAbs(my - ry2) <= 12)
              {
               m_edit_mode = 5;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
           }
        }

      for(int i = m_shape_count - 1; i >= 0; i--)
        {
         SSimShape s = m_shapes[i];
         if(s.kind == SHAPE_RR)
           {
            int a = TimeToXCenter(s.t1), b = TimeToXCenter(s.t2);
            if(mx < MathMin(a,b) - 7 || mx > MathMax(a,b) + 7)
               continue;
            int ey = (int)MathRound(PriceToY(s.p1, m_min_p, m_max_p, m_top_pad, m_plot_h));
            int sy = (int)MathRound(PriceToY(s.p2, m_min_p, m_max_p, m_top_pad, m_plot_h));
            int ty = (int)MathRound(PriceToY(s.p3, m_min_p, m_max_p, m_top_pad, m_plot_h));
            if(my < MathMin(sy,ty) - 7 || my > MathMax(sy,ty) + 7)
               continue;
            m_selected_shape_idx = i;
            m_edit_mode = MathAbs(mx - a) <= 7 ? 9 : (MathAbs(mx - b) <= 7 ? 10 :
                          (MathAbs(my - ey) <= 6 ? 6 : (MathAbs(my - sy) <= 6 ? 7 :
                          (MathAbs(my - ty) <= 6 ? 8 : 11))));
            m_rr_move_time = XToTime(mx);
            m_rr_move_price = YToPrice(my);
            m_is_dragging = startDrag;
            ForceRedraw();
            return true;
           }
         if(s.kind == SHAPE_HLINE)
           {
            int hy = (int)MathRound(PriceToY(s.p1, m_min_p, m_max_p, m_top_pad, m_plot_h));
            if(MathAbs(my - hy) <= 8)
              {
               m_selected_shape_idx = i;
               m_edit_mode = 2;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
           }
         else if(s.kind == SHAPE_TREND || s.kind == SHAPE_RR_FIB)
           {
            int x1, y1, x2, y2;
            ComputeTrendSegmentCoords(s.t1, s.p1, s.t2, s.p2, s.extend_right, x1, y1, x2, y2);

            int ax1 = TimeToXCenter(s.t1);
            int ay1 = (int)MathRound(PriceToY(s.p1, m_min_p, m_max_p, m_top_pad, m_plot_h));
            int ax2 = TimeToXCenter(s.t2);
            int ay2 = (int)MathRound(PriceToY(s.p2, m_min_p, m_max_p, m_top_pad, m_plot_h));

            if(MathAbs(mx - ax1) <= 11 && MathAbs(my - ay1) <= 11)
              {
               m_selected_shape_idx = i;
               m_edit_mode = 2;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
            if(MathAbs(mx - ax2) <= 11 && MathAbs(my - ay2) <= 11)
              {
               m_selected_shape_idx = i;
               m_edit_mode = 3;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
            if(DistToSegmentPx(mx, my, x1, y1, x2, y2) <= 9)
              {
               m_selected_shape_idx = i;
               m_edit_mode = 1;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
           }
         else if(s.kind == SHAPE_BOX)
           {
            int bx1 = TimeToXCenter(s.t1) - m_half_body;
            int bx2 = TimeToXCenter(s.t2) + m_half_body;
            int by1 = (int)MathRound(PriceToY(s.p2, m_min_p, m_max_p, m_top_pad, m_plot_h));
            int by2 = (int)MathRound(PriceToY(s.p1, m_min_p, m_max_p, m_top_pad, m_plot_h));
            int rx1 = MathMin(bx1, bx2);
            int rx2 = MathMax(bx1, bx2);
            int ry1 = MathMin(by1, by2);
            int ry2 = MathMax(by1, by2);

            if(MathAbs(mx - rx1) <= 11 && MathAbs(my - ry1) <= 11)
              {
               m_selected_shape_idx = i;
               m_edit_mode = 4;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
            if(MathAbs(mx - rx2) <= 11 && MathAbs(my - ry2) <= 11)
              {
               m_selected_shape_idx = i;
               m_edit_mode = 5;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }

            bool nearEdge = (MathAbs(mx - rx1) <= 8 || MathAbs(mx - rx2) <= 8 || MathAbs(my - ry1) <= 8 || MathAbs(my - ry2) <= 8) &&
                            (mx >= rx1 - 8 && mx <= rx2 + 8 && my >= ry1 - 8 && my <= ry2 + 8);
            bool inside   = (mx >= rx1 && mx <= rx2 && my >= ry1 && my <= ry2);
            if(nearEdge || inside)
              {
               m_selected_shape_idx = i;
               m_edit_mode = 1;
               m_is_dragging = startDrag;
               ForceRedraw();
               return true;
              }
           }
        }

      m_selected_shape_idx = -1;
      m_edit_mode = 0;
      m_is_dragging = false;
      ForceRedraw();
      return false;
     }

   bool UpdateEditAt(const int mx, const int my, const bool commitAndFinish = false)
     {
      if(m_selected_shape_idx < 0 || m_selected_shape_idx >= m_shape_count || m_edit_mode == 0)
         return false;
      if(!IsInPlotArea(mx, my))
         return false;

      datetime curT = XToTime(mx);
      double curP   = NormalizeDouble(YToPrice(my), _Digits);

      if(m_shapes[m_selected_shape_idx].kind == SHAPE_RR)
        {
         int i = m_selected_shape_idx;
         bool longSide = m_shapes[i].p2 < m_shapes[i].p1;
         if(m_edit_mode == 6 && curP > MathMin(m_shapes[i].p2, m_shapes[i].p3) &&
            curP < MathMax(m_shapes[i].p2, m_shapes[i].p3))
            m_shapes[i].p1 = curP;
         if(m_edit_mode == 7 && (longSide ? curP < m_shapes[i].p1 : curP > m_shapes[i].p1))
            m_shapes[i].p2 = curP;
         if(m_edit_mode == 8 && (longSide ? curP > m_shapes[i].p1 : curP < m_shapes[i].p1))
            m_shapes[i].p3 = curP;
         if(m_edit_mode == 9 && curT != m_shapes[i].t2)
            m_shapes[i].t1 = curT;
         if(m_edit_mode == 10 && curT != m_shapes[i].t1)
            m_shapes[i].t2 = curT;
         if(m_edit_mode == 11)
           {
            long elapsed = (long)curT - m_rr_move_time;
            double delta = curP - m_rr_move_price;
            m_shapes[i].t1 = (datetime)(m_shapes[i].t1 + elapsed);
            m_shapes[i].t2 = (datetime)(m_shapes[i].t2 + elapsed);
            m_shapes[i].p1 += delta;
            m_shapes[i].p2 += delta;
            m_shapes[i].p3 += delta;
            m_rr_move_time = curT;
            m_rr_move_price = curP;
           }
        }
      else if(m_shapes[m_selected_shape_idx].kind == SHAPE_HLINE)
        {
         m_shapes[m_selected_shape_idx].p1 = curP;
         m_shapes[m_selected_shape_idx].p2 = curP;
        }
      else if(m_edit_mode == 2)
        {
         m_shapes[m_selected_shape_idx].t1 = curT;
         m_shapes[m_selected_shape_idx].p1 = curP;
        }
      else if(m_edit_mode == 3)
        {
         m_shapes[m_selected_shape_idx].t2 = curT;
         m_shapes[m_selected_shape_idx].p2 = curP;
        }
      else if(m_edit_mode == 4)
        {
         m_shapes[m_selected_shape_idx].t1 = curT;
         m_shapes[m_selected_shape_idx].p2 = curP;
         if(m_shapes[m_selected_shape_idx].t1 > m_shapes[m_selected_shape_idx].t2)
           {
            datetime tmpT = m_shapes[m_selected_shape_idx].t1;
            m_shapes[m_selected_shape_idx].t1 = m_shapes[m_selected_shape_idx].t2;
            m_shapes[m_selected_shape_idx].t2 = tmpT;
           }
         if(m_shapes[m_selected_shape_idx].p1 > m_shapes[m_selected_shape_idx].p2)
           {
            double tmpP = m_shapes[m_selected_shape_idx].p1;
            m_shapes[m_selected_shape_idx].p1 = m_shapes[m_selected_shape_idx].p2;
            m_shapes[m_selected_shape_idx].p2 = tmpP;
           }
        }
      else if(m_edit_mode == 5)
        {
         m_shapes[m_selected_shape_idx].t2 = curT;
         m_shapes[m_selected_shape_idx].p1 = curP;
         if(m_shapes[m_selected_shape_idx].t1 > m_shapes[m_selected_shape_idx].t2)
           {
            datetime tmpT = m_shapes[m_selected_shape_idx].t1;
            m_shapes[m_selected_shape_idx].t1 = m_shapes[m_selected_shape_idx].t2;
            m_shapes[m_selected_shape_idx].t2 = tmpT;
           }
         if(m_shapes[m_selected_shape_idx].p1 > m_shapes[m_selected_shape_idx].p2)
           {
            double tmpP = m_shapes[m_selected_shape_idx].p1;
            m_shapes[m_selected_shape_idx].p1 = m_shapes[m_selected_shape_idx].p2;
            m_shapes[m_selected_shape_idx].p2 = tmpP;
           }
        }
      else if(m_edit_mode == 1)
        {
         long dt = (long)curT - (long)m_shapes[m_selected_shape_idx].t1;
         double dp = curP - m_shapes[m_selected_shape_idx].p1;
         m_shapes[m_selected_shape_idx].t1 = (datetime)((long)m_shapes[m_selected_shape_idx].t1 + dt);
         m_shapes[m_selected_shape_idx].t2 = (datetime)((long)m_shapes[m_selected_shape_idx].t2 + dt);
         m_shapes[m_selected_shape_idx].p1 = NormalizeDouble(m_shapes[m_selected_shape_idx].p1 + dp, _Digits);
         m_shapes[m_selected_shape_idx].p2 = NormalizeDouble(m_shapes[m_selected_shape_idx].p2 + dp, _Digits);
        }

      if(commitAndFinish)
        {
         m_edit_mode = 0;
         m_is_dragging = false;
        }
      ForceRedraw();
      return true;
     }

   void CancelEditMode()
     {
      m_edit_mode = 0;
      m_is_dragging = false;
      ForceRedraw();
     }

   bool DeleteSelectedShape()
     {
      if(m_selected_shape_idx < 0 || m_selected_shape_idx >= m_shape_count)
         return false;

      for(int i = m_selected_shape_idx; i < m_shape_count - 1; i++)
         m_shapes[i] = m_shapes[i + 1];

      m_shape_count--;
      ArrayResize(m_shapes, m_shape_count);
      m_selected_shape_idx = (m_shape_count > 0) ? (m_shape_count - 1) : -1;
      m_edit_mode = 0;
      m_is_dragging = false;
      ForceRedraw();
      return true;
     }

   void UndoLastShape()
     {
      if(m_shape_count > 0)
        {
         m_shape_count--;
         ArrayResize(m_shapes, m_shape_count);
         if(m_selected_shape_idx >= m_shape_count)
            m_selected_shape_idx = m_shape_count - 1;
         m_edit_mode = 0;
         m_is_dragging = false;
         ForceRedraw();
        }
     }

   bool AttachCleanCanvas()
     {
      m_props[0]=CHART_SHOW_OHLC;
      m_props[1]=CHART_AUTOSCROLL;
      m_props[2]=CHART_SCALEFIX;
      m_props[3]=CHART_MODE;
      m_props[4]=CHART_COLOR_CANDLE_BULL;
      m_props[5]=CHART_COLOR_CANDLE_BEAR;
      m_props[6]=CHART_COLOR_CHART_UP;
      m_props[7]=CHART_COLOR_CHART_DOWN;
      m_props[8]=CHART_COLOR_CHART_LINE;
      m_props[9]=CHART_COLOR_BACKGROUND;
      m_props[10]=CHART_COLOR_FOREGROUND;
      m_props[11]=CHART_COLOR_GRID;
      m_props[12]=CHART_FOREGROUND;
      m_props[13]=CHART_SHOW_BID_LINE;
      m_props[14]=CHART_SHOW_ASK_LINE;
      m_props[15]=CHART_SHOW_GRID;
      m_props[16]=CHART_SHOW_DATE_SCALE;
      m_props[17]=CHART_SHOW_PRICE_SCALE;
      for(int i=0;i<ArraySize(m_props);i++) m_prev_props[i]=ChartGetInteger(m_chart_id,m_props[i]);
      m_chart_saved=true;
      ChartSetInteger(m_chart_id,m_props[0],false);
      ChartSetInteger(m_chart_id,m_props[1],false);
      ChartSetInteger(m_chart_id,m_props[2],false);
      ChartSetInteger(m_chart_id,m_props[3],CHART_LINE);
      ChartSetInteger(m_chart_id,m_props[4],C'15,18,24');
      ChartSetInteger(m_chart_id,m_props[5],C'15,18,24');
      ChartSetInteger(m_chart_id,m_props[6],C'15,18,24');
      ChartSetInteger(m_chart_id,m_props[7],C'15,18,24');
      ChartSetInteger(m_chart_id,m_props[8],C'15,18,24');
      ChartSetInteger(m_chart_id,m_props[9],C'15,18,24');
      ChartSetInteger(m_chart_id,m_props[10],C'15,18,24');
      ChartSetInteger(m_chart_id,m_props[11],C'15,18,24');
      ChartSetInteger(m_chart_id,m_props[12],false);
      ChartSetInteger(m_chart_id,m_props[13],false);
      ChartSetInteger(m_chart_id,m_props[14],false);
      ChartSetInteger(m_chart_id,m_props[15],false);
      ChartSetInteger(m_chart_id,m_props[16],false);
      ChartSetInteger(m_chart_id,m_props[17],false);
      int w = (int)ChartGetInteger(m_chart_id, CHART_WIDTH_IN_PIXELS);
      int h = (int)ChartGetInteger(m_chart_id, CHART_HEIGHT_IN_PIXELS);
      if(w <= 0)
         w = 800;
      if(h <= 0)
         h = 500;

      if(!EnsureCanvasObject(w, h))
         return false;

      m_canvas.Erase(ColorToARGB(C'15,18,24', (uchar)255));
      m_canvas.Update(true);
      ChartRedraw(m_chart_id);
      return true;
     }

   void DetachCleanCanvas()
     {
      m_canvas.Destroy();
      ObjectDelete(m_chart_id, m_canvas_name);
      m_canvas_created = false;
      if(m_chart_saved)
        {
         for(int i=0;i<ArraySize(m_props);i++) ChartSetInteger(m_chart_id,m_props[i],m_prev_props[i]);
         m_chart_saved=false;
        }
      ChartRedraw(m_chart_id);
     }

   void SetPlotTop(const int top)
     {
      if(m_top_pad != top)
        {
         m_top_pad = top;
         ForceRedraw();
        }
     }

   void SetStartupDataSummary(const string summary, const datetime simTime, const string suggestion)
     {
      m_startup_data_summary = summary;
      m_startup_suggestion = suggestion;
      m_startup_data_time = simTime;
      m_market_view_time = -1;
     }

   double GetBarPixelWidth() const { return MathMax(0.1, m_step_x); }

   bool IsInTimeAxis(const int x, const int y) const
     {
      return m_drawn_count > 0 && x >= m_left_pad && x <= m_left_pad + m_plot_w &&
             y > m_top_pad + m_plot_h && y < m_height;
     }

   bool IsInPriceAxis(const int x, const int y) const
     {
      return m_drawn_count > 0 && x > m_left_pad + m_plot_w && x < m_width &&
             y >= m_top_pad && y <= m_top_pad + m_plot_h && y < m_height;
     }

   bool BeginZoomArea(const int x, const int y)
     {
      if(m_drawn_count <= 0 || !IsInPlotArea(x, y))
         return false;
      m_area_dragging = true;
      m_area_x1 = x;
      m_area_x2 = x;
      m_area_y1 = y;
      m_area_y2 = y;
      m_has_hover = false;
      ForceRedraw();
      return true;
     }

   bool IsZoomAreaDragging() const { return m_area_dragging; }

   bool CanvasSizeChanged() const
     {
      return ChartGetInteger(m_chart_id, CHART_WIDTH_IN_PIXELS) != m_width ||
             ChartGetInteger(m_chart_id, CHART_HEIGHT_IN_PIXELS) != m_height;
     }
   bool CanZoomBack() const { return ArraySize(m_zoom_history) > 0; }

   void UpdateZoomArea(const int x, const int y)
     {
      m_area_x2 = MathMax(m_left_pad, MathMin(m_left_pad + m_plot_w, x));
      m_area_y2 = MathMax(m_top_pad, MathMin(m_top_pad + m_plot_h, y));
      ForceRedraw();
     }

   void CancelZoomArea()
     {
      m_area_dragging = false;
      ForceRedraw();
     }

   bool FinishZoomArea(const int x, const int y)
     {
      if(!m_area_dragging)
         return false;
      UpdateZoomArea(x, y);
      CancelZoomArea();
      if(MathAbs(m_area_x2 - m_area_x1) < 5 || MathAbs(m_area_y2 - m_area_y1) < 5 ||
         m_drawn_count <= 0 || m_step_x <= 0.0)
         return false;

      int left = MathMin(m_area_x1, m_area_x2);
      int right = MathMax(m_area_x1, m_area_x2);
      int first = (int)MathFloor((left - m_left_pad) / m_step_x);
      int last = (int)MathCeil((right - m_left_pad) / m_step_x) - 1;
      if(first >= m_drawn_count || last < first)
         return false;
      last = MathMin(last, m_drawn_count - 1);

      double low = YToPrice(MathMax(m_area_y1, m_area_y2));
      double high = YToPrice(MathMin(m_area_y1, m_area_y2));
      if(high <= low)
         return false;

      int depth = ArraySize(m_zoom_history);
      if(ArrayResize(m_zoom_history, depth + 1, 8) != depth + 1)
         return false;
      m_zoom_history[depth].visible_bars = m_visible_bars;
      m_zoom_history[depth].right_offset = m_right_offset_bars;
      m_zoom_history[depth].context_fit = m_context_fit_active;
      m_zoom_history[depth].area_first = m_area_first;
      m_zoom_history[depth].area_last = m_area_last;
      m_zoom_history[depth].area_following = m_area_following;
      m_zoom_history[depth].area_slots = m_area_slots;
      m_zoom_history[depth].price_locked = m_price_locked;
      m_zoom_history[depth].min_price = m_zoom_min_price;
      m_zoom_history[depth].max_price = m_zoom_max_price;
      m_zoom_history[depth].price_factor = m_price_zoom_factor;

      m_context_fit_active = false;
      m_area_following = false;
      m_area_first = m_drawn_bars[first].time;
      m_area_last = m_drawn_bars[last].time;
      m_visible_bars = last - first + 1;
      int growthBars = MathMax(2, MathMin(5, m_visible_bars / 25));
      m_area_slots = m_visible_bars + m_right_shift_bars + growthBars;
      m_price_locked = true;
      m_zoom_min_price = low;
      m_zoom_max_price = high;
      m_price_zoom_factor = 1.0;
      return true;
     }

   void ZoomBack()
     {
      int depth = ArraySize(m_zoom_history);
      if(depth <= 0)
         return;
      SChartZoomState previous = m_zoom_history[depth - 1];
      ArrayResize(m_zoom_history, depth - 1);
      m_visible_bars = previous.visible_bars;
      m_right_offset_bars = previous.right_offset;
      m_context_fit_active = previous.context_fit;
      m_area_first = previous.area_first;
      m_area_last = previous.area_last;
      m_area_following = previous.area_following;
      m_area_slots = previous.area_slots;
      m_price_locked = previous.price_locked;
      m_zoom_min_price = previous.min_price;
      m_zoom_max_price = previous.max_price;
      m_price_zoom_factor = previous.price_factor;
      ForceRedraw();
     }

   void ResetPriceScale()
     {
      m_price_locked = false;
      m_price_zoom_factor = 1.0;
      ForceRedraw();
     }

   void ClearAreaZoomOnRewind()
     {
      if(m_price_locked || CanZoomBack())
         ResetPriceScale();
      m_area_first = 0;
      m_area_following = false;
      ArrayFree(m_zoom_history);
     }


   void AdjustZoom(const int deltaBars)
     {
      int currentBars = GetVisibleBars();
      m_area_first = 0;
      m_area_following = false;
      m_context_fit_active = false;
      m_visible_bars = MathMax(20, MathMin(1500, currentBars + deltaBars));
      ForceRedraw();
     }

   void AdjustPriceZoom(const double factorDelta)
     {
      m_price_zoom_factor = MathMax(0.25, MathMin(4.0, m_price_zoom_factor + factorDelta));
      ForceRedraw();
     }

   void AdjustScroll(const int deltaRightOffset, const int maxAvailableBars = 1000000)
     {
      m_context_fit_active = false;
      m_area_first = 0;
      m_area_following = false;
      int maxOff = MathMax(0, maxAvailableBars - m_visible_bars);
      m_right_offset_bars = MathMax(0, MathMin(maxOff, m_right_offset_bars + deltaRightOffset));
      ForceRedraw();
     }

   void PreserveHistoryOnTimeframeChange(const CBarProviderBase &provider, const ENUM_TIMEFRAMES tf)
     {
      SSimBar newest;
      if(m_right_offset_bars > 0 && m_drawn_right_offset > 0 && m_drawn_count > 0 &&
         provider.GetBar(tf, 0, newest))
        {
         int seconds = PeriodSeconds(tf);
         long anchor = (long)m_drawn_bars[m_drawn_count - 1].time;
         long periodStart = anchor - anchor % seconds;
         int shift = (int)(((long)newest.time - periodStart) / seconds);
         m_right_offset_bars = MathMax(0, shift);
        }
      ForceRedraw();
     }

   void SnapToSimTimeFrontier(const bool restoreContext = true)
     {
      m_area_first = 0;
      m_area_following = false;
      if(restoreContext || m_right_offset_bars > 0)
         m_context_fit_active = m_context_fit_enabled;
      m_right_offset_bars = 0;
      ForceRedraw();
     }

   void FollowPlayback(const bool restoreContext)
     {
      if(m_area_first <= 0 && !m_area_following)
        {
         SnapToSimTimeFrontier(restoreContext);
         return;
        }

      // A box ending before the replay cursor remains a historical view.
      if(m_right_offset_bars == 0)
         m_area_following = true;
      ForceRedraw();
     }

   uint GetCanvasGeneration() const { return m_canvas_generation; }

   void ForceRedraw()
     {
      m_last_sim_time = 0;
     }

   bool WriteCheckpoint(const int file)
     {
      SReplayChartState state;
      state.zoom.visible_bars = m_visible_bars;
      state.zoom.right_offset = m_right_offset_bars;
      state.zoom.context_fit = m_context_fit_active;
      state.zoom.area_first = m_area_first;
      state.zoom.area_last = m_area_last;
      state.zoom.area_following = m_area_following;
      state.zoom.area_slots = m_area_slots;
      state.zoom.price_locked = m_price_locked;
      state.zoom.min_price = m_zoom_min_price;
      state.zoom.max_price = m_zoom_max_price;
      state.zoom.price_factor = m_price_zoom_factor;
      state.context_enabled = m_context_fit_enabled;
      state.right_margin = m_right_shift_bars;
      state.next_shape_id = m_next_shape_id;
      state.shape_count = m_shape_count;
      if(FileWriteStruct(file, state) != sizeof(SReplayChartState))
         return false;
      for(int i = 0; i < m_shape_count; i++)
         if(FileWriteStruct(file, m_shapes[i], sizeof(SSimShape) - 8) != sizeof(SSimShape) - 8 ||
            (m_shapes[i].kind == SHAPE_RR && FileWriteDouble(file, m_shapes[i].p3) != 8))
            return false;
      return true;
     }

   bool ReadCheckpoint(const int file, SReplayChartState &state, SSimShape &shapes[])
     {
      if(FileReadStruct(file, state) != sizeof(SReplayChartState) ||
         state.shape_count < 0 || state.shape_count > 100000 || state.next_shape_id < 1 ||
         state.zoom.visible_bars <= 0 || state.zoom.right_offset < 0 ||
         state.zoom.price_factor <= 0 || !MathIsValidNumber(state.zoom.price_factor))
         return false;
      if(ArrayResize(shapes, state.shape_count) != state.shape_count)
         return false;
      for(int i = 0; i < state.shape_count; i++)
        {
         if(FileReadStruct(file, shapes[i], sizeof(SSimShape) - 8) != sizeof(SSimShape) - 8 ||
            shapes[i].kind < SHAPE_BOX || shapes[i].kind > SHAPE_RR_FIB)
            return false;
         if(shapes[i].kind == SHAPE_RR)
           {
            if(FileSize(file) - FileTell(file) < 8)
               return false;
            shapes[i].p3 = FileReadDouble(file);
           }
        }
      return true;
     }

   void ApplyCheckpoint(const SReplayChartState &state, SSimShape &shapes[])
     {
      m_visible_bars = state.zoom.visible_bars;
      m_right_offset_bars = state.zoom.right_offset;
      m_context_fit_active = state.zoom.context_fit;
      m_area_first = state.zoom.area_first;
      m_area_last = state.zoom.area_last;
      m_area_following = state.zoom.area_following;
      m_area_slots = state.zoom.area_slots;
      m_price_locked = state.zoom.price_locked;
      m_zoom_min_price = state.zoom.min_price;
      m_zoom_max_price = state.zoom.max_price;
      m_price_zoom_factor = state.zoom.price_factor;
      m_context_fit_enabled = state.context_enabled;
      SetRightShiftBars(state.right_margin);
      m_next_shape_id = state.next_shape_id;
      ArrayResize(m_shapes, state.shape_count);
      ArrayCopy(m_shapes, shapes);
      m_shape_count = state.shape_count;
      m_selected_shape_idx = -1;
      ArrayResize(m_zoom_history, 0);
      ForceRedraw();
     }

   bool GetHoverPrice(double &price) const
     {
      price = m_hover_p;
      return m_has_hover;
     }

   void SetTradeOverlay(const double entry, const double sl, const double tp, const string label, const string cursor = "")
     {
      m_trade_entry = entry;
      m_trade_sl = sl;
      m_trade_tp = tp;
      m_trade_label = label;
      m_trade_cursor = cursor;
     }

   void DrawMarketLevel(const double price, const string label, const uint colour, const int lane)
     {
      if(price < m_min_p || price > m_max_p)
         return;
      int right = m_left_pad + m_plot_w;
      int y = (int)MathRound(PriceToY(price, m_min_p, m_max_p, m_top_pad, m_plot_h));
      int x = MathMax(m_left_pad, right - 57 - lane * 54);
      int tagY = MathMax(m_top_pad, y - 7);
      m_canvas.LineHorizontal(m_left_pad, right, y, colour);
      m_canvas.FillRectangle(x - 2, tagY, x + 44, tagY + 13, ColorToARGB(C'22,27,36',255));
      m_canvas.TextOut(x, tagY, label, colour);
     }

   void DrawMarketRange(const SMarketRange &range, const string prefix, const uint colour, const int lane)
     {
      if(!range.valid)
         return;
      if(range.high == range.low)
        {
         DrawMarketLevel(range.high, prefix + " H/L", colour, lane);
         return;
        }
      DrawMarketLevel(range.high, prefix + "H", colour, lane);
      DrawMarketLevel(range.low, prefix + "L", colour, lane);
     }

   int FirstScheduledBar(const datetime time) const
     {
      int lo = 0;
      int hi = m_drawn_count;
      while(lo < hi)
        {
         int mid = lo + (hi - lo) / 2;
         if(m_drawn_bars[mid].time < time)
            lo = mid + 1;
         else
            hi = mid;
        }
      return lo;
     }

   int ScheduleX(const int index, const datetime time) const
     {
      double fraction = (double)(time - m_drawn_bars[index].time) / m_tf_sec;
      fraction = MathMax(0.0, MathMin(1.0, fraction));
      return m_left_pad + (int)MathRound((index + fraction) * m_step_x);
     }

   void DrawSession(const CBarProviderBase &provider, const datetime from, const datetime to,
                    const int row, const string label, const ENUM_LAB_SESSION_MODE mode)
     {
      if(from >= to)
         return;
      int first = FirstScheduledBar(from - m_tf_sec + 1);
      int last = FirstScheduledBar(to) - 1;
      if(first > last || first >= m_drawn_count)
         return;

      int left = ScheduleX(first, from);
      int right = ScheduleX(last, to);
      if(right <= left)
         return;

      color barColours[3] = {C'42,71,89', C'51,81,72', C'82,63,94'};
      color boxColours[3] = {C'64,56,28', C'30,61,45', C'27,50,75'};
      color labelColours[3] = {C'233,202,110', C'129,211,153', C'127,179,236'};
      int bottom = m_top_pad + m_plot_h;
      int top = bottom - 13 * (3 - row);
      int endY = top + 11;
      uint shade = ColorToARGB(barColours[row],255);
      uint text = ColorToARGB(C'220,227,237',255);

      if(mode == LAB_SESSION_EXPANDED)
        {
         SMarketRange range;
         provider.GetClosedMarketRange(from, to, range);
         if(!range.valid || range.high <= range.low || range.high < m_min_p || range.low > m_max_p)
            return;

         top = (int)MathRound(PriceToY(MathMin(range.high, m_max_p), m_min_p, m_max_p,
                                      m_top_pad, m_plot_h));
         endY = (int)MathRound(PriceToY(MathMax(range.low, m_min_p), m_min_p, m_max_p,
                                       m_top_pad, m_plot_h));
         shade = ColorToARGB(boxColours[row],255);
         text = ColorToARGB(labelColours[row],255);
        }

      m_canvas.FillRectangle(left, top, right - 1, endY, shade);
      if(right - left >= 54)
         m_canvas.TextOut(left + 3, MathMax(m_top_pad, top - 1), label, text);
     }

   void DrawSessions(const CBarProviderBase &provider, const CMarketSchedule &schedule,
                     const datetime visibleUntil, const ENUM_LAB_SESSION_MODE mode)
     {
      datetime firstDay = LabMarketPeriodStart(m_drawn_bars[0].time, false);
      datetime lastDay = LabMarketPeriodStart(m_drawn_bars[m_drawn_count - 1].time, false);
      for(datetime date = firstDay - 86400; date <= lastDay + 86400; date += 86400)
        {
         for(int session = 0; session < 3; session++)
           {
            datetime from, to;
            if(schedule.ResolveSession(session, date, from, to))
              {
               if(to > visibleUntil)
                  to = visibleUntil;
               DrawSession(provider, from, to, session, schedule.SessionName(session), mode);
              }
           }
        }
     }

   bool KeyTimeX(const SKeyTimeMarker &marker, const bool allowProjection, int &x) const
     {
      datetime time = marker.broker_time;
      int index = FirstScheduledBar(time - m_tf_sec + 1);
      if(index < m_drawn_count && m_drawn_bars[index].time <= time)
         x = ScheduleX(index, time);
      else if(allowProjection && index == m_drawn_count)
        {
         datetime last = m_drawn_bars[m_drawn_count - 1].time;
         double barsAhead = (double)(time - last) / m_tf_sec;
         x = m_left_pad + (int)MathRound((m_drawn_count - 1 + barsAhead) * m_step_x);
        }
      else
         return false;
      return x >= m_left_pad && x <= m_left_pad + m_plot_w;
     }

   int PinnedKeyTimeX(const SKeyTimeMarker &marker, bool &edge) const
     {
      int x;
      edge = !KeyTimeX(marker, true, x);
      if(!edge)
         return x;
      return marker.broker_time < m_drawn_bars[0].time ? m_left_pad : m_left_pad + m_plot_w;
     }

   void PaintKeyTime(const int x, const uint colour, const string label, const int labelOffset)
     {
      int bottom = m_top_pad + m_plot_h;
      for(int y = m_top_pad; y < bottom; y += 10)
         m_canvas.LineVertical(x, y, MathMin(y + 5, bottom), colour);
      int labelX = MathMin(x + 2, m_left_pad + m_plot_w - 58);
      m_canvas.TextOut(MathMax(m_left_pad, labelX), bottom - labelOffset, label, colour);
     }

   void DrawKeyTimes(const CMarketSchedule &schedule, const datetime visibleUntil, const ENUM_LAB_KEY_TIME_MODE mode)
     {
      SKeyTimeMarker elapsed, upcoming;
      schedule.ResolveKeyTimeWindow(visibleUntil, elapsed, upcoming);
      if(mode != LAB_KEY_TIME_WINDOW)
        {
         datetime first = m_drawn_bars[0].time;
         datetime firstDay = LabMarketPeriodStart(first, false);
         datetime lastDay = LabMarketPeriodStart(visibleUntil, false);
         int count = mode == LAB_KEY_TIME_COMPACT ? LAB_KEY_TIME_MAIN_COUNT : LAB_KEY_TIME_COUNT;
         for(datetime date = firstDay - 2 * 86400; date <= lastDay + 2 * 86400; date += 86400)
           {
            for(int index = count - 1; index >= 0; index--)
              {
               SKeyTimeMarker marker;
               schedule.ResolveKeyTime(index, date, marker);
               int x;
               if(marker.utc != elapsed.utc && marker.broker_time >= first &&
                  marker.broker_time <= visibleUntil && KeyTimeX(marker, false, x))
                 {
                  bool main = index < LAB_KEY_TIME_MAIN_COUNT;
                  uint colour = main ? ColorToARGB(C'109,139,160',255) : ColorToARGB(C'65,83,101',255);
                  PaintKeyTime(x, colour, TimeToString(marker.broker_time, TIME_MINUTES), main ? 55 : 42);
                 }
              }
           }
        }

      bool elapsedAtEdge, upcomingAtEdge;
      int elapsedX = PinnedKeyTimeX(elapsed, elapsedAtEdge);
      int upcomingX = PinnedKeyTimeX(upcoming, upcomingAtEdge);
      if(upcomingX == elapsedX)
        {
         upcomingAtEdge = true;
         if(upcomingX == m_left_pad + m_plot_w)
           {
            elapsedAtEdge = true;
            elapsedX -= 5;
           }
         else
            upcomingX = m_left_pad + m_plot_w;
        }

      string lastText = TimeToString(elapsed.broker_time, TIME_MINUTES);
      string nextText = TimeToString(upcoming.broker_time, TIME_MINUTES);
      string lastLabel = elapsedAtEdge ? "Last* " : "Last ";
      string nextLabel = upcomingAtEdge ? "Next* " : "Next ";
      PaintKeyTime(elapsedX, ColorToARGB(C'113,202,226',255), lastLabel + lastText, 62);
      PaintKeyTime(upcomingX, ColorToARGB(C'244,194,97',255), nextLabel + nextText, 76);
      m_canvas.TextOut(m_left_pad + 4, m_top_pad + 31, lastLabel + lastText + "   " + nextLabel + nextText,
                       ColorToARGB(C'182,203,219',255));
     }

   bool HitTradeLabel(const int x, const int y, int &id, ENUM_TRADE_LINE &line) const
     {
      for(int i = ArraySize(m_trade_hits) - 1; i >= 0; i--)
        {
         if(x < m_trade_hits[i].left || x > m_trade_hits[i].right ||
            y < m_trade_hits[i].top || y > m_trade_hits[i].bottom)
            continue;
         id = m_trade_hits[i].id;
         line = m_trade_hits[i].line;
         return true;
        }
      return false;
     }

   ENUM_TRADE_LINE HitProtectionLine(const int y, const double sl, const double tp) const
     {
      double slDist = sl >= m_min_p && sl <= m_max_p ?
                      MathAbs(y - PriceToY(sl, m_min_p, m_max_p, m_top_pad, m_plot_h)) : DBL_MAX;
      double tpDist = tp >= m_min_p && tp <= m_max_p ?
                      MathAbs(y - PriceToY(tp, m_min_p, m_max_p, m_top_pad, m_plot_h)) : DBL_MAX;
      if(MathMin(slDist, tpDist) > 5.0)
         return TRADE_ENTRY_LINE;
      return slDist <= tpDist ? TRADE_SL_LINE : TRADE_TP_LINE;
     }

   void DrawTradeLevel(const double price, string label, const uint ink, const bool pending,
                       int &occupied[], const int lanes, const int digits, const int orderId,
                       const ENUM_TRADE_LINE line, const bool selected)
     {
      int right = m_left_pad + m_plot_w;
      int height = ArraySize(occupied);
      double visiblePrice = MathMax(m_min_p, MathMin(m_max_p, price));
      int y = (int)MathRound(PriceToY(visiblePrice, m_min_p, m_max_p, m_top_pad, m_plot_h));
      if(price != visiblePrice)
         label += (price > visiblePrice ? " ^ " : " v ") + DoubleToString(price, digits);
      else if(pending)
         for(int x = m_left_pad; x < right; x += 10)
            m_canvas.LineHorizontal(x, MathMin(x + 5, right), y, ink);
      else
         m_canvas.LineHorizontal(m_left_pad, right, y, ink);

      int row = MathMax(0, MathMin(height - 15, y - m_top_pad - 7));
      int used = 0;
      for(int i = row; i < row + 15; i++)
         used |= occupied[i];
      int lane = 0;
      while(lane + 1 < lanes && (used & (1 << lane)) != 0)
         lane++;
      int width = m_canvas.TextWidth(label) + 8;
      int left = MathMax(m_left_pad, right - 8 - lane * 216 - width);
      int top = m_top_pad + row;
      for(int i = row; i < row + 15; i++)
         occupied[i] |= 1 << lane;
      int end = MathMin(right, left + width);
      m_canvas.FillRectangle(left, top, end, top + 14,
                             ColorToARGB(selected ? C'56,65,80' : C'22,27,36'));
      int hit = ArraySize(m_trade_hits);
      if(ArrayResize(m_trade_hits, hit + 1, 24) == hit + 1)
        {
         m_trade_hits[hit].id = orderId;
         m_trade_hits[hit].line = line;
         m_trade_hits[hit].left = left;
         m_trade_hits[hit].right = end;
         m_trade_hits[hit].top = top;
         m_trade_hits[hit].bottom = top + 14;
        }
      m_canvas.TextOut(left + 4, top + 1, label, ink);
     }

   string TradeEntryLabel(const SReplayOrder &order) const
     {
      string side = order.buy ? " BUY" : " SELL";
      string kind = !order.pending ? "" : (order.kind == REPLAY_LIMIT ? " LIMIT" : " STOP");
      string volume = DoubleToString(order.lots, 8);
      int decimal = StringFind(volume, ".");
      int length = StringLen(volume);
      while(length > decimal + 3 && StringGetCharacter(volume, length - 1) == '0')
         length--;
      return "trade" + IntegerToString(order.id) + side + kind + " " + StringSubstr(volume, 0, length) + " lot";
     }

   void DrawTradeOrders(const CVirtualExecution &execution, const int digits, const int selectedId,
                        const ENUM_TRADE_LINE draggedLine, const double dragPrice)
     {
      ArrayResize(m_trade_hits, 0);
      if(execution.ActiveCount() == 0)
         return;
      int occupied[];
      if(ArrayResize(occupied, m_plot_h) != m_plot_h)
         return;
      ArrayInitialize(occupied, 0);
      int lanes = MathMax(1, MathMin(24, (m_plot_w - 8) / 216));
      m_canvas.FontSet("Consolas", -100);
      for(int index = 0; index < execution.ActiveCount(); index++)
        {
         SReplayOrder order;
         if(!execution.GetActiveOrder(index, order))
            continue;
         string label = "trade" + IntegerToString(order.id);
         uint entryInk = ColorToARGB(order.pending ? clrGold : clrDodgerBlue);
         bool selected = order.id == selectedId;
         double sl = selected && draggedLine == TRADE_SL_LINE ? dragPrice : order.sl;
         double tp = selected && draggedLine == TRADE_TP_LINE ? dragPrice : order.tp;
         DrawTradeLevel(order.entry, TradeEntryLabel(order), entryInk, order.pending, occupied, lanes, digits,
                        order.id, TRADE_ENTRY_LINE, selected);
         DrawTradeLevel(sl, label + " SL", ColorToARGB(clrTomato), order.pending, occupied, lanes, digits,
                        order.id, TRADE_SL_LINE, selected);
         DrawTradeLevel(tp, label + " TP", ColorToARGB(clrLimeGreen), order.pending, occupied, lanes, digits,
                        order.id, TRADE_TP_LINE, selected);
        }
     }

   void PaintRewardRiskFibo(const datetime t1, const datetime t2, const double sl,
                            const double entry, const uint ink)
     {
      if(entry == sl)
         return;
      int a = TimeToXCenter(t1), b = TimeToXCenter(t2);
      int left = MathMax(m_left_pad, MathMin(a,b)), right = MathMin(m_left_pad + m_plot_w, MathMax(a,b));
      if(right < left)
         return;
      double factors[9] = {0.0,0.5,1.0,2.0,3.0,4.0,5.0,6.0,7.0};
      string labels[9] = {"SL","2X","Entry","R1","R2","R3","R4","R5","R6"};
      m_canvas.FontSet("Consolas", -100);
      for(int i = 0; i < 9; i++)
        {
         double price = sl + (entry - sl) * factors[i];
         if(price < m_min_p || price > m_max_p)
            continue;
         int y = (int)MathRound(PriceToY(price, m_min_p, m_max_p, m_top_pad, m_plot_h));
         m_canvas.LineHorizontal(left, right, y, ink);
         int labelX = MathMax(left, right - m_canvas.TextWidth(labels[i]) - 3);
         m_canvas.TextOut(labelX, MathMax(m_top_pad, y - 13), labels[i], ink);
        }
      int x1,y1,x2,y2;
      ComputeTrendSegmentCoords(t1, sl, t2, entry, false, x1,y1,x2,y2);
      if(ClipSegmentToPlot(x1,y1,x2,y2))
        {
         int steps = MathMax(MathAbs(x2 - x1), MathAbs(y2 - y1));
         for(int i = 0; i < steps; i += 4)
            m_canvas.PixelSet(x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps, ink);
        }
     }

   void PaintRewardRisk(const datetime t1, const datetime t2, const double entry,
                        const double sl, const double tp, const int digits, const bool selected)
     {
      int a = TimeToXCenter(t1), b = TimeToXCenter(t2);
      int left = MathMax(m_left_pad, MathMin(a,b));
      int right = MathMin(m_left_pad + m_plot_w, MathMax(a,b));
      if(right <= left)
         return;
      double prices[3];
      prices[0] = entry; prices[1] = sl; prices[2] = tp;
      int y[3] = {0,0,0};
      for(int i = 0; i < 3; i++)
         y[i] = (int)MathRound(PriceToY(MathMax(m_min_p, MathMin(m_max_p, prices[i])),
                                       m_min_p, m_max_p, m_top_pad, m_plot_h));
      m_canvas.FillRectangle(left, MathMin(y[0],y[1]), right, MathMax(y[0],y[1]), ColorToARGB(C'94,42,48'));
      m_canvas.FillRectangle(left, MathMin(y[0],y[2]), right, MathMax(y[0],y[2]), ColorToARGB(C'33,79,59'));
      for(int i = 0; i < 3; i++)
         m_canvas.LineHorizontal(left, right, y[i], ColorToARGB(selected ? clrWhite : clrSilver));
      if(selected)
        {
         m_canvas.LineVertical(left, MathMin(y[1],y[2]), MathMax(y[1],y[2]), ColorToARGB(clrSilver));
         m_canvas.LineVertical(right, MathMin(y[1],y[2]), MathMax(y[1],y[2]), ColorToARGB(clrSilver));
        }
      double risk = MathAbs(entry - sl), reward = MathAbs(tp - entry);
      if(risk > 0)
        {
         m_canvas.FontSet("Consolas", -100);
         int textY = MathMax(m_top_pad, MathMin(m_top_pad + m_plot_h - 15, y[0] - 15));
         string label = (sl < entry ? "Long" : "Short") + StringFormat(" %.2fR | Risk %s | Reward %s",
                         reward / risk, DoubleToString(risk,digits), DoubleToString(reward,digits));
         m_canvas.TextOut(left + 4, textY, label, ColorToARGB(clrWhite));
        }
     }

   void Render(CBarProviderBase &provider,
               const CVirtualExecution &execution,
               const int priceDigits,
               const int emaPeriod,
               const int selectedTrade,
               const ENUM_TRADE_LINE draggedLine,
               const double dragPrice,
               const ENUM_TIMEFRAMES tf,
               const string statusLine,
               const bool showDayLevels,
               const bool showWeekLevels,
               const bool showDaySeparators,
               const bool showWeekSeparators,
               const CMarketSchedule &schedule,
               const ENUM_LAB_SESSION_MODE sessionMode,
               const ENUM_LAB_KEY_TIME_MODE keyTimeMode,
               const ENUM_DRAW_TOOL activeTool = TOOL_NONE,
               const bool hasPendingP1 = false,
               const datetime pendingT1 = 0,
               const double pendingP1 = 0.0,
               const bool shiftExtendPreview = false)
     {
      int curW = (int)ChartGetInteger(m_chart_id, CHART_WIDTH_IN_PIXELS);
      int curH = (int)ChartGetInteger(m_chart_id, CHART_HEIGHT_IN_PIXELS);
      if(curW <= 40 || curH <= 40)
         return;

      if(!EnsureCanvasObject(curW, curH))
         return;

      int totalBars = provider.GetBarCount(tf);
      datetime simT = provider.GetSimTime();
      if(simT != m_startup_data_time)
        {
         m_startup_data_summary = "";
         m_startup_suggestion = "";
        }
      if(totalBars <= 0)
        {
         m_drawn_count = 0;
         m_canvas.Erase(ColorToARGB(C'15,18,24', (uchar)255));
         m_canvas.FillRectangle(0, 0, m_width, 45, ColorToARGB(C'22,27,36', (uchar)255));
         m_canvas.FontSet("Consolas", -100);
         m_canvas.TextOut(12, 9, statusLine + " | Step to close first base bar", ColorToARGB(C'255,193,7', (uchar)255));
         m_canvas.TextOut(12, 21, m_startup_data_summary, ColorToARGB(clrSilver,255));
         m_canvas.TextOut(12, 33, m_startup_suggestion, ColorToARGB(clrSilver,255));
         m_canvas.Update(true);
         ChartRedraw(m_chart_id);
         return;
        }

      int visibleBars = m_context_fit_active ? MathMax(m_visible_bars, totalBars) : m_visible_bars;
      int safeRightOffset = MathMin(m_right_offset_bars, MathMax(0, totalBars - visibleBars));
      bool areaView = m_area_first > 0;
      if(areaView)
        {
         SSimBar newest;
         if(!provider.GetBar(tf, 0, newest))
            return;

         int seconds = PeriodSeconds(tf);
         long firstTime = (long)m_area_first - (long)m_area_first % seconds;
         long lastTime = (long)m_area_last - (long)m_area_last % seconds;
         int firstShift = (int)MathMax(0, MathMin(totalBars - 1, ((long)newest.time - firstTime) / seconds));
         safeRightOffset = m_area_following ? 0 :
                           (int)MathMax(0, MathMin(firstShift, ((long)newest.time - lastTime) / seconds));
         visibleBars = firstShift - safeRightOffset + 1;
        }
      m_right_offset_bars = safeRightOffset;

      bool interactivePreview = (activeTool != TOOL_NONE) || (m_edit_mode > 0) || m_has_hover;

      if(!m_first_frame && !interactivePreview &&
         simT == m_last_sim_time &&
         tf == m_last_tf &&
         visibleBars == m_last_visible_bars &&
         safeRightOffset == m_last_right_offset &&
         MathAbs(m_price_zoom_factor - m_last_zoom_factor) < 0.0001 &&
         m_width == m_last_w &&
         m_height == m_last_h &&
         m_shape_count == m_last_shape_count &&
         m_selected_shape_idx == m_last_selected_idx)
        {
         return;
        }

      int newestShift = safeRightOffset;
      int oldestShift = MathMin(totalBars - 1, newestShift + visibleBars - 1);
      int capacity = oldestShift - newestShift + 1;
      if(m_area_following)
         capacity = MathMin(capacity, m_area_slots - m_right_shift_bars);
      if(capacity <= 0)
         return;

      double minP = DBL_MAX;
      double maxP = -DBL_MAX;
      SSimBar bars[];
      if(ArrayResize(bars, capacity) != capacity)
         return;

      int drawCount = 0;
      // Weekend and holiday slots are skipped. The limit counts actual candles.
      for(int s = newestShift; s <= oldestShift && drawCount < capacity; s++)
        {
         SSimBar b;
         if(provider.GetBar(tf, s, b))
           {
            bars[capacity - 1 - drawCount] = b;
            minP = MathMin(minP, b.low);
            maxP = MathMax(maxP, b.high);
            drawCount++;
           }
        }

      int offset = capacity - drawCount;
      if(offset > 0)
         for(int i = 0; i < drawCount; i++)
            bars[i] = bars[i + offset];

      if(drawCount <= 0 || minP == DBL_MAX || maxP == -DBL_MAX)
        {
         m_drawn_count = 0;
         m_canvas.Erase(ColorToARGB(C'15,18,24',255));
         m_canvas.FontSet("Consolas",-100);
         m_canvas.TextOut(12,9,"Provider returned no valid bars",ColorToARGB(clrWhite,255));
         m_canvas.Update(true);
         return;
        }

      if(maxP <= minP)
         maxP = minP + _Point * 10.0;

      double visibleLow = minP;
      double visibleHigh = maxP;
      if(m_price_locked)
        {
         minP = m_zoom_min_price;
         maxP = m_zoom_max_price;
        }
      double rawSpan  = (maxP - minP) * (m_price_locked ? 1.0 : 1.16);
      double midP     = 0.5 * (maxP + minP);
      double halfSpan = 0.5 * rawSpan * m_price_zoom_factor;
      minP = midP - halfSpan;
      maxP = midP + halfSpan;
      if(safeRightOffset == 0 && (m_area_following || !areaView))
        {
         double replayLow = bars[drawCount - 1].low;
         double replayHigh = bars[drawCount - 1].high;
         if(m_area_following)
            for(int i = drawCount - 2; i >= 0 && bars[i].time > m_area_last; i--)
              {
               replayLow = MathMin(replayLow, bars[i].low);
               replayHigh = MathMax(replayHigh, bars[i].high);
              }

         double bid = provider.GetCurrentBid();
         double ask = provider.GetCurrentAsk();
         if(bid > 0.0 && ask >= bid)
           {
            replayLow = MathMin(replayLow, bid);
            replayHigh = MathMax(replayHigh, ask);
           }
         double edgeBuffer = (maxP - minP) * 0.04;
         if(replayLow < minP + edgeBuffer || replayHigh > maxP - edgeBuffer)
           {
            double fitLow = MathMin(minP, MathMin(visibleLow, replayLow));
            double fitHigh = MathMax(maxP, MathMax(visibleHigh, replayHigh));
            double padding = (fitHigh - fitLow) * 0.08;
            minP = fitLow - padding;
            maxP = fitHigh + padding;
           }
        }

      m_canvas.Erase(ColorToARGB(C'15,18,24', (uchar)255));

      m_left_pad   = 14;
      m_right_pad  = 92;
      m_bottom_pad = 28;
      m_plot_w     = MathMax(40, m_width - m_left_pad - m_right_pad);
      m_plot_h     = MathMax(40, m_height - m_top_pad - m_bottom_pad);
      m_min_p      = minP;
      m_max_p      = maxP;
      m_tf_sec     = MathMax(60, PeriodSeconds(tf));

      int rightMarginBars = m_right_shift_bars;
      int totalSlots = MathMax(visibleBars, drawCount) + rightMarginBars;
      if(areaView)
         totalSlots = MathMax(m_area_slots, drawCount + rightMarginBars);
      m_step_x          = (double)m_plot_w / (double)MathMax(1, totalSlots);

      int rawBodyW = MathMax(1, (int)MathFloor(m_step_x * 0.66));
      int bodyW    = ((rawBodyW % 2) == 0) ? (rawBodyW + 1) : rawBodyW;
      m_half_body  = bodyW / 2;

      m_view_start_time    = bars[0].time;
      m_drawn_count        = drawCount;
      m_drawn_right_offset = safeRightOffset;
      ArrayResize(m_drawn_bars, drawCount);
      for(int k = 0; k < drawCount; k++)
         m_drawn_bars[k] = bars[k];

      uint gridColor = ColorToARGB(C'30,36,48', (uchar)255);
      uint textColor = ColorToARGB(C'200,210,225', (uchar)255);
      m_canvas.FontSet("Consolas", -100);

      m_canvas.LineVertical(m_left_pad + m_plot_w, m_top_pad, m_top_pad + m_plot_h,
                            ColorToARGB(C'80,95,120',255));
      for(int g = 0; g <= 4; g++)
        {
         double pLevel = minP + (maxP - minP) * ((double)g / 4.0);
         int yGrid = (int)MathRound(PriceToY(pLevel, minP, maxP, m_top_pad, m_plot_h));
         m_canvas.LineHorizontal(m_left_pad, m_left_pad + m_plot_w, yGrid, gridColor);
         m_canvas.TextOut(m_left_pad + m_plot_w + 6, yGrid - 7, DoubleToString(pLevel, _Digits), textColor);
        }

      datetime levelTime = simT;
      if(safeRightOffset > 0)
         levelTime = (datetime)MathMin(simT, bars[drawCount - 1].time + m_tf_sec);

      if(sessionMode == LAB_SESSION_EXPANDED)
         DrawSessions(provider, schedule, levelTime, sessionMode);

      if(showDaySeparators || showWeekSeparators)
        {
         uint dayColour = ColorToARGB(C'67,79,98',255);
         uint weekColour = ColorToARGB(C'224,172,85',255);
         if(showWeekSeparators)
           {
            string weekDate = StringSubstr(TimeToString(LabMarketPeriodStart(levelTime, true), TIME_DATE), 5);
            m_canvas.TextOut(m_left_pad + 4, m_top_pad + 3, "Week of Mon " + weekDate, weekColour);
           }
         int lastLabelX = m_left_pad + (showWeekSeparators ? 110 : 0);
         for(int i = 1; i < drawCount; i++)
           {
            datetime day = LabMarketPeriodStart(bars[i].time, false);
            if(day == LabMarketPeriodStart(bars[i - 1].time, false))
               continue;

            datetime week = LabMarketPeriodStart(day, true);
            bool newWeek = week != LabMarketPeriodStart(bars[i - 1].time, true);
            bool markWeek = showWeekSeparators && newWeek;
            if(!markWeek && !showDaySeparators)
               continue;

            int x = m_left_pad + (int)MathRound(i * m_step_x);
            uint colour = markWeek ? weekColour : dayColour;
            m_canvas.LineVertical(x, m_top_pad, m_top_pad + m_plot_h, colour);
            if(markWeek || x - lastLabelX >= 46)
              {
               string date = StringSubstr(TimeToString(markWeek ? week : day, TIME_DATE), 5);
               string label = markWeek ? "MON " + date : date;
               m_canvas.TextOut(x + 3, m_top_pad + (markWeek ? 17 : 3), label,
                                markWeek ? weekColour : textColor);
               lastLabelX = x;
              }
           }
        }

      if(showDayLevels || showWeekLevels)
        {
         if(levelTime != m_market_view_time)
           {
            provider.GetMarketLevelsAt(levelTime, m_market_view_levels);
            m_market_view_time = levelTime;
           }
         if(showDayLevels)
            DrawMarketRange(m_market_view_levels.previous_day, "PD", ColorToARGB(C'95,156,195',255), 0);
         if(showWeekLevels)
            DrawMarketRange(m_market_view_levels.previous_week, "PW", ColorToARGB(C'166,143,211',255), 1);
        }
      for(int sIdx = 0; sIdx < m_shape_count; sIdx++)
        {
         SSimShape sh = m_shapes[sIdx];
         bool isSel = (sIdx == m_selected_shape_idx);
         uchar baseAlpha = isSel ? (uchar)255 : (uchar)210;
         uint baseCol = ColorToARGB(sh.col, baseAlpha);
         uint selHandleCol = ColorToARGB(C'255,255,255', (uchar)255);
         uint handleBorder = ColorToARGB(C'15,18,24', (uchar)255);

         if(sh.kind == SHAPE_RR)
            PaintRewardRisk(sh.t1, sh.t2, sh.p1, sh.p2, sh.p3, priceDigits, isSel);
         else if(sh.kind == SHAPE_BOX)
           {
            int bx1 = TimeToXCenter(sh.t1) - m_half_body;
            int bx2 = TimeToXCenter(sh.t2) + m_half_body;
            int by1 = (int)MathRound(PriceToY(sh.p2, minP, maxP, m_top_pad, m_plot_h));
            int by2 = (int)MathRound(PriceToY(sh.p1, minP, maxP, m_top_pad, m_plot_h));

            int rx1 = MathMax(m_left_pad, MathMin(m_left_pad + m_plot_w, MathMin(bx1, bx2)));
            int rx2 = MathMax(m_left_pad, MathMin(m_left_pad + m_plot_w, MathMax(bx1, bx2)));
            int ry1 = MathMax(m_top_pad,  MathMin(m_top_pad + m_plot_h,  MathMin(by1, by2)));
            int ry2 = MathMax(m_top_pad,  MathMin(m_top_pad + m_plot_h,  MathMax(by1, by2)));

            if(rx2 > rx1 && ry2 > ry1)
              {
               uchar fillAlpha = isSel ? (uchar)65 : (uchar)42;
               m_canvas.FillRectangle(rx1, ry1, rx2, ry2, ColorToARGB(sh.col, fillAlpha));
               m_canvas.LineHorizontal(rx1, rx2, ry1, baseCol);
               m_canvas.LineHorizontal(rx1, rx2, ry2, baseCol);
               m_canvas.LineVertical(rx1, ry1, ry2, baseCol);
               m_canvas.LineVertical(rx2, ry1, ry2, baseCol);
               if(isSel)
                 {
                  m_canvas.FillRectangle(rx1 - 5, ry1 - 5, rx1 + 5, ry1 + 5, handleBorder);
                  m_canvas.FillRectangle(rx1 - 4, ry1 - 4, rx1 + 4, ry1 + 4, selHandleCol);
                  m_canvas.FillRectangle(rx2 - 5, ry2 - 5, rx2 + 5, ry2 + 5, handleBorder);
                  m_canvas.FillRectangle(rx2 - 4, ry2 - 4, rx2 + 4, ry2 + 4, selHandleCol);
                 }
              }
           }
         else if(sh.kind == SHAPE_TREND || sh.kind == SHAPE_RR_FIB)
           {
            int x1, y1, x2, y2;
            ComputeTrendSegmentCoords(sh.t1, sh.p1, sh.t2, sh.p2, sh.extend_right, x1, y1, x2, y2);
            if(sh.kind == SHAPE_RR_FIB)
               PaintRewardRiskFibo(sh.t1, sh.t2, sh.p1, sh.p2, baseCol);
            if(ClipSegmentToPlot(x1, y1, x2, y2))
              {
               if(sh.kind == SHAPE_TREND)
                  m_canvas.Line(x1, y1, x2, y2, baseCol);
               if(isSel)
                 {
                  int ax1 = TimeToXCenter(sh.t1);
                  int ay1 = (int)MathRound(PriceToY(sh.p1, minP, maxP, m_top_pad, m_plot_h));
                  int ax2 = TimeToXCenter(sh.t2);
                  int ay2 = (int)MathRound(PriceToY(sh.p2, minP, maxP, m_top_pad, m_plot_h));
                  m_canvas.FillRectangle(ax1 - 5, ay1 - 5, ax1 + 5, ay1 + 5, handleBorder);
                  m_canvas.FillRectangle(ax1 - 4, ay1 - 4, ax1 + 4, ay1 + 4, selHandleCol);
                  m_canvas.FillRectangle(ax2 - 5, ay2 - 5, ax2 + 5, ay2 + 5, handleBorder);
                  m_canvas.FillRectangle(ax2 - 4, ay2 - 4, ax2 + 4, ay2 + 4, selHandleCol);
                 }
              }
           }
         else if(sh.kind == SHAPE_HLINE)
           {
            int hy = (int)MathRound(PriceToY(sh.p1, minP, maxP, m_top_pad, m_plot_h));
            if(hy >= m_top_pad && hy <= (m_top_pad + m_plot_h))
              {
               m_canvas.LineHorizontal(m_left_pad, m_left_pad + m_plot_w, hy, baseCol);
               m_canvas.TextOut(m_left_pad + m_plot_w + 6, hy - 7, DoubleToString(sh.p1, _Digits), ColorToARGB(sh.col, (uchar)255));
               if(isSel)
                 {
                  int hx = MathMax(m_left_pad + 8, MathMin(m_left_pad + m_plot_w - 8, TimeToXCenter(sh.t1)));
                  m_canvas.FillRectangle(hx - 5, hy - 5, hx + 5, hy + 5, handleBorder);
                  m_canvas.FillRectangle(hx - 4, hy - 4, hx + 4, hy + 4, selHandleCol);
                 }
              }
           }
        }

      if(activeTool != TOOL_NONE && activeTool != TOOL_ZOOM_AREA && m_has_hover)
        {
         uint prevCol = ColorToARGB(C'255,215,64', (uchar)230);
         if(activeTool == TOOL_RR && hasPendingP1)
            PaintRewardRiskFibo(m_hover_t, pendingT1, m_hover_p, pendingP1, ColorToARGB(clrSilver));
         else if(activeTool == TOOL_HLINE)
           {
            int hy = (int)MathRound(PriceToY(m_hover_p, minP, maxP, m_top_pad, m_plot_h));
            if(hy >= m_top_pad && hy <= (m_top_pad + m_plot_h))
              {
               m_canvas.LineHorizontal(m_left_pad, m_left_pad + m_plot_w, hy, prevCol);
               m_canvas.TextOut(m_left_pad + m_plot_w + 6, hy - 7, DoubleToString(m_hover_p, _Digits), prevCol);
              }
           }
         else if(hasPendingP1)
           {
            if(activeTool == TOOL_BOX)
              {
               int bx1 = TimeToXCenter(pendingT1) - m_half_body;
               int bx2 = TimeToXCenter(m_hover_t) + m_half_body;
               int by1 = (int)MathRound(PriceToY(m_hover_p, minP, maxP, m_top_pad, m_plot_h));
               int by2 = (int)MathRound(PriceToY(pendingP1, minP, maxP, m_top_pad, m_plot_h));
               int rx1 = MathMax(m_left_pad, MathMin(m_left_pad + m_plot_w, MathMin(bx1, bx2)));
               int rx2 = MathMax(m_left_pad, MathMin(m_left_pad + m_plot_w, MathMax(bx1, bx2)));
               int ry1 = MathMax(m_top_pad,  MathMin(m_top_pad + m_plot_h,  MathMin(by1, by2)));
               int ry2 = MathMax(m_top_pad,  MathMin(m_top_pad + m_plot_h,  MathMax(by1, by2)));
               if(rx2 > rx1 && ry2 > ry1)
                 {
                  m_canvas.FillRectangle(rx1, ry1, rx2, ry2, ColorToARGB(C'255,193,7', (uchar)45));
                  m_canvas.LineHorizontal(rx1, rx2, ry1, prevCol);
                  m_canvas.LineHorizontal(rx1, rx2, ry2, prevCol);
                  m_canvas.LineVertical(rx1, ry1, ry2, prevCol);
                  m_canvas.LineVertical(rx2, ry1, ry2, prevCol);
                 }
              }
            else if(activeTool == TOOL_TREND)
              {
               int x1, y1, x2, y2;
               ComputeTrendSegmentCoords(pendingT1, pendingP1, m_hover_t, m_hover_p, shiftExtendPreview, x1, y1, x2, y2);
               if(ClipSegmentToPlot(x1, y1, x2, y2))
                  m_canvas.Line(x1, y1, x2, y2, prevCol);
              }
           }
         else
           {
            int px = TimeToXCenter(m_hover_t);
            int py = (int)MathRound(PriceToY(m_hover_p, minP, maxP, m_top_pad, m_plot_h));
            m_canvas.LineVertical(px, m_top_pad, m_top_pad + m_plot_h, prevCol);
            m_canvas.LineHorizontal(m_left_pad, m_left_pad + m_plot_w, py, prevCol);
           }
        }

      uint bullCol = ColorToARGB(C'38,166,154', (uchar)255);
      uint bearCol = ColorToARGB(C'239,83,80', (uchar)255);
      uint formCol = ColorToARGB(C'255,193,7', (uchar)255);

      for(int i = 0; i < drawCount; i++)
        {
         int cx = m_left_pad + (int)MathRound(((double)i + 0.5) * m_step_x);
         int yO = (int)MathRound(PriceToY(bars[i].open,  minP, maxP, m_top_pad, m_plot_h));
         int yC = (int)MathRound(PriceToY(bars[i].close, minP, maxP, m_top_pad, m_plot_h));
         int yH = (int)MathRound(PriceToY(bars[i].high,  minP, maxP, m_top_pad, m_plot_h));
         int yL = (int)MathRound(PriceToY(bars[i].low,   minP, maxP, m_top_pad, m_plot_h));

         bool isForming = (i == drawCount - 1 && safeRightOffset == 0 && bars[i].time + m_tf_sec > simT);
         uint col = isForming ? formCol : ((bars[i].close >= bars[i].open) ? bullCol : bearCol);

         int plotBottom = m_top_pad + m_plot_h;
         if(yH <= plotBottom && yL >= m_top_pad)
            m_canvas.LineVertical(cx, MathMax(yH, m_top_pad), MathMin(yL, plotBottom), col);

         int topY = MathMin(yO, yC);
         int botY = MathMax(yO, yC);
         if(botY - topY < 1)
            botY = topY + 1;

         int x0 = cx - m_half_body;
         int x1 = cx + m_half_body;
         if(topY <= plotBottom && botY >= m_top_pad)
            m_canvas.FillRectangle(x0, MathMax(topY, m_top_pad), x1, MathMin(botY, plotBottom), col);
        }

      if(sessionMode == LAB_SESSION_COMPACT)
         DrawSessions(provider, schedule, levelTime, sessionMode);
      if(keyTimeMode != LAB_KEY_TIME_OFF)
         DrawKeyTimes(schedule, levelTime, keyTimeMode);

      int axisY = m_top_pad + m_plot_h;
      int plotRight = m_left_pad + m_plot_w;
      if(axisY + 20 < m_height)
        {
         uint axisColor = ColorToARGB(C'80,95,120',255);
         m_canvas.FillRectangle(m_left_pad, axisY + 1, plotRight, m_height - 1,
                                ColorToARGB(C'22,27,36',255));
         m_canvas.LineHorizontal(m_left_pad, plotRight, axisY, axisColor);
         int labelStride = MathMax(1, (int)MathCeil(104.0 / m_step_x));
         for(int i = 0; i < drawCount; i += labelStride)
           {
            int x = m_left_pad + (int)MathRound((i + 0.5) * m_step_x);
            if(x + 98 > plotRight)
               break;
            m_canvas.LineVertical(x, axisY, axisY + 4, axisColor);
            string stamp = TimeToString(bars[i].time, TIME_DATE | TIME_MINUTES);
            m_canvas.TextOut(x + 2, axisY + 7, StringSubstr(stamp, 5), textColor);
           }
        }

      string viewStatus = (m_context_fit_active ? "LIVE + CONTEXT | " : "LIVE | ") + statusLine;
      if(safeRightOffset > 0)
         viewStatus = "HISTORY | " + statusLine + StringFormat(" | Offset=-%d", safeRightOffset);
      else
        {
         SSimBar frontier;
         if(provider.GetBar(tf, 0, frontier) && bars[drawCount - 1].time == frontier.time)
           {
            double bid = provider.GetCurrentBid();
            double ask = provider.GetCurrentAsk();
            string closeText = DoubleToString(bars[drawCount - 1].close, _Digits);
            string bidText = DoubleToString(bid, _Digits);
            if(bidText == closeText)
              {
               int plotBottom = m_top_pad + m_plot_h;
               int yBid = (int)MathRound(PriceToY(bid, minP, maxP, m_top_pad, m_plot_h));
               int yAsk = (int)MathRound(PriceToY(ask, minP, maxP, m_top_pad, m_plot_h));
               if(yBid >= m_top_pad && yBid <= plotBottom)
                  m_canvas.LineHorizontal(m_left_pad, m_left_pad + m_plot_w, yBid, ColorToARGB(C'100,181,246',230));
               if(yAsk >= m_top_pad && yAsk <= plotBottom)
                  m_canvas.LineHorizontal(m_left_pad, m_left_pad + m_plot_w, yAsk, ColorToARGB(C'255,138,101',210));
               viewStatus += " | Bid=" + bidText + " Ask=" + DoubleToString(ask, _Digits);
              }
           }
        }

      m_canvas.FillRectangle(0, 0, m_width, 45, ColorToARGB(C'22,27,36', (uchar)255));
      string toolInfo   = "";
      if(activeTool == TOOL_ZOOM_AREA)
         toolInfo = " | Zoom Area: Drag, Esc cancels";
      else if(activeTool == TOOL_RR)
         toolInfo = hasPendingP1 ? " | R/R Fibo: Click SL" : " | R/R Fibo: Click Entry";
      else if(activeTool == TOOL_BOX)
         toolInfo = hasPendingP1 ? " | BOX: Click/Drag 2nd corner" : " | BOX: Click 1st corner";
      else if(activeTool == TOOL_TREND)
         toolInfo = hasPendingP1 ? (shiftExtendPreview ? " | TREND(RAY+Shift): Click 2nd pt" : " | TREND: Click 2nd pt") : " | TREND: Click 1st pt";
      else if(activeTool == TOOL_HLINE)
         toolInfo = " | HLINE: Click price level";
      else if(m_edit_mode == 2 || m_edit_mode == 4)
         toolInfo = " | EDIT P1: Drag/Click";
      else if(m_edit_mode == 3 || m_edit_mode == 5)
         toolInfo = " | EDIT P2: Drag/Click";
      else if(m_edit_mode == 1)
         toolInfo = " | MOVE: Drag/Click";
      else
         toolInfo = StringFormat(" | Shapes=%d (Sel=%d)", m_shape_count, GetSelectedShapeId());

      if(m_area_dragging)
        {
         int left = MathMin(m_area_x1, m_area_x2);
         int right = MathMax(m_area_x1, m_area_x2);
         int top = MathMin(m_area_y1, m_area_y2);
         int bottom = MathMax(m_area_y1, m_area_y2);
         uint outline = ColorToARGB(C'120,190,245',255);
         m_canvas.BlendSelection(left, top, right, bottom);
         m_canvas.Rectangle(left, top, right, bottom, outline);
        }

      m_canvas.TextOut(12, 21, m_startup_data_summary, ColorToARGB(clrSilver,255));
      m_canvas.TextOut(12, 33, m_startup_suggestion, ColorToARGB(clrSilver,255));
      if(safeRightOffset > 0 && (showDayLevels || showWeekLevels))
         viewStatus += " | Levels @ " + TimeToString(levelTime, TIME_DATE | TIME_MINUTES);
      if(showWeekLevels && !m_market_view_levels.previous_week.valid)
         viewStatus += " | PW unavailable";
      m_canvas.TextOut(12, 9, viewStatus + StringFormat(" | Win=%d", areaView ? drawCount : visibleBars) + toolInfo, ColorToARGB(C'235,240,248', (uchar)255));

      if(emaPeriod > 0)
        {
         SClosedEmaPoint ema[];
         int count = provider.CopyClosedEma(tf, emaPeriod, bars[0].time, bars[drawCount - 1].time, ema);
         uint ink = ColorToARGB(C'245,181,74');
         for(int i = 1; i < count; i++)
           {
            int x1 = TimeToXCenter(ema[i-1].time), x2 = TimeToXCenter(ema[i].time);
            int y1 = (int)MathRound(PriceToY(ema[i-1].value, minP, maxP, m_top_pad, m_plot_h));
            int y2 = (int)MathRound(PriceToY(ema[i].value, minP, maxP, m_top_pad, m_plot_h));
            if(ClipSegmentToPlot(x1,y1,x2,y2))
               m_canvas.Line(x1,y1,x2,y2,ink);
           }
        }
      DrawTradeOrders(execution, priceDigits, selectedTrade, draggedLine, dragPrice);
      if(m_trade_label != "")
        {
         DrawMarketLevel(m_trade_entry, m_trade_label, ColorToARGB(clrDodgerBlue), 1);
         if(m_trade_sl != 0.0)
            DrawMarketLevel(m_trade_sl, "SL", ColorToARGB(clrTomato), 1);
         if(m_trade_tp != 0.0)
            DrawMarketLevel(m_trade_tp, "TP", ColorToARGB(clrLimeGreen), 1);
        }
      if(m_has_hover && m_trade_cursor != "")
        {
         uint guide = ColorToARGB(clrGold);
         m_canvas.Line(m_left_pad, m_hover_y, m_left_pad + m_plot_w - 1, m_hover_y, guide);
         m_canvas.FontSet("Consolas", -100);
         int labelWidth = m_canvas.TextWidth(m_trade_cursor) + 10;
         int x = MathMax(m_left_pad, MathMin(m_hover_x + 12, m_left_pad + m_plot_w - labelWidth));
         int y = MathMax(m_top_pad, m_hover_y - 18);
         m_canvas.FillRectangle(x, y, x + labelWidth, y + 15, ColorToARGB(C'22,27,36'));
         m_canvas.TextOut(x + 5, y + 2, m_trade_cursor, guide);
        }
      m_canvas.Update(true);
      ChartRedraw(m_chart_id);

      if(m_first_frame)
         Print("[MT4BL] First frame submitted bars=",drawCount," min=",minP," max=",maxP);
      m_first_frame=false;
      m_last_sim_time     = simT;
      m_last_tf           = tf;
      m_last_visible_bars = visibleBars;
      m_last_right_offset = safeRightOffset;
      m_last_zoom_factor  = m_price_zoom_factor;
      m_last_w            = m_width;
      m_last_h            = m_height;
      m_last_shape_count  = m_shape_count;
      m_last_selected_idx = m_selected_shape_idx;
     }
  };

